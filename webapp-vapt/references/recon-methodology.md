# Reconnaissance — the complete surface

**Read this at Stage B, every engagement, before any depth work.**

Recon is the phase where an assessment is silently won or lost. Everything downstream —
every "Not Vulnerable", every coverage claim — is only as honest as the surface you found.
A missed host is not a missed finding; it is an entire untested system that the report
implicitly claims was fine.

This file is the checklist. Work it top to bottom and **record a decision for every line** —
`done`, `nothing found`, `not applicable (reason)`, or `blocked (reason)`. Silence is not a
decision, and an empty output file is not a "nothing found".

---

## The two rules that make recon trustworthy

**1. A control test, or the result is void.**

Every enumeration technique needs a negative control proving it can return "no":

| Technique | Control | If the control fails |
|---|---|---|
| DNS hostname sweep | 3 random names must return NXDOMAIN | Wildcard DNS — every result is fake |
| Port scan | ≥1 port must report closed | A middlebox answers everything — every OPEN is fake |
| Path/dir bruteforce | A random path must 404 | Catch-all routing — every 200 is fake |
| Vhost fuzzing | A random Host must differ from a real one | No vhost separation — results meaningless |
| Bucket enumeration | A random bucket name must 404 | Provider wildcard |

Run the control **first**. A tool that cannot say "no" cannot be trusted when it says "yes".

**2. An empty artifact and a broken tool look identical on disk.**

Verify every step produced output. `recon.sh` now does this via `require_output` and lists
failures in `00-summary.md` under *STEPS THAT PRODUCED NO OUTPUT*. Read that section before
you record any step as performed. A step that silently failed and was written up as
"reviewed — nothing found" is a **false coverage claim in a client report**, which is worse
than not having run it.

---

## Stage 1 — Passive OSINT (zero packets to the target)

Safe on any engagement, including before authorization is finalised.

### 1.1 Registration & ownership
- WHOIS / RDAP: registrar, creation & expiry dates, registrant org, abuse contact
- Nameserver set — third-party DNS? self-hosted? (self-hosted NS is itself a target)
- Registrar lock status, DNSSEC enabled
- Related domains registered by the same org / registrant email

### 1.2 DNS records — all of them, not just A
```
A AAAA CNAME MX NS TXT SOA CAA SRV PTR DNSKEY DS NAPTR
```
- **AAAA especially** — IPv6 endpoints are routinely less protected and less monitored than
  their IPv4 twins, and are frequently outside the WAF.
- **CAA** — which CAs may issue; a permissive CAA widens cert-based attacks
- **TXT** — SPF, domain verification tokens (each names a SaaS vendor in use: Google, MS,
  Atlassian, Zoom, Adobe, AI vendors…), and occasionally stray internal notes
- **SRV** — `_sip`, `_sips`, `_ldap`, `_kerberos`, `_autodiscover`, `_caldav`, `_xmpp`,
  `_minecraft`; these expose internal service topology
- **SOA** — the primary nameserver name, often an internal hostname

### 1.3 Email security posture
- **SPF** — `-all` (hardfail) vs `~all` (softfail) vs `?all` (neutral). Softfail means
  spoofed mail is *accepted and flagged*, not rejected.
- **DMARC** — `p=none` / `p=quarantine` / `p=reject`, plus `sp=` for subdomains, `pct=`,
  and the `rua`/`ruf` reporting addresses (which disclose an internal mailbox)
- **DKIM** — probe common selectors: `google, default, selector1, selector2, k1, k2, dkim,
  mail, s1, s2, mandrill, sendgrid, mailchimp, zoho, amazonses`
- **MTA-STS** (`_mta-sts` TXT + `/.well-known/mta-sts.txt`) and **TLS-RPT**
- **BIMI** (`default._bimi`)
- Missing/weak = a phishing path against the org's own brand. On a security vendor, that is
  a reportable business risk even with no technical vulnerability.

### 1.4 Certificate Transparency — use more than one source
crt.sh is frequently 502. Never let one source define your estate:
- `crt.sh/?q=%.<domain>&output=json`
- `certspotter` API, `censys.io`, Facebook CT, `tls.bufferover.run`
- **Every certificate's SAN list** — a single cert often names a dozen internal hostnames
- Historical certs — expired certs name hosts that may still resolve

### 1.5 Passive DNS & internet-wide scan data
- SecurityTrails, RiskIQ/PassiveTotal, VirusTotal domain relations
- **Shodan / Censys / FOFA / ZoomEye** on the domain *and* on each resolved IP
- **Favicon hash pivot** — `http.favicon.hash:<mmh3>` in Shodan finds every other host
  serving the same favicon, which is the standard way to locate an origin behind a CDN
- **Analytics-ID pivot** — a Google Analytics / GTM / AdSense ID found in page source,
  searched across internet-wide datasets, reveals sibling properties owned by the same org

### 1.6 Historical content
- **Wayback Machine** (`web.archive.org/cdx/search/cdx?url=*.<domain>/*&output=text&fl=original&collapse=urlkey`)
  — historical endpoints, parameters, files since deleted but often still reachable
- **Common Crawl** index for the same
- Google/Bing dorks: `site:`, `filetype:pdf|xls|doc|sql|log|bak|conf`, `inurl:`, `intitle:index of`

### 1.7 Code & artifact leaks
- GitHub / GitLab / Bitbucket code search: the domain, internal hostnames, API base URLs,
  `<org>` account repos, and committed secrets
- Gists, Pastebin, and public CI logs
- Public package registries under the org name (npm, PyPI, Docker Hub, NuGet, Maven) —
  also the **dependency-confusion** surface: an internal package name published publicly
- Public S3/GCS/Azure buckets by naming permutation (`<org>-backup`, `<org>-dev`, `<org>-assets`)

### 1.8 Human surface (red-team)
- Employee enumeration and the **email-format pattern** (`first.last@`, `f.last@`)
- Breach-corpus exposure for the domain (HIBP domain search, or a licensed corpus)
- Job postings — they name the exact stack, cloud provider and internal tooling
- Support/contact addresses; who answers, and how
- **Typosquat / lookalike domains** already registered against the brand (`dnstwist`)

---

## Stage 2 — DNS enumeration (resolver traffic only)

### 2.1 Wildcard control — always first
Resolve 3 random names. If they answer, the whole sweep is void and must be reported as
*producing no result* rather than as a host list.

### 2.2 Hostname sweep
- A focused wordlist (the ~90 names in `recon.sh`) catches the common estate cheaply
- A large wordlist if the engagement warrants it
- **Permutations of names you already have**: `dev-www`, `www-dev`, `www2`, `api-staging`,
  `staging.api`, numeric suffixes
- Sweep **each discovered subdomain as its own apex** (`x.target.com` → `dev.x.target.com`)

### 2.3 Zone transfer
Try `AXFR` against **every** nameserver, not just the first. Still occasionally works and
returns the entire zone in one request.

### 2.4 Subdomain takeover
For every `CNAME`, resolve the target and fingerprint it. A dangling CNAME to an unclaimed
S3 bucket, Heroku app, GitHub Pages site, Azure resource, Shopify/Fastly/Netlify/Surge
endpoint is a takeover.
**Be strict about the claim:** a name that resolves but serves nothing is a *stale record*,
not a takeover. Takeover requires that the pointed-at resource is actually claimable by an
attacker. Say which one you have proven.

### 2.5 Correlate by IP — the step most often skipped
Group every discovered host by resolved IP:
- Two names on one IP → the sibling may serve a **control panel** the main vhost does not
- Shared hosting (a `*.host.secureserver.net`-style PTR) → neighbouring tenants share the
  filesystem boundary, and the hosting control plane becomes the real crown jewel
- A host **not** behind the CDN → that is your origin-IP bypass

---

## Stage 3 — Network & infrastructure

The methodology below HTTP. Skipping this is how an assessment tests a website thoroughly
and never notices the control panel that owns it.

### 3.1 Port exposure
Scan the target IP(s). Include a port you expect to be **closed** as the control.

| Class | Ports |
|---|---|
| Web alt | 8000 8008 8080 8081 8443 8888 9000 9090 3000 5000 |
| Control panels | **2082 2083** cPanel · 2086 2087 WHM · 8443 8880 Plesk · 10000 Webmin · 2222 DirectAdmin |
| Mail | 25 465 587 110 995 143 993 |
| File | 21 FTP · 22 SSH/SFTP · 445 SMB · 873 rsync · 2049 NFS |
| Database | 3306 MySQL · 5432 Postgres · 1433 MSSQL · 27017 Mongo · 6379 Redis · 9200 Elastic · 11211 Memcached · 9042 Cassandra |
| Remote | 3389 RDP · 5900 VNC |
| Infra | 161 SNMP · 623 IPMI · 2375/2376 Docker · 6443/10250 Kubernetes · 2379 etcd |

**Databases and caches reachable from the internet are frequently unauthenticated** —
Redis, Memcached, Elasticsearch and MongoDB have all shipped with no auth by default.

### 3.2 Service identification — read-only
Banner and TLS certificate on **every** open port. Certificates on non-web ports routinely
carry SANs naming internal hostnames that DNS never revealed.
**Never submit a credential to any of these.** Identification only.

### 3.3 The control-plane correlation
If a control panel, FTP or SSH is reachable, immediately ask: **does the application leak
the account name?** On cPanel-style hosting, a `/home/<account>/` path in any error message
is the control-panel, FTP and SSH login. Disclosure plus a reachable panel is materially
more serious than either alone, and neither half is visible from the other.

### 3.4 CDN / WAF and origin discovery
- Fingerprint the edge (headers, cookies, challenge pages, error pages). **Name the WAF/edge
  product** — its block page, its cookie (`TS*`=F5 BIG-IP ASM, `__cf*`=Cloudflare, `incap_*`=
  Imperva, `ak_*`=Akamai), its `Server`/challenge signature. Knowing the WAF tells you which
  bypass class to reach for and lets you label a block "edge, application untested" honestly.
- Find the origin IP behind it — historical DNS, an SPF record naming the mail host, an MX
  pointing at origin, a subdomain not proxied, Shodan/Censys certificate search
- Verify by requesting the site directly from the candidate IP with the correct `Host`
- **An origin reachable directly is a WAF bypass for every finding in the report**

### 3.4a Fingerprint & visual triage the whole surface
- **Technology fingerprint** every live host — server, framework, language, CMS, JS libs and
  versions (feeds 4.9 and the component-CVE review). The **favicon hash** is a strong pivot: it
  identifies the product and clusters hosts sharing the same app even without DNS names.
- **Screenshot every live host/root** for visual triage. A wall of screenshots surfaces the
  odd one out — a stray admin panel, a default install page, a login you would otherwise never
  have opened — far faster than reading response bodies. `browser.py shot` does this in-skill.

### 3.5 Protocol surface
HTTP/2, HTTP/3, TLS versions and cipher suites, IPv6 reachability, and whether the IPv6
endpoint is behind the same protections as IPv4 (often it is not).

---

## Stage 4 — Web application surface

### 4.1 Metadata files
`robots.txt` (its *Disallow* list is a map), `sitemap.xml` + all children, `security.txt`,
`humans.txt`, `ads.txt`, `app-ads.txt`, `crossdomain.xml`, `clientaccesspolicy.xml`

### 4.2 `.well-known/` — probe the whole set
`openid-configuration` · `oauth-authorization-server` · `jwks.json` · `change-password` ·
`security.txt` · `mta-sts.txt` · `assetlinks.json` · `apple-app-site-association` ·
`host-meta` · `webfinger` · `matrix/server` · `nostr.json` · `acme-challenge/` ·
`dnt-policy.txt` · `gpc.json` · `ai.txt` · `llms.txt`

`openid-configuration` in particular hands you the entire auth architecture.

### 4.3 The CSP is an architecture map
On a modern app the Content-Security-Policy names the CMS, the API hosts, the payment
provider, the CDN, analytics and any AI vendor. Read it before you fuzz anything.

### 4.4 Content & path discovery
- Directory/file bruteforce with a wordlist matched to the detected stack
- **Random-path 404 control first**
- Backup and config: `.env` `.git/` `.svn/` `.hg/` `.bzr/` `.DS_Store` `web.config`
  `appsettings.json` `wp-config.php.bak` and `*.old .bak .swp .orig .save ~ .1 .txt`
- **VCS exposure** — `.git/HEAD` reachable means the whole repository is reconstructable
- **Source maps** — `.js.map` for every chunk returns original source
- **403 is not a wall.** Try path variants (`//x`, `/./x`, `/x/`, `/x.`, `/..;/x`, encoded,
  case-varied) and header overrides (`X-Original-URL`, `X-Rewrite-URL`, `X-Forwarded-For`,
  `X-Custom-IP-Authorization`). Record it as a positive finding when none work.

### 4.5 JavaScript — multi-page, always
Chunks differ per route. Harvest from **several pages**, not the landing page, and report
the **per-page chunk delta** — a page introducing new chunks is introducing new surface.
Then mine the union for:
- API base URLs and route manifests · `fetch(`/`axios.` call sites
- Provider keys and secret-shaped assignments (verify before reporting — bundles are full
  of placeholders and example keys)
- Internal hostnames, RFC1918 addresses, `.local`/`.internal` names
- Feature flags, debug parameters, role names, client-side-only checks
- Developer comments and TODOs
- **admin-ajax / RPC action names that appear nowhere in the HTML**

Do this at scale, not by eye: run an endpoint/secret extractor over the whole JS union
(`jsluice`, `xnLinkFinder`/`LinkFinder`, `getjswords`/`mantra` for secrets) and pull original
source via `sourcemapper` wherever a `.js.map` resolves — reconstructed source turns guesswork
into reading. Every endpoint or root a JS file references, feed back through SKILL step 6a.

Re-run the whole harvest once authenticated — the unauthenticated bundle is a small
fraction of the real client code.

### 4.6 API discovery
`/api` `/api/v1` `/v1` `/graphql` `/graphiql` `/swagger.json` `/swagger-ui` `/openapi.json`
`/api-docs` `/redoc` `/.well-known/openapi` `?wsdl` `/rest` `/jsonrpc` `/rpc`
Framework debug: `/actuator/*` `/jolokia` `/_profiler` `/telescope` `/horizon`
`/rails/info/routes` `/__debug__/` `/debug/pprof` `/server-status` `/server-info`
Build artifacts: `/_next/` `/_nuxt/` `/.nuxt/` `/build-manifest.json`
- **Don't stop at the endpoint — interrogate the protocol.** For **GraphQL**, send an
  introspection query (and try it when `__schema` is "disabled" — field suggestions and
  batching often still leak the schema); enumerate queries/mutations. For **gRPC**, try server
  reflection. For **WebSocket**, complete the upgrade handshake and observe the message
  protocol. A found API base is the start of the surface, not the whole of it.
- **A recovered spec IS the surface.** A reachable `swagger.json`/`openapi.json`/WSDL enumerates
  every operation, parameter and auth scheme — parse it and feed each operation into Phase 12.

### 4.7 Parameter discovery
From the JS, from Wayback URLs, from the sitemap, and by fuzzing common names. Undocumented
parameters (`debug=`, `admin=`, `test=`, `preview=`, `impersonate=`) are a recurring source
of real findings.

### 4.8 Virtual-host discovery
Fuzz the `Host` header against the IP. A server may serve several applications on one
address, some of which have no public DNS name at all.

### 4.9 Platform fingerprint → platform playbook
Identify CMS/framework and version, then run its specific checks. See
`references/platform-playbooks.md`.

### 4.10 URL harvesting from archives + active crawl, then CLASSIFY into candidate buckets
Two sources, unioned, are the backbone of a real recon — most operators do neither in full:
- **Historical / passive URLs** — pull every URL the internet already knows for the host from
  web archives and index data: the Wayback Machine, `gau`/`waybackurls`/`waymore`, Common Crawl,
  URLScan, AlienVault OTX. Dead and forgotten endpoints, old API versions, and parameters that
  no longer appear in the live UI live here — and they still often work.
- **Active crawl** — drive the live app (headless crawl, e.g. `katana`/`hakrawler`, and the
  skill's own `browser.py crawl`) so runtime-built URLs that never appear in source are captured
  (see SKILL step 6a).
- **Then CLASSIFY the union** — this is the step that turns a URL dump into a test plan. Bucket
  URLs by the vulnerability class their shape suggests (the `gf-patterns` sets are the reference):
  URLs carrying a redirect-like param (`url=`,`next=`,`return=`,`dest=`) → open-redirect/SSRF
  candidates; `id=`,`file=`,`path=`,`page=` → IDOR/LFI/traversal; `q=`,`search=`,`s=` → XSS/SQLi;
  `debug=`,`admin=`,`test=`,`cmd=` → logic/RCE. Each bucket feeds the matching test phase directly.
- **De-duplicate by pattern**, not by literal string (`qsreplace`-style: collapse
  `?id=1`/`?id=2` to one template) so the candidate list is testable, not a million near-dupes.

For an internal / single-IP target with no internet history, the archive half is Not Applicable
— say so — but the active crawl and the classification still apply in full.

---

## Stage 5 — Cloud & supply chain

- Storage buckets by permutation, and their ACLs
- CI/CD artifacts in the web root: `.github/` `.gitlab-ci.yml` `Jenkinsfile` `.circleci/`
  `Dockerfile` `docker-compose.yml` `*.tfstate`
- Cloud metadata references in client code
- Third-party scripts loaded into the page — each is a supply-chain dependency, and the CSP
  tells you which are permitted to execute. **When there is no CSP, that mechanism gives you
  nothing, and the reconciliation below is the only thing that will.**

<a id="third-party-reconciliation"></a>
### Third-party host reconciliation — close the loop the recon output opens

`recon.sh` emits a section headed *"Hostnames referenced from JavaScript (feed back into
Phase 01)"*. **Feed it back.** Every host on that list gets a row, and the table is an
artifact, not a mental note:

| Host | What it does | Data flowing to it | In scope? | Containment on our side |
|---|---|---|---|---|

Four questions per host, and none of them is optional:

1. **Which host exactly?** Not "a vendor widget" — the hostname, from the page or the bundle.
   Follow the loader: a local route such as `/api/widgets/<vendor>` usually proxies or
   bootstraps a remote one, and the remote one is the answer.
2. **What data flows to it?** Read the integration. A tracking pixel and a form that collects
   applicants' details are both "third-party scripts" and they are not the same finding.
3. **Is it in scope?** A managed SaaS host is the vendor's. It is out of scope unless the
   authorisation *names the vendor*. **And if the platform is multi-tenant — check whether a
   sibling tenant resolves to the same addresses — then a test reaches infrastructure shared
   with organisations that are not party to your engagement. That is a second, independent
   reason to stay off it, and it holds even if the client says yes.**
4. **What containment does the client have?** This part is always in scope, because it is the
   client's own configuration:
   - **Subresource Integrity** on the script tag — `grep -c 'integrity='`
   - **A Content-Security-Policy** restricting `script-src` and `connect-src`
   - Neither present means third-party code runs on the client's origin with full DOM access
     and no restriction on where it may send what it reads.

**"Third-party integration — Tested (vendor-hosted, observed to be referenced)" is not a
coverage decision.** It reads as coverage and is a non-answer. If the host is out of scope,
say so, say why, and say what the client has protecting them — that is the finding.

*This section exists because an engagement wrote exactly that sentence and shipped. Following
the reference afterwards showed the target's primary business workflow — an admissions
application handling children's data — was a vendor widget on a page with no CSP and no SRI,
on a multi-tenant platform the assessment had no authority to test. The hostname had been sitting
in that engagement's own recon output, under the heading that says to feed it back.*
- **Premium/commercial themes and plugins** — a paid component on a site with no visible
  licence is a nulled-copy candidate, and nulled components are a well-documented backdoor
  vector. Check for licence markers and update-server calls.

---

## Stage 6 — Correlate before you test

Produce, in `intel/`, a single table:

| Host | IP | Behind CDN? | Prod/non-prod | Purpose | Tech | Ports open | Priority |
|---|---|---|---|---|---|---|---|

Then rank by **(attacker capability required) × (asset value reached)** and test top-down.

Ask explicitly, and write the answers down:

1. **What owns this system?** Not what it does — what could change it. Hosting account,
   cloud tenancy, CI/CD pipeline, DNS registrar.
2. **What did DNS say exists that I have not visited?**
3. **Which hosts share an IP, and what else is on it?**
4. **What is reachable that is not HTTP?**
5. **Where is the origin, and can I reach it directly?**
6. **What does the client's own JavaScript know that its HTML does not say?**
7. **Which of my "nothing found" results has a passing control test behind it?**

---

## Recon coverage backstop — the checklist you reconcile against before writing "Completed"

The stages above are how you *think*; this is the backstop you *reconcile against*, the way the
13 phases reconcile against the WSTG checklist. It is derived from the union of this skill and a
mature open-recon pipeline (reconftw, github.com/six2dez/reconftw — 90+ techniques). **Before any
recon phase is recorded `Completed`, walk this list and give every row a decision — done, or
`N/A because X`.** "Completed" written without this reconciliation is the exact over-claim that
lets a whole surface go unmapped. Rows that are `N/A` for a bare internal IP or single host (no
DNS estate, no internet history) are marked — say so rather than skipping silently.

**OSINT (mostly N/A for an internal IP — mark it):** WHOIS/ownership · leaked-credential search
(dehashed/leak dbs) · **GitHub org dorking + secret scan** (trufflehog/gitleaks/noseyparker) ·
Google/GitHub dorks · document-metadata (metagoofil) · **exposed API specs** (SwaggerSpy/porch-
pirate/postman) · **M365/Azure tenant map** (msftrecon) · **cloud-bucket enum** (cloud_enum/
S3Scanner) · SPF/DMARC spoofability · third-party misconfig (misconfig-mapper).

**Subdomains / DNS estate (N/A for single IP):** passive sources (subfinder/multiple) · CT logs
(≥2 sources) · DNS brute (puredns) · **permutations** (gotator/altdns) · **recursive** enum ·
**analytics-ID correlation** · **reverse-IP / favicon pivot** · from-JS subdomains · zone transfer
· **subdomain takeover** · resolve + wildcard control.

**Host / network:** IP/ASN/geo · **CDN detect** (cdncheck) · **WAF fingerprint** (wafw00f — name
it) · port scan active (nmap/naabu) **and passive** (shodan/smap) · service/version fingerprint ·
**CVE correlation** on versions (vulners/component review) · IPv6 · control-plane correlation.

**Web surface:** live-host probe (httpx) · **tech fingerprint** (wappalyzer) · **favicon hash** ·
**screenshots of every root** · metadata files (robots/sitemap/security.txt) · full `.well-known`
set · CSP-as-architecture · **content/dir fuzz** (ffuf) with 404 control · **custom wordlist from
the site** (cewl) · **IIS shortname** (shortscan) · backup/VCS/`.git`/source-map exposure · **40x
bypass** (nomore403 / path+header tricks) · vhost fuzz · CMS scan.

**URLs & JS:** **archive/history URLs** (wayback/gau/waymore/CommonCrawl) · **active crawl**
(katana / `browser.py crawl`) · **JS endpoint+secret extraction** (jsluice/xnLinkFinder) · **source
maps** (sourcemapper) · **gf-pattern candidate classification** (redirect/ssrf/xss/sqli/lfi
buckets) · GraphQL introspection · gRPC reflection · WebSocket handshake · **distinct-root/context
enumeration** (SKILL step 6a) · parameter discovery (arjun + from archives).

Anything genuinely reachable that this list names and you did not do is an open item for the phase
log — not a silent gap under a "Completed".

---

## Scope discipline

Discovering a host is always in scope — CT logs, passive DNS and public datasets are
third-party queries. **Sending a request to a discovered host is not**, until the
authorization covers it.

When recon surfaces more estate than the authorization names: finish the passive work,
present the map categorised, name anything whose compromise would be organisation-wide
(identity, ERP, CI/CD, secret stores, **hosting control panels**), state plainly which hosts
the recorded authorization covers, and ask for an explicit decision — while continuing to
work the authorized target. Everything excluded goes in the report as an attack-surface
appendix marked *Out of Scope — not tested*, with counts and categories. That is valuable
client intelligence and it documents exactly where the assessment's assurance ends.
