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

## Adding a playbook

Keep them short and tell-driven. A playbook earns its place when it names something an
operator would otherwise have to rediscover — a non-obvious endpoint, an enumeration channel,
or a control test. Version-specific CVE lists age badly and belong in the research feed, not
here — which is exactly why the lookup happens live at test time. See
`#component-version-review` above for how; never paste a CVE list into a playbook.
