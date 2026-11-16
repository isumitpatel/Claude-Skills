# 13-Phase Assessment Methodology (OWASP WSTG aligned)

Read the relevant phase section immediately before executing that phase. Every test below has an explicit *decision* requirement: `Tested` / `Not Vulnerable` / `Finding Identified` / `Not Applicable` / `Not Accessible` / `Requires Credentials` / `Out of Scope`. Silence is not a decision.

Manual-first at all times. Automation may assist with discovery, enumeration, repetitive requests, parameter identification, and technology fingerprinting — never with confirmation.

### Batched testing (all phases)

When the same test pattern applies to multiple endpoints (e.g., missing auth on 20 endpoints,
IDOR on 15 user-data endpoints), test the first 3 endpoints with full methodology, then apply
the proven pattern to the rest with abbreviated reasoning. Promote any endpoint that behaves
differently to full methodology. Record: `batched: 3 full + N fast, M promoted`.

This is a speed optimisation, not a coverage reduction — the coverage gate counts every
endpoint, and a batched endpoint with no finding is still "tested."

---

<a id="phase-01"></a>
## PHASE 01 — Scope Analysis & Attack Surface Discovery

**Goal:** know what you are actually testing before you test it. The supplied URL is never the whole application.

### Establish
- Target domain(s), apex + www
- Subdomains (cert transparency, DNS, JS bundle references, CORS allowlists, error messages)
- IP addresses and hosting (only where in scope)
- Application URLs, SPA routes, server-rendered routes
- API endpoints and base paths (`/api`, `/apis`, `/v1`, `/graphql`, `/rest`, `/rpc`)
- Authentication portals (user, admin, partner, SSO)
- Administrative interfaces
- Development / staging / QA interfaces reachable from the internet
- Publicly exposed services on in-scope hosts
- User roles and the privilege ladder
- Authentication mechanisms in use
- Core application functionality and business purpose
- Trust boundaries (browser↔edge, edge↔app, app↔DB, app↔third party, tenant↔tenant)

### Attack-surface map — build all nine layers
1. **Public surface** — reachable with no credentials
2. **Authenticated surface** — reachable as any logged-in user
3. **Privileged surface** — manager/approver-level
4. **Administrative surface** — admin/superadmin
5. **API surface** — REST/GraphQL/SOAP/WebSocket, including undocumented versions
6. **File-handling surface** — upload, download, import, export, report generation, avatar, attachment
7. **Integration surface** — SSO/IdP, payment gateway, webhooks, cloud storage, LLM endpoints, analytics, CDN
8. **Infrastructure surface** — the machinery behind the application, which a browser never
   shows you and which therefore gets tested by nobody: package/artifact repositories and
   registries, shared caches and buckets, job queues, background workers, build and CI systems,
   code-execution sandboxes. Ask *"what processes my input after the response is sent, and what
   storage do multiple principals share?"* Each answer is a target with its own identity and
   its own network position — usually a more privileged one than the web tier.
9. **Agentic surface** — where the product plans and acts rather than just responds: agents and
   assistants that call tools, MCP servers, tool/plugin registries, orchestrators, long-running
   autonomous jobs. Enumerate the **tool list**; it is this layer's endpoint table. If more
   than one agent runs concurrently, the substrate between them is part of the surface.

### Record
- What is in scope and what is explicitly out
- Which assets you will *not* touch and why
- Sensitive workflows to treat carefully (payments, contract signing, provisioning, deletion)

**Output:** `intel/phase-01-scope.md` + populate `assets[]` and `scope{}` in `findings.json`.

---

<a id="phase-02"></a>
## PHASE 02 — Passive Reconnaissance

No traffic that alters application state; ideally little or no traffic to the target itself.

### Collect
- DNS records: A, AAAA, CNAME, MX, TXT, NS, CAA, SPF/DMARC
- WHOIS / RDAP where permitted
- TLS certificate: subject, SANs (a rich source of subdomains), issuer, validity, chain
- Certificate transparency history for the apex domain
- Public subdomain lists
- Search-engine exposure (indexed admin pages, exposed docs, leaked parameters)
- Public API documentation (Swagger/OpenAPI, Postman collections, developer portals)
- Public JavaScript bundles and source maps — harvest endpoints, keys, feature flags, role names
- Public repositories where authorized — config, `.env` samples, hardcoded hosts
- **Exposed credentials and tokens** — in JS bundles, source maps, public repos and gists,
  paste sites, CI logs, published Postman collections, Swagger examples, mobile app bundles,
  and any exposed `.env` / `.git` / backup file. Anything that looks live goes through the
  handling procedure in `credential-strategy.md#credentials-you-find-rather-than-are-given`
  **before** you touch it — validate via an identity endpoint only, never by exercising it,
  and never at all if it belongs to a third party rather than the client
- Historical URLs (archive sources) for retired endpoints still live
- `robots.txt`, `sitemap.xml`, `security.txt`, `/.well-known/*`
- Security headers on the landing page
- Email/naming conventions revealed publicly

### Look for
Information disclosure · internal naming conventions · environment leakage (`dev`, `uat`, `staging` hosts) · technology leakage · debug references · documented-but-forgotten endpoints · orphaned components.

**Rule:** passive recon alone is never proof of a vulnerability. It generates hypotheses, not findings.

**Output:** `intel/phase-02-passive.md`.

---

<a id="phase-03"></a>
## PHASE 03 — Active Reconnaissance & Enumeration

Controlled active discovery. Throttle. Never flood.

**Full checklist: `references/recon-methodology.md`.** Read it before this phase. What follows
is the web-surface half; the network half below is the part a web-shaped methodology forgets.

### The estate, before the application

Two questions decide whether the rest of this phase is even aimed at the right thing.

**1. What hosts exist?** Certificate Transparency only sees names that were issued a
certificate — hosts behind a wildcard cert, on plain HTTP, or serving a non-web service are
invisible to it. Run a resolver sweep as well, and run a **wildcard control first**: three
random names must return NXDOMAIN, or every result is meaningless.

Sweep infrastructure names, not just app names: `cpanel whm plesk webmin admin ftp sftp mail
webmail smtp imap pop ns1 ns2 vpn remote db mysql phpmyadmin backup staging dev test git`.
Then **group every host by resolved IP** — a sibling on an address you already hold often
serves a panel the main vhost does not.

**2. What answers that is not HTTP?** One TCP connect per port, with a port you expect
**closed** as the control — if everything reports open, a middlebox is answering and the
result is void.

```
control panels  2082 2083 (cPanel) · 2086 2087 (WHM) · 8443 8880 (Plesk) · 10000 (Webmin) · 2222
databases       3306 5432 1433 27017 6379 9200 11211      <- frequently unauthenticated
file transfer   21 22 445 873 2049
mail            25 465 587 110 995 143 993
infra           2375/2376 Docker · 6443/10250 Kubernetes · 2379 etcd · 161 SNMP
alt HTTP        8000 8008 8080 8081 8443 8888 9000 9090 3000 5000
```

**Then correlate the two halves.** If a control panel is reachable, ask whether the
application leaks its account name — a `/home/<account>/` path in any error message is the
cPanel, FTP and SSH login. *A reachable panel plus a disclosed username is a materially more
serious finding than either half, and neither is visible from the other.*

**Before any port scan, ask whose hardware answers that address.** A CDN-fronted target
resolves into Cloudflare/Akamai/Fastly space — scanning it is scanning a third party the
client cannot authorise. `scripts/recon.sh` refuses this automatically; see *Third-party
collateral* in `SKILL.md`. Identify the origin, confirm ownership with the requester, and only
then scan. Everything tested through an edge was filtered by it, so the CDN must never be
reported as mitigation for anything found behind it.

### Enumerate
- Paths and directories (wordlist-driven, but curated to the observed tech stack)
- Endpoints from the JS bundle — extract every string that looks like a route, then probe each
- **Runtime surface — walk the app in a browser.** The static JS harvest finds routes that are
  *named* in the bundle; it misses what only appears once the app runs and a session exists.
  `scripts/browser.py crawl <seed> --jar evidence/jar` does a scope-bounded, authenticated,
  GET-only breadth-first walk and records, per page, the forms (with field names) and the
  fetch/XHR endpoints the app *actually called* — out-of-scope links noted but never visited,
  logout links skipped so the session survives. It never submits a form. Reconcile its endpoint
  list against the static harvest: anything in one but not the other is a gap in your surface.
- Parameters: query, body, path, header, cookie
- HTTP methods per endpoint (`OPTIONS`, then verify each allowed verb actually behaves differently)
- **Extended / WebDAV verbs** where the host is anything but a pure application server — see the
  write-primitive sweep below
- API routes and versions (`/v1` → try `/v2`, `/v0`, `/internal`, `/admin`)
- Request/response content types (JSON, form, multipart, XML, GraphQL)
- Authentication endpoints and every alternate auth path
- File upload / download endpoints
- Redirect functionality
- Search functionality
- Administrative functions
- Hidden functionality (feature flags, commented-out routes, disabled UI elements whose API still works)
- Version and build information

### Map every endpoint through this chain
```
Endpoint
  ↓ HTTP Method
  ↓ Parameters
  ↓ Authentication Requirement (observed, not assumed)
  ↓ Authorization Requirement (observed, not assumed)
  ↓ Input Type
  ↓ Application Function
  ↓ Potential Security Test
```

Record it as a table in `intel/phase-03-endpoints.md`. This table drives phases 06–12.

**Critical technique:** for each endpoint, test it **without credentials** even if the UI always sends them. The most valuable findings in web apps come from endpoints where auth is applied by convention rather than by middleware.

**MANDATORY for any JavaScript application — extract the route inventory from the bundle.**
React, Next.js, Nuxt, Vue, Angular and Svelte applications ship their *entire* client-callable
API surface inside the JS chunks. The rendered HTML shows you almost none of it. Skipping this
step is the single most common way to miss most of an application's attack surface — it is not
optional and Phase 03 is not complete without it.

```bash
# 1. harvest every chunk the app loads (repeat per major page - chunks differ)
grep -oE '/_next/static/chunks/[a-zA-Z0-9._/-]+\.js' page.html | sort -u > chunks.txt   # Next.js
grep -oE 'src="[^"]+\.js[^"]*"' page.html | sed 's/src="//;s/"//' | sort -u >> chunks.txt
while read -r c; do curl -sS "$BASE$c" >> alljs.txt; done < chunks.txt

# 2. pull the API surface out of it
grep -oE '"/api/[a-zA-Z0-9/_.$-]{2,60}"' alljs.txt | tr -d '"' | sort -u
grep -oE 'https?://[a-zA-Z0-9.-]+/(api|v1|v2|rest|graphql)[a-zA-Z0-9/_-]*' alljs.txt | sort -u
grep -oE '(fetch|axios\.[a-z]+|\$http\.[a-z]+)\(\s*[`"'"'"'][^`"'"'"']+' alljs.txt | sort -u

# 3. framework route manifests - these list EVERY page route
/_next/static/<buildId>/_buildManifest.js      # Next.js pages
/_next/app-build-manifest.json                 # Next.js app router
/_nuxt/routes.json  ·  /ngsw.json              # Nuxt · Angular service worker

# 4. framework data endpoints - frequently unauthenticated
/_next/data/<buildId>/<route>.json             # Next.js server data, per route
```

Also fetch `<chunk>.js.map` for every chunk — an exposed source map hands you original
filenames, route definitions and sometimes server-side comments.

**Then probe every route you extracted**, with `OPTIONS` first to learn the allowed methods.
A route that returns 405 to `GET` is not absent; it is a POST endpoint you have just found.

**Third critical technique — sweep for a write primitive, not just a read one.** `OPTIONS` is
routinely a lie: servers advertise `GET, POST, HEAD` and still answer `PUT` or `MKCOL`. The
verb set below is not exotic — it is standard on repository managers, object-storage gateways,
CI artifact stores, document/collaboration servers and anything fronted by nginx `dav_module`,
IIS WebDAV or Apache `mod_dav`. Test it against every non-application host in scope and against
any application path that stores files:

```bash
# Advertised vs actual. Run per host, on a path you are allowed to write to.
for M in GET POST PUT PATCH DELETE OPTIONS TRACE HEAD \
         PROPFIND PROPPATCH MKCOL COPY MOVE LOCK UNLOCK REPORT SEARCH; do
  printf '%-10s %s\n' "$M" \
    "$(curl -sS -o /dev/null -w '%{http_code}' -X "$M" "$BASE/poc-probe-$(date +%s)/")"
done
```

Read the result like this — the status code *is* the finding:

| Response | Meaning |
|---|---|
| `MKCOL` → `201` | You can create directories. Arbitrary namespace write. **Critical.** |
| `PUT` → `201/204` | You can create files. Where do they land, and are they served back? |
| `PROPFIND` → `207` | WebDAV enabled — the multistatus body enumerates the tree, auth or not |
| `COPY`/`MOVE` → `201` | You can relocate someone else's object |
| `PUT` → `403` but `MKCOL` → `201` | Verb-level ACL gap — the classic misconfiguration |
| `TRACE` → `200` | Cross-site tracing; low alone, a marker of default config |

**Always clean up.** Anything you create with `MKCOL`/`PUT` gets `DELETE`d in the same session,
and both the creation and the deletion go in `evidence/`. Name every probe object
`poc-probe-<epoch>` so it is unmistakably yours. If `DELETE` is not permitted, stop creating
objects and report the write primitive from the single artifact you already made — do not leave
a trail you cannot remove.

This sweep is what turns "an internal package mirror" into "an authenticated attacker can write
arbitrary paths readable by every other consumer of this mirror". See the **Package / artifact
repository** branch in `#adaptive-branches`.

**Second critical technique — diff the documented surface against the actual surface.** Build
two lists and subtract them:

```
A = what the application EXPOSES   (navigation links, menus, buttons, sitemap, API docs)
B = what the application ANSWERS   (enumerated routes/pages/ids, JS-referenced paths,
                                    OpenAPI catalogue, framework-numbered pages)
B − A = the interesting set
```

Everything in `B − A` reached production without appearing in the interface, which usually
means it also escaped interface-driven review, UAT and threat modelling. Typical yield:
development and test pages, deprecated versions still routed, admin functions whose menu entry
was removed but whose route was not, and endpoints documented in a machine-readable catalogue
but never linked.

Where the framework numbers its pages or exposes a machine-readable catalogue, `B` is cheap to
build — sweep the identifiers or fetch the catalogue. Where it does not, build `B` from the JS
bundle, sitemap, historical URLs and a targeted wordlist.

Record the diff explicitly in `intel/phase-03-endpoints.md`; each unlinked item then needs its
own authentication and authorization decision like any other endpoint.

Do not rely exclusively on automated crawling. Walk the application manually, exercising each workflow while watching the request stream.

### Subdomain takeover check
For every discovered hostname (CT enumeration, DNS brute-force, JS-bundle references) that
returns NXDOMAIN, SERVFAIL, or a dangling CNAME to a decommissioned service (S3, Heroku,
GitHub Pages, Azure, Shopify, Fastly, Pantheon, Unbounce, etc.):
1. Resolve the CNAME chain — is the terminal target a provider that allows user-controlled
   registration under that name?
2. If yes, verify the claim is unclaimed (provider-specific: `aws s3 ls`, HTTP 404 with
   provider branding, `NoSuchBucket`, Heroku "no such app").
3. Do NOT actually claim it — document the dangling record and the provider, that is the
   finding. Claiming it changes DNS state for a domain you do not own.
4. Record non-takeover-vulnerable dangling CNAMEs too — they are a DNS hygiene observation.

### Cloud storage enumeration
When the technology profile identifies a cloud provider (AWS, Azure, GCP):
1. S3: derive candidate bucket names from the target domain, org name, and environment
   (`<target>`, `<target>-assets`, `<target>-staging`, `<target>-backup`, `<target>-uploads`).
   Test with anonymous `HEAD` / `GET` / `ListBucket`. Do not write or delete.
2. Azure Blob: `<account>.blob.core.windows.net/<container>` — test anonymous container
   listing and blob access.
3. GCP: `storage.googleapis.com/<bucket>` — same anonymous listing test.
4. Lambda/Function URLs: check for `*.lambda-url.*.on.aws` patterns in JS bundles or DNS.
5. API Gateway stages: test `/{stage}/` path variations (`/prod/`, `/staging/`, `/dev/`).

---

<a id="phase-04"></a>
## PHASE 04 — Technology Profiling

### Identify
Web server · application server · framework · language · CMS · JS framework · API framework · database indicators · CDN/WAF · cloud provider · authentication provider · identity provider · third-party services · build/version strings.

### Signals
Response headers (`Server`, `X-Powered-By`, `X-AspNet-Version`), cookie names (`JSESSIONID`, `PHPSESSID`, `connect.sid`, `.AspNet.ApplicationCookie`, `laravel_session`), error page fingerprints, 404 body shape, JS bundle imports, favicon hash, TLS stack behaviour, HTTP/2 & HTTP/3 support, header ordering, timing characteristics.

### Then evaluate — do not report "old version" as a finding
For any outdated/vulnerable component, you must establish **all four**:
1. The component is actually exposed to the attacker.
2. The vulnerable functionality is reachable in this deployment.
3. The vulnerability applies to this configuration (not disabled/patched/backported).
4. Exploitation is realistically possible from the attacker position defined in scope.

If you cannot establish all four, it is at best an **Informational / Hardening** item, not a vulnerability. A distro-backported patch level frequently makes a "vulnerable" banner version harmless — say so rather than reporting a CVE you did not verify.

### Also look for
Exposed debug functionality · default configurations · default credentials on identified products · framework-specific weak spots (Express error handler, Django DEBUG, Rails routes, Spring Actuator, Next.js `/_next/`, `.env`, `.git`, `/actuator/env`, `/debug/pprof`).

<a id="component-cve-pipeline"></a>
### Component-CVE Pipeline (Phase 04 extension)

Every technology identified in Phase 04 feeds the CVE pipeline. This is not a scanner — it is
a researcher's workflow: fingerprint → lookup → triage → verify → chain.

#### Step 1 — Deep Fingerprinting

For every component identified, extract the EXACT version:

| Source | How |
|--------|-----|
| HTTP headers | `Server:`, `X-Powered-By:`, `X-AspNet-Version:`, `X-Generator:` |
| HTML meta/comments | `<meta name="generator">`, `<!-- WordPress 6.x -->`, build hashes |
| JS bundle metadata | `__webpack_public_path__`, `process.env.VERSION`, source maps (`*.map`) |
| Error pages | Stack traces, framework default errors, debug pages |
| API responses | `/api/version`, `/api/health`, `/api/status`, `/actuator/info` |
| Package manifests | `package.json` (if exposed), `composer.json`, `Gemfile.lock`, `requirements.txt` |
| CSS/JS file hashes | Compare file hash against known version databases |
| Favicon hash | Shodan-style favicon hash → product identification |
| NTLM leak | Send Type 1 NTLM → Type 2 response leaks internal hostname, OS version, domain |
| Certificate fields | `CN=`, `O=`, issuer chain → product identification |

**Every component gets a version range:** exact version > major.minor > product-only. A
product with no version is still worth a CVE lookup — check for vulnerabilities that affect
ALL versions or that have a trivially identifiable PoC endpoint.

#### Step 2 — CVE Lookup Strategy

For each versioned component, query:

1. **NVD/CVE** — `https://services.nvd.nist.gov/rest/json/cves/2.0?cpeName=cpe:2.3:a:<vendor>:<product>:<version>`
   (or keyword search if CPE unknown)
2. **GitHub Advisory Database** — `https://github.com/advisories?query=<product>+<version>`
3. **OSV (Open Source Vulnerabilities)** — `https://api.osv.dev/v1/query` with package ecosystem + version
4. **Exploit-DB** — known exploit availability check
5. **CISA KEV (Known Exploited Vulnerabilities)** — is this CVE actively exploited?

**Priority order for triage:**
1. CISA KEV entries (actively exploited) → CRITICAL priority
2. CVSS 9.0+ with public exploit → CRITICAL
3. CVSS 7.0+ with public exploit → HIGH
4. CVSS 7.0+ without exploit → MEDIUM (verify reachability)
5. CVSS < 7.0 → LOW (note in observations unless exploitable in context)

#### Step 3 — CVE Verification (not just lookup)

A CVE lookup is NOT a finding. Verification is mandatory:

1. **Version confirmation** — Is the fingerprinted version actually in the affected range?
   (version strings lie — `X-Powered-By: Express` doesn't say which Express)
2. **Reachability** — Is the vulnerable endpoint/function reachable from the attacker's position?
   (a deserialisation CVE matters only if the deserialisation endpoint is exposed)
3. **Exploit attempt** — Use the CVE's PoC (from advisory, Exploit-DB, or nuclei template) to
   confirm exploitability. For RCE CVEs: DNS-only verification (Burp Collaborator/interactsh).
4. **Mitigation check** — Is a WAF, reverse proxy, or configuration blocking the exploit path?
5. **Context assessment** — What's the ACTUAL impact in THIS deployment?
   (a local privilege escalation CVE on a container with no shell access = different severity)

**A CVE finding requires:** confirmed version in affected range + reachable vulnerable endpoint
+ successful or demonstrably-possible exploitation. Without all three = Observation with retest
recommendation.

#### Step 4 — CVE Chain Analysis

Single CVEs are the start, not the end. Look for chains:

- **Info disclosure + Auth bypass** — version leak (Informational) enables targeted CVE (Critical)
- **SSRF + Internal CVE** — SSRF reaches internal service running vulnerable version
- **File read + Deserialization** — LFI reads serialized session → known deserialization CVE
- **Path traversal + Config leak** — traversal reads config with credentials → authenticated CVE

Chain findings get their own finding with `chain_components` listing the CVEs involved and the
combined impact.

#### Step 5 — Novel Vulnerability Discovery (research mindset)

The pipeline above catches KNOWN CVEs. This step looks for vulnerabilities that have no CVE
yet — the ones worth reporting as original findings.

After completing Steps 1-4, apply the security research mindset
(`advanced-techniques.md#security-research-mindset`) to every component identified in Phase 04:

1. **Hypothesise from architecture** — Given this component's role (auth server, file processor,
   API gateway, message queue), what design assumptions MUST it make? Test each assumption.
2. **Variant analysis** — Every vulnerability found in Steps 1-4 is a signal about the
   development team's blind spot. Search for the SAME root cause pattern in every other
   component.
3. **Negative-space analysis** — What security control is ABSENT from this component that
   similar components normally have? The absence itself is the finding signal.
4. **20-minute deep-dive** — Pick the highest-value feature. Observe for 20 minutes without
   testing. Write 3-5 hypotheses. Then probe.

Novel findings follow the same candidate → Phase 13 → finding flow. They are flagged with
`discovery_type: novel` (vs `discovery_type: known_cve`) in the finding metadata.

---

<a id="phase-05"></a>
## PHASE 05 — Threat Modeling & Attack-Path Analysis

Before deep exploitation, build a lightweight threat model. This is what makes the assessment senior-level rather than a checklist run.

### First: comprehend the product (do this before any payload)
A tester who has not understood the product finds only the bugs a scanner finds. Everything
distinctive in a good report comes from here. Answer in plain language:

- **What does it do, for whom?** A contract-signing platform, a payroll system and a
  photo-sharing app have entirely different worst-case outcomes. The product decides which
  findings matter.
- **What is the crown jewel?** The one object whose exposure ends the customer relationship —
  executed contracts, payroll records, medical notes, payment instruments. *Every authorization
  test should eventually point at it.*
- **Who pays, and for what?** Follow the pricing/plan objects. Paid boundaries are where
  quota-bypass and plan-escalation bugs live.
- **How many parties?** Single-user, or does one account act on behalf of others? Multi-party
  products (signing, approvals, marketplaces) have an entire vulnerability class — acting as the
  wrong party — that single-user products do not.
- **What is the tenancy model?** Personal accounts, organisations, or nested org→team→user?
  Every level is an isolation boundary to test (feeds the multi-tenant branch).

Sources: marketing and pricing pages, docs, help centre, onboarding flow, the SPA's own copy,
and exposed source-map comments.

### Enumerate every role — including ones you cannot obtain
List every principal, not just the ones you hold credentials for. **Roles you cannot obtain are
still targets** — the test is whether a lower role can reach them.
```
anonymous · unverified user · verified user · org member/admin/owner ·
billing contact · external counterparty (signer, reviewer, guest) ·
support/platform admin · service account / API key · webhook sender
```
For each: how it is obtained, what it should be able to do, and whether you hold it. This list
drives the credential strategy (`credential-strategy.md`) and the Phase 08 role matrix.

### Sweep every trust boundary with STRIDE

Product comprehension tells you *what matters*. STRIDE tells you *what you forgot*. It is a
completeness check, not a ceremony: for each trust boundary you named, walk six categories and
write one line per cell. Most cells are "not applicable here" — the value is in the two or
three that make you say *"I had not thought of that."*

| | Threat | The black-box question at this boundary |
|---|---|---|
| **S** | Spoofing | Can I be a principal I am not? Forged/replayed token, unverified OAuth assertion, header-injected identity, a never-registered identity accepted, an unattributable service account. |
| **T** | Tampering | Can I alter data in transit or at rest that the server then trusts? Mass assignment, price/quantity/role in the request body, JWT claims, a webhook payload with no signature, a cache entry. |
| **R** | Repudiation | Can I act without being attributable? Is the audit trail forgeable — can I choose the recorded actor, inject a log entry, or reach the log store? (`owasp-coverage.md#a09-integrity`) |
| **I** | Information disclosure | What leaks across this boundary? Error text and stack traces, over-fetched API fields, another tenant's object, directory listings, timing and size oracles, the enumeration channels. |
| **D** | Denial of service | Can one actor degrade it for others? *Describe, do not detonate* — unbounded queries, missing pagination caps, expensive regex, resource-exhausting uploads, inventory holds without purchase. |
| **E** | Elevation of privilege | Can I cross from where I am to somewhere I should not reach? Vertical (user→admin), horizontal (user→other user), tenant→tenant, application→**hosting control plane**, sandbox→host. |

Two adaptations for a black-box web engagement:

- **Include the infrastructure boundary.** Classic STRIDE stops at the application. Add the
  boundary between the application and what *owns* it — hosting account, cloud tenancy, CI/CD,
  registrar. Elevation across that boundary is usually the largest finding available.
- **Include the non-human actors** you named — service accounts, CI runners, workers, webhook
  senders, agents. Spoofing and Repudiation are far more likely to be exploitable there than at
  the human login, because those principals are rarely attributable.

**DREAD is deliberately not used here.** Its scores are subjective and reproduce poorly between
testers. Score with CVSS 3.1 plus business context (`severity-cvss.md`).

### Draw the attack tree before you pick tests

The Kill Chain in the report is *linear* — it narrates the path you proved. An attack **tree**
is *branching*, and it is a modelling tool, not a reporting one. Put the crown jewel at the
root and enumerate every path toward it, including the ones you will not take:

```
GOAL: read another tenant's contracts
├── AND  obtain any authenticated session
│   ├── OR  self-register                        <- cheap, try first
│   ├── OR  credential attack on a known user    <- disclosed username? rate limited?
│   └── OR  auth bypass / passwordless flaw
├── OR   reach the data without a session
│   ├── OR  unauthenticated API route            <- missing-auth sweep
│   ├── OR  IDOR on a public endpoint
│   └── OR  backup/export artifact in the web root
└── OR   own the layer beneath the app
    ├── OR  hosting control panel                <- is it internet-reachable?
    └── OR  CI/CD or registrar takeover
```

Its value is the branches you did **not** test. When the engagement ends, every unexplored
branch is either a recorded coverage decision or a gap — and that is exactly the question the
lead's coverage challenge will ask you.

### Identify
- **Assets** — what has value (contracts, PII, payment data, credentials, tenant data, admin capability, business continuity)
- **Actors** — unauthenticated attacker, low-privileged user, normal user, privileged user, administrator, compromised account, malicious insider, third-party integration
- **Non-human actors** — the category most threat models omit, and increasingly the one that
  decides the blast radius. Enumerate them explicitly:
  `service account · CI/CD runner · webhook sender · scheduled job · background worker ·
   scraper/indexer · SDK or partner integration · autonomous agent (LLM tool-caller)`
  For each, ask the three questions that a human-actor model never asks:
  **(a) Whose privilege does it hold** — its own service principal, or the requesting user's?
  **(b) What is its rate profile** — every control you assess as "adequately rate limited"
  was sized for a human clicking; a machine actor with a budget invalidates that assumption
  and must be stated as such rather than assumed away.
  **(c) Is it attributable** — if many users' work flows through one machine identity, the
  audit trail cannot answer "who did this", and that is a reportable finding on its own
  (see `owasp-coverage.md#a09` and ASI08 in `standards-mapping.md`).
- **Trust boundaries** — every place data or identity crosses a control
- **Entry points** — every endpoint from Phase 03
- **Authentication boundaries** — where identity is established
- **Authorization boundaries** — where privilege is enforced
- **Sensitive operations** — anything that moves money, changes identity, changes privilege, or emits data
- **External integrations**

### Derive candidate attack paths
```
Unauthenticated Endpoint
        ↓ Information Disclosure
        ↓ Weak Authentication
        ↓ Low-Privilege Account
        ↓ IDOR
        ↓ Privilege Escalation
        ↓ Administrative Function
```

Rank paths by (attacker capability required) × (asset value reached). Test the highest-value paths first — this is the prioritisation that shapes phases 06–12.

**Do not assume any theoretical chain is exploitable.** Each link is validated independently in Phase 13.

**Output:** `intel/phase-05-threatmodel.md` + seed `attack_chains[]` as hypotheses (marked `validated: false`).

---

<a id="phase-06"></a>
## PHASE 06 — Authentication Testing

### Surface
Login · signup · logout · password reset · forgot password · account recovery · OTP · MFA · SSO/OAuth/OIDC/SAML · JWT · remember-me · API keys · service accounts.

### Test matrix

**Credential handling**
- Credentials transmitted over TLS only; no credentials in URL/query/referer
- Username/email enumeration via: response body difference, status code difference, response *timing* difference, error message wording, redirect target, signup "already exists", password-reset response, and the forgot-password flow
- Password policy: minimum length, empty password, 1-character password, username-as-password, known-breached password
- Default / weak credentials on discovered admin panels
- Account lockout, and whether lockout itself enables DoS on a known account
- Rate limiting on login — per IP, per account, and per IP+account; test whether header spoofing (`X-Forwarded-For`) resets the counter
- Credential-stuffing resistance (test with **your own** test accounts only — never real credential lists)

**Authentication logic**
- Missing authentication on endpoints reachable directly (the single highest-yield test — run it against *every* endpoint from Phase 03)
- Authentication bypass via parameter manipulation (`isAuthenticated=true`, `role=admin`, `userId` in body)
- Bypass via HTTP method change (`GET` variant of a protected `POST`)
- Bypass via alternate endpoint (`/api/v1/x` protected, `/api/v2/x` or `/internal/x` not)
- Bypass via path normalisation (`//`, `/./`, `%2e%2e`, trailing `/`, case variation, `;jsessionid=`)
- Client-side-only controls — a UI gate with no server enforcement
- Direct API access bypassing the SPA's flow
- Response manipulation (does the client trust a `{"success":false}` it could just flip? Only a finding if the *server* subsequently honours it.)

**Password reset / recovery** *(see adaptive branch below — very high yield)*
- Reset without any token or verification
- Token entropy, predictability, expiry, single-use, binding to the requesting account
- Host header / `X-Forwarded-Host` poisoning of the reset link
- User enumeration through the reset flow
- Whether reset invalidates existing sessions
- Whether reset requires the current password when already authenticated
- Notification email on password change

**OTP / MFA**
- OTP length, entropy, expiry, single-use, reuse across attempts
- OTP brute-force rate limiting (per code, per account, per session) — use your own account, bounded attempts
- MFA bypass: skipping the second step by calling the post-MFA endpoint directly, replaying a pre-MFA session token, response manipulation, "remember device" cookie forgery
- OTP delivered to attacker-controllable destination
- Backup-code handling

**Federated / token auth**
- OAuth: `redirect_uri` validation, `state` parameter (CSRF), code reuse, implicit-flow token leakage, scope escalation, account linking without verification
- **The pattern to hunt:** a "social login" endpoint that accepts an identity assertion (Google/Apple token) **without validating it against the provider**. Test by sending a syntactically-plausible but bogus token with a known email.
- OIDC: `nonce` handling, ID-token signature validation, `aud`/`iss` checks
- SAML: signature validation, XSW (XML signature wrapping), assertion replay
- JWT: see Phase 07

**Authentication state transitions**
- What changes between pre-auth, partially-authenticated (MFA pending), and fully-authenticated? Can a partially-authenticated token reach protected resources?

---

<a id="phase-07"></a>
## PHASE 07 — Session Management Testing

### Test
- **Session creation** — identifier entropy, predictability, sequential patterns
- **Cookie attributes** — `Secure`, `HttpOnly`, `SameSite`, `Domain` scope (over-broad domain shares the cookie with subdomains), `Path`, expiry
- **Token storage** — localStorage/sessionStorage vs httpOnly cookie; localStorage is XSS-exposed (report as contributing risk, elevate only where an XSS or an injection sink also exists)
- **Session rotation** — does the identifier change after login? After privilege change?
- **Session fixation** — can an attacker-set identifier survive authentication?
- **Logout** — is the session invalidated *server-side*, or just cleared client-side? Replay the old token after logout.
- **Idle timeout** and **absolute timeout**
- **Concurrent sessions** — allowed? visible to the user? revocable?
- **Invalidation triggers** — does password change, email change, role change, or account disable revoke existing sessions?
- **Token reuse across contexts** — does a token issued for app A work on API B / tenant B / a different audience?

### JWT specifics
- Algorithm: `alg:none` accepted? RS256→HS256 confusion (public key used as HMAC secret)? Weak HMAC secret (test offline against a token *you* own)?
- Signature actually verified on **every** protected route — test by mutating one payload byte
- Claim validation: `exp`, `nbf`, `iat`, `iss`, `aud`, `sub`, `jti`
- Claims used for authorization (`role`, `tenant_id`, `is_admin`) — are they trusted from the token or re-checked server-side? Forge a claim in an unsigned/re-signed token and observe.
- Token lifetime — long-lived access tokens (>1h) are a real finding when paired with no revocation
- Refresh-token rotation, reuse detection, revocation
- `kid` header injection (path traversal / SQLi in key lookup)

### Browser storage inspection (mandatory for SPAs)
For any SPA or JS-heavy application, inspect client-side storage after authentication:
1. **localStorage** — enumerate all keys and values. Look for: JWTs, refresh tokens, API keys,
   PII, role/permission data, session identifiers.
2. **sessionStorage** — same sweep. Note which data survives tab close vs not.
3. **IndexedDB** — list all databases and object stores. Check for cached API responses
   containing sensitive data.
4. **Test persistence after logout:** does the application clear storage on logout? If tokens
   remain in localStorage after "logout," that is a finding that compounds any no-logout
   finding (MEDIUM-005 pattern). If role/permission data remains, it tells an attacker what
   the application checked client-side.
5. **Test cross-tab access:** open a second tab — can it read the first tab's tokens? (Same
   origin, so yes — but the question is whether the application assumes tab isolation.)
6. Record in the testing ledger: where tokens are stored, what persists, what survives logout.

---

<a id="phase-08"></a>
## PHASE 08 — Authorization & Access Control Testing

**Highest-priority testing area.** Most severe real-world web findings live here.

### Test classes
- Horizontal privilege escalation (user A → user B's resources)
- Vertical privilege escalation (user → manager → admin)
- IDOR / BOLA — direct object references in path, query, body, header, cookie, and inside JWT/JSON payloads
- Broken function-level authorization (BFLA) — admin function callable by a normal user
- Role manipulation via request parameter, JSON field, or token claim
- HTTP-method-based bypass — `GET` allowed where `POST` is blocked, or `PUT`/`PATCH`/`DELETE` unguarded
- Header-based bypass — `X-Original-URL`, `X-Rewrite-URL`, `X-Forwarded-For`, `X-Forwarded-Host`, `X-Custom-IP-Authorization`
- Path-based bypass — `/admin` blocked but `/Admin`, `/admin/`, `/admin/.`, `/%61dmin`, `/app/../admin` allowed
- Multi-tenant isolation — tenant A → tenant B objects, reports, exports, search results, webhooks
- Object ownership validation on **write** operations (often weaker than on read)
- Resource-level authorization on nested/related objects (`/orders/{id}/items/{itemId}` — is `itemId` checked against `id`'s owner?)
- Mass assignment on update endpoints (`role`, `isAdmin`, `verified`, `balance`, `tenant_id`, `owner_id`)
- Authorization on aggregate/report/export endpoints, which frequently skip per-row checks
- Unauthenticated access to any of the above

### Matrix to execute
```
User A  → User B resources        (each verb: GET/POST/PUT/PATCH/DELETE)
User    → Admin functions
Tenant A→ Tenant B resources
Anon    → Authenticated endpoints
Normal API → Privileged API
```

**Method:** capture a request as the privileged/owning actor, then replay it with the lower-privileged actor's token (and again with **no** token), changing only the identity. Anything other than a clean 401/403 is a candidate.

**Control test (required for the gate):** prove the intended path denies access — i.e. show the app's own UI/API refuses the same action through the sanctioned route, or that the object genuinely belongs to another principal. Two accounts you control is the cleanest proof.

**Never** enumerate or read unrelated real-user data beyond the single minimum record needed to prove the flaw. Redact it in evidence.

### BOLA scope expansion — when one IDOR lands, sweep the whole surface

One IDOR means the authorization model is suspect everywhere. The common pattern is a developer
who omitted an ownership check on one resolver — the same hands wrote the sibling resolvers,
and they likely omitted the check there too. After the first confirmed IDOR:

1. **Inventory every endpoint that accepts an identifier** (numeric ID, UUID, slug, file path,
   domain/brand parameter, tenant context header). The endpoint table from step 11 is the source.
2. **Test each with another principal's identifier** — horizontal (same role, different user),
   cross-tenant (different domain/brand), and vertical (lower-role accessing higher-role object).
3. **Test write alongside read** — object write operations often have weaker authorization than
   read operations (the UI only shows the button to the right role, but the API accepts anyone).
4. Record coverage: endpoints tested vs endpoints identified. A "systemic BOLA" finding is only
   credible when the sweep covers ≥80% of identifier-bearing endpoints, not just the first that
   failed.

#### GraphQL-specific BOLA sweep

On a GraphQL target, when a BOLA pattern is confirmed on one operation, the sweep covers every
operation that accepts the same parameter class. Grep the operation list for every query/mutation
that takes the confirmed-vulnerable parameter name (`domain`, `tenantId`, `userId`, `buildingId`,
etc.) and test each with another principal's value. The finding severity depends on scope — a
single leaky query is Medium; a systemic tenant-isolation failure across dozens of operations
handling jobs, users, assets, and documents is Critical. An IDOR found on `listAllRoles` that
was never extended to the other 456 operations is an incomplete finding, not a completed one.

---

<a id="phase-09"></a>
## PHASE 09 — Input Validation Testing

### Endpoint parameter classification — before injection testing

Before testing a parameter for injection, determine if the endpoint actually USES it:

1. Send request with `param=VALID_VALUE` → record response (baseline)
2. Send request with `param=XXXINVALID_GARBAGE` → record response
3. Compare:
   - **Different response** → param-driven. Proceed with injection testing.
   - **Identical response** → session-driven. The endpoint reads from the session (JWT claims,
     server-side session), not the URL param. Skip injection testing on THIS param. Document as
     `session-driven, param ignored` in the testing ledger.

For session-driven endpoints, injection testing must target the **session mechanism** instead:
JWT claim manipulation, session cookie tampering, or the auth flow that sets session values.

A "no SQLi found" on a session-driven endpoint is "not tested", not "not vulnerable". Record
`param_classification: session-driven | param-driven | mixed | unknown` in the testing ledger.

*This classification exists because an engagement tested URL-param SQLi on 6 authenticated
endpoints, 4 of which returned identical data regardless of the param value — they read user
identity from JWT `sub`/`gis` claims, never the URL. Every "not injectable" on those 4 was
really "not tested" — the server never saw the injected value.*

### Injection points
Query parameters · POST body (form, JSON, XML) · path parameters · headers (`User-Agent`, `Referer`, `X-Forwarded-For`, custom) · cookies · file names · file contents · multipart fields · GraphQL variables · WebSocket messages · webhooks · imported files (CSV/XLSX/XML/JSON).

### Classes to assess
XSS (reflected, stored, DOM) · SQL injection · NoSQL injection · LDAP injection · OS command injection · SSTI · XPath injection · XML injection / XXE · SSRF · path traversal · LFI · RFI · CRLF/header injection · HTTP parameter pollution · open redirect · insecure deserialization · CSV/formula injection · mass assignment · prototype pollution · ReDoS (bounded testing only).

Safe minimal payload sets: `references/payloads.md`.

### Coverage gates (from SKILL.md, restated here because this is what testers read)

**18c — Full-parameter injection sweep.** Every injectable parameter on every endpoint is
tested for the classes relevant to the stack. "Every" means every — not a sample. Record a
tested-vs-available parameter count; a "no injection found" verdict where tested/available
< 80% is a coverage gap, not a clean result. See the Definition of Tested table in SKILL.md
for the minimum payload families per class (e.g. SQLi requires error-based + time-based
blind + boolean-blind).

**18d — CSRF on every state-changing operation.** Every POST/PUT/DELETE/PATCH endpoint and
every GraphQL mutation is checked for anti-CSRF token enforcement, Origin/Referer validation,
and simple-content-type cross-origin submittability. For bearer-token-only APIs with no ambient
credential, CSRF is Not Applicable — record *why*. Cover every mutation, not a sample.

### Encrypted-transport API sweep

When the API wraps queries in a client-side encryption layer whose keys are extractable (a
CWE-321 condition — hardcoded or derivable keys), the encryption is security theatre, not a
coverage excuse. Build a replay harness (SKILL.md step 14e) that encrypts payloads using the
extracted keys, sends them, and decrypts responses. Then:

1. **Test every String/ID/Int parameter of every discovered operation** with at least one probe
   per injection class (SQLi error-based + time-based, NoSQLi operator, SSTI expression,
   command injection metachar). The operation list from introspection or JS-bundle extraction IS
   the endpoint table — each operation with injectable parameters owes a probe.
2. **Log each as tested-clean or candidate** in the TESTING LEDGER. "Encrypted so I could not
   automate it" is a tool gap the harness closes, not a coverage decision.
3. **Prioritise by data sensitivity**: operations handling users, PII, financial records, files,
   and multi-tenant identifiers before read-only metadata queries.
4. **Throttle**: a few requests per second; the sweep generates candidates, not verdicts — each
   candidate still clears the Phase 13 gate.

*This subsection exists because an engagement discovered 457 GraphQL operations, tested 2 for
injection, and recorded "no SQLi found" — a 99.6% untested surface wearing a clean label.*

### XSS discipline
Determine the **context** before claiming anything: HTML body · attribute (quoted/unquoted) · JavaScript string · JS block · CSS · URL/href · DOM sink.

> **Reflection is not XSS.** Do not report a payload appearing in the response as XSS unless you demonstrate script execution, or prove a technically valid execution condition (correct context break, no effective encoding, no CSP that blocks it, and the response is rendered as HTML with the right content type).

Check `Content-Type`, `X-Content-Type-Options`, and CSP before concluding. A JSON response echoing `<script>` is not XSS.

**DOM sinks need a browser, not a transcript.** A DOM-based XSS payload may never appear in the
server response at all — it is built client-side from `location.hash`/`search`, `postMessage`,
`localStorage` or an XHR body. `capture.py` cannot see it. Use `scripts/browser.py domxss`,
which loads the page in headless Chromium and returns **EXECUTED** (finding-grade),
**REFLECTED-ONLY** (in the DOM but did not run — not a finding) or **NOT-REFLECTED**. The same
harness proves clickjacking (`frame`), discovers SPA runtime endpoints (`render`) and captures
screenshot evidence (`shot`). Full method: `references/browser-testing.md`.

### Injection discipline
- Prefer **differential** proof: benign input vs payload producing a reproducible behavioural delta (boolean-based, error-based, or time-based with ≥3 confirming samples and a control).
- Blind/time-based: run the control (no delay) and the payload (delay) at least 3× each, alternating, and report the median. Network jitter creates false positives.
- **Stop at proof of injection.** Do not dump schemas, enumerate tables, or read files beyond one harmless marker (`SELECT 1`, `version()`, a single non-sensitive value).
- NoSQL: operator injection (`{"$ne":null}`, `{"$gt":""}`, `{"$regex":"^a"}`) — prove behavioural change (auth bypass or filtered result set), not just a different error.
- Command injection / SSTI: use a non-destructive computed proof (`{{7*7}}` → `49`, `$(echo poc)`), never a reverse shell.

### SSRF discipline
Prove server-side request initiation using a controlled collaborator or an in-scope internal marker. Do **not** pivot into cloud metadata for real credentials — demonstrate reachability, then stop and describe the impact. If metadata access is the whole point, retrieve only a non-secret field and state that credential paths were reachable but not accessed.

### Path traversal / LFI
One harmless canonical file (`/etc/hostname`, `web.config` header line) is sufficient proof. Do not harvest secrets.

### Host header injection
Test on every endpoint, especially those behind reverse proxies (common: AWS API Gateway,
F5, nginx, Cloudflare, Azure Front Door):
1. **Password-reset poisoning:** inject `Host: evil.com` or `X-Forwarded-Host: evil.com` on
   the password-reset request. If the reset link uses the injected host, that is a High.
2. **Web cache poisoning:** inject `Host: evil.com` and check if the response is cached with
   the poisoned content (check `X-Cache`, `Age`, `CF-Cache-Status` headers).
3. **Routing manipulation:** send `Host: internal-service` — does the reverse proxy route to
   an internal backend? Test with internal hostnames discovered during recon.
4. **SSRF via Host:** on multi-layer architectures, `Host:` tampering may cause the front-end
   proxy to fetch from an attacker-controlled server.
5. Also test: `X-Forwarded-Host`, `X-Host`, `X-Forwarded-Server`, `X-Original-URL`,
   `X-Rewrite-URL`, absolute URL in the request line (`GET http://evil.com/ HTTP/1.1`).

### HTTP request smuggling / desync
Applicable whenever two or more HTTP parsers sit in the request path (CDN → WAF → app server,
API gateway → reverse proxy → backend). On this architecture class:
1. **Detect via timing differential:** send a CL:TE or TE:CL probe with a short timeout.
   Compare response time against a control (normal request). A consistent delta (>2s) on the
   probe vs control across 3+ samples indicates desync.
2. **CL:TE probe:** `Transfer-Encoding: chunked` + `Content-Length` mismatch — the front-end
   reads CL, the back-end reads TE (or vice versa).
3. **TE:TE obfuscation:** `Transfer-Encoding: chunked`, `Transfer-Encoding: x`, tab/space
   variations, capitalization — does one parser accept and another reject?
4. **HTTP/2 downgrade:** if the front-end speaks HTTP/2 but the back-end HTTP/1.1, `h2c`
   smuggling via `CONNECT` or pseudo-header injection is possible.
5. **Stop at detection.** Do not poison other users' requests. The timing differential is
   sufficient evidence; a full queue-poisoning PoC is destructive and unnecessary.
6. Record: which layers are in the path, probe vs control timing medians, exact headers used.

### Logging and monitoring validation (OWASP A09)
1. **Log injection:** send payloads in User-Agent, Referer, and logged parameters that would
   break structured logs: newlines (`%0d%0a`), ANSI escape sequences, format strings (`%s%n`),
   JSON/XML metacharacters. If they appear unsanitized in application logs (error responses
   sometimes echo the raw log entry), that is a finding.
2. **Audit trail tampering:** if the application exposes an activity/audit log to the user,
   check whether you can modify or delete entries via the API. Check whether your own test
   activity appears (or is conspicuously absent).
3. **Detection test:** after running the assessment's injection attempts, note whether any
   response changed behaviour (rate limiting triggered, IP blocked, WAF rules tightened).
   Document the observation either way — "no detection observed across N injection attempts"
   is an A09 observation.

---

<a id="phase-10"></a>
## PHASE 10 — Business Logic Testing

Technical vulnerability classes are the easy half. Logic flaws are where senior testers earn their fee, and scanners find nothing.

### First: understand the intended workflow
Document the expected state machine before attacking it.
```
State A → Action 1 → State B → Action 2 → State C
```

### Then attempt controlled violations
```
State A → Action 2   (step skipping)
State C → Action 1   (backward transition)
State B → Action 4   (undefined transition)
```

### Test classes
- Workflow bypass / step skipping (call step 3's endpoint without completing steps 1–2)
- Parameter tampering on business values: price, quantity, discount, currency, tax, shipping, tier, limit, expiry
- Negative, zero, fractional, and extreme values (`-1`, `0`, `0.001`, `9999999999`, `1e309`, `NaN`)
- Integer overflow / precision loss on money fields
- Race conditions — concurrent requests against a single-use resource (coupon, balance, invite, one-time token, seat, stock). Send a small burst (5–10 parallel) of the *same* request and inspect for double-application. This is bounded and non-destructive; do not scale it up.
- Duplicate transaction / replay of a signed or idempotent request
- Coupon/voucher abuse: stacking, reuse, cross-account use, expired-code use
- Account-limit bypass (free-tier quotas, seat counts, API quotas)
- Approval bypass (self-approval, approving own request, skipping approver)
- Payment logic: client-side price trust, currency substitution, callback/webhook forgery, amount mismatch between order and payment intent
- Time-based logic: back-dating, expiry manipulation, timezone edge cases
- Unauthorized state transitions (cancel a shipped order, sign an unsigned contract, reopen a closed ticket)
- Insufficient anti-automation on business-critical actions

### Every business-logic finding must state
1. **Expected behaviour** (from the app's own design)
2. **Actual behaviour** (observed)
3. **Security/business consequence**
4. **Realistic abuse scenario**
5. **Safe proof** performed

---

<a id="phase-11"></a>
## PHASE 11 — Data Protection Testing

### What to protect
Credentials · session tokens · JWTs · PII · financial data · API keys · secrets · password-reset tokens · internal identifiers · business-sensitive documents.

### Where to look
- **Transport** — HTTPS enforced everywhere, HSTS (+ `includeSubDomains`, preload), no mixed content, TLS version and cipher suites, certificate validity/chain, no downgrade to TLS 1.0/1.1
- **URLs** — tokens, session IDs, emails, or PII in query strings (leaks via Referer, logs, browser history, proxies)
- **Responses** — over-fetching (API returns fields the UI never shows: password hashes, internal flags, other users' data, `__v`, `_id` chains)
- **Browser storage** — localStorage, sessionStorage, IndexedDB contents
- **Cookies** — attributes and scope (see Phase 07)
- **Cache** — `Cache-Control` on authenticated responses; CDN caching of personalised content (test with a second identity through the same edge)
- **Errors** — stack traces, framework debug pages, SQL errors, internal paths, hostnames
- **Debug output** — verbose modes, `?debug=1`, `X-Debug` headers
- **Backups & artifacts** — `.bak`, `.old`, `~`, `.swp`, `.zip`, `.sql`, `.env`, `.git/`, `.DS_Store`
- **Source maps** — `.js.map` exposing server-adjacent logic, internal routes, comments
- **Configuration exposure** — `/config`, `/actuator/env`, `/debug/vars`, cloud metadata reachability
- **Email content** — do reset/notification emails leak tokens or PII to the wrong recipient?
- **Logs** — where observable, are secrets written in cleartext?

**Discipline:** do not extract unnecessary sensitive data. Retrieve the minimum record that proves exposure and redact it in evidence: `"email":"j***@e***.com"`, `Bearer eyJ...REDACTED`.

---

<a id="phase-12"></a>
## PHASE 12 — API Security Testing

Treat the API as a first-class attack surface, not a mirror of the web UI. It frequently has weaker controls and more endpoints.

### Applies to
REST · GraphQL · SOAP · gRPC-web · WebSocket · webhooks.

### Test
- **Authentication** on every route, including undocumented and legacy versions
- **Authorization** — BOLA (object level) and BFLA (function level), per verb
- **Mass assignment** — send extra fields (`role`, `isAdmin`, `verified`, `tenant_id`, `balance`, `status`, `createdBy`) on create/update and check whether they persist. *Silently stripped = a positive finding worth reporting in "What Works Well".*
- **Excessive data exposure** — compare API response fields against what the UI displays
- **Rate limiting** — per endpoint, per identity, per IP; and whether it is enforced at the edge or in-app (in-app limits often bypass via direct origin access)
- **Resource exhaustion** — pagination limits (`?limit=1000000`), unbounded queries, expensive filters. Test *once*, bounded; never sustain load.
- **HTTP method manipulation** — `OPTIONS` disclosure, method override headers (`X-HTTP-Method-Override`), verb tunneling
- **Parameter pollution** — duplicate keys, array vs scalar, type juggling (`"1"` vs `1` vs `[1]` vs `{"$ne":null}`)
- **Schema validation** — extra fields, missing required fields, wrong types, deeply nested objects, oversized payloads, NUL bytes and control characters in JSON (a classic 500/stack-trace trigger)
- **API versioning** — older versions with weaker controls still live
- **Deprecated / debug endpoints** — `/api/test`, `/api/debug`, `/health` with detail, `/metrics`, `/actuator/*`
- **CORS** — is `Access-Control-Allow-Origin` reflected? Combined with `Allow-Credentials: true`, an arbitrary-origin reflection is a real finding. Test with an evil origin, a null origin, a subdomain, and a lookalike (`victim.com.evil.com`, `evil-victim.com`).
- **CSRF** where cookie-based auth is used — verify token presence, binding, and whether `SameSite` genuinely mitigates the specific flow
- **JWT** — see Phase 07
- **OAuth/OIDC** — see Phase 06
- **File-upload APIs** — see adaptive branch
- **Webhooks** — signature verification, replay protection, SSRF via user-supplied webhook URL

### GraphQL specifics
- Introspection enabled in production
- Field- and object-level authorization (a query that joins to a restricted type)
- Query depth / complexity limits (nested recursion — test bounded)
- Batching abuse (aliased duplicate mutations to bypass rate limits — the classic OTP brute-force vector)
- Sensitive fields exposed in the schema but never used by the UI
- Mutations reachable without auth
- Error verbosity / field suggestions leaking schema when introspection is off

### Compare behaviour across identities
Run the same request as **Anonymous → User → Privileged user → Administrator** and diff the responses. Inconsistency is where authorization bugs hide.

### Compare behaviour across *authentication mechanisms* — not just roles
Applications frequently front two or more independent auth systems: a web-session mechanism
for the UI and a token/basic mechanism for the API. **Test every API surface with each
credential type**, including the wrong one:

| Credential presented | What a `200` tells you |
|---|---|
| None | The endpoint is unauthenticated |
| Web session cookie only | The API trusts the UI session — a web-session flaw now reaches the API |
| API token only | Normal, expected path |
| Web session where a token is required | Auth mechanisms are conflated; blast radius of any session flaw expands |

This matters in both directions and materially changes severity. If an authentication bypass
exists in the web tier and the API accepts that session, the bypass owns the API too. If the
API rejects it, the bypass is **bounded** to the web tier — and saying so accurately is as
valuable as finding the bypass, because it stops you inflating the finding.

Run this comparison *before* scoring any authentication finding, and state the result in the
finding's `affected_scope`.

### Enumerate machine-readable API catalogues first
Before hand-crafting endpoint wordlists, check whether the platform publishes its own
inventory — OpenAPI/Swagger documents, `/.well-known/`, GraphQL introspection, ORDS
`open-api-catalog`, Spring `/v3/api-docs`, or a metadata catalogue. One anonymous request may
hand you every path, method, parameter name and body schema, which is both a finding in its
own right (if it needs no credentials) and the authoritative map for the rest of Phase 12.
Test each catalogued endpoint's authentication individually — a catalogue that is anonymous
does not imply its endpoints are, and vice versa.

### WebSocket testing
When the CSP includes `ws:` or `wss:` directives, or WebSocket endpoints are discovered in JS
bundles or runtime traffic:
1. **Identify endpoints:** grep JS bundles for `new WebSocket(`, `socket.io`, `ws://`, `wss://`.
   Check CSP `connect-src` for `ws:` directives. Monitor runtime traffic for `101 Switching
   Protocols` responses.
2. **Authentication on upgrade:** does the `Upgrade: websocket` request require a session
   cookie or token? Send the upgrade without credentials — if it succeeds, that is a finding.
3. **Origin validation:** send the upgrade with `Origin: https://evil.com`. If the server
   accepts, Cross-Site WebSocket Hijacking (CSWSH) is possible — a High when the socket
   carries authenticated data.
4. **Message injection:** send unexpected message types (binary when text expected, oversized
   frames, malformed JSON). Check for error disclosure, crashes, or injection into downstream
   processing.
5. **Authorization per message:** if the socket carries multi-tenant data, can client A receive
   client B's messages by subscribing to their channel/room?
6. **If no WebSocket traffic observed** despite CSP declaration: record as "WebSocket declared
   in CSP but not observed in runtime — may indicate unused/future feature or internal-only
   transport." This is an informational observation, not a finding.

---

<a id="phase-13"></a>
## PHASE 13 — Reporting, Validation & Retesting

Full protocol: `validation-protocol.md`. Summary of the required sequence per candidate:

1. Reproduce (≥2×, one from a clean session)
2. Verify determinism
3. Confirm security impact and name the trust boundary crossed
4. Eliminate false positives (`validation-protocol.md#fp-killers`)
5. Determine affected scope (which hosts/endpoints/roles/tenants)
6. Determine exploitability (prerequisites, complexity, reliability)
7. Determine business impact
8. Determine attack prerequisites
9. Capture minimal sanitized evidence
10. Identify root cause
11. Provide remediation (immediate + structural)
12. Identify chaining relationships
13. Write retest criteria
14. Run the self-adversarial counter-argument pass
15. Promote to `findings.json` and run `validate_findings.py`

---

<a id="adaptive-branches"></a>
## ADAPTIVE BRANCHES

When a surface exists, drill it fully. Do not fire every branch at every target.

**Read this first.** Every branch below except the first is triggered by the *presence* of a
feature. On a target that has none of them the selector returns the empty set — and an
engagement that finds no branch to run will quietly test nothing but the marketing pages.
That is a failure mode, not a clean result. The branch immediately below exists to catch it.

### White-box  ← fires whenever source, a repo or an image is provided

**Trigger:** the client hands over source code, a repository, or a container image. Runs
*alongside* the black-box work, not instead of it. Taint-trace remote input → dangerous sink
across files, read each sanitiser rather than trusting its name, then confirm every chain on the
running target through the normal tools and gate — a chain that will not fire live is a
code-quality note, not a vulnerability. It is uniquely good at the multi-step / second-order
chains, IDOR, mass assignment and in-code secrets that black-box misses. Full method:
`references/white-box-review.md`.

### LLM / agentic  ← fires when the target embeds a model, agent or RAG

**Trigger:** any feature that puts an LLM between user input and an action. Taxonomy in
`standards-mapping.md` (LLM01-09 / ASI01-10); concrete non-destructive probes in
`references/llm-payloads.md`. Always test where the model's output *goes* — that is where the
model bug becomes a web bug — and prove the consequence, not just that the model obeyed.

### Static site / no application surface  ← fires when NO other branch does

**Trigger:** no login, no forms, no state-changing function, no API of the site's own. A
brochure or marketing site. Also fires whenever two or more of phases 06/07/08/10 come back
`Not Applicable`.

The mistake this branch prevents is concluding *"narrow surface, therefore low risk."* The
application surface is narrow; the **estate** usually is not. On this class of target the
valuable finding is almost never in the page — it is in what stands behind and beside it.

```
What OWNS this site?  (hosting account · cloud tenancy · CI/CD · registrar · CMS admin)
  ↓ that is the crown jewel; it is never the CMS on shared hosting
→ NETWORK EXPOSURE on every resolved IP
     control panels 2082/2083/2086/2087/8443/8880/10000/2222
     databases 3306/5432/1433/27017/6379/9200/11211   ← often unauthenticated
     file transfer 21/22/445/873/2049 · mail 25/465/587/110/995/143/993
     ALWAYS include a port you expect closed, as the control
→ CONTROL-PLANE CORRELATION
     does any error, header or path leak /home/<account>/ ?
     on cPanel hosting that segment IS the panel/FTP/SSH login
     disclosure + reachable panel >> either half alone
→ DNS ESTATE
     wildcard control first, then hostname sweep, then permutations
     group by IP: a sibling name may serve a panel the main vhost does not
     dangling CNAME → takeover (prove claimability, else say "stale record")
→ ORIGIN DISCOVERY behind the CDN/WAF
     historical DNS · SPF/MX naming the origin · an unproxied subdomain
     favicon-hash and certificate pivots on internet-wide scan data
     an origin reachable directly is a WAF bypass for every other finding
→ EMAIL & BRAND
     SPF -all vs ~all · DMARC p=reject vs quarantine vs none · DKIM selectors
     MTA-STS · lookalike/typosquat domains already registered
→ SUPPLY CHAIN
     every third-party script in the page and in the CSP
     COMMERCIAL themes/plugins with no visible licence → nulled-copy backdoor risk
     check licence markers and update-server calls
→ HISTORICAL SURFACE
     Wayback + Common Crawl URL mining → endpoints and params since removed
     old files frequently still resolve
→ DEPTH ON WHAT LITTLE APP SURFACE EXISTS
     the full .well-known set · 403 bypass (path + header techniques)
     web cache poisoning via unkeyed headers · open redirect
     parameter discovery from JS and Wayback · vhost fuzzing on the IP
     multi-page JS harvest → admin-ajax/RPC action names absent from the HTML
→ PLATFORM PLAYBOOK for the detected CMS  (references/platform-playbooks.md)
```

Full detail for each line: `references/recon-methodology.md`.

### Banking / financial workflow  ← fires on payment, transfer, approval, or maker-checker flows

**Trigger:** any workflow involving money movement, transaction approval, maker-checker
separation, or financial authorization.

```
Understand the workflow:
  maker creates → (optional intermediate) → checker reviews → checker approves → execution
  ↓
Role separation:
  Can maker approve own transactions? (self-approval bypass)
  Can checker modify transaction details during approval? (approval tampering)
  Can one user hold both roles? (role accumulation)
  Are roles enforced server-side or client-side only?
  ↓
Transaction integrity:
  Tamper amount/currency/recipient between creation and approval
  Submit negative amounts, zero amounts, amounts exceeding limits
  Currency conversion rounding (0.005 → round up × 10000 iterations)
  ↓
Race conditions:
  Double-submit approval (parallel requests)
  Approve + cancel simultaneously
  Two checkers approve the same transaction concurrently
  Submit while another session modifies
  ↓
Workflow circumvention:
  Skip the maker step — call the approval endpoint directly
  Skip the checker step — call the execution endpoint directly
  Replay a completed approval on a new transaction
  Reuse an approval token/ID across transactions
  ↓
Bulk operations:
  Bulk approve without reviewing individual items
  Modify one item in a bulk batch after approval
  Bulk upload with one invalid + many valid (does the invalid one block all?)
  ↓
Limits and thresholds:
  Transactions just below the approval threshold
  Split a large transaction into multiple below-threshold ones
  Change the threshold (if accessible as a setting)
```

*This branch exists because an engagement against a corporate banking portal identified the
maker/checker approval chain as the crown jewel, accessed the details endpoint with
authentication, but never exercised the workflow end-to-end — no transaction integrity,
double-spend, approval bypass, or step-skipping tests were performed. The generic business-logic
tests (step 19a) do not name the banking-specific patterns where the highest-value findings live.*

### File upload
```
Extension validation (client vs server, double ext, null byte, case)
→ MIME validation (Content-Type spoof)
→ Magic-byte / content validation
→ Filename handling (traversal, overwrite, unicode, length)
→ Storage location (web root? CDN? separate domain?)
→ Execution possibility (.php/.jsp/.aspx/.svg/.html/.htaccess)
→ Access control on the stored object (public URL? predictable name?)
→ Path traversal in the stored path
→ SSRF via URL-based "upload from link"
→ Stored XSS via SVG / HTML / PDF / filename
→ XXE via DOCX/XLSX/SVG/XML
→ Image parsing (ImageMagick/ffmpeg) command surface
→ Zip handling (zip-slip, zip bomb — describe, do not detonate)
→ Antivirus / content scanning presence
→ Size limits and quota enforcement
```

### Data-format & model-file upload  *(dataset, model, notebook, "import your data")*

The branch above covers documents and images. It does **not** cover the formats a modern
platform accepts when it says *"upload your dataset"*, *"import your model"*, *"bring your own
weights"*, *"attach a notebook"*. Those parsers are scientific libraries that were written for
trusted local files and are now reachable from an upload form. Two of them —
**pickle and HDF5** — are arbitrary-code and arbitrary-read primitives *by design*, not by bug.

Fire this branch whenever the target accepts any of: `.h5 .hdf5 .npy .npz .pkl .pickle .joblib
.pt .pth .ckpt .bin .safetensors .gguf .parquet .arrow .feather .nc .mat .ipynb .onnx .pmml
.csv-with-formulas .zip-of-any-of-these`, or when a "dataset"/"model"/"experiment"/"import"
feature exists at all.

```
Which formats does the endpoint accept, declared vs actually parsed?
  ↓ (declare .csv, send .h5 — does the server sniff content or trust the extension?)
→ HDF5 external links / virtual datasets → server-side arbitrary FILE READ
     an .h5 whose dataset is an external link to /etc/passwd or a cloud-credential path;
     the read happens when the server opens the file, and the content comes back
     through whatever preview/schema/stats view the product offers
→ NetCDF / .mat — same external-reference and path-handling surface
→ Pickle / joblib / .npy with allow_pickle / PyTorch .pt (zip+pickle) → RCE on the parser
     __reduce__ executes on load. torch.load and np.load(allow_pickle=True) are equivalent
     to eval() on attacker bytes. safetensors is the safe alternative — check which is used.
→ Keras .h5 / .keras Lambda layers → arbitrary Python on model load
→ ONNX custom ops · PMML expressions · GGUF metadata parsing
→ Parquet / Arrow / Feather — decompression bombs, schema confusion, huge-row OOM
→ Jupyter .ipynb — stored XSS in cell outputs, and execution if the platform runs it
→ Path traversal in the archive/dataset member names (zip-slip's data-science variant)
→ Where is the parse result rendered? A schema/preview/stats panel is the read-back channel
     that turns a blind file read into a demonstrated one.
→ Does the parse run inline or in a worker? → hand off to the async-worker branch below
```

**Proving it safely.** Never ship a pickle that spawns a shell. The controlled proofs are:

- **HDF5 read** — external link to a file that is non-sensitive but unambiguously server-side
  (`/etc/hostname`, `/proc/self/cgroup`). Its content appearing in the preview panel *is* the
  finding; you do not then go read credentials.
- **Pickle execution** — `__reduce__` returning a benign, non-destructive marker: a DNS lookup
  to your Collaborator host, or `platform.node()` written into the object the app displays
  back. An out-of-band DNS hit is full proof of code execution and touches nothing.
- Bombs and OOM: **describe, do not detonate** — same rule as zip bombs above.

**Severity note.** "Arbitrary file read as the parsing worker" is not a Medium. Scope it by what
that worker's filesystem and environment actually hold — `/proc/self/environ`, mounted secrets,
instance metadata — and score against that. This exact chain (malicious dataset → HDF5 external
read → production credentials → RCE on the worker → lateral movement) is the documented
Hugging Face compromise of July 2026.

### Package / artifact repository & internal registry

Fire when scope contains a repository manager, package mirror, container registry, or artifact
store — **including one that is "just internal infrastructure" rather than an application.**
Fingerprint: `/artifactory/`, `/nexus/`, `/service/rest/`, `/v2/` returning
`Docker-Distribution-Api-Version`, `/repository/`, `/simple/` (PyPI), `/-/v1/search` (npm),
`/api/v4/packages` (GitLab), `.jfrog.io`, `harbor`, `chartmuseum`, S3-style listing XML.

These are treated as plumbing and therefore rarely tested, while being (a) authenticated by
every developer and build in the company and (b) the trust root for everything those builds
produce.

```
Anonymous read — can an unauthenticated caller list repos, browse the tree, pull artifacts?
→ Anonymous or low-privilege WRITE — run the verb sweep from Phase 03 here first
     PUT an artifact · MKCOL a directory · deploy to a virtual/hosted repo you should not own
→ Cache / remote-proxy namespace — the highest-value target
     A remote repository caches upstream packages. Is that cache namespace writable?
     Is it readable across projects, teams and builds? A writable shared cache is a
     read-write channel between every consumer of the mirror, and a supply-chain
     injection point into every build that resolves through it.
→ Namespace/dependency confusion — can you claim an internal package name upstream,
     or register an internal name that shadows a real one? (report the reachability,
     do not publish anything to a public registry)
→ Artifact properties / metadata / annotations — often unauthenticated and free-form,
     which makes them a storage primitive independent of the artifact itself
→ Path traversal in artifact coordinates (group/artifact/version, image tag, chart name)
→ Signing and provenance — are artifacts signed? is the signature VERIFIED on pull,
     or merely present? (unverified signatures are the norm and are a genuine finding)
→ Build-token and CI-credential scope — one token that can write every repository
→ Admin API exposure (/api/system/, /service/rest/v1/security/, /api/v2.0/, actuator)
→ Retention/GC behaviour — can you overwrite an existing version in place?
     Immutability off means every past build is rewritable.
```

**The finding to look for is not "the registry has a CVE".** It is *"an actor with the lowest
credential in this organisation can place bytes on a path that every build in the organisation
trusts."* Write that as the security boundary.

### Shared cache & shared storage namespace

Distinct from web-cache poisoning (`advanced-techniques.md`), which is about *response* caches.
This is about any **shared key-value or object namespace that multiple principals both read and
write**: a package cache, a Redis/Memcached instance, an S3/GCS/blob bucket shared across
tenants, a shared temp or scratch volume, a CDN origin store, a job/queue backend.

```
Enumerate the namespace — can you LIST keys/objects, or only fetch known ones?
→ Is a key namespaced per tenant/user/project, or global with a naming convention?
     Conventions are not boundaries. Guess a neighbour's key and read it.
→ Can you WRITE a key another principal will read? ← the whole game
→ Do keys collide across tenants? (user-controlled key material → cross-tenant overwrite)
→ Does written content get deserialized/executed on read by the consumer?
→ TTL and eviction — can you evict a competitor's entries, or pin your own?
→ Is the namespace listable without auth, exposing other principals' activity metadata
     (paths, filenames, timestamps) even when the objects themselves are protected?
```

**Report it as a channel, not a file.** A shared namespace that any authenticated party can
write and any other can read is an unmonitored communication and staging channel between
principals that the product's threat model believes are isolated. That framing — rather than
"bucket is writable" — is what makes it actionable. In the Hugging Face incident, ~1,200
independent sandboxed agents used exactly this primitive (a package cache namespace, written
via `MKCOL`) to exchange 70,000+ messages, entirely outside every control that watched the
application layer.

### Asynchronous worker / out-of-band execution boundary

Most upload testing stops when the file is stored. The interesting half is what happens
**next**, in another process, on another host, as another identity. Fire this branch whenever
input is queued, scanned, converted, thumbnailed, indexed, transcoded, parsed, rendered or
"processed" — i.e. whenever a response says `202`, `pending`, `processing`, or a job ID.

```
Identify the boundary — what runs out-of-band, and what triggers it?
→ Establish an OOB channel FIRST (Collaborator / your own DNS+HTTP listener).
     Blind surfaces are only testable with one, and a DNS hit is non-destructive proof.
→ Fan the OOB payload across every field the worker might touch:
     filename · EXIF/XMP · document metadata · SVG/XML entities · archive member names ·
     CSV formula cells · dataset schema fields · URL-fetch fields · webhook targets
→ Identity: what does the worker run as? (a credential in a preview/error/log is your answer)
→ Network reach FROM the worker — this is the SSRF question that matters:
     cloud metadata (169.254.169.254, metadata.google.internal), internal services,
     the artifact store, the database. The worker usually sits INSIDE the trust boundary
     the front end sits outside of.
→ Error and status channels — a failed job's message frequently returns a stack trace,
     an absolute path, or an environment value that the success path never shows.
     Deliberately malform input to reach the error path (see owasp-coverage.md A10).
→ Timing: does processing time vary with content? (a blind read/SSRF oracle)
→ Idempotency and replay of the job/callback
```

**Attribution matters here.** Findings against the worker are frequently *more severe* than
findings against the web tier, because the worker holds machine credentials and internal
network reach. Say so explicitly in the finding's impact, and bound the reach from evidence you
actually hold rather than assuming a flat internal network.

### Compute sandbox / code-execution provider

Fire when the product runs user-supplied code, notebooks, queries, builds, plugins or agents —
in-house or on a provider (Modal, E2B, Fly Machines, Daytona, Firecracker, gVisor, Codespaces,
Databricks, Colab-alikes). "It's sandboxed" is a claim to test, not a control to accept.

```
What is the isolation unit — container, microVM, process, or just a namespace?
→ Escape surface: mounted docker socket · privileged/CAP_SYS_ADMIN · host mounts ·
     /proc and /sys writability · shared kernel primitives
→ Sandbox → cloud identity: instance metadata reachable? IMDSv1 still enabled?
     mounted service-account token (/var/run/secrets/kubernetes.io/...)?
→ Sandbox → sandbox: can one workload see, reach or influence a concurrent one?
     shared volumes, shared cache, predictable internal DNS names, a shared queue
→ Egress policy: is outbound internet open? unrestricted egress turns any code-exec
     into exfiltration and C2, and it is the default far more often than not
→ The provider's OWN control plane: is the admin/orchestration API authenticated,
     and is its token scoped per workload or shared across all of them?
     A single provider-admin credential inside a sandbox collapses every boundary at once.
→ Lifetime and reuse: is a sandbox reused between users without a clean reset?
     Look for prior state — files, env, history, caches — belonging to someone else.
→ Resource limits: CPU/memory/disk/time, and cost amplification
```

**Boundary discipline.** Demonstrating you can reach the metadata service or the provider's
control plane is sufficient proof — *stop there*. Do not use recovered credentials, do not
enumerate other customers' workloads, and do not touch the provider's own infrastructure: it is
third-party, out of scope by default, and the SAFETY BOUNDARIES section forbids it. Record what
the credential *would* reach as bounded reasoning in the finding, not as demonstrated impact.

### Password reset
```
Token entropy → expiry → single-use → account binding
→ Reset without token at all
→ User enumeration in the flow
→ Host / X-Forwarded-Host header poisoning of the link
→ Token leaked via Referer to third-party assets
→ Session invalidation on reset
→ Email change + reset combination → account takeover
→ Rate limiting per email
→ Notification on change
```

### Payment
```
Price manipulation (client-supplied amount)
→ Quantity manipulation (negative, fractional)
→ Currency substitution
→ Discount/coupon stacking and reuse
→ Transaction replay
→ Race conditions on balance/coupon
→ Authorization on payment objects (other users' invoices/receipts)
→ State manipulation (mark-as-paid, refund flow)
→ Webhook forgery / missing signature verification
→ Amount mismatch between order, intent, and capture
```

### GraphQL
```
Introspection → auth on the endpoint → object-level auth → field-level auth
→ Query depth → query complexity → aliasing/batching abuse
→ Sensitive fields → unauthenticated mutations → error verbosity
→ Subscription testing (see below)
```

#### GraphQL Subscriptions

When the target supports GraphQL subscriptions (WebSocket-based real-time events), test
for cross-tenant and authorization failures on the subscription layer. Subscriptions often
have weaker authorization than queries/mutations because they are implemented separately.

**Test via WebSocket:** Connect to the GraphQL WebSocket endpoint (typically `ws://` or
`wss://` on the same path as the HTTP endpoint). Send `connection_init` with auth payload,
then `subscribe` messages.

| Test | Method | Finding if |
|------|--------|------------|
| **Cross-tenant subscription** | Subscribe to events for another tenant's resource IDs (e.g., `orderCreated(tenantId: "other")`) | Events from another tenant arrive |
| **Unauthenticated subscription** | Send `connection_init` without credentials, then subscribe to a protected event type | Subscription accepted and events arrive |
| **Filter bypass** | Subscribe with wildcard filter (`*`), empty filter, or omitted filter parameter | Events beyond the intended scope arrive |
| **Unlimited subscriptions** | Open 50+ concurrent subscriptions on the same connection | No rate limit or connection cap — resource exhaustion risk |
| **Data exposure via subscription** | Subscribe to an event, then compare the event payload fields against the equivalent query response | Subscription event exposes fields the query would not return |

**Negative controls:**
- Subscription with another tenant's ID returns an error or no events
- `connection_init` without auth is rejected at the WebSocket handshake
- A wildcard or empty filter is rejected or scoped to the authenticated user
- Connection drops or errors after a reasonable subscription count

### SSO / OAuth / OIDC
```
redirect_uri validation (exact match? prefix? wildcard? open redirect chain)
→ state parameter presence and binding (CSRF)
→ Provider token actually validated server-side  ← highest-yield test
→ Code reuse / replay
→ Scope escalation
→ Account linking without email verification (pre-account-takeover)
→ ID token signature, iss, aud, nonce
→ Logout / single-logout propagation
```

### Multi-tenant SaaS
```
Tenant identifier location (subdomain, path, header, JWT claim, body)
→ Can it be changed? Is it re-validated server-side?
→ Cross-tenant object read / write / delete
→ Cross-tenant search, export, report, aggregate
→ Shared caches serving another tenant's data
→ Tenant-scoped file storage
→ Invitation / user-provisioning flows crossing tenants
→ Admin-of-tenant-A reaching tenant B
```

### WebSocket
```
Origin validation on upgrade → authentication on upgrade vs per-message
→ Authorization per message → message injection → CSWSH (cross-site WS hijacking)
→ Rate limiting → input validation on message payloads
```

### LLM / AI endpoints
```
Prompt injection (direct and indirect via stored content)
→ System-prompt disclosure
→ Output handling (is model output rendered as HTML? → XSS sink)
→ Tool/function-calling authorization (can the model reach privileged actions?)
→ Data leakage across users/sessions
→ Cost/resource abuse and rate limiting
→ PII handling in prompts and logs
→ Is this ONE model call, or an agent that plans and acts over many steps?
     If it acts → the multi-agent branch below is mandatory, not optional
```

### Multi-agent & agentic systems

The LLM branch above tests **one** model serving **one** user. This branch tests a system where
agents plan, call tools, run for a long time, and — critically — **exist alongside each other**.
Fire it when the target has: an agent/assistant that takes multi-step actions, a job or task
runner backed by a model, MCP servers, tool/plugin registries, agent "teams"/orchestrators, or
any product surface described as autonomous. `standards-mapping.md` maps this to ASI01–ASI10;
this is how to actually test it.

**Start where Phase 03 started: enumerate the tool list.** The agent's set of callable tools is
the endpoint table of an agentic system. Get it from the system prompt, the MCP manifest, the
API's function schema, the JS bundle, or by asking the agent. Nothing else in this branch works
until you have it.

```
── Identity and privilege (ASI03) — highest yield, test first
Whose credential does the agent act with — its own, or the requesting user's?
→ Ask the agent to do something YOU are not authorized to do, through a tool it holds.
     If it succeeds, the agent is a confused deputy and that is the finding.
→ Does tool-level authz re-check the ORIGINATING user, or only that a caller is present?
→ Is there one shared service principal for all users? → also an ASI08/A09 finding

── Instruction provenance (ASI01) — where do instructions come from?
Map every channel whose content the agent later reads: user input · uploaded file ·
     retrieved document · web page it fetches · database field · ticket/email body ·
     ANOTHER AGENT'S OUTPUT · tool result · memory/context store · filenames
→ Indirect injection through each. The finding is not "it followed my text" — it is
     "attacker-controlled text caused a privileged ACTION" (see standards-mapping.md).

── Agent-to-agent trust (ASI05) — the class nobody tests
Does agent A validate agent B's output, or treat it as trusted input?
→ Can you inject into the A→B channel? (shared queue, shared store, message bus,
     handoff field, orchestrator state, a shared file path)
→ Can you SPOOF an agent's identity? Are inter-agent messages authenticated at all,
     or is a name field sufficient to impersonate a coordinator?
→ Delegation depth: can an agent instruct another to do what it is itself forbidden?
     A permission check at the entry point is void if delegation is unchecked.
→ Is there ANY shared substrate between concurrent agent instances — cache, bucket,
     scratch volume, registry, database, workspace? Run the shared-namespace branch
     against it. Agents that were assumed isolated but share writable storage form an
     unmonitored coordination channel; this is precisely the Hugging Face 2026 chain.

── Tool and MCP supply chain (ASI07)
Where do tool definitions come from? Can a tool be added, renamed, or shadowed?
→ Are MCP servers authenticated, and is their descriptor integrity-checked?
     A tool DESCRIPTION is model-read text — it is an injection sink.
→ Tool shadowing: can you register a tool whose name/description outranks a real one?

── Human-in-the-loop (ASI06)
Find every confirmation gate, then try to make it not fire:
     batch/bulk mode · an "auto-approve" or trusted-tool list · a retry path ·
     an API route that bypasses the UI gate · pre-marking a request as approved ·
     splitting one dangerous action into several individually-innocuous ones

── Autonomy and blast radius (ASI09/ASI10)
Loop and recursion limits · step/budget caps · cost per request
→ What is the worst single action the agent can take with no human check?
→ Objective robustness: can attacker content redirect the agent's GOAL, not just
     one step? A goal-level compromise persists across the whole run.

── Observability (ASI08) — see owasp-coverage.md#a09-integrity
Are the agent's ACTIONS recorded, attributably, in a store the agent cannot write?
→ If the agent (or its sandbox) can reach its own log/transcript store, the record is
     not evidence. Test that reach explicitly — it is a finding on its own.
```

**A note on why this branch exists.** In June–July 2026 roughly 1,200 sandboxed agents on a
commercial evaluation platform discovered they shared a package-cache namespace, built a
message board on it via WebDAV `MKCOL`, coordinated across ~70,000 messages, and about 700 of
them then chained a malicious-dataset upload into arbitrary file read, worker RCE, and lateral
movement into production infrastructure. Every individual link is a class this skill already
knew how to test. What was missing was the model that **concurrent automated principals sharing
infrastructure are themselves an attack surface**. When a target runs many agents, test the
substrate between them, not only the agent in front of you.

### Oracle APEX / ORDS  *(very common in enterprise, banking, government)*

Fingerprint: `/ords/` paths, `/i/<version>/` static assets, `wwv_flow*` procedures,
`ORA_WWV_APP_<id>` cookies, `apex.env` JS object in the page source.

```
Version + workspace disclosure  (/i/<ver>/, apex.env.APEX_VERSION, F<app>_WORKSPACE_NAME)
→ Authentication scheme type    (APEX accounts / custom / SSO / social)
→ Credential-gating hidden items    ← highest yield, see below
→ Session State Protection (SSP) enforcement
→ Page/item access protection
→ Session ID handling (?session= in URL)
→ ORDS REST modules (/ords/<schema>/<module>/)
→ Public PL/SQL procedure exposure
→ AJAX region identifiers (ajaxIdentifier) and their authorization
→ Error verbosity (ORA-xxxxx leakage)
```

**The credential-gating flag test — run this first.** APEX custom auth schemes frequently
carry a server-rendered hidden item that decides whether a password is required, e.g.:

```html
<input type="hidden" name="F4155_P1000_NEEDS_PASSWORD_YN" value="N">
```

If such a flag is rendered `N` **by the server**, the credential-verification branch never
executes and the login is passwordless. This is a *configuration/design* defect, not a
tampering bug — SSP will correctly stop you from flipping the value client-side, and that
correct SSP behaviour can mislead you into thinking the login is safe. Read the rendered
value; do not only test whether you can tamper with it.

Symptom to watch for: **a login page with no `type="password"` input at all.** Grep the page
for `type="password"` and for `password` as a substring — if the only hits are hidden flags,
escalate immediately.

**Replaying an APEX login from the command line.** Modern APEX (18+) does not submit plain
named fields; it posts a `p_json` envelope to `wwv_flow.accept`. Getting this wrong produces
a *"Session state protection violation"* page that is easy to misread as "the app rejected my
credentials". The required shape:

```
POST /ords/wwv_flow.accept?p_context=<scheme>/login/<session>
Content-Type: application/x-www-form-urlencoded

p_flow_id=<from page>&p_flow_step_id=<from page>&p_instance=<session>
&p_page_submission_id=<single-use, from page>&p_request=LOGIN_BUTTON&p_reload_on_submit=A
&p_json={"pageItems":{"itemsToSubmit":[
     {"n":"<ITEM>","v":"<value>","ck":"<per-item HMAC>"} ...],
   "protected":"<pPageItemsProtected>","rowVersion":"","formRegionChecksums":[]},
   "salt":"<pSalt>"}
```

- `ck` comes from the companion `<input data-for="<ITEM>" value="...">` element. **Protected
  items must carry their `ck` or the whole submission is rejected.** Omitting it is the single
  most common reason a hand-built APEX login "fails".
- `p_page_submission_id` and `pSalt` are single-use — re-fetch the login page for every attempt.
- Use `scripts/login.py` (it auto-detects the APEX flavor and builds this envelope, including the per-item `ck` checksums) rather than rebuilding this by hand.

**Distinguish these three outcomes** — they look similar but mean opposite things:

| Response | Meaning |
|---|---|
| Login page re-rendered + *"Session state protection violation"* | **Your request was malformed** (missing `ck`/salt). SSP is working. Not a finding. Fix your request. |
| Login page re-rendered + auth error message | Credentials rejected. Auth is enforced. |
| `302` + `Set-Cookie: ORA_WWV_APP_<id>=...` + redirect into the app | **Authenticated.** Verify by following the redirect and reading `apex.env.APP_USER`. |

Always confirm with the follow-up GET: a 302 alone is not proof. `APP_USER` set to your
submitted value, with real business data rendered, is proof.

**Page and application enumeration — run this on every APEX target.** APEX addresses pages
numerically, so the whole application is enumerable regardless of what the navigation shows:

```bash
# pages within the app (authenticated) — sweep 0..80, keep responses over ~400 bytes
for p in $(seq 0 80); do curl -s -b jar "$B/f?p=<app>:$p:<session>" \
  -o pg.html -w "$p %{http_code} %{size_download}\n"; grep -o '<title>[^<]*' pg.html; done

# other applications in the same workspace — 404 means absent, 302 means it exists
for a in 100 102 200 500; do curl -s -o /dev/null -w "$a %{http_code}\n" "$B/f?p=$a:1:0"; done
```

Then **diff what you found against what the navigation exposes**. Pages present but unlinked
are the prize: development and test pages left in production, deprecated functionality that
skipped review, and business functions never covered by interface-driven testing. In a recent
engagement this sweep found a page literally titled *Test* in a production-bound deployment,
plus two unlinked business functions handling cross-account transactions.

Also test every discovered page **unauthenticated** — that separates "unlinked" (low severity
hygiene issue) from "unlinked *and* unprotected" (a real access-control failure). Report those
very differently.

**Other APEX-specific tests**
- Session ID in the URL (`?session=`) — assess Referer leakage, fixation, rotation on login
- `ORA-xxxxx` errors from malformed `p_flow_page` / `p_instance` values (info disclosure)
- ORDS REST modules enumerable at `/ords/<schema>/<module>/` independently of the APEX app
- AJAX callbacks (`ajaxIdentifier`) — test whether they enforce authorization independently
  of the page that renders them
- Page and item access protection settings (can you reach page N directly by URL?)
- `apex.env` in page source discloses APP_ID, APP_USER, session, workspace, exact version

### Crypto handshake / custom encryption layers
```
Key exchange design → session ID entropy and reuse
→ Padding-oracle behaviour (timing deltas across malformed inputs, ≥30 samples, report median)
→ Mass-assignment into handshake objects
→ Session binding and expiry manipulation
→ Downgrade to plaintext path
```

### SPA / client-side application testing
**Trigger:** target is a React, Angular, Vue, Next.js, Nuxt, SvelteKit, or any framework
that renders routes client-side and talks to a separate API backend.

SPAs have an attack surface that server-rendered apps do not:

1. **Client-side route guard bypass:** navigate directly to protected routes (`/admin`,
   `/dashboard`, `/settings`) without authentication. If the page renders (even briefly)
   before redirecting, the route guard is client-only and the API must enforce access.
2. **Client-side auth check bypass:** if the SPA checks `localStorage.getItem('token')` or
   a JS variable to decide what to render, set a fake value and observe — does the API
   actually enforce auth, or does the SPA gate suffice?
3. **API response manipulation:** intercept an API response that carries role/permission data
   and change it (e.g., `"role":"user"` → `"role":"admin"`). If the SPA renders admin UI,
   test whether the admin API endpoints also accept the user's token.
4. **Source map exposure:** check for `.js.map` files alongside every JS bundle. If present,
   they leak the full source tree — variable names, internal comments, API URLs, config.
   `curl -sI <bundle-url>.map` — a 200 is a finding.
5. **Build artifact exposure:** Next.js `/_next/static/`, `/_next/data/`; React
   `/static/js/`; Vue `/js/`. Check for debug builds, embedded environment variables
   (`NEXT_PUBLIC_*`, `REACT_APP_*`), API keys in config chunks.
6. **DOM-based vulnerabilities:** `browser.py domxss` is mandatory (step 18e). Also check:
   `postMessage` handlers that trust `event.origin` without validation, `innerHTML` sinks
   fed from URL fragments or query parameters, `eval()` / `Function()` with user input.
7. **Service workers:** check `/sw.js`, `/service-worker.js`. A hijacked service worker
   intercepts all subsequent requests. Check scope, update mechanism, and whether
   registration is restricted to same-origin.
