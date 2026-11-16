#!/usr/bin/env python3
"""
Scope-enforcing evidence capture. Bind every claim to a saved HTTP transcript.

The rule the whole skill rests on: a claim that is not bound to a captured request does not go
in the report. This helper makes capturing correct at test time trivial, and refuses to touch a
host outside the engagement scope — the same guarantee the reference core.Capture provides.

Setup (once per engagement): write the allowed hosts to <engagement>/scope.allow, one per line.

    printf '%s\n' stg-addresshotels.emaar.ae dev-accounts-emaar-com.azurewebsites.net > scope.allow

Capture a request (saves evidence/<id>.http and prints the path + a summary):

    python capture.py --id MEDIUM-002-invalid-code \
        -X POST 'https://stg-addresshotels.emaar.ae/api/booking/validate-code' \
        -H 'Content-Type: application/json' \
        --data '{"hotelId":"1","codeType":"ccode","codeValue":"ZZINVALID"}'

    python capture.py --id LOGIN-probe 'https://host/login'        # simple GET

Every capture writes a self-contained transcript: the exact request line, headers, body, then
the response status, headers and body. That file is what a finding's `evidence_file` points at,
and what validate_findings.py checks exists.

Scope is enforced from scope.allow (searched in --engagement-dir, then the cwd). An out-of-scope
host is refused with exit code 3 — do not work around it; widen scope only with authorization.
"""

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import http.cookiejar
from pathlib import Path

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

UA = "Mozilla/5.0 (VAPT-Assessment; authorized-security-testing)"
REDACT = ("authorization", "cookie", "set-cookie", "x-api-key", "x-auth-token")


def load_scope(engagement_dir):
    for base in (Path(engagement_dir) if engagement_dir else None, Path.cwd(),
                 Path.cwd().parent):
        if base is None:
            continue
        f = base / "scope.allow"
        if f.exists():
            hosts = [ln.strip().lower() for ln in f.read_text(encoding="utf-8").splitlines()
                     if ln.strip() and not ln.startswith("#")]
            wild = [h for h in hosts if h.startswith("*.")]
            if wild:
                print(f"SCOPE NOTE: wildcard entries in effect: {', '.join(wild)}",
                      file=sys.stderr)
                print("  A wildcard authorises every subdomain, including production "
                      "siblings.\n  Confirm the authorisation actually covers them.",
                      file=sys.stderr)
            return set(hosts), f
    return None, None


def host_in_scope(host, allow):
    """Exact hostname match. Subdomains are NOT implied.

    This used to strip a leading '*.' and then accept any subdomain, so a
    scope.allow containing `example.com` silently authorised
    `prod.example.com` — the production sibling of the staging host the
    operator actually meant. Implicit subdomain wildcards in an
    authorisation scope are one of the main ways unauthorised testing
    happens, so they are gone.

    A wildcard now has to be written deliberately as `*.example.com`, and
    load_scope announces it when it is used.
    """
    host = host.lower().split(":")[0].rstrip(".")
    for a in allow:
        a = a.lower().strip()
        if a.startswith("*."):
            base = a[2:]
            if host == base or host.endswith("." + base):
                return True
        elif host == a:
            return True
    return False


def redact(headers_text):
    out = []
    for line in headers_text.splitlines():
        k = line.split(":", 1)[0].strip().lower()
        if k in REDACT and ":" in line:
            name, val = line.split(":", 1)
            val = val.strip()
            if k == "set-cookie":
                # Redact only the cookie value, preserve attributes
                # (Secure, HttpOnly, SameSite, Path, Expires, Domain) —
                # those are the evidence for session-hardening findings
                # (AUDIT-20260929-2).
                parts = val.split(";", 1)
                cookie_part = parts[0].strip()
                attrs = (";" + parts[1]) if len(parts) > 1 else ""
                if "=" in cookie_part:
                    cname, cval = cookie_part.split("=", 1)
                    out.append(f"{name}: {cname}=REDACTED({len(cval)} chars){attrs}")
                else:
                    out.append(f"{name}: REDACTED({len(cookie_part)} chars){attrs}")
            else:
                keep = val[:12]
                out.append(f"{name}: {keep}...REDACTED ({len(val)} chars)")
        else:
            out.append(line)
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser(description="Scope-enforcing evidence capture")
    ap.add_argument("url")
    ap.add_argument("--id", required=True, help="evidence id, e.g. MEDIUM-002-invalid-code")
    ap.add_argument("-X", "--method", default="GET")
    ap.add_argument("-H", "--header", action="append", default=[], help="repeatable")
    ap.add_argument("--data", help="request body")
    ap.add_argument("--jar", help="cookie jar path (Netscape/LWP) to send + update")
    ap.add_argument("--engagement-dir", help="where scope.allow and evidence/ live")
    ap.add_argument("--evidence-dir", help="override evidence output dir")
    ap.add_argument("--no-redact", action="store_true",
                    help="store credentials in the transcript (default: redact)")
    ap.add_argument("--note", help="one-line note recorded in the transcript header")
    ap.add_argument("--follow", action="store_true",
                    help="follow 3xx redirects (default: OFF). By default the 3xx is "
                         "recorded as-is with its Location header and NOT followed — "
                         "following silently corrupts evidence (records the final 200, "
                         "not the real redirect) and bypasses scope (the redirect target "
                         "is a NEW scope decision and may be an out-of-scope host).")
    a = ap.parse_args()

    host = urllib.parse.urlparse(a.url).hostname or ""
    allow, scope_file = load_scope(a.engagement_dir)
    if allow is None:
        print("ERROR: no scope.allow found. Create it before capturing:\n"
              "  printf '%s\\n' host1 host2 > scope.allow", file=sys.stderr)
        return 2
    if not host_in_scope(host, allow):
        print(f"REFUSED: {host} is not in scope ({scope_file}). "
              f"Allowed: {sorted(allow)}.\nWiden scope only with authorization — "
              f"do not work around this.", file=sys.stderr)
        return 3

    ev_dir = Path(a.evidence_dir) if a.evidence_dir else \
        (Path(a.engagement_dir) / "evidence" if a.engagement_dir else Path("evidence"))
    ev_dir.mkdir(parents=True, exist_ok=True)
    out = ev_dir / f"{a.id}.http"

    # build request
    req_headers = {}
    for h in a.header:
        if ":" in h:
            k, v = h.split(":", 1)
            req_headers[k.strip()] = v.strip()
    req_headers.setdefault("User-Agent", UA)

    jar = None
    handlers = []
    if a.jar:
        jar = http.cookiejar.MozillaCookieJar(a.jar)
        if Path(a.jar).exists():
            try:
                jar.load(ignore_discard=True)
            except Exception:
                pass
        handlers.append(urllib.request.HTTPCookieProcessor(jar))
    if not a.follow:
        # Default: do NOT follow 3xx. Returning None from redirect_request makes
        # urllib raise the 3xx as an HTTPError, which the handler below records
        # verbatim (status + Location). Following silently would corrupt evidence
        # (final 200 recorded instead of the real redirect) AND bypass scope — the
        # redirect target is a new scope decision and may be an out-of-scope host.
        class _NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, req, fp, code, msg, headers, newurl):
                return None
        handlers.append(_NoRedirect())
    opener = urllib.request.build_opener(*handlers)

    data = a.data.encode() if a.data is not None else None
    req = urllib.request.Request(a.url, data=data, method=a.method.upper())
    for k, v in req_headers.items():
        req.add_header(k, v)

    t0 = time.time()
    try:
        resp = opener.open(req, timeout=30)
        code, resp_header_items, body = resp.getcode(), resp.headers.items(), resp.read()
    except urllib.error.HTTPError as e:
        code, resp_header_items, body = e.code, e.headers.items(), e.read()
    except Exception as e:
        print(f"ERROR: request failed: {e}", file=sys.stderr)
        return 1
    dt = int((time.time() - t0) * 1000)
    resp_headers = dict(resp_header_items)  # for Content-Type lookup below

    if jar:
        try:
            jar.save(ignore_discard=True)
        except Exception:
            pass

    body_text = body.decode("utf-8", "replace")
    req_hdr_text = "\n".join(f"{k}: {v}" for k, v in req_headers.items())
    resp_hdr_text = "\n".join(f"{k}: {v}" for k, v in resp_header_items)
    if not a.no_redact:
        req_hdr_text = redact(req_hdr_text)
        resp_hdr_text = redact(resp_hdr_text)

    transcript = (
        f"### EVIDENCE {a.id}\n"
        f"### captured {time.strftime('%Y-%m-%d %H:%M:%S UTC', time.gmtime())} "
        f"· {dt} ms · host in scope ({scope_file})\n"
        + (f"### note: {a.note}\n" if a.note else "")
        + "\n===== REQUEST =====\n"
        f"{a.method.upper()} {a.url}\n{req_hdr_text}\n"
        + (f"\n{a.data}\n" if a.data is not None else "")
        + "\n===== RESPONSE =====\n"
        f"HTTP {code}  ({len(body)} bytes)\n{resp_hdr_text}\n\n"
        f"{body_text[:20000]}"
        + ("\n...[truncated]" if len(body_text) > 20000 else "")
        + "\n"
    )
    out.write_text(transcript, encoding="utf-8")

    # Append to MANIFEST.sha256 for evidence chain integrity
    file_hash = hashlib.sha256(out.read_bytes()).hexdigest()
    manifest = ev_dir / "MANIFEST.sha256"
    ts = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    with open(manifest, "a", encoding="utf-8") as mf:
        mf.write(f"{file_hash}  {out.name}  {ts}  operator\n")

    print(f"CAPTURED  {out}")
    print(f"  HTTP {code}  {len(body)} bytes  {dt} ms")
    ct = resp_headers.get("Content-Type", "")
    print(f"  Content-Type: {ct}")
    print(f"  body[:160]: {body_text[:160].strip()}")
    print(f"  -> cite this path in the finding's validation.evidence_file")
    return 0


if __name__ == "__main__":
    sys.exit(main())
