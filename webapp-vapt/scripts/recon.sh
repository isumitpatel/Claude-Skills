#!/usr/bin/env bash
# Phase 02-04 collection: passive recon, active enumeration, technology profiling.
#
#   bash recon.sh <target-domain> [engagement-dir] [page-list-file] [--proxy URL]
#
# page-list-file: optional, one path per line. The JS harvest fetches each of
# them and reports the per-page chunk delta. Chunks differ per route, so a
# landing-page-only harvest sees a fraction of the client-side surface.
# Omitted -> the sitemap is used, else a small default page set.
#
# --proxy URL: route all HTTP/HTTPS curl calls through the given proxy
# (e.g. http://127.0.0.1:8080). Steps that cannot traverse an HTTP proxy
# (DNS resolution, TLS handshake, raw-TCP port scan) are recorded as
# "Blocked (proxy channel)" in the summary — the AUDIT-20260929-4 channel
# declaration, produced mechanically.
#
# Writes raw intel to <engagement-dir>/intel/. Output is INTELLIGENCE, never a
# finding — every observation still requires manual interpretation and the
# Phase 13 verification gate before it can be reported.
#
# Degrades gracefully when optional tools are missing. Requires: curl.
# Optional: openssl, dig/nslookup, jq, python3.

set -uo pipefail

# Parse --proxy from any position in the argument list.
PROXY=""
POSITIONAL=()
for arg in "$@"; do
  case "$arg" in
    --proxy) PROXY="__next__" ;;
    --proxy=*) PROXY="${arg#--proxy=}" ;;
    *)
      if [ "$PROXY" = "__next__" ]; then
        PROXY="$arg"
      else
        POSITIONAL+=("$arg")
      fi
      ;;
  esac
done
set -- "${POSITIONAL[@]+"${POSITIONAL[@]}"}"

TARGET="${1:-}"
ENGDIR="${2:-./vapt-${TARGET}}"

if [ -z "$TARGET" ]; then
  echo "usage: bash recon.sh <target-domain> [engagement-dir] [page-list-file] [--proxy URL]" >&2
  exit 1
fi

TARGET="${TARGET#http://}"; TARGET="${TARGET#https://}"; TARGET="${TARGET%%/*}"
# Host-namespace the intel output. recon.sh writes fixed filenames (phase-02-dns.md,
# phase-03-network-exposure.md, 00-summary.md, ...); running it for a second host into
# the same intel/ silently OVERWRITES the first host's artifacts, and on Windows/Git-Bash
# a shorter re-write can even byte-splice stale content into the new file. Namespacing by
# host makes multi-host engagements safe and keeps every artifact host-attributable.
# Override with a 4th arg if a flat layout is genuinely wanted.
HOSTSLUG=$(printf '%s' "$TARGET" | tr -c 'A-Za-z0-9._-' '_')
INTEL="${4:-$ENGDIR/intel/$HOSTSLUG}"
mkdir -p "$INTEL"

UA="Mozilla/5.0 (VAPT-Assessment; authorized-security-testing)"
CURL=(curl -sS --max-time 20 -A "$UA")
if [ -n "$PROXY" ]; then
  CURL+=(-x "$PROXY")
fi

have() { command -v "$1" >/dev/null 2>&1; }
hr() { printf '\n%s\n' "----------------------------------------------------------------"; }

# Resolve a Python that actually RUNS, not merely one that exists on PATH.
# Windows ships an "App Execution Alias" - a real, executable file named python3
# that satisfies `command -v` and does nothing but print
#   "Python was not found; run without arguments to install from the Microsoft Store"
# A presence check (`have python3`) therefore passes while every invocation fails,
# silently producing no output. Test function, not presence.
PYBIN=""
for _c in python3 python py; do
  if command -v "$_c" >/dev/null 2>&1 && "$_c" -c 'import sys; sys.exit(0)' >/dev/null 2>&1; then
    PYBIN=$(command -v "$_c"); break
  fi
done
[ -n "$PYBIN" ] && echo "  [python] using $PYBIN" || echo "  [python] no working interpreter - text fallbacks will be used"

# Assert that a step actually produced an artifact. An empty result and a failed
# step look identical on disk; never let the second be recorded as the first.
require_output() {  # require_output <file> <step-name>
  if [ ! -s "$1" ]; then
    echo "  *** STEP PRODUCED NO OUTPUT: $2"
    echo "  *** Do NOT record this step as performed. Re-run it manually before"
    echo "  *** relying on any 'nothing found' conclusion that depends on it."
    echo "$2" >> "$INTEL/.failed-steps"
    return 1
  fi
  return 0
}

echo "=================================================================="
echo "  RECON — $TARGET"
echo "  Output: $INTEL"
[ -n "$PROXY" ] && echo "  Proxy: $PROXY"
echo "=================================================================="
echo "  NOTE: authorized testing only. This script performs read-only"
echo "        requests and does not attempt exploitation."
if [ -n "$PROXY" ]; then
  echo
  echo "  PROXY MODE: HTTP-layer steps route through $PROXY."
  echo "  Steps that cannot traverse an HTTP proxy (DNS, TLS handshake,"
  echo "  raw-TCP port scan) are recorded as 'Blocked (proxy channel)'."
fi
echo

# ---------------------------------------------------------------- DNS --------
{
  echo "# DNS — $TARGET"
  if [ -n "$PROXY" ]; then
    echo "## Blocked (proxy channel)"
    echo "DNS resolution cannot traverse an HTTP proxy. The records below"
    echo "would reflect the runner's resolver, not the proxy's network view."
    echo "Collect DNS manually from a host that shares the proxy's network."
  elif have dig; then
    for rec in A AAAA CNAME MX NS TXT CAA SOA; do
      echo; echo "## $rec"
      dig +short "$TARGET" "$rec" 2>/dev/null
    done
    echo; echo "## SPF / DMARC"
    dig +short TXT "$TARGET" 2>/dev/null | grep -i spf
    dig +short TXT "_dmarc.$TARGET" 2>/dev/null
  elif have nslookup; then
    nslookup "$TARGET" 2>/dev/null
    echo; echo "## MX"; nslookup -type=MX "$TARGET" 2>/dev/null
    echo; echo "## TXT"; nslookup -type=TXT "$TARGET" 2>/dev/null
  else
    echo "(no dig/nslookup available)"
  fi
} > "$INTEL/phase-02-dns.md" 2>&1
echo "[+] DNS               -> phase-02-dns.md"

# -------------------------------------------------- CT SUBDOMAIN ENUM --------
# Queries crt.sh (a public third-party CT aggregator) - no traffic reaches the
# target. Discovery is in scope; TESTING any host found here is NOT, unless the
# engagement authorization names it. See SKILL.md "When recon reveals more
# estate than the authorization covers".
APEX_DOMAIN=$(echo "$TARGET" | awk -F. '{ if (NF>=2) print $(NF-1)"."$NF; else print $0 }')
{
  echo "# Certificate Transparency subdomain enumeration - $APEX_DOMAIN"
  echo "# Source: crt.sh (public third-party). No packets sent to the target."
  echo
  # crt.sh 502s frequently. Keep this FAST-FAILING: it is optional passive intel and
  # must not hold up the rest of the recon run. Two short attempts, then move on.
  # Never overwrite an existing subdomains.txt on failure.
  for attempt in 1 2; do
    "${CURL[@]}" --max-time 25 -H 'Accept: application/json' \
      "https://crt.sh/?q=%.$APEX_DOMAIN&output=json" -o "$INTEL/.crt.json" 2>/dev/null
    if head -c 1 "$INTEL/.crt.json" 2>/dev/null | grep -q '\['; then
      echo "  crt.sh responded on attempt $attempt"
      break
    fi
    echo "  (attempt $attempt: no JSON - crt.sh is frequently 502)"
    [ "$attempt" = 1 ] && sleep 3
  done

  if head -c 1 "$INTEL/.crt.json" 2>/dev/null | grep -q '\['; then
    if [ -n "$PYBIN" ]; then
      PY="$PYBIN"
      "$PY" - "$INTEL/.crt.json" "$INTEL/subdomains.txt" <<'PYEOF'
import json, sys, re
raw, out = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(raw, encoding="utf-8"))
except Exception as e:
    print("  parse failed:", e); raise SystemExit
names = set()
for row in data:
    blob = str(row.get("name_value", "")) + "\n" + str(row.get("common_name", ""))
    for n in blob.split("\n"):
        n = n.strip().lower().lstrip("*.")
        if n and " " not in n and "." in n:
            names.add(n)
open(out, "w").write("\n".join(sorted(names)))
print("  CT entries parsed :", len(data))
print("  unique names      :", len(names))
print()
buckets = {
    "non-prod (dev/stg/uat/test)": r"dev|stg|stag|uat|test|qa|sandbox|demo|preprod",
    "auth / identity  [HIGH BLAST RADIUS]": r"auth|sso|idp|login|adfs|okta|ping|identity",
    "api / integration": r"api|gw|gateway|integration|soa|esb|mule",
    "admin / internal / cicd": r"admin|internal|intranet|mgmt|console|jenkins|git|jira|kibana|elastic",
    "erp / finance": r"erp|sap|oracle|ebs|fusion|finance|invoice|billing|pay",
}
for label, pat in buckets.items():
    hits = sorted(x for x in names if re.search(pat, x))
    print(f"  --- {label} ({len(hits)})")
    for h in hits[:20]:
        print("     ", h)
    if len(hits) > 20:
        print(f"      ... +{len(hits)-20} more")
    print()
PYEOF
    else
      grep -oE '"(name_value|common_name)":"[^"]+"' "$INTEL/.crt.json" \
        | cut -d'"' -f4 | tr -d '*' | sed 's/^\.//' | sort -u > "$INTEL/subdomains.txt"
      echo "  unique names: $(wc -l < "$INTEL/subdomains.txt") (python unavailable, unfiltered)"
    fi
  else
    echo "  crt.sh did not respond. This block fast-fails by design so the rest of"
    echo "  recon is not delayed; any existing subdomains.txt was left untouched."
    echo
    echo "  Re-run just this step later (crt.sh is usually up within a few minutes):"
    echo "    curl -sS --max-time 120 -H 'Accept: application/json' \\"
    echo "      'https://crt.sh/?q=%.$APEX_DOMAIN&output=json' -o crt.json"
    echo
    echo "  Or enumerate by another route:"
    echo "    - TLS SAN list from phase-02-tls.md (already collected)"
    echo "    - https://crt.sh/?q=%.$APEX_DOMAIN  (HTML view, often up when JSON is not)"
    echo "    - other CT aggregators, or an authorized DNS brute-force"
  fi
  rm -f "$INTEL/.crt.json"
  echo
  echo "SCOPE WARNING: hosts listed here are DISCOVERED, not authorized. Do not send"
  echo "any request to them until the engagement lead confirms they are in scope."
} > "$INTEL/phase-02-subdomains.md" 2>&1
echo "[+] CT subdomains     -> phase-02-subdomains.md"
require_output "$INTEL/subdomains.txt" "CT subdomain enumeration (phase-02-subdomains.md)" || true

# ------------------------------------------------- DNS HOSTNAME SWEEP --------
# Certificate Transparency only sees names that were issued a certificate. Hosts
# behind a wildcard cert, on plain HTTP, or serving a non-web service are invisible
# to it. This resolver-only sweep catches those. No packet reaches the target.
#
# A WILDCARD CONTROL runs first: if random names resolve, every result here is
# meaningless and the sweep says so rather than reporting a fake estate.
{
  echo "# DNS hostname sweep - $APEX_DOMAIN"
  if [ -n "$PROXY" ]; then
    echo "## Blocked (proxy channel)"
    echo "DNS hostname sweep uses resolver queries that cannot traverse an HTTP proxy."
    echo "Run this step manually from a host on the proxy's network."
  else
  echo "# Resolver queries only. No packets sent to the target."
  echo
  RESOLVER="8.8.8.8"
  resolve1() {  # resolve1 <fqdn> -> prints "fqdn -> ip" or nothing
    if have dig; then
      a=$(dig +short @"$RESOLVER" "$1" A 2>/dev/null | grep -E '^[0-9]+\.' | head -1)
    else
      a=$(nslookup "$1" "$RESOLVER" 2>/dev/null | awk '/^Address/{ip=$2} /^Name:/{n=1} END{if(n)print ip}')
    fi
    [ -n "$a" ] && echo "$1 -> $a"
  }

  echo "## Wildcard control (these MUST NOT resolve)"
  WILDCARD=0
  for r in zz-nonexistent-$$-a qq-random-$$-b no-such-host-$$-c; do
    hit=$(resolve1 "$r.$APEX_DOMAIN")
    if [ -n "$hit" ]; then echo "  RESOLVED: $hit"; WILDCARD=1; else echo "  NXDOMAIN: $r.$APEX_DOMAIN"; fi
  done
  echo
  if [ "$WILDCARD" = "1" ]; then
    echo "*** WILDCARD DNS DETECTED - every name below resolves regardless of existence."
    echo "*** Treat this sweep as PRODUCING NO RESULT. Verify hosts by service response,"
    echo "*** not by resolution."
    echo
  fi

  echo "## Hostname sweep"
  WORDS="www mail webmail smtp imap pop ftp sftp cpanel whm admin administrator panel manage
console portal dashboard login sso auth secure vpn remote api api2 app apps dev develop
staging stage stg test testing uat qa demo sandbox preprod beta blog shop store cdn static
assets img media files download downloads docs wiki support helpdesk status monitor stats
analytics git gitlab jenkins jira confluence crm erp intranet internal corp partner client
customer my account user db database sql phpmyadmin backup old legacy new m mobile ns1 ns2"
  FOUND=0
  for w in $WORDS; do
    hit=$(resolve1 "$w.$APEX_DOMAIN")
    if [ -n "$hit" ]; then echo "  FOUND $hit"; FOUND=$((FOUND+1)); fi
  done
  echo
  echo "  hosts found: $FOUND"
  echo
  echo "SCOPE WARNING: DISCOVERED, not authorized. Confirm scope before sending any"
  echo "request to a host listed here. Note which resolve to an IP you already hold -"
  echo "same-IP siblings often expose a control panel the main vhost does not."
  fi
} > "$INTEL/phase-02-hostname-sweep.md" 2>&1
echo "[+] DNS hostname sweep-> phase-02-hostname-sweep.md"

# --------------------------------------------- NETWORK SERVICE EXPOSURE ------
# The web application is not always the crown jewel. On shared/cPanel hosting the
# control panel owns the web root, the database and the mail - and it is reachable
# on its own port, invisible to every HTTP-only test in this methodology.
#
# One TCP connect per port. No banner grabbing beyond what the service volunteers,
# no authentication, ever. Ports 2086/2087 double as the negative control: if
# EVERYTHING reports open, the result is meaningless and the block says so.
{
  echo "# Network service exposure - $TARGET"
  if [ -n "$PROXY" ]; then
    echo "## Blocked (proxy channel)"
    echo "Raw TCP port scanning cannot traverse an HTTP proxy. Run this step"
    echo "manually from a host that has direct network access to the target,"
    echo "or note in the report that network exposure was not assessed."
  else
  echo "# One TCP connect per port. No credential is ever submitted."
  echo
  # Resolve the TARGET - carefully. `nslookup` prints the RESOLVER's own address
  # in its "Server:" preamble, so a naive "last Address: line" parse returns the
  # resolver whenever the lookup fails. That would point this port scan at the
  # DNS server (e.g. 8.8.8.8) - a third party, and precisely the collateral this
  # methodology forbids. Only accept an address that appears AFTER a "Name:" line.
  TIP=""
  if have dig; then
    TIP=$(dig +short "$TARGET" A 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | head -1)
  fi
  if [ -z "$TIP" ] && have nslookup; then
    # Everything from the first "Name:" onward is the ANSWER section; anything
    # before it is the resolver's own "Server:/Address:" preamble. Windows
    # nslookup also prints multi-homed results as "Addresses:" with the extra
    # records on bare continuation lines, and lists IPv6 first - so scan the
    # whole answer block for the first IPv4 rather than parsing one line.
    NSOUT=$(nslookup "$TARGET" 2>/dev/null)
    TIP=$(printf '%s\n' "$NSOUT" | sed -n '/^Name:/,$p' \
          | grep -oE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' | head -1)
    # If the host is IPv6-only, say so explicitly rather than "did not resolve".
    if [ -z "$TIP" ] && printf '%s\n' "$NSOUT" | sed -n '/^Name:/,$p' | grep -q ':.*:'; then
      echo "  NOTE: $TARGET resolves to IPv6 only. This step scans IPv4; assess the"
      echo "  IPv6 endpoint separately - it is frequently outside the same protections."
    fi
  fi

  # Refuse anything that is not a plausible, scannable target address.
  REFUSE=""
  [ -z "$TIP" ] && REFUSE="did not resolve to an IPv4 address"
  case "$TIP" in
    127.*|0.*|255.*)              REFUSE="is a loopback/reserved address" ;;
    169.254.*)                    REFUSE="is link-local (cloud metadata range)" ;;
    10.*|192.168.*)               REFUSE="is RFC1918 - confirm it is the client's before scanning" ;;
    172.1[6-9].*|172.2[0-9].*|172.3[01].*) REFUSE="is RFC1918 - confirm it is the client's before scanning" ;;
  esac
  # Never scan the resolver we just queried.
  for r in 8.8.8.8 8.8.4.4 1.1.1.1 1.0.0.1 9.9.9.9 "$RESOLVER"; do
    [ "$TIP" = "$r" ] && REFUSE="is the DNS RESOLVER, not the target - the lookup failed"
  done

  if [ -n "$REFUSE" ]; then
    echo "  PORT SCAN SKIPPED: '${TIP:-<empty>}' $REFUSE."
    echo "  Resolve the target manually and confirm the address is client-owned"
    echo "  before scanning anything. Never scan an address you cannot attribute."
  else
    echo "  target IP: $TIP"

    # ---- CDN / WAF GUARD -------------------------------------------------
    # If the name resolves to a CDN edge, that IP belongs to Cloudflare /
    # Akamai / Fastly / AWS - NOT to the client. Port-scanning it is scanning
    # a THIRD PARTY, which is out of scope on every engagement and is exactly
    # the kind of collateral this methodology forbids. Detect and refuse.
    # Collect every name we can associate with this host: the CNAME chain, the
    # full resolver output (Windows nslookup reports the chain as "Name:" and
    # "Aliases:", not "canonical name"), the PTR, and the response headers -
    # Server/Via/CF-Ray name the edge outright.
    CDN_HIT=""
    CDN_WHY=""
    # Inputs, in order of reliability. Three lessons are baked in here, each
    # from a guard failure that let a third party's address be scanned:
    #
    #  (1) DO NOT filter response headers by name. The previous version kept
    #      only server/via/x-cache/cf-ray/x-amz-cf-id/x-akamai/x-served-by,
    #      which silently discarded `X-CDN: Imperva` and `X-Iinfo:` - the only
    #      headers that named the CDN on that target. `curl -sI` returns
    #      headers only, so matching the whole block is strictly safer.
    #  (2) An APEX has no CNAME of its own. Fold in www.<target>, and any
    #      sibling we already resolved, or the CNAME input is blind exactly
    #      when the apex is the host being scanned.
    #  (3) Netblock backstop, for when DNS and headers are both uninformative.
    CHAIN=$( { have dig && dig +short CNAME "$TARGET" 2>/dev/null; \
               have dig && dig +short CNAME "www.$TARGET" 2>/dev/null; \
               have dig && dig +short -x "$TIP" 2>/dev/null; } ; \
             { have nslookup && nslookup "$TARGET" 2>/dev/null; } ; \
             { have nslookup && nslookup "www.$TARGET" 2>/dev/null; } ; \
             { have nslookup && nslookup "$TIP" 2>/dev/null; } ; \
             "${CURL[@]}" -sI "https://$TARGET/" 2>/dev/null ; \
             "${CURL[@]}" -sI "https://www.$TARGET/" 2>/dev/null )

    for c in cloudflare akamai akamaiedge edgekey edgesuite cloudfront fastly \
             azureedge azurefd incapdns impervadns imperva incapsula x-iinfo \
             stackpathdns cdn77 llnwd edgecastcdn bunnycdn b-cdn sucuri \
             googleusercontent gcdn cachefly keycdn arvancloud qrator \
             ddos-guard x-sucuri x-azure-ref x-fastly awselb elb.amazonaws; do
      if printf '%s' "$CHAIN" | grep -qi "$c"; then
        CDN_HIT="$c"; CDN_WHY="name or header matched '$c'"
      fi
    done

    # Netblock backstop - a prefix match on well-known edge ranges. Not
    # exhaustive and not a substitute for the checks above; it exists so that a
    # target whose DNS and headers say nothing is still caught.
    if [ -z "$CDN_HIT" ]; then
      case "$TIP" in
        45.60.*|45.223.*|107.154.*|198.143.*|149.126.*)  CDN_HIT="imperva"    ;;
        104.1[6-9].*|104.2[0-7].*|172.6[4-9].*|172.7[01].*|162.158.*|188.114.*|190.93.*|197.234.*|198.41.*)
                                                          CDN_HIT="cloudflare" ;;
        151.101.*|199.232.*)                              CDN_HIT="fastly"     ;;
        192.124.249.*|192.88.134.*|185.93.2*)             CDN_HIT="sucuri"     ;;
        23.3[2-9].*|23.4[0-9].*|23.5[0-9].*|104.64.*|104.6[5-9].*|104.7[0-9].*|184.24.*|184.2[5-9].*)
                                                          CDN_HIT="akamai"     ;;
      esac
      [ -n "$CDN_HIT" ] && CDN_WHY="IP $TIP falls inside a known $CDN_HIT netblock"
    fi

    if [ -n "$CDN_HIT" ]; then
      cat <<EOF

  *** PORT SCAN SKIPPED - THIS IP BELONGS TO A CDN ($CDN_HIT), NOT THE CLIENT ***
  detection: $CDN_WHY

  $TARGET resolves into $CDN_HIT infrastructure. Scanning $TIP would be
  scanning a third party's network, which is out of scope on every engagement
  regardless of what the client authorised - they do not own it and cannot
  authorise it.

  What to do instead:
    1. Identify the ORIGIN first (see references/recon-methodology.md 3.4):
       historical DNS, an SPF record naming the mail host, an MX pointing at
       origin, a sibling subdomain that is not proxied, certificate or
       favicon-hash pivots on internet-wide scan data.
    2. CONFIRM with the engagement requester that the origin IP is in scope
       and is client-owned before sending it a single packet.
    3. Only then re-run this step against the origin.

  Also note for the report: everything you test through the CDN is being
  filtered by it. The CDN is not a security boundary and must not be reported
  as mitigation for anything found behind it.

EOF
    else
    cat <<EOF

  NOTE - NO CDN SIGNAL DETECTED, WHICH IS NOT THE SAME AS "VERIFIED CLIENT-OWNED".
  This guard is best-effort. It reads the CNAME chain (apex and www), the
  resolver output, the PTR, every response header, and a netblock table. All of
  those can be silent for a target that is nonetheless fronted by a shared edge,
  a reverse proxy or someone else's hosting.

  BEFORE TRUSTING ANY RESULT BELOW, ANSWER: whose hardware answers $TIP?
  If you cannot say, the ports below are not evidence about the client and must
  not be written into a report. A single host reporting a control panel AND a
  database AND a search engine AND mail is the signature of a proxy answering
  for everything, not of a real host - treat that pattern as VOID.

EOF
    echo
    probe() {  # probe <port> <label>
      if timeout 6 bash -c "echo > /dev/tcp/$TIP/$1" 2>/dev/null; then
        echo "  $1/tcp OPEN      $2"
      else
        echo "  $1/tcp closed    $2"
      fi
    }
    probe 21   "FTP"
    probe 22   "SSH"
    probe 25   "SMTP"
    probe 3306 "MySQL           <- remote DB access is rarely required"
    probe 5432 "PostgreSQL"
    probe 6379 "Redis           <- often unauthenticated"
    probe 27017 "MongoDB"
    probe 2082 "cPanel (http)"
    probe 2083 "cPanel (https)  <- owns web root + DB + mail"
    probe 2086 "WHM (http)      [also serves as negative control]"
    probe 2087 "WHM (https)     [also serves as negative control]"
    probe 2095 "Webmail (http)"
    probe 2096 "Webmail (https)"
    probe 8080 "HTTP alt"
    probe 8443 "HTTPS alt"
    probe 9200 "Elasticsearch"
    echo
    echo "  CONTROL: if every port above reports OPEN, a middlebox is answering for"
    echo "  all of them and this result is worthless. At least one closed port is"
    echo "  required before any OPEN result may be reported."
    echo
    echo "  IF A CONTROL PANEL IS OPEN: check whether the application leaks the"
    echo "  account name for it - a /home/<account>/ path in any error message is"
    echo "  the cPanel, FTP and SSH login. Disclosure + reachable panel is a"
    echo "  materially more serious finding than either alone."
    fi
  fi
  fi
} > "$INTEL/phase-03-network-exposure.md" 2>&1
echo "[+] Network exposure  -> phase-03-network-exposure.md"

# ---------------------------------------------------------------- TLS --------
{
  echo "# TLS / Certificate — $TARGET"
  if [ -n "$PROXY" ]; then
    echo "## Blocked (proxy channel)"
    echo "openssl s_client cannot negotiate through an HTTP proxy without"
    echo "CONNECT tunnelling, which changes the certificate the peer presents."
    echo "Collect TLS details manually (e.g. via the proxy's own TLS view)."
  elif have openssl; then
    # `openssl s_client` has no built-in timeout. If the peer stops responding -
    # which a rate-limiting WAF will eventually do after a long recon run - it
    # blocks forever and takes the whole script with it. Always wrap it.
    SSL_TO="timeout 15"
    have timeout || SSL_TO=""
    echo "## Certificate"
    echo | $SSL_TO openssl s_client -connect "$TARGET:443" -servername "$TARGET" 2>/dev/null \
      | openssl x509 -noout -subject -issuer -dates -ext subjectAltName 2>/dev/null
    echo; echo "## Protocol versions (a successful handshake on tls1/tls1_1 is reportable)"
    echo "   NOTE: 'rejected/unsupported' can also mean the handshake timed out."
    echo "   Confirm a negative manually before reporting a protocol as disabled."
    for v in tls1 tls1_1 tls1_2 tls1_3; do
      if echo | $SSL_TO openssl s_client -"$v" -connect "$TARGET:443" -servername "$TARGET" \
           >/dev/null 2>&1; then
        echo "  $v : ACCEPTED"
      else
        echo "  $v : rejected/unsupported"
      fi
    done
  else
    echo "(openssl not available — collect TLS details manually)"
  fi
  echo
  echo "## Subject Alternative Names are a primary subdomain source — feed them into Phase 01."
} > "$INTEL/phase-02-tls.md" 2>&1
echo "[+] TLS               -> phase-02-tls.md"

# ------------------------------------------------------------- HEADERS -------
{
  echo "# HTTP Response Headers"
  for scheme in https http; do
    echo; echo "## $scheme://$TARGET"
    "${CURL[@]}" -D - -o /dev/null -L "$scheme://$TARGET" 2>&1
  done
  echo
  echo "## Security header presence"
  H=$("${CURL[@]}" -D - -o /dev/null -L "https://$TARGET" 2>/dev/null)
  for h in strict-transport-security content-security-policy x-frame-options \
           x-content-type-options referrer-policy permissions-policy \
           cross-origin-opener-policy cache-control; do
    if printf '%s' "$H" | grep -qi "^$h:"; then
      echo "  [present] $h"
    else
      echo "  [absent ] $h"
    fi
  done
  echo
  echo "## Disclosure headers (reportable only with demonstrated impact)"
  printf '%s' "$H" | grep -iE '^(server|x-powered-by|x-aspnet-version|x-generator|via):' \
    || echo "  none observed"
  echo
  echo "NOTE: an absent header is a HARDENING item unless paired with a demonstrated"
  echo "      exploit path. See references/validation-protocol.md#fp-killers."
} > "$INTEL/phase-04-headers.md" 2>&1
echo "[+] Headers           -> phase-04-headers.md"

# ------------------------------------------- BOT-CHALLENGE / WAF DETECTION ---
# A JavaScript interstitial answers 200 to EVERYTHING, including paths that do
# not exist. Left undetected it turns this script's path probe into a list of
# fictional findings - /phpinfo.php, /backup.zip and /.git/config all "200 OK".
# Detect it before anything downstream is interpreted.
{
  echo "# Bot-challenge / WAF interstitial detection"
  echo
  RAND="/zzz-does-not-exist-$$-$(date +%s)"
  B1=$("${CURL[@]}" -s -o /dev/null -w '%{size_download}' "https://$TARGET$RAND" 2>/dev/null)
  BODY=$("${CURL[@]}" -s "https://$TARGET$RAND" 2>/dev/null | head -c 4000)
  CHALLENGED=0
  echo "  control request: $RAND -> ${B1:-0} bytes"
  for m in "One moment, please" "Please wait while your request is being verified" \
           "Checking your browser" "cf-browser-verification" "DDoS protection by" \
           "Just a moment" "_Incapsula_Resource" "Attention Required" "Access denied"; do
    if printf '%s' "$BODY" | grep -qiF "$m"; then
      echo "  MARKER MATCHED: \"$m\""
      CHALLENGED=1
    fi
  done
  echo
  if [ "$CHALLENGED" = "1" ]; then
    cat <<'EOF'
  *** BOT CHALLENGE / WAF INTERSTITIAL ACTIVE ***

  A non-existent path returned an interstitial, which means this layer answers
  200 to everything. TREAT EVERY RESULT IN phase-03-paths.md AS UNRELIABLE until
  you have cleared the challenge - the "interesting path responses" list is very
  likely fictional.

  Before interpreting anything:
    1. Note the response SIZE of the interstitial. Any probe returning that
       same size is a challenge page, not a real response.
    2. Re-run discovery from a client that clears the challenge (a real browser
       session, or a scripted solver), then re-read every result.
    3. Findings live at the ORIGIN. The WAF is not a security boundary and must
       not be reported as mitigation for anything found behind it.
EOF
  else
    echo "  No interstitial markers on a non-existent path."
    echo "  Still compare sizes in phase-03-paths.md: a block of identical-size 200s"
    echo "  is a catch-all response, not a set of discoveries."
  fi
} > "$INTEL/phase-04-waf-challenge.md" 2>&1
echo "[+] WAF challenge chk -> phase-04-waf-challenge.md"

# --------------------------------------------------------------- WELL-KNOWN --
{
  echo "# Well-known and metadata files"
  for p in /robots.txt /sitemap.xml /.well-known/security.txt \
           /.well-known/openid-configuration /.well-known/assetlinks.json \
           /crossdomain.xml /humans.txt /ads.txt; do
    code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "https://$TARGET$p")
    echo; echo "## $p  [$code]"
    if [ "$code" = "200" ]; then
      "${CURL[@]}" "https://$TARGET$p" | head -c 3000
      echo
    fi
  done
} > "$INTEL/phase-02-wellknown.md" 2>&1
echo "[+] Well-known        -> phase-02-wellknown.md"

# ------------------------------------------------------------- COMMON PATHS --
PATHS=(
  /admin /administrator /login /signin /signup /register /dashboard
  /api /api/v1 /api/v2 /apis /v1 /v2 /graphql /graphiql /rest /rpc
  /swagger /swagger-ui.html /swagger.json /openapi.json /api-docs /docs
  /health /healthz /status /metrics /actuator /actuator/health /actuator/env
  /debug /debug/vars /test /dev /staging /uat /internal
  /.env /.git/HEAD /.git/config /config.json /appsettings.json /web.config
  /server-status /phpinfo.php /info.php /.DS_Store /backup /backup.zip /db.sql
  /wp-login.php /wp-admin /.svn/entries /package.json /composer.json
  # --- Oracle APEX / ORDS (common in enterprise, banking, government) ---
  /ords /ords/ /ords/f?p=1:1 /ords/apex /ords/apex_admin /ords/_/landing
  /ords/wwv_flow.show /ords/wwv_flow_custom_auth_std.login_page
  /ords/_/db-api/stable/metadata-catalog/ /ords/_/sql /ords/_/sql-developer
  /pls /apex /i/ /i/css /ords/r
  # --- other enterprise app servers ---
  /actuator/mappings /actuator/heapdump /jolokia /console /manager/html
  /solr /jmx-console /web-console /adminer.php /pgadmin
)
{
  echo "# Common path probe (HTTPS)"
  echo "# 200/401/403 on a sensitive path is a LEAD, not a finding."
  echo
  printf '%-34s %-6s %-10s %s\n' "PATH" "CODE" "SIZE" "CONTENT-TYPE"
  for p in "${PATHS[@]}"; do
    read -r code size ctype < <("${CURL[@]}" -o /dev/null \
      -w '%{http_code} %{size_download} %{content_type}\n' "https://$TARGET$p" 2>/dev/null)
    case "$code" in
      200|201|204|301|302|401|403|405|500)
        printf '%-34s %-6s %-10s %s\n' "$p" "$code" "$size" "$ctype" ;;
    esac
  done
} > "$INTEL/phase-03-paths.md" 2>&1
echo "[+] Path probe        -> phase-03-paths.md"

# ------------------------------------------------------------- METHODS -------
{
  echo "# HTTP method probe on /"
  for m in GET POST PUT PATCH DELETE HEAD OPTIONS TRACE; do
    code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' -X "$m" "https://$TARGET/")
    echo "  $m : $code"
  done
  echo
  echo "## OPTIONS response headers (Allow / Access-Control-Allow-Methods)"
  "${CURL[@]}" -D - -o /dev/null -X OPTIONS "https://$TARGET/" 2>&1 \
    | grep -iE '^(allow|access-control)' || echo "  none"
} > "$INTEL/phase-03-methods.md" 2>&1
echo "[+] Method probe      -> phase-03-methods.md"

# --------------------------------------------------------------- CORS --------
{
  echo "# CORS probe"
  echo "# A finding requires reflected/permissive ACAO + ACAC:true + sensitive data."
  for origin in "https://evil.example.test" "null" \
                "https://$TARGET.evil.example.test" "https://sub.$TARGET"; do
    echo; echo "## Origin: $origin"
    "${CURL[@]}" -D - -o /dev/null -H "Origin: $origin" "https://$TARGET/" 2>&1 \
      | grep -iE '^access-control' || echo "  (no CORS headers returned)"
  done
} > "$INTEL/phase-03-cors.md" 2>&1
echo "[+] CORS probe        -> phase-03-cors.md"

# ---------------------------------------------------------- JS / ENDPOINTS ---
{
  echo "# JavaScript bundle harvest"
  echo "# Endpoints extracted here MUST be probed manually in Phase 03."
  echo
  # MULTI-PAGE HARVEST. Chunks differ per route: a landing page loads only a
  # fraction of the bundle set. Harvesting "/" alone is the single most common way
  # a route's API surface stays invisible for an entire engagement.
  #
  # Pages come from: $3 (a page-list file, one path per line), else the sitemap,
  # else a small default set. Capped at 15 pages to bound traffic.
  PAGELIST="${3:-}"
  PAGES=""
  if [ -n "$PAGELIST" ] && [ -f "$PAGELIST" ]; then
    PAGES=$(grep -vE '^[[:space:]]*(#|$)' "$PAGELIST" | head -15)
    echo "## Pages harvested (from $PAGELIST)"
  else
    SM=$("${CURL[@]}" -L "https://$TARGET/sitemap.xml" 2>/dev/null; \
         "${CURL[@]}" -L "https://$TARGET/wp-sitemap.xml" 2>/dev/null)
    PAGES=$(printf '%s' "$SM" | grep -oE '<loc>[^<]+</loc>' \
            | sed 's#<loc>##; s#</loc>##' | grep -viE '[.]xml$' \
            | sed 's#https\?://[^/]*##' | sort -u | head -15)
    if [ -n "$PAGES" ]; then
      echo "## Pages harvested (from sitemap)"
    else
      PAGES=$(printf '%s\n' /search /login /account /contact /about /products /services)
      echo "## Pages harvested (default set - no sitemap reachable; 404s here are harmless)"
      echo "   NOTE: if this target HAS a sitemap, the fetch was blocked (WAF/bot challenge)."
      echo "   Re-run with a page-list file as \$3 once you can reach it - route-differentiated"
      echo "   chunks are exactly what a landing-page-only harvest misses."
    fi
  fi
  # One path per line, always including "/", deduped. tr guards against a
  # space-separated list being treated as a single entry.
  PAGES=$(printf '/\n%s\n' "$PAGES" | tr ' \t' '\n\n' | grep -v '^$' | sort -u)
  printf '%s\n' "$PAGES" | sed 's/^/  /'
  echo

  HTML=""
  SCRIPTS=""
  PREV=0
  echo "## Per-page chunk delta (a page introducing new chunks introduces new surface)"
  for pg in $PAGES; do
    case "$pg" in
      http*) purl="$pg" ;;
      /*)    purl="https://$TARGET$pg" ;;
      *)     purl="https://$TARGET/$pg" ;;
    esac
    PHTML=$("${CURL[@]}" -L "$purl" 2>/dev/null)
    HTML=$(printf '%s\n%s' "$HTML" "$PHTML")
    PGS=$(printf '%s' "$PHTML" | grep -oE 'src="[^"]+\.js[^"]*"' | sed 's/src="//;s/"$//')
    SCRIPTS=$(printf '%s\n%s' "$SCRIPTS" "$PGS" | grep -v '^$' | sort -u)
    NOW=$(printf '%s\n' "$SCRIPTS" | grep -c .)
    echo "  $pg -> +$((NOW-PREV)) new chunk(s), $NOW total"
    PREV=$NOW
  done
  echo
  echo "## Script references (union across all pages)"
  printf '%s\n' "$SCRIPTS"
  echo
  echo "## Harvested path-like strings"
  # Fetch each bundle ONCE into .alljs; the secret scan below reuses it rather
  # than re-downloading (which previously doubled the runtime of this script).
  : > "$INTEL/.alljs"
  for s in $SCRIPTS; do
    case "$s" in
      http*) url="$s" ;;
      //*)   url="https:$s" ;;
      /*)    url="https://$TARGET$s" ;;
      *)     url="https://$TARGET/$s" ;;
    esac
    "${CURL[@]}" "$url" 2>/dev/null >> "$INTEL/.alljs"
  done
  grep -oE '"(/[a-zA-Z0-9_./-]{3,80})"' "$INTEL/.alljs" 2>/dev/null \
    | tr -d '"' | sort -u | head -300
  echo
  echo "## Referenced hostnames"
  printf '%s' "$HTML" | grep -oE 'https?://[a-zA-Z0-9.-]+\.[a-z]{2,}' \
    | sed 's#https\?://##' | sort -u
  echo
  echo "## Source map references (check whether .js.map is retrievable)"
  for s in $SCRIPTS; do
    case "$s" in /*) url="https://$TARGET$s" ;; http*) url="$s" ;; *) continue ;; esac
    code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "${url}.map")
    [ "$code" = "200" ] && echo "  EXPOSED: ${url}.map"
  done
} > "$INTEL/phase-03-js-endpoints.md" 2>&1
echo "[+] JS harvest        -> phase-03-js-endpoints.md"
require_output "$INTEL/.alljs" "JS bundle harvest - 0 bytes of JavaScript retrieved" || true

# ------------------------------------------------------ JS SECRET SCAN -------
{
  echo "# Client-side JavaScript secret scan"
  echo "# A hit here is a CANDIDATE. Verify the value is live and reachable before"
  echo "# reporting it - bundles are full of example keys, test fixtures and placeholders."
  echo
  echo "## COVERAGE LIMIT - READ THIS"
  echo "# This pass is UNAUTHENTICATED. On any application that redirects anonymous"
  echo "# visitors to a login page, it sees only the login bundle, which is a small"
  echo "# fraction of the real client-side code. Observed in practice: 9 KB harvested"
  echo "# unauthenticated versus 881 KB from an authenticated page of the same app."
  echo "#"
  echo "# RE-RUN THIS SCAN MANUALLY against authenticated pages once you hold a"
  echo "# session, e.g.:"
  echo "#   for js in \$(grep -oE 'src=\"[^\"]+\\.js[^\"]*\"' authed-page.html | sed 's/src=\"//;s/\"//'); do"
  echo "#     curl -s -b jar \"https://$TARGET\$js\" ; done > alljs.txt"
  echo "# then apply the same greps below. Treat the results here as a floor, not a result."
  echo
  # Reuses .alljs written by the JS harvest step above - no refetching.
  echo "## Scanned $(wc -c < "$INTEL/.alljs" 2>/dev/null || echo 0) bytes of JavaScript"
  echo
  echo "## High-confidence provider keys"
  grep -oE 'AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|sk_live_[0-9a-zA-Z]{16,}|gh[pousr]_[A-Za-z0-9]{30,}|xox[baprs]-[A-Za-z0-9-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----' \
    "$INTEL/.alljs" 2>/dev/null | sort -u | head -20 || true
  echo
  echo "## Generic secret-shaped assignments"
  grep -oiE '(api[_-]?key|apikey|secret|client_secret|access[_-]?token|auth[_-]?token|password|passwd|bearer)["'"'"' :=]{1,4}[A-Za-z0-9_\.\-]{16,}' \
    "$INTEL/.alljs" 2>/dev/null | sort -u | head -25 || true
  echo
  echo "## Hostnames referenced from JavaScript (feed back into Phase 01)"
  grep -oE 'https?://[a-zA-Z0-9.-]+\.[a-z]{2,}' "$INTEL/.alljs" 2>/dev/null \
    | sed 's#https\?://##' | sort -u \
    | grep -viE 'w3\.org|schema\.org|jquery|googleapis|gstatic|oracle\.com|github\.io|mozilla\.org' \
    | head -25 || true
  echo
  echo "## Internal / RFC1918 references"
  grep -oE '\b(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\.[0-9]{1,3}\b' \
    "$INTEL/.alljs" 2>/dev/null | sort -u | head -15 || true
  rm -f "$INTEL/.alljs"
} > "$INTEL/phase-11-js-secrets.md" 2>&1
echo "[+] JS secret scan    -> phase-11-js-secrets.md"

# --------------------------------------------------------------- TECH --------
{
  echo "# Technology profiling signals"
  echo
  echo "## Response headers"
  "${CURL[@]}" -D - -o /dev/null -L "https://$TARGET/" 2>&1 | grep -iE \
    '^(server|x-powered-by|x-aspnet|x-generator|x-drupal|x-shopify|x-vercel|cf-|x-amz|x-azure|via|x-cache):'
  echo
  echo "## Cookies (names fingerprint the stack; flags matter for Phase 07)"
  "${CURL[@]}" -D - -o /dev/null -L "https://$TARGET/" 2>&1 | grep -i '^set-cookie:'
  echo
  echo "## 404 body fingerprint"
  "${CURL[@]}" "https://$TARGET/poc-nonexistent-$RANDOM" 2>/dev/null | head -c 800
  echo
  echo
  echo "## Meta generator"
  "${CURL[@]}" -L "https://$TARGET/" 2>/dev/null | grep -oiE '<meta[^>]+generator[^>]*>' | head -5
  echo
  echo "REMINDER (Phase 04): never report an old version banner as a vulnerability."
  echo "Establish exposure, reachability, configuration applicability, and realistic"
  echo "exploitability first."
} > "$INTEL/phase-04-tech.md" 2>&1
echo "[+] Tech profiling    -> phase-04-tech.md"

# --------------------------------------------------------------- SUMMARY -----
{
  echo "# Recon Summary — $TARGET"
  echo
  echo "Collected: $(date -u '+%Y-%m-%d %H:%M UTC' 2>/dev/null || echo 'n/a')"
  [ -n "$PROXY" ] && echo "Channel: proxy ($PROXY)"
  echo
  if [ -n "$PROXY" ]; then
    echo "## STEPS BLOCKED BY PROXY CHANNEL"
    echo "The following steps cannot traverse an HTTP proxy and were not run:"
    echo "  - DNS resolution (phase-02-dns.md)"
    echo "  - DNS hostname sweep (phase-02-hostname-sweep.md)"
    echo "  - TLS / certificate (phase-02-tls.md)"
    echo "  - Network service exposure / port scan (phase-03-network-exposure.md)"
    echo "Collect these manually from a host with direct network access."
    echo
  fi
  echo "## Files"
  for f in "$INTEL"/*.md; do
    [ "$(basename "$f")" = "00-summary.md" ] && continue
    echo "- $(basename "$f")"
  done
  echo
  echo "## Interesting path responses"
  grep -E '^\s*/' "$INTEL/phase-03-paths.md" 2>/dev/null | head -40
  echo
  echo "## STEPS THAT PRODUCED NO OUTPUT"
  if [ -s "$INTEL/.failed-steps" ]; then
    echo
    echo "  *** THE FOLLOWING STEPS FAILED OR RETURNED NOTHING. ***"
    echo "  *** An empty result and a broken tool look identical on disk.        ***"
    echo "  *** Re-run each one manually. Do NOT record any of them as performed, ***"
    echo "  *** and do NOT rely on a 'nothing found' conclusion that depends on   ***"
    echo "  *** one of them until you have re-run it.                             ***"
    echo
    sed 's/^/    - /' "$INTEL/.failed-steps"
    echo
  else
    echo "  (none - every step produced output)"
  fi
  echo
  echo "## Next steps (manual)"
  cat <<'EOF'
1. Feed cert SANs, the hostname sweep and JS-referenced hostnames back into the
   Phase 01 asset list. Same-IP siblings deserve particular attention: a control
   panel is frequently reachable on a sibling name the main vhost does not serve.
2. Read phase-03-network-exposure.md. If a control panel, database or file-transfer
   port is open, the application is not the only target - and if the app also leaks
   a /home/<account>/ path, that path segment is the login name for those services.
3. Probe every harvested endpoint WITHOUT credentials (Phase 06 missing-auth sweep).
4. Build the endpoint → method → params → auth → authz table (Phase 03).
5. Register test accounts (if authorized) for the Phase 08 authorization matrix.
6. Nothing in intel/ is a finding until it clears the Phase 13 verification gate.
EOF
} > "$INTEL/00-summary.md" 2>&1
rm -f "$INTEL/.failed-steps"

hr
echo "Recon complete. Read $INTEL/00-summary.md, then interpret each file manually."
echo "Reminder: intel is not evidence. Candidates must pass the Phase 13 gate."
