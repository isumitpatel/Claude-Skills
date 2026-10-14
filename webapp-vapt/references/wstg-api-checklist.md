# Complete Coverage Checklist — WSTG test IDs + OWASP API Security Top 10

The completeness backstop. Every WSTG test category and every API Security Top 10 category maps
here to a phase. Work this list before declaring an engagement complete: it is the difference
between "I tested what I thought of" and "I tested what the standard defines".

Tests that the main methodology covers thinly are expanded inline — those are the ones testers
most often skip.

---

## OWASP API Security Top 10 (2023)

| ID | Category | Phase | Notes |
|---|---|---|---|
| **API1** | Broken Object Level Authorization | 08 | The two-account matrix. Every object identifier, every verb. |
| **API2** | Broken Authentication | 06 | Includes the never-registered-identity control test. |
| **API3** | Broken Object **Property** Level Authorization | 08, 12 | See below — most-missed of the ten. |
| **API4** | Unrestricted Resource Consumption | 12 | Rate limits, pagination caps, expensive queries, third-party cost amplification. |
| **API5** | Broken Function Level Authorization | 08 | Admin functions callable by lower roles; verb-level gaps. |
| **API6** | Unrestricted Access to Sensitive Business Flows | 10 | See below — under-covered by most methodologies. |
| **API7** | Server Side Request Forgery | 09 | Any endpoint accepting a URL. |
| **API8** | Security Misconfiguration | 04, 11 | CORS, headers, verbose errors, debug endpoints. |
| **API9** | Improper Inventory Management | 03 | See below — shadow and zombie APIs. |
| **API10** | Unsafe Consumption of APIs | 12 | See below — trusting upstream responses. |

### API3 — Broken Object *Property* Level Authorization
Object-level access can be correct while property-level access is not. Test both directions on
every object endpoint:
- **Read direction (excessive data exposure)** — diff the API response against what the UI
  actually renders. Extra fields are the finding: internal flags, other users' identifiers,
  password hashes, tier/pricing internals, PII the screen never shows.
- **Write direction (mass assignment)** — send properties the UI never sends: `role`,
  `isAdmin`, `verified`, `balance`, `tenantId`, `ownerId`, `status`, `createdBy`, `price`.
  **Re-read the object afterwards** — silently stripped is a positive finding, not a bug.
- Test on `PATCH` as well as `PUT`/`POST`; partial-update handlers frequently skip the filter
  the create handler applies.

### API6 — Unrestricted Access to Sensitive Business Flows
Not a technical flaw — a flow that is individually authorised but harmful when automated.
Ask of every workflow: *what happens if one actor performs this ten thousand times?*
- Inventory reservation without purchase (seat, room, stock hold — denial of inventory)
- Promo/voucher/referral enumeration and redemption at scale
- Account creation at scale (fake accounts, review manipulation)
- Message, invite, notification or email sending (spam through the client's reputation)
- Price or availability scraping that undercuts the business
- Loyalty accrual loops
Look for the compensating controls, not just the auth check: CAPTCHA, device fingerprinting,
velocity limits, human review, cost per action. Their absence on a flow that carries business
harm **is** the finding, even when every individual request is perfectly authorised.

### API9 — Improper Inventory Management
- **Shadow APIs** — endpoints in the JS bundle that no documentation mentions (Phase 03).
- **Zombie APIs** — older versions still routed: `/v1` beside `/v2`, `/api-old`, `/legacy`.
  Test each independently; older versions routinely carry weaker controls.
- **Environment bleed** — staging/dev hosts reachable, or a production client pointing at a
  non-production API.
- **Documentation exposure** — Swagger/OpenAPI/GraphQL introspection reachable anonymously.
- **Undocumented verbs** — `OPTIONS` every endpoint.

### API10 — Unsafe Consumption of APIs
The application trusts its upstreams more than its users. Assess:
- Are third-party API responses validated before use, or rendered/deserialised directly?
- Does the app follow redirects from a third-party integration blindly?
- Are webhook payloads signature-verified and replay-protected?
- Is TLS certificate validation enforced on outbound calls?
- Can a user supply the upstream URL (webhook target, image URL, callback)? That is API7.
- What happens when the upstream returns an error, times out, or returns unexpected types?
  (Ties to A10:2025 — does the security decision fail open?)

---

## WSTG test-ID coverage

Legend: ✓ covered in `methodology.md` · **+** expanded below because it is commonly skipped

### WSTG-INFO — Information Gathering (Phase 02–03)
✓ Search engine discovery · ✓ Fingerprint web server · ✓ Review metafiles (robots, sitemap,
security.txt) · ✓ Enumerate applications on webserver · ✓ Review webpage content (comments,
JS) · ✓ Identify entry points · ✓ Map execution paths · ✓ Fingerprint framework ·
✓ Fingerprint application · **+** Map application architecture

**+ Map application architecture** — draw the actual request path: client → CDN/WAF → load
balancer → app → CMS/API/DB → third parties. Every hop is a parser and a trust boundary, and
the gaps between them are where cache, smuggling and header attacks live. The CSP header, the
JS bundle's API bases, and load-balancer cookies each disclose part of this map.

### WSTG-CONF — Configuration & Deployment (Phase 04, 11)
✓ Network infrastructure config · ✓ Application platform config · **+** File extensions
handling · ✓ Old backup and unreferenced files · ✓ Admin interfaces · ✓ HTTP methods ·
✓ HSTS · **+** RIA cross-domain policy · **+** File permissions · ✓ Subdomain takeover
(`advanced-techniques.md`) · **+** Cloud storage

**+ File extensions handling** — request the same resource with alternate extensions and
suffixes: `.bak .old .orig .save .swp .tmp .txt .src .inc .config .zip ~ .1`, and casing
variants. Also test whether the server serves source rather than executing it (`.php.txt`,
`.asp;.jpg`, `.aspx::$DATA`).

**+ RIA cross-domain policy** — `/crossdomain.xml`, `/clientaccesspolicy.xml`. A wildcard
`allow-access-from domain="*"` grants cross-origin read to Flash/Silverlight-era clients and
occasionally to modern SDKs. Rare but a clean finding when present.

**+ File permissions** — where a directory listing or an upload path is reachable, check
whether uploaded content is served with execute permission, and whether write-then-read of an
attacker-named file is possible.

**+ Cloud storage — a major real-world finding source, frequently missed.**
Modern applications serve assets from object storage. Enumerate buckets from the page source,
CSP, CDN hostnames and JS bundles, then test each:
```bash
# S3
curl -s https://<bucket>.s3.amazonaws.com/                 # listable?
curl -s https://<bucket>.s3.amazonaws.com/?list-type=2
curl -X PUT https://<bucket>.s3.amazonaws.com/poc.txt -d x # writable?  (ONLY if authorized)
curl -s https://<bucket>.s3.amazonaws.com/?acl             # ACL readable?
# Azure Blob
curl -s "https://<account>.blob.core.windows.net/<container>?restype=container&comp=list"
# Google Cloud Storage
curl -s "https://storage.googleapis.com/<bucket>?prefix="
```
Check for: public listing, public read of non-public objects, **public write** (defacement or
malware hosting under the client's domain), readable ACL/policy, and predictable object names
that make private uploads guessable. Bucket names are commonly `<brand>-<env>-<purpose>` —
enumerate by convention. Test writes **only** with explicit authorization, and delete anything
you create.

### WSTG-IDNT — Identity Management (Phase 06)
**+** Role definitions · **+** User registration process · **+** Account provisioning ·
✓ Account enumeration · **+** Weak/unenforced username policy

**+ Role definitions** — enumerate every role the application defines (from the UI, the JS, the
API responses, the docs) and record what each is *supposed* to be able to do. Without that
model, Phase 08 has nothing to test against.

**+ Registration process** — can anyone register? Is email/phone ownership actually verified
before privileges are granted? Can registration overwrite or collide with an existing account
(Unicode normalisation, case, whitespace, `+` addressing, dots in Gmail addresses)? Are
role/tenant fields accepted at registration (mass assignment)? Is a self-registered account
auto-approved into a trusted group by email-domain matching?

**+ Account provisioning** — who can create, modify, deprovision accounts? Does deprovisioning
actually terminate sessions and revoke tokens? Are invitations bound to the invited address,
single-use, and expiring? Can an invite be redeemed by a different identity?

**+ Username policy** — can a username impersonate (`admin`, `support`, `emaar-official`), be
whitespace/homoglyph-confusable with an existing one, contain markup that renders in another
user's context (stored XSS through a display name), or be excessively long?

### WSTG-ATHN — Authentication (Phase 06)
✓ Credentials over encrypted channel · ✓ Default credentials · ✓ Weak lockout · ✓ Bypassing
authentication schema · **+** Vulnerable remember-password · **+** Browser cache weaknesses ·
✓ Weak password policy · **+** Weak security question · ✓ Password change/reset ·
**+** Weaker authentication in alternative channel

**+ Remember-me** — is the persistent token independent of the password (does it survive a
password change)? Is it long-lived, revocable, bound to a device? Is it a reversible encoding
of the username?

**+ Browser cache weaknesses** — after logout, does the back button re-render authenticated
pages from cache? Are authenticated responses served without `Cache-Control: no-store`? Are
credentials stored in autocomplete-enabled fields on shared-device flows?

**+ Security questions** — are answers low-entropy or publicly discoverable? Can they be
brute-forced without rate limiting? Do they permit password reset *without* email possession —
a full bypass of the reset flow?

**+ Alternative channels — high yield, routinely missed.** The web login may be hardened while
another path to the same account is not. Enumerate every way in:
mobile app API (often a different, older endpoint), SMS/OTP-only login, legacy or `/v1`
authentication endpoints, partner/B2B SSO, kiosk or in-store flows, IVR/call-centre reset,
QR/magic-link login, browser extensions. **Each is a complete authentication surface and must
be tested independently.** Ask the client what other clients consume the same identity.

### WSTG-ATHZ — Authorization (Phase 08)
✓ Directory traversal / file include · ✓ Bypassing authorization schema · ✓ Privilege
escalation · ✓ IDOR

### WSTG-SESS — Session Management (Phase 07)
✓ Session management schema · ✓ Cookie attributes · ✓ Session fixation · ✓ Exposed session
variables · ✓ CSRF · ✓ Logout · ✓ Session timeout · **+** Session puzzling · ✓ Session
hijacking

**+ Session puzzling (session variable overloading)** — the application reuses one session
variable for different purposes across flows. Start a flow that legitimately sets a variable
(a password-reset flow setting `user_id`), abandon it midway, then enter a different flow that
*reads* that variable as an authorisation input. Result: authentication bypass without ever
completing the first flow. Test by walking each multi-step flow partway and then jumping into
another flow that touches the same identity concept.

### WSTG-INPV — Input Validation (Phase 09)
✓ Reflected XSS · ✓ Stored XSS · ✓ HTTP verb tampering · ✓ HTTP parameter pollution ·
✓ SQL injection · ✓ LDAP injection · ✓ XML injection · **+** SSI injection · ✓ XPath
injection · **+** IMAP/SMTP injection · ✓ Code injection · ✓ Command injection ·
**+** Format string · **+** Incubated (second-order) · ✓ HTTP splitting/smuggling
(`advanced-techniques.md`) · ✓ Host header injection · ✓ SSTI · ✓ SSRF

**+ SSI injection** — where `.shtml` or server-side includes are in use:
`<!--#exec cmd="id"-->`, `<!--#include virtual="/etc/hostname"-->`. Rare, trivially fatal.

**+ IMAP/SMTP injection — the email-header vector.** Anywhere user input reaches an outbound
email (contact forms, invitations, password reset, notification preferences), inject CR/LF to
add headers: `poc@example.test%0d%0aBcc:attacker@example.test`. Consequences: mail relay through
the client's reputation, and **redirecting a password-reset email to an attacker address** —
which is account takeover. Test the name, subject and address fields of every email-sending
flow.

**+ Email authentication posture (SPF / DMARC / DKIM) — spoofing exposure.** The domain's own
DNS decides whether an attacker can send mail *as* the client. Check all three, passively:
```bash
dig +short TXT example.com        | grep -i spf     # v=spf1 ... -all (hard fail) vs ~all/?all/none
dig +short TXT _dmarc.example.com                   # v=DMARC1; p=reject|quarantine|none
dig +short TXT <selector>._domainkey.example.com    # DKIM public key present
```
Findings: **no SPF, or SPF ending `~all`/`?all`** (soft/neutral — spoofable); **no DMARC, or
`p=none`** (no enforcement — the common real finding); **DMARC without `rua`** (no visibility);
**missing DKIM**. These enable phishing that spoofs the client's own domain, which pairs
directly with any account-takeover or reset finding. Rate as Low–Medium on their own; elevate
when the product's whole trust model rests on emails it sends (signing, banking, reset links).

**+ Format string** — `%s %x %n %@` in fields reaching native or logging layers. Rare in
managed runtimes, present in embedded and C/C++ backends.

**+ Incubated / second-order** — the payload is stored benignly and executes later, in a
different context: a profile field rendered on an *admin* page, a filename surfacing in a
report, a value exported to CSV (formula injection: `=cmd|'/c calc'!A1`), a log entry rendered
in a log viewer. **Store the marker, then hunt every place it resurfaces.** Most stored-XSS
findings that matter are found this way, not by testing the input page.

### WSTG-ERRH — Error Handling (Phase 11)
✓ Improper error handling · ✓ Stack traces · see also A10:2025 in `owasp-coverage.md`

### WSTG-CRYP — Weak Cryptography (Phase 11)
✓ Weak TLS · ✓ Padding oracle · ✓ Sensitive information over unencrypted channels ·
**+** Weak encryption

**+ Weak encryption** — where the application exposes ciphertext to the user (tokens, cookies,
URL parameters, exported files): is it ECB (look for repeating 16-byte blocks)? Is CBC without
integrity, allowing bit-flipping? Is the IV static or predictable? Is the same key used across
tenants? Is "encryption" actually base64 or XOR? Decode any opaque blob before assuming it is
protected.

### WSTG-BUSLOGIC — Business Logic (Phase 10)
✓ Data validation · ✓ Ability to forge requests · **+** Integrity checks · **+** Process
timing · ✓ Function-use limits · ✓ Workflow circumvention · **+** Defenses against application
misuse · ✓ Upload of unexpected file types · ✓ Upload of malicious files

**+ Integrity checks** — where the client carries a value the server should own (price, tier,
discount, total, role), is it recomputed server-side or trusted? Where a signature or checksum
protects it, is the signature *verified* (test with a substituted value and a stale signature —
see the integrity-token test in `validation-protocol.md`)?

**+ Process timing** — response-time differences that leak state: user existence, permission
outcome, whether a record was found before the authorisation check ran. Also timing *within* a
workflow: can a step be performed before its prerequisite completes, or during a window when
state is inconsistent?

**+ Defenses against application misuse** — does the application notice and respond to a user
behaving abusively (rapid enumeration, repeated failures, impossible sequences)? Absence of any
response is a finding under A09:2025 and API6:2023. Record what you did and what happened.

### WSTG-CLNT — Client-Side (Phase 09, 11)
✓ DOM-based XSS · ✓ JavaScript execution · ✓ HTML injection · ✓ Client-side URL redirect ·
✓ CSS injection (`advanced-techniques.md`) · **+** Client-side resource manipulation ·
✓ CORS · ⊘ Cross-site flashing *(obsolete — Flash is end-of-life; skip)* · ✓ Clickjacking ·
✓ WebSockets · ✓ Web messaging / postMessage · ✓ Browser storage · **+** XSSI

**+ Client-side resource manipulation** — user input controlling a URL the *client* then loads:
script `src`, iframe `src`, `link href`, XHR/fetch target, WebSocket URL. Consequences range
from loading attacker script in-origin to redirecting an authenticated fetch (client-side path
traversal, see `advanced-techniques.md`).

**+ Cross-Site Script Inclusion (XSSI)** — a JS or JSONP endpoint returning *user-specific
data* that another origin can include with `<script src>` and read. Look for: JSONP callbacks,
JS files containing user data (`var user = {...}`), arrays or non-standard JSON without an
anti-hijacking prefix (`)]}',`). Test by including the URL from a different origin and reading
the resulting globals.

### WSTG-APIT — API Testing (Phase 12)
✓ GraphQL · plus the full OWASP API Security Top 10 above · plus REST, SOAP, gRPC-web and
WebSocket coverage in `methodology.md#phase-12`

---

## Infrastructure & agentic surface  *(not in WSTG — sweep it anyway)*

WSTG models a human browsing a web application. These lines cover the surfaces that model does
not reach and that consequently go untested by default. Record a decision for each, exactly as
for a WSTG ID. `Not Applicable` is a perfectly good answer **with a reason** — but decide it,
do not skip it.

| # | Line | Where | Applies when |
|---|---|---|---|
| **+INF-01** | Extended / WebDAV verb sweep (`PUT`, `MKCOL`, `PROPFIND`, `COPY`, `MOVE`) against every host and every file-storing path | `methodology.md#phase-03` | Always. `OPTIONS` alone is not this test |
| **+INF-02** | Package / artifact repository, registry or mirror tested as an application — anonymous read, low-privilege write, writable cache namespace, unverified signatures, mutable versions, admin API | `methodology.md` branch | Any repo manager, package mirror, container registry or artifact store in scope |
| **+INF-03** | Shared cache / storage namespace — listable? writable by one principal, readable by another? key collisions across tenants? | `methodology.md` branch | Any Redis/Memcached, shared bucket, CDN origin, scratch volume, queue backend |
| **+INF-04** | Asynchronous worker boundary — OOB channel established, payload fanned across every field the worker parses, worker identity and network reach established | `methodology.md` branch | Anything returning `202`/`pending`/a job ID, or that scans, converts, indexes, renders |
| **+INF-05** | Data-format & model-file upload — HDF5 external links, pickle/`torch.load` RCE, Keras Lambda, Parquet/Arrow, `.ipynb` | `methodology.md` branch | Any dataset/model/notebook/"import your data" feature |
| **+INF-06** | Compute sandbox — isolation unit, escape surface, metadata reachability, sandbox-to-sandbox, egress policy, control-plane auth, reuse without reset | `methodology.md` branch | Product runs user code, notebooks, queries, builds, plugins or agents |
| **+INF-07** | **DNS estate enumeration** — CT logs *and* a resolver hostname sweep, with a 3-name wildcard control. CT only sees names that were issued a certificate | `recon-methodology.md` §2 | **Always.** A missed host is an untested system the report implicitly calls clean |
| **+INF-08** | **Network service exposure** — one TCP connect per port across control panels (2082/2083/2086/2087/8443/10000/2222), databases (3306/5432/1433/27017/6379/9200/11211), file transfer (21/22/445/873), mail and orchestration. A port you expect **closed** is the mandatory control | `recon-methodology.md` §3 | **Always**, unless the address belongs to a CDN — see +INF-10 |
| **+INF-09** | **Hosting control-plane correlation** — if a panel is reachable, does the application leak its account name? A `/home/<account>/` path in any error is the cPanel/FTP/SSH login. Disclosure + reachable panel ≫ either half | `platform-playbooks.md` | Any shared/cPanel/Plesk hosting, or any panel port found by +INF-08 |
| **+INF-10** | **Origin vs edge** — is the target CDN-fronted? Everything tested through the edge was filtered by it. Identify the origin, and **confirm ownership with the requester before sending it a packet** — a CDN address is a third party's asset the client cannot authorise | `recon-methodology.md` §3.4 | Any target resolving into CDN/WAF address space |
| **+AGT-01** | Agent tool inventory enumerated (the agentic equivalent of the Phase 03 endpoint table) | `methodology.md` branch | Target embeds an agent. Nothing else in this section is testable without it |
| **+AGT-02** | Agent identity & privilege (ASI03) — does it act as itself or as the requesting user? | `standards-mapping.md` | As above |
| **+AGT-03** | Agent-to-agent trust & impersonation (ASI05) — is the A→B channel authenticated and injectable? do concurrent agents share writable substrate? | `methodology.md` branch | Multiple agents, an orchestrator, or a shared backend between agent runs |
| **+AGT-04** | Tool / MCP supply chain and tool shadowing (ASI07) | `standards-mapping.md` | Tool or plugin registry, MCP servers |
| **+AGT-05** | Human-in-the-loop bypass (ASI06) — every confirmation gate, and a route around each | `standards-mapping.md` | Any agent action requiring approval |
| **+LOG-01** | Audit-trail **integrity** — log injection, attribution forgery, client-controlled timestamps, record mutability, reach from a compromised component | `owasp-coverage.md#a09-integrity` | Always. A09's other half; almost universally skipped |

**+INF-01, +INF-07, +INF-08, +INF-10, +LOG-01 and +AGT-01 apply to essentially every
engagement.** +INF-07/08/09/10 are the layer WSTG does not model at all: they are how you find
out whether the application is even the most valuable thing on the address you were given.
*An engagement that skipped them tested a website exhaustively and missed a live hosting
control panel whose username the site itself disclosed.* The rest are
surface-conditional. If a target has an upload feature and you did not decide +INF-04 and
+INF-05, the upload is not tested — it is only half-tested at the storage layer.

---

## How to use this list

1. Work it **after** the phases, as a completeness sweep — not instead of them.
2. For every line, record a decision in `functional_coverage`: `Finding Identified` ·
   `Not Vulnerable` · `Not Applicable` · `Not Accessible` · `Requires Client Input` ·
   `Out of Scope`.
3. `Not Applicable` needs a reason. "No email-sending flow exists" is a reason; silence is not.
4. Anything marked **+** above is a test most testers skip. If your report has no findings and
   you skipped all of them, you have not finished.

**On completeness.** This checklist covers the known, standardised classes. It cannot cover
what has not been published yet — novel classes appear continuously. The defence against that
is method, not enumeration: understand the architecture (WSTG-INFO), find the boundaries
between components, and test what happens *between* them. That is where new classes always
appear first, and it is why `advanced-techniques.md` is organised around boundaries — parsers,
caches, trust transitions — rather than around payload lists.


---

## External payload corpus

`https://github.com/swisskyrepo/PayloadsAllTheThings` — 63 attack classes with payload syntax
for each. The skill is measured against it: every class has a home here or in
`references/payloads.md`. Use it to look up **how to phrase** a payload for a class you have
already selected from discovered surface — never as a list to fire at every target, and never
as a substitute for the Phase 13 gate. Its payloads are written to work; ours are written to
be the minimum that proves the condition. Reduce before sending.
