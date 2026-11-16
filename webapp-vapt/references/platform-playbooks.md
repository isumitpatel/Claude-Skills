# Platform playbooks — tell → test

Fingerprint the platform in Phase 04, then run its playbook. These are **tell-driven, not
version-driven**: a version banner is not a finding, and a version is not a test plan. Each
playbook lists what to look at and what the negative control is.

Oracle APEX / ORDS has its own full branch in `references/methodology.md#adaptive-branches`.

---

## WordPress

**Tells:** `/wp-content/`, `/wp-includes/`, `Link: <…/wp-json/>` header, `X-Redirect-By:
WordPress`, `<meta name="generator" content="WordPress …">`, `wp-sitemap.xml`,
`?ver=` query strings on assets.

### Inventory first
```
/wp-json/                      -> namespaces = the real plugin list, better than the HTML
/wp-json/wp/v2/                -> every core route with its args
meta generator tags            -> WP, Elementor, Slider Revolution … versions
asset ?ver= parameters         -> theme + plugin versions
/wp-content/plugins/<name>/    -> confirms each plugin directory
/wp-sitemap.xml                -> pages, and a users sitemap if enabled
/readme.html                   -> core version (often removed)
```
The **REST namespace list is the highest-value single request on a WordPress target.**
Non-core namespaces name every plugin that registers routes, including ones with no visible
UI. Enumerate every concrete route in each and probe it unauthenticated.

### User enumeration — four independent channels, close all four
```
/wp-json/wp/v2/users              -> "slug" IS the login name, not the display name
/?author=1                        -> 301 whose Location embeds the slug
/wp-sitemap-users-1.xml           -> search-engine-facing author index
/wp-json/oembed/1.0/embed?url=…   -> "author_name"
```
**Control:** `/wp-json/wp/v2/users/<n+1>` must 404 while `<n>` returns 200 — that proves an
oracle rather than a static page. Also check whether the admin account still uses `admin`;
that turns an information disclosure into a confirmed weak configuration.

### Always probe
```
/xmlrpc.php                    POST system.listMethods
     -> pingback.ping = SSRF · system.multicall = brute-force amplification
     -> a 403 here is a genuine positive finding worth reporting
/wp-login.php                  reachable? (do NOT attempt credentials)
/wp-admin/                     redirect vs leak
/wp-cron.php                   reachable = a DoS-ish and timing surface
/wp-content/debug.log          the classic WP_DEBUG leftover
/wp-config.php.bak .old .save ~ .txt .swp
/wp-content/uploads/           directory listing; and mine /wp-json/wp/v2/media for
                               unlinked documents that were never meant to be public
```

### Testing a WordPress REST route's permission gate — do not use the 400/401 differential

WordPress validates required arguments **before** it evaluates `permission_callback`
(`dispatch()` -> `has_valid_params()`, then `respond_to_request()` -> `permission_callback`).
So an unauthenticated `400 rest_missing_callback_param` proves **nothing** about authorization,
and a sibling route returning 401 while this one returns 400 is **not** evidence of a missing
gate.

```
POST /wp-json/<ns>/<route>            -> 400 rest_missing_callback_param   (says nothing)
POST /wp-json/<ns>/<route> +all args  -> 401 rest_forbidden                (gate holds)
                                      -> 200 / 403 / other                 (gate is open)
```

**Always supply every required argument**, then read the status. Where the route is
state-changing and has no required arguments (`toggle-debug`, `reset-settings` and similar),
do not invoke it: verify the callback by reading the plugin's published source from
wordpress.org and say in the finding that it was verified by inspection rather than execution.

Full reasoning and the general framework rule: `validation-protocol.md#framework-dispatch-order`.

### REST routes worth individual attention
```
/wp/v2/users                        unauth read?          (see above)
/wp/v2/settings /plugins /themes    must be 401
/wp/v2/posts?status=draft|private   must be 400/401 - never silently ignored
/oembed/1.0/proxy?url=              SSRF if not auth-gated
/wp-block-editor/v1/url-details     SSRF if not auth-gated
/wp-site-health/v1/*                info disclosure if not auth-gated
/batch/v1                           does it bypass inner permission callbacks? (it should not)
```

### admin-ajax — the surface that is invisible in HTML
`/wp-admin/admin-ajax.php` is reachable unauthenticated for any `wp_ajax_nopriv_*` handler.
Handler names appear **only in the JavaScript**, never in the page markup. Harvest the JS
across several pages and grep for `action:` / `action=` assignments, then probe each name.

*This is not theoretical: on a static WordPress marketing site the JS harvest was the only
thing that revealed four unauthenticated handlers, one of them Slider Revolution's.*

### Error handling → the finding that travels furthest
Any PHP fatal error discloses the **absolute path**, and on cPanel-style hosting the segment
after `/home/` is the **hosting account name — the cPanel, FTP and SSH login**.
```
Trigger candidates: malformed REST params, plugin routes with permission-callback bugs,
                    direct requests to theme templates (see below)
Then:               is a control panel reachable on 2082/2083?  (Stage B network exposure)
                    disclosure + reachable panel >> either half alone
```

### Direct template execution
Theme and plugin PHP files that lack `defined('ABSPATH') || exit;` execute when requested
directly:
```
/wp-content/themes/<theme>/index.php header.php footer.php single.php 404.php
```
**Control:** files that *do* carry the guard return an empty 200. If some return an empty body
and others return a fatal error, the difference is the guard — which proves a per-file
omission rather than a server behaviour.

### Plugin-specific quick checks
- **Slider Revolution** — `/wp-json/sliderrevolution/*`, and
  `admin-ajax.php?action=revslider_ajax_call_front&client_action=…`. The historical LFI is
  `get_captions_css` with an `img` parameter. Test it with encoded traversal variants too: a
  literal `../` is often blocked by the WAF while the origin is what you actually need to
  assess.
- **Elementor** — `/wp-json/elementor/v1/*`. Several routes have permission callbacks that
  fail *into* a fatal error rather than a 401.
- **LiteSpeed Cache** — `/wp-json/litespeed/v1|v3/*` callback endpoints; also a web-cache
  poisoning surface, so test unkeyed headers behind a unique cache-buster URL.
- **WooCommerce** — `/wp-json/wc/v3/*`, coupon and order logic, the payment branch.
- **Contact Form 7 / WPForms / Gravity** — file upload branch, email header injection.

### WordPress negative findings worth reporting
XML-RPC blocked · SSRF-capable REST routes correctly gated · draft/private content refused ·
no directory listing · search output correctly encoded. These are real controls and a client
should be told they hold.

---

## Generic PHP hosting (cPanel / Plesk / shared)

**Tells:** `Server: Apache` or `LiteSpeed`, `/home/<user>/` in any error, `X-Powered-By: PHP`,
control-panel ports answering.

```
display_errors on?         any fatal error -> absolute path + account name
/home/<account>/           that IS the cPanel/FTP/SSH login
2082 2083 2086 2087        cPanel / WHM        <- Stage B network exposure
8443 8880                  Plesk
10000                      Webmin
2222                       DirectAdmin
21 22 3306                 FTP / SSH / MySQL, frequently all open on shared hosting
/cpanel /whm /webmail      on the main host AND on sibling hostnames
cpanel.<domain> whm.<domain> ftp.<domain>   ← resolve these explicitly
```
On shared hosting **the control panel, not the application, is the crown jewel** — it owns
the web root, the database and the mail. An assessment that tests only HTTP will not see it.

Also: neighbouring tenants share the filesystem boundary. Note the shared-hosting fact in the
report even when the neighbours are out of scope, because it changes the blast radius of any
local file read.

---

## Generic SPA (React / Vue / Angular / Next / Nuxt)

**Tells:** a near-empty HTML body with a root div, `/_next/`, `/_nuxt/`, `main.<hash>.js`.

```
MULTI-PAGE chunk harvest - chunks differ per route; the landing page is a fraction
  -> report the per-page chunk delta; a page adding chunks is adding surface
/_next/data/<buildId>/*.json      framework data endpoints
build-manifest.json / route manifests
*.js.map                          source maps -> original source
grep the union for: /api/ bases, fetch(/axios., feature flags, role names,
                    debug params, internal hostnames, comments
Then DIFF: what the UI exposes vs what actually answers. The delta is where the bugs are.
```

<a id="component-version-review"></a>
## Component version review — the live lookup

Every playbook above is tell-driven, and that is right. But a platform is also a **bill of
materials**, and the components in it have published defects that no amount of behavioural
testing will surface. Fingerprinting tells you a version; only a lookup tells you what that
version means.

**Run this after Phase 04 fingerprinting, on every engagement with third-party components.**

### 1. Get the exact version from authoritative metadata

Asset query strings lie. On one engagement the plugin's CSS was enqueued as `ver=2` while the
plugin was 3.2.9, and another was enqueued as `ver=2.70` while shipping 2.94.5. Use what the
component itself declares:

```
WordPress plugin/theme   /wp-content/plugins/<slug>/readme.txt   -> "Stable tag:"
                         cross-check the changelog's newest entry in the same file
WordPress core           meta generator, /readme.html, api.wordpress.org/core/version-check/1.7/
Composer / npm           composer.lock, package-lock.json if exposed (usually not)
```

**Negative control:** a slug that cannot exist must 404. Without it a catch-all makes every
200 a false positive.

### 2. Enumerate components the page HTML does not reveal

A plugin that is installed but not loaded on the page you fetched is still code on the
server. If `readme.txt` files are served, sweep a slug list for presence. *On one engagement
this found two plugins invisible in the HTML, one of which was the plugin hiding the login
page — the single most useful thing to know before attacking that site's authentication.*

### 3. Check at least TWO sources, and compare against the affected RANGE

| Source | Note |
|---|---|
| WPScan (`wpscan.com/plugin/<slug>/`, `/wordpress/<ver>/`) | Best WordPress coverage. The API needs a token; the public pages do not |
| NVD (`services.nvd.nist.gov/rest/json/cves/2.0?keywordSearch=`) | No key needed. Keyword search is noisy — confirm with `?cveId=` for the ranges |
| GitHub Advisory Database (`github.com/advisories`) | Ecosystem-aware — covers npm, PyPI, Maven, RubyGems, Composer, Go |
| OSV (`api.osv.dev/v1/query`) | Cross-ecosystem aggregator; accepts package name + version directly |
| Exploit-DB (`exploit-db.com`) | Confirms public exploit availability — escalates triage priority |
| CISA KEV (`cisa.gov/known-exploited-vulnerabilities-catalog`) | Actively exploited = CRITICAL triage regardless of CVSS |
| Patchstack, Wordfence Intelligence | Frequently carry WordPress issues before a CVE is assigned |

**One source is not enough, and this is not a theoretical caution.** An NVD keyword search for
`wpcf7-redirect` returned four entries whose newest affected `<= 2.9.2` — all patched in the
installed 3.2.9. A clean result. The issue that actually applied, an unauthenticated
shortcode execution fixed 18 days earlier, was carried only by WPScan.

**Compare against the published affected range, not against "is this the latest version".**
Being behind is not the finding; sitting inside a range is.

### 4. Test reachability for anything that applies

A version match is the start of the finding, not the end. For each applicable issue, ask what
it needs and then test that:

- *Needs an account?* Is registration open, is the login reachable? If not, say so — it is a
  real compensating control and it belongs in the client's column.
- *Needs a feature?* One engagement found four unauthenticated core issues; two were
  comment-based and comments were closed and login-gated, which was proven in two requests.
- *Vector not published?* Test the documented entry points for that class and report
  reachability as **undetermined** — not as exploitable, and not as safe.

### 5. Declare what you could not check

A commercial component with no public advisory feed cannot be assessed by you or by the next
tester. Name it, say why, and put it in `scope.limitations`. Silence reads as "checked and
clean".

### 6. A summary is a candidate; the test is the result

A vulnerability-database summary once asserted that Stop User Enumeration 1.7.7 was affected
by a bypass fixed in 1.7.3 — reasoning that "any version below 1.7.3, including 1.7.7", which
is backwards. Where a published technique exists, run it. Five requests settled that one, and
the same run corrected an attribution: the 401 on the users endpoint came from the plugin, not
from WordPress core, which means the protection disappears if the plugin is deactivated.

---

## Container & orchestration exposure

**Scope note:** Kubernetes and container infrastructure is typically OUT of scope for web
application VAPT. When discovered during reconnaissance, record as attack surface and report
as an informational finding. Test actively only when the engagement scope explicitly includes
infrastructure.

### Tells

| Signal | Meaning |
|--------|---------|
| Port 6443 / 8443 open | Kubernetes API server |
| Port 10250 / 10255 open | kubelet API (10255 = read-only, deprecated but still found) |
| Port 2379 / 2380 open | etcd (cluster state store — extremely sensitive) |
| Port 8001 open | kubectl proxy |
| Port 30000-32767 open | NodePort services |
| `Server: openresty` + `/dashboard/` path | Kubernetes Dashboard |
| Response headers containing `kubernetes`, `k8s`, `kubectl` | Cluster tooling exposed |
| Port 2375 / 2376 open | Docker daemon socket (unauthenticated = full host control) |
| Port 5000 open | Container registry (Docker Registry, Harbor, Nexus) |

### First probes (only if infrastructure is in scope)

```
GET /api                       → API server discovery (version, no auth required)
GET /api/v1/namespaces         → namespace enumeration (tests RBAC)
GET https://host:10250/pods    → kubelet pod listing (unauthenticated kubelet)
GET https://host:10255/pods    → read-only kubelet
GET /v2/_catalog               → container registry image listing
GET /dashboard/                → Kubernetes Dashboard (auth-less?)
curl https://host:2379/v2/keys/  → etcd key listing (extremely sensitive)
```

### Negative controls

- 401/403 on `/api/v1/namespaces` → RBAC enforced (expected)
- Port 10255 closed → read-only kubelet disabled (good)
- etcd requires client certificate → properly configured
- Docker socket not exposed / requires TLS client cert → properly configured

### Reporting

If infrastructure exposure is discovered but **out of scope**, record it as:
- Severity: **Informational** (out of scope — document the attack surface)
- Recommendation: "Restrict [service] to internal network, enforce mTLS/RBAC"

If infrastructure is **in scope** and unauthenticated access confirmed:
- Docker socket unauthenticated: **Critical** (full host compromise)
- etcd unauthenticated: **Critical** (cluster secrets)
- kubelet unauthenticated: **High** (pod control)
- API server unauthenticated namespace listing: **High** (cluster enumeration)
- Registry anonymous pull: **Medium** (image/secret exposure)
- Dashboard without auth: **High** (cluster control)

---

## CI/CD pipeline exposure

**Scope note:** CI/CD exposure is part of OWASP A03:2025 (broadened to include supply chain).
Discovery through the web application surface is always in scope. Active testing of CI/CD
infrastructure requires confirmation that it falls within the engagement scope.

### Tells (discoverable from the web application)

| Signal | Meaning |
|--------|---------|
| `/.git/config` returns 200 | Full repo URL, branch names, remote origin exposed |
| `/.git/HEAD` returns 200 | Current branch reference — confirms `.git` exposure |
| `*.js.map` files served | Source maps — full source code including build configuration |
| `X-Jenkins` or `X-Hudson` response headers | Jenkins instance behind the same host / load balancer |
| `/jenkins/`, `/ci/`, `/gitlab/`, `/bamboo/` discoverable | CI interface on a path prefix |
| `<!-- Build: pipeline-123 -->` in HTML | Build version strings leak pipeline identifiers |
| `process.env.CI`, `GITHUB_TOKEN`, `JENKINS_URL` in JS bundles | Environment variable leakage at build time |
| GitHub Actions workflow files in public repos | `.github/workflows/*.yml` — review for injection points |

### First probes

```
GET /.git/config               → repo URL, CI remote (if exposed, full git dump possible)
GET /.git/HEAD                 → branch reference (confirms .git exposure)
GET /jenkins/script            → Groovy console (RCE if unauthenticated)
GET /jenkins/api/json          → build info disclosure
GET /-/health  or  /explore    → GitLab public instance detection
GET /repository/               → Nexus/Artifactory anonymous access
GET /artifactory/api/system/version  → Artifactory version disclosure
```
For every JS bundle: check whether `<bundle-url>.map` is served.

### Source-map and JS-bundle review

When a `.js.map` file is accessible, it contains the complete pre-minified source. Look for:
- API keys, tokens, secrets baked in at build time
- Internal API endpoint URLs not visible in production
- Build-time environment variables (`process.env.*`)
- Comments referencing internal infrastructure, credentials, staging URLs

### GitHub Actions injection patterns (source review)

When the target organisation's repo is public or you have read access:

```yaml
# UNSAFE — user-controlled input directly in a run step
- run: echo "${{ github.event.issue.title }}"          # → injection via issue title
- run: echo "${{ github.event.pull_request.title }}"   # → injection via PR title
- run: echo "${{ github.event.comment.body }}"         # → injection via comment

# UNSAFE — pull_request_target with checkout of PR HEAD
on: pull_request_target
steps:
  - uses: actions/checkout@v4
    with:
      ref: ${{ github.event.pull_request.head.sha }}   # → code execution in privileged context

# SAFE — same expressions inside with: (passed as env, not shell-expanded)
- uses: some-action@v1
  with:
    title: ${{ github.event.issue.title }}             # → OK, not shell-interpreted
```
Self-hosted runners with persistent filesystem → cross-workflow data leakage.

### CI log secret leakage

Build logs commonly contain secrets the masking rules missed:
- `/jenkins/job/<name>/lastBuild/console` — console output
- GitLab CI job logs (public pipelines on public repos)
- GitHub Actions run logs (`/actions/runs/<id>/logs`)
- Artifact downloads (may contain `.env`, config with secrets, deploy keys)

### Negative controls

- `/.git/` returns 403 or 404 → properly configured (web server blocks dotfiles)
- Jenkins requires authentication on all endpoints → properly configured
- No `.js.map` files served → build strips source maps
- Workflow files use `${{ }}` only inside `with:` (safe), never in `run:` (unsafe)
- Public CI pipelines show no unmasked secrets in logs

### Reporting

| Finding | Severity |
|---------|----------|
| `.git` directory exposed | **High** — full source code access |
| Jenkins unauthenticated Groovy console | **Critical** — remote code execution |
| Source map exposure | **Medium** — source code disclosure |
| CI secret in JS bundle | **High** — credential leakage |
| GitHub Actions injection in public workflow | **High** — supply chain compromise |
| Build version / pipeline ID in HTML comments | **Low** — information disclosure |
| CI/CD infrastructure detected, not in scope | **Informational** — attack surface noted |

---

## Django / Flask

**Tells:** `csrfmiddlewaretoken` in form bodies, `Set-Cookie: csrftoken=` +
`Set-Cookie: sessionid=`, `X-Frame-Options: DENY` (Django default, not SAMEORIGIN),
Django-style debug page with yellow background and traceback, `Server: WSGIServer` or
`Server: gunicorn`, `/admin/` redirect to `/admin/login/`, `Content-Type: text/html;
charset=utf-8` (Django default charset declaration).

### First probes
```
/admin/                        -> Django admin panel — try default, check if exposed
/admin/login/                  -> confirm admin exists, check for username enum in error
/static/                       -> directory listing? (DEBUG=True often enables it)
/?format=api                   -> DRF browsable API — schema + endpoint list
/api/?format=api               -> DRF alternate path
/api/schema/                   -> OpenAPI schema exposure
/__debug__/                    -> Django Debug Toolbar (DjDT) — SQL queries, settings, signals
/silk/                         -> Django Silk profiler — request history with SQL
/.env                          -> environment file exposure
/settings.py                   -> direct settings file access (misconfigured static serving)
```
**DRF browsable API is the highest-value single request on a Django REST target.** It lists
every registered endpoint with allowed methods, field names, and often includes example
payloads. Test every listed endpoint unauthenticated, then authenticated with each role.

### Negative controls
- `/admin/` returns 404 (removed from URLs) vs 302 (exists, login-gated) vs 200 (open admin)
- Error pages: Django debug page (yellow, `DEBUG=True`) vs generic 500 (production)
- `csrfmiddlewaretoken` present = Django CSRF active; test enforcement by omitting it

---

## Spring Boot

**Tells:** `Whitelabel Error Page` on unhandled paths, JSON error body with `timestamp`,
`status`, `error`, `path` keys, `X-Application-Context` header, `Set-Cookie: JSESSIONID`,
Tomcat default `Server` header, `/error` returning structured JSON.

### First probes
```
/actuator                      -> actuator index — lists all enabled endpoints
/actuator/env                  -> environment variables, config properties, API keys
/actuator/health               -> health checks, database names, broker URLs
/actuator/heapdump             -> JVM heap dump — credentials, session data in memory
/actuator/mappings             -> every request mapping (controller → URL)
/actuator/configprops          -> all configuration properties with values
/actuator/beans                -> all Spring beans — reveals internal architecture
/actuator/loggers              -> read/write log levels (POST to enable DEBUG remotely)
/actuator/threaddump           -> thread state, can reveal query strings and headers
/h2-console/                   -> H2 in-memory database console (default enabled in dev)
/swagger-ui.html               -> Swagger UI — full API documentation
/swagger-ui/index.html         -> Swagger UI alternate path
/v2/api-docs                   -> Swagger 2 JSON spec
/v3/api-docs                   -> OpenAPI 3 JSON spec
/jolokia                       -> JMX over HTTP — read/invoke MBeans
/env                           -> Spring Cloud Config endpoint (pre-Boot 2.x)
```
**`/actuator/heapdump` is the crown jewel.** A downloadable JVM heap contains session tokens,
database credentials, API keys, and encryption secrets in cleartext. If accessible
unauthenticated, it is Critical.

### SpEL injection
If error pages reflect input parameters, test Spring Expression Language injection:
`${7*7}` in a query param or path variable — if the response contains `49`, SpEL is
evaluated. Follow with `${T(java.lang.Runtime).getRuntime().exec('id')}` pattern but
**use DNS-only OOB** (nslookup to collaborator), never destructive commands.

### Negative controls
- `/actuator` returns 404 (not on classpath) vs 401 (protected) vs 200 (exposed)
- `/actuator/env` 404 vs `{"message":"Sensitive"}` (masked) vs full values (exposed)

---

## .NET / ASP.NET

**Tells:** `X-AspNet-Version` header, `X-Powered-By: ASP.NET`, `__VIEWSTATE` hidden field,
`.aspx`/`.asmx`/`.ashx` extensions, `Server: Microsoft-IIS/10.0`, `Set-Cookie: .AspNetCore.`
or `ASP.NET_SessionId`, `X-SourceFiles` header (debug mode).

### First probes
```
/web.config                    -> direct download (IIS short-name or misconfigured handler)
/Web.config                    -> case variation
/elmah.axd                     -> ELMAH error log — stack traces, SQL, request data
/trace.axd                     -> ASP.NET request tracing — full request/response history
/swagger/                      -> Swashbuckle API docs
/swagger/v1/swagger.json       -> OpenAPI spec
/_blazor                       -> Blazor SignalR endpoint
/Identity/Account/Login        -> ASP.NET Identity default auth
/_framework/blazor.boot.json   -> Blazor assembly list (DLL names = class names)
/Telerik.Web.UI.WebResource.axd -> Telerik UI handler (CVE-2017-9248 and later)
/WebResource.axd               -> embedded resource handler — version fingerprinting
/ScriptResource.axd            -> ASP.NET AJAX script handler
```

### ViewState testing
1. Check if `__VIEWSTATE` has MAC validation: tamper one byte, submit — if the app returns
   a `Validation of viewstate MAC failed` error, MAC is enforced (good).
2. If no error on tampered ViewState, MAC is disabled — test deserialization:
   `ysoserial.net` DNS-only payload in the ViewState field.
3. Check `__VIEWSTATEGENERATOR` value — it is the hash of the page path, useful for crafting
   valid ViewState in white-box scenarios.

### Negative controls
- Custom error page vs default IIS `<!DOCTYPE html PUBLIC` yellow error
- `<customErrors mode="Off">` = stack traces exposed vs `mode="On"` = generic errors
- `X-AspNet-Version` present = version disclosure vs removed (hardened)

---

## Ruby on Rails

**Tells:** `X-Request-Id` header with UUID format, `Set-Cookie: _appname_session=`,
`X-Runtime` header (request processing time in seconds), `/rails/info/routes` accessible
in development, `ActionController::RoutingError` in 404 pages.

### First probes
```
/rails/info/routes             -> all defined routes (dev mode only)
/rails/info/properties         -> Ruby/Rails/environment info
/rails/mailers                 -> mailer previews (dev mode)
/rails/conductor/              -> Action Mailbox conductor (if enabled)
/assets/                       -> Sprockets asset pipeline — source maps
/.bundle/config                -> Bundler configuration
/Gemfile                       -> dependency list
/Gemfile.lock                  -> dependency versions with exact gems
/config/database.yml           -> database configuration
/config/secrets.yml            -> secret_key_base (pre-Rails 5.2)
/config/master.key             -> master key for credentials (Rails 5.2+)
```
### Mass assignment
Rails uses strong parameters (`params.require(:user).permit(:name, :email)`). Test by
sending extra fields in JSON/form body — `role`, `admin`, `is_admin`, `account_type`.
If the app does not use `permit`, all fields are assignable.

### Negative controls
- `/rails/info/routes` returns 404 (production) vs route listing (development/staging exposed)
- Error pages: `ActionController::RoutingError` with backtrace vs generic 404
- `X-Runtime` precision — high precision (6+ decimals) suggests development mode

---

## Laravel

**Tells:** `Set-Cookie: laravel_session=`, `Set-Cookie: XSRF-TOKEN=` (encrypted),
`X-Powered-By: PHP/8.x` with Laravel-style exception page (Ignition), `APP_NAME` in
page title, `MethodNotAllowedHttpException` in error responses.

### First probes
```
/.env                          -> environment file — DB creds, APP_KEY, mail creds, API keys
/.env.backup                   -> backup of .env
/.env.production               -> production environment overrides
/telescope                     -> Laravel Telescope — requests, queries, logs, mail, dumps
/telescope/requests            -> full request/response history
/horizon                       -> Laravel Horizon — Redis queue dashboard
/horizon/api/stats             -> queue statistics
/_ignition/health-check        -> Ignition debug tool presence
/_ignition/execute-solution     -> Ignition RCE (CVE-2021-3129, if old version)
/storage/logs/laravel.log      -> application log — stack traces, SQL, secrets
/storage/framework/sessions/   -> session file directory listing
/api/                          -> default API route group
/sanctum/csrf-cookie           -> Laravel Sanctum CSRF initialization
/nova/login                    -> Laravel Nova admin panel
/admin                         -> common custom admin path
```
**`.env` is the crown jewel.** It contains `APP_KEY` (used for encryption/signing —
possession enables session forgery and RCE via deserialization), database credentials,
SMTP credentials, third-party API keys, and cloud storage secrets.

### Negative controls
- `/.env` returns 403 (web server blocks dotfiles) vs 404 vs 200 (exposed)
- Error pages: Ignition debug page (interactive, `APP_DEBUG=true`) vs generic 500
- `XSRF-TOKEN` cookie — double-submit CSRF; test by omitting `X-XSRF-TOKEN` header

---

## Express / Node.js

**Tells:** `X-Powered-By: Express` header, npm-style JSON error `{"error": {"message":
"..."}}`, `ETag` with weak validator prefix `W/"`, `RangeError` or `TypeError` stack
traces showing `/node_modules/` paths.

### First probes
```
/package.json                  -> dependency list with versions
/package-lock.json             -> full dependency tree with integrity hashes
/node_modules/                 -> directory listing of installed packages
/.npmrc                        -> npm configuration — registry tokens
/*.js.map                      -> source maps — full original source code
/graphql                       -> GraphQL introspection (if framework used)
/.git/config                   -> git configuration
/Procfile                      -> Heroku process file — reveals entry point
```
### Prototype pollution
Send JSON body with prototype-manipulating keys:
```json
{"__proto__": {"isAdmin": true}}
{"constructor": {"prototype": {"isAdmin": true}}}
```
If a subsequent request shows `isAdmin: true` on the user object, server-side prototype
pollution is confirmed. Test on non-production or synthetic data only.

### Path traversal via path.join
Node.js `path.join('/uploads', userInput)` with `userInput = '../../../etc/passwd'` resolves
to `/etc/passwd`. Test with `..%2F` and `..%5C` URL-encoded variants.

### Negative controls
- `X-Powered-By: Express` present vs removed (`app.disable('x-powered-by')`)
- Error format: Express default stack trace vs custom error handler
- Source maps: `.js.map` 200 vs 404 (production build stripped maps)

---

## Mobile API backend

When a web API also serves mobile clients (Android/iOS), these additional checks apply.
The web VAPT covers the API surface; full binary/runtime mobile testing is a separate
engagement (MASVS/MASTG). This playbook catches what is testable from the API side.

### Tells

```
User-Agent patterns:    okhttp/  ·  Alamofire/  ·  Dart/  ·  CFNetwork/  ·  Mobile Safari
Custom headers:         X-Device-Id  ·  X-App-Version  ·  X-Platform  ·  X-Build-Number
API versioning paths:   /api/v1/  ·  /api/v2/  ·  /v1/  (older versions may still be live)
Body encryption:        AES-GCM, custom client-side encryption (Enc-Gcm header, opaque payloads)
Binary protocols:       Content-Type: application/protobuf  ·  application/msgpack  ·  application/bson
Push endpoints:         /device/register  ·  /push/token  ·  /fcm/  ·  /apns/
App-specific OAuth:     redirect_uri with a custom URI scheme (myapp://callback)
Deep link files:        /.well-known/assetlinks.json (Android)  ·  /.well-known/apple-app-site-association (iOS)
```

### First probes

**API version enumeration.** If the current version is `/v3/`, probe `/v1/` and `/v2/`. Older
versions often have weaker auth, no rate limits, extra response fields, or deprecated
endpoints still routed to the same backend. A `/v1/user/profile` returning more fields
than `/v3/user/profile` is a data-exposure finding on the legacy path.

**Device attestation bypass.** Strip `X-Device-Id`, `X-App-Version`, `X-Platform` and any
other app-specific headers. If the API responds normally without them, device attestation
is absent — the API trusts any HTTP client. Report as defense-in-depth deficiency.

**PKCE enforcement.** In the OAuth flow, attempt the token exchange *without* a
`code_verifier`. If the server returns a token, PKCE is not enforced and auth-code
interception via a malicious app on the same device is viable.

**Push notification token abuse.** If a push-token registration endpoint exists, test:
(a) register an arbitrary FCM/APNs token for your own userId — does it accept any token?
(b) register YOUR token with ANOTHER user's userId — if accepted, you receive their push
notifications (PII leakage + impersonation vector).

**Deep link / universal link misconfiguration.** Fetch `/.well-known/assetlinks.json` and
`/.well-known/apple-app-site-association`. Check: wildcard package names, overly broad
path patterns, missing SHA-256 certificate fingerprint, HTTP instead of HTTPS. A
misconfigured file allows a malicious app to claim the domain's deep links.

**Encryption key extraction.** If the API uses client-side encryption (AES-GCM, custom
cipher), check whether the key is retrievable from: (a) a public config/init endpoint
(like `/user/user/config` returning the AES key), (b) the JS bundle (search for hex key
patterns), (c) hardcoded in source maps (`.js.map`). A key obtainable without
authentication defeats the encryption entirely.

**Old API version authorization.** If `/v1/` is alive, replay an IDOR or privilege-escalation
test against it. Legacy versions often lack authorization fixes shipped in newer versions.

### Negative controls

- API rejects requests without valid `X-Device-Id` → attestation enforced
- OAuth token exchange fails without `code_verifier` → PKCE enforced
- `/v1/` and `/v2/` return `404` or `410 Gone` → legacy properly decommissioned
- Push token registration requires matching authenticated session → binding enforced
- `/.well-known/assetlinks.json` has specific package name + SHA-256 → properly configured

### Severity guidance

| Finding | Typical severity |
|---------|-----------------|
| Encryption key in public config/JS | High |
| Old API version with weaker auth/authz | Medium–High |
| Push notification token hijack (cross-user) | Medium |
| PKCE not enforced | Medium |
| Deep link misconfiguration | Medium |
| No device attestation (defense-in-depth) | Low–Medium |
| API version information disclosure | Low |

### Cross-skill handoff

For full mobile app testing (binary analysis, runtime instrumentation, cert pinning bypass,
local storage, IPC, Frida hooking), hand off to:
- `android-reverse-engineering` skill — APK/XAPK decompilation, Retrofit/OkHttp endpoint
  extraction, hardcoded secrets, call-flow tracing
- `ios-reverse-engineering` skill — IPA analysis, Objective-C/Swift method tracing

These are separate engagement types under OWASP MASVS/MASTG methodology.

---

## API Gateway & Service Mesh

When a reverse proxy, API gateway or service mesh sits between the client and the
application, test the **gap** between them — the security decision made at one layer that
the other layer does not enforce.

### Gateway identification tells

| Signal | Platform |
|--------|----------|
| `X-Kong-*` headers, `Server: kong` | Kong |
| `X-Traefik-*` headers, `/dashboard/` admin | Traefik |
| `x-envoy-upstream-service-time`, `server: envoy`, `/server_info` | Envoy |
| `x-amzn-RequestId`, `x-amz-apigw-id` | AWS API Gateway |
| `Ocp-Apim-Subscription-Key`, `Ocp-Apim-Trace` | Azure APIM |
| `X-Goog-*` headers | Google Cloud API Gateway / Apigee |

### Common bypass patterns

**Rate-limit layer mismatch.** The gateway enforces rate limits, the backend does not.
Bypass: send requests that reach the backend through a path the gateway does not meter
(WebSocket upgrade, gRPC-Web, a `/internal/` path prefix, direct-to-origin if origin IP
is known). Negative control: confirm the gateway rate limit fires on the metered path.

**Auth trust boundary.** The gateway authenticates; the backend trusts any request that
arrives on the internal network. Bypass: strip the `Authorization` header and add
`X-Forwarded-For: 127.0.0.1` or the gateway's internal IP. If the backend responds as
authenticated, the trust model is broken.

**Path normalisation disagreement.** The gateway blocks `/admin`; the backend normalises
`/admin/../admin`, `/Admin`, `/admin/`, `//admin`, `/admin;x` to the same handler.
Test each variant. Negative control: a truly non-existent path returns 404.

**Header injection.** Gateway-trusted headers (`X-Forwarded-For`, `X-Real-IP`,
`X-Forwarded-Host`, `X-Original-URL`) accepted from the client. The gateway should
overwrite, not append. Test by sending a spoofed value and checking whether the
application honours it.

**WebSocket upgrade bypass.** The gateway's HTTP policy does not apply to upgraded
WebSocket connections. After upgrade, send payloads the HTTP policy would have blocked.

**gRPC-Web bypass.** The gateway inspects HTTP/JSON but not `application/grpc-web`
payloads. Send a gRPC-Web request carrying the same operation the HTTP path blocks.

### Service mesh checks

- **mTLS enforcement:** Is every service-to-service call encrypted and authenticated, or
  do some sidecars accept plain HTTP? Test by sending an HTTP request to the service port
  directly (if reachable).
- **Authorization policy consistency:** The mesh policy allows `GET` but the application
  also accepts `POST` on the same path. Test method override.
- **Sidecar bypass:** If the application port is reachable without traversing the sidecar
  (direct pod IP, localhost from a shared namespace), the mesh policy is decorative.

### Negative controls

- Gateway rate limit fires consistently on the expected path
- Stripping auth headers results in 401 at the backend
- Path normalisation variants all resolve to the same access-control decision
- `X-Forwarded-*` headers from the client are overwritten, not appended
- WebSocket and gRPC-Web traffic is subject to the same policy as HTTP

---

## Post-Quantum Cryptographic Readiness

**When to assess:** TLS 1.3 deployments, long-lived secrets (certificates > 2 years,
stored encryption keys), regulated industries (finance, healthcare, government), or when
the client requests a PQ readiness review.

### What to check

- **PQ-hybrid key exchange:** Does the TLS handshake offer `X25519MLKEM768` or another
  hybrid PQ cipher suite? Check with `openssl s_client` or Wireshark ClientHello.
- **ML-KEM-768 / ML-KEM-1024:** Are key encapsulation mechanisms supported for key
  agreement? Look for `kem` in supported groups.
- **ML-DSA / SLH-DSA signatures:** Are post-quantum signature algorithms used for
  certificates or code signing?
- **Harvest-now-decrypt-later exposure:** Are long-lived encrypted secrets (database
  backups, encrypted config, stored credentials) protected only by classical algorithms?
  If so, note the risk of future quantum decryption.
- **Crypto agility:** Can the system switch algorithms without a full re-deployment?

### Scope note

This is **observational and advisory** — severity is **Informational** unless the client
explicitly requests a PQ readiness assessment, in which case score based on the gap
between current state and the client's stated PQ migration timeline.

---

## Adding a playbook

Keep them short and tell-driven. A playbook earns its place when it names something an
operator would otherwise have to rediscover — a non-obvious endpoint, an enumeration channel,
or a control test. Version-specific CVE lists age badly and belong in the research feed, not
here — which is exactly why the lookup happens live at test time. See
`#component-version-review` above for how; never paste a CVE list into a playbook.
