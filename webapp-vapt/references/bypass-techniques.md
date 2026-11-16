# Filter & WAF Bypass — do not give up on the first block

## WAF product fingerprinting — identify before you bypass

Before modelling the filter, identify which WAF product is in the path. Each product has known
inspection gaps; knowing the product narrows your bypass search from "everything" to "what THIS
product is known to miss."

**Fingerprinting signals (check all, cross-reference):**

| Signal | Products |
|---|---|
| `Server: BigIP` header, `TS*` cookies | F5 BigIP ASM / LTM |
| `Server: cloudflare`, `cf-ray` header, `__cfduid`/`cf_clearance` cookies | Cloudflare WAF |
| `X-CDN: Imperva`, `X-Iinfo` header, `visid_incap_*`/`incap_ses_*` cookies | Imperva SecureSphere / Cloud WAF |
| `AWSALB*` cookies, `x-amzn-RequestId`, `x-amz-apigw-id` headers | AWS WAF / API Gateway |
| `ak_bmsc`/`bm_sz` cookies, `Akamai-*` headers | Akamai Kona / App & API Protector |
| `X-Sucuri-ID` header | Sucuri WAF |
| `x-ms-*` headers, `ApplicationGateway` affinity cookie | Azure WAF / Front Door |

**Known product weaknesses (starting points, not guaranteed bypasses):**
- **F5 BigIP ASM**: JSON body often less inspected than query params; double URL-encode and Unicode
  normalization; parameter pollution across content types; SQL comment injection in keywords
- **AWS WAF**: rule groups are opt-in — missing rules common; body inspection limited to first 8KB;
  payloads >8KB may not be inspected
- **Cloudflare**: managed rules updated frequently but custom rules have gaps; Workers can bypass;
  certain content-types uninspected
- **Akamai**: sensitivity levels vary per policy; JSON key names often not inspected; multipart
  body handling varies
- **Imperva**: SecureSphere vs Cloud have different rule sets; certain HTTP methods uninspected;
  chunked encoding handling varies

**Then model the SPECIFIC rules** using the method below — the vendor weaknesses above are
starting points for your probes, not substitutes for testing.

---

**The rule this file exists for:**

> A class is not "Not Vulnerable" because your first payload was blocked. It is Not Vulnerable
> when the **underlying behaviour** is absent after the relevant bypass set has been worked.

A blocked payload tells you a filter exists. It tells you nothing about the code behind it.
Reporting "no SQL injection" after one quote came back 403 is not a negative result — it is an
untested class with a confident label on it, and it is how real vulnerabilities ship.

This is the mirror image of `validation-protocol.md#fp-killers`. Those stop you reporting
something that is not there. This stops you *missing* something that is.

**And the method matters more than the payloads.** The sections below are ordered
deliberately: how to *model* an unknown filter first, then worked syntax as reference. A filter
written yesterday by someone who read the same public lists will not be in any list — but it
will still answer your probes, and it can still only match what it was told to match.

---

## Read this before the payload lists

**The lists further down are the last resort, not the method.** They are what other people's
filters looked like. Yours is in front of you and it will tell you what it does if you ask it
properly.

A tester who works from a list stops when the list stops. A tester who builds a *model* of the
filter derives payloads the list never contained — including for a filter written last week by
someone who read the same list.

So: **probe the filter until you can describe its rule in one sentence, then construct a
payload that satisfies the sink while violating that rule.**

### Step 1 — What does it DO? (four behaviours, three of them silent)

| Behaviour | How to detect it |
|---|---|
| **Block** | Explicit rejection — 403, error page, connection reset. The only loud one. |
| **Strip** | Send `SELSELECTECT`. If `SELECT` comes back, it removed the inner one and did not re-scan. Also try `<scr<script>ipt>`. |
| **Escape / encode** | The payload arrives intact but inert. Look at the reflection: is your `'` now `\'` or `&#39;`? |
| **Replace** | `'` becomes `''`, or the keyword becomes empty, or a space becomes `+`. Compare the echo byte for byte. |

Strip and replace are the interesting ones, because a strip-once filter is defeated by
nesting and a replace filter is often defeated by making the replacement itself useful.

### Step 2 — What exactly is it matching?

Bisect. Never send a full payload while characterising — send **one property at a time** and
keep everything else constant:

```
'                 single character
"  `  \  ;  |     each metacharacter alone
OR                bare keyword, no syntax
SELECT            bare keyword
' OR              two characters together
1 OR 1=1          full clause, no quote
%27               encoded form of a blocked character
```

Each result narrows the rule. If `'` blocks and `%27` passes, you have learned something far
more valuable than a bypass: **the filter runs before URL decoding**, and everything downstream
follows from that.

Then test the *shape* of the match:
- **Case** — `SeLeCt`. Passing means the regex is case-sensitive.
- **Boundaries** — `SELECTX`, `XSELECT`. Passing means it uses word boundaries.
- **Whitespace** — `OR%09`, `OR%0a`, `OR/**/`. Which separators does it not recognise?
- **Position** — same payload in a different parameter, header, or JSON field. Many filters
  guard only what someone remembered to guard.
- **Length** — some inspect only the first N bytes. Pad with harmless content and retry.
- **Content-Type** — send the same value as JSON instead of form-encoded, or vice versa.
  Filters routinely parse one and pass the other through untouched.

### Step 3 — Where does each layer decode, and in what order?

This is where most real bypasses come from. A request passes through several parsers — edge,
web server, framework, application, driver — and **each one may decode, normalise or re-parse**.
The filter sits at one point in that chain; the sink at another.

```
edge WAF ──▶ web server ──▶ framework ──▶ app code ──▶ driver/sink
   │              │             │            │
   └── decodes? ──┴── decodes? ─┴── decodes? ─┘     ← every "yes" is an opportunity
```

If any layer decodes **after** the filter inspected the bytes, then an encoding the filter does
not understand becomes the plaintext the sink receives. That is the entire mechanism behind
`%2527`, overlong UTF-8, and multi-byte tricks — not magic strings, just a decode that happened
on the wrong side of the check.

Probe it directly: send `%2527`, `%c0%a7`, `%u0027`, a UTF-16 form, a `+` where a space belongs.
Whatever arrives at the sink as `'` tells you exactly where decoding happens.

**The general form: find any disagreement between the parser that inspects and the parser that
executes.** Path normalisation (`/admin/./`, `/admin;x/`, `//admin`), HTTP header parsing,
JSON duplicate keys, parameter pollution (`?id=1&id=2` — which one does each layer see?),
charset confusion — all the same idea.

### Step 4 — Derive the payload from what the SINK needs

Stop thinking in payload strings. Think in **what the sink grammar requires**, then find any
syntax that satisfies it and is not what the filter matches.

| Sink | What you actually need | Therefore |
|---|---|---|
| SQL | terminate the current token · inject a clause · neutralise the remainder | Quote only matters if you are inside a string. In numeric context you need none. Comment, `OR`, or a second statement all end the remainder. |
| Shell | a token separator the shell honours · a command name it resolves | Separator: `; \| & newline $() backtick`. Space: `${IFS}` `<` tab `{a,b}`. Name: any expansion producing the bytes. |
| HTML/JS | escape the current context · reach a script-executing position | Depends entirely on context — see below. Tag names are not required; an event attribute or a `javascript:` URI is enough. |
| Path | leave the intended directory, or never enter it | Traversal is one option; an absolute path is another and involves no `../` at all. |
| Template | reach the expression evaluator | `{{ }}` `${ }` `<%= %>` `#{ }` — the engine decides, so fingerprint the engine first. |

**For XSS, the context is the whole problem.** Reflect a unique harmless marker first and read
where it lands, because each context needs a different escape:

```
HTML text            <p>MARKER</p>              need: a tag or an entity-decoded sink
double-quoted attr   <input value="MARKER">     need: " then an event handler
single-quoted attr   <input value='MARKER'>     need: ' then an event handler
unquoted attr        <input value=MARKER>       need: only a space — no quote at all
inside <script>      var x = "MARKER";          need: " and JS syntax, not HTML
JS template literal  `...MARKER...`             need: ${ }
href / src           <a href="MARKER">          need: javascript: or data: — no escape at all
inside a comment     <!-- MARKER -->            need: -->
CSS                  style="width:MARKER"       need: ; and an expression sink
```

Two of those need no metacharacter the filter is likely to be watching. That is the point:
**the right question is not "which payload gets through" but "what is the minimum this context
requires".**

### Step 5 — Change one thing per request, and keep the control

Characterisation is a differential experiment. Vary a single property, keep a benign control
alongside, and record both. Two variables at once produces a result you cannot attribute, and
you will draw the wrong conclusion about the filter — which is worse than no conclusion.

Write each attempt into `candidates.json` → `bypass_attempts` as you go: payload, where it was
blocked, evidence file. That array is the proof you actually worked the class.

### Step 6 — Know when the model says stop

If the model you have built says *"input reaches the sink intact and the sink treats it as
data"*, you are finished, and the answer is genuinely **not vulnerable**. Say so, name the
control, and move on. Grinding through more list entries after the model has explained the
behaviour is wasted time — see *Defence recognition* at the end of this file.

---

## Where a block actually happened — establish this first

Three very different situations look identical from a single 403:

| Signal | Where the block is | What to do |
|---|---|---|
| Generic block page, no app template, sub-50ms, same for every path | **Edge / WAF** | Bypass the signature; the app is untested |
| App's own error page or JSON error envelope | **Application input validation** | Bypass the validator; the sink may still be reachable |
| Correct-looking application response, just no injection effect | **Parameterised query / safe sink** | Genuinely not vulnerable — this is the real negative |

Distinguish them before spending effort:
```
send a benign control to the same parameter        -> does it pass?
send the payload to a nonexistent path             -> same block? then it is the edge
compare timing: edge blocks are fast, app is slow
compare byte size: an edge page is usually identical across paths
```
An edge block plus an unknown application is **not a result**. Record it as
`Blocked at edge — application behaviour unknown`, never as `Not Vulnerable`.

---

## Known equivalence classes

Everything below is **reference material for Step 4** — worked examples of syntax that
satisfies a given sink. Use them to save time once you know what you need, not as a sequence
to fire blindly. When none of them fits, go back to Step 2 and characterise further; the model
is the tool, these are just its previously-cast outputs.

---

## SQL injection

Quote filtered or escaped:
```
numeric context      1 OR 1=1            -- drop the quote entirely
alternate quote      "  `
comment splitting    1/**/OR/**/1=1      O/**/R
hex literal          0x61646d696e        (= 'admin')
CHAR()               CHAR(65,66)         (= 'AB')
case variation       OoRr SeLeCt         (naive strip-once filters)
double encoding      %2527               (decoded twice -> ')
multi-byte           %bf%27              (single-byte unescape mangling)
whitespace           %09 %0a %0c %0d %a0 /**/ ( )
```
Keyword filtered: `UNION` → `UNIunionON` (strip-once), `/*!50000UNION*/` (MySQL versioned
comment), `SELECT` → `SEL/**/ECT`.

**Stay bounded.** A boolean or timing differential proves the class. Do not enumerate schemas,
do not dump tables — see `payloads.md`.

## Command injection

Separator filtered:
```
newline     %0a        carriage return  %0d
pipe        | ||       background       & &&
substitution $(cmd)    `cmd`
```
Spaces filtered: `${IFS}`, `$IFS$9`, `{cmd,arg}`, `<`, tab `%09`.
Command name filtered: `s""leep`, `s'l'eep`, `sl\eep`, `a=sl;b=eep;${a}${b}`,
globbing `/???/?l??p`, or base64 `bash<<<$(base64 -d<<<c2xlZXAgNQ==)`.

Blind only: prove with a **timing differential**, alternating control and payload at least
three times each, and confirm the delay tracks the value you set. Never a reverse shell.

## Path traversal

```
%2e%2e%2f              url-encoded
%252e%252e%252f        double-encoded
..%2f   %2e./          mixed
....//                 strip-once collapse
%c0%ae%c0%ae%c0%af     overlong UTF-8 (older stacks)
..\..\                 Windows separator
/etc/passwd            absolute — skips traversal entirely
```
If a base directory is prepended, the traversal still works unless `realpath` is enforced.
Where a suffix is appended, older platforms truncate at `%00`.

Prove with a file that is unambiguously server-side and harmless — `/etc/hostname`,
`/proc/self/cgroup`, `win.ini`. Then stop. Do not read credentials or keys.

## XSS

`<script>` blocked:
```
<img src=x onerror=X>          <svg/onload=X>
<details ontoggle=X open>      <video><source onerror=X>
<input autofocus onfocus=X>    <iframe srcdoc="&lt;script&gt;X&lt;/script&gt;">
<body onpageshow=X>            <marquee onstart=X>
```
Parentheses filtered: template literals ``onerror=alert`1` ``, or
`onerror=eval(name)` with `window.name` set from your own page.

Handlers stripped: `javascript:` in `href`/`action`/`formaction`, or
`<svg><animate attributeName=href values=javascript:X>`.

`alert` filtered: `confirm` · `print()` · `top['ale'+'rt']` · `window['alert']` ·
`Function("X")()`.

**CSP is part of the bypass surface, not a wall.** Read the policy first:
`unsafe-inline` means an injected inline handler runs · `unsafe-eval` means `eval`/`Function`
work · a wildcard host or a JSONP endpoint in `script-src` is a gadget · a policy with no
`default-src`/`script-src` constrains nothing.

Proof is a benign, unique marker that demonstrates **execution** — not reflection.
`document.title`, a unique `console.log`, or a request to your own collaborator. Never
`document.cookie` exfiltration on a real user.

## Authentication & authorization

```
verb            GET blocked -> POST, PUT, HEAD, OPTIONS, PATCH, or X-HTTP-Method-Override
path            /admin -> /admin/  //admin  /./admin  /admin..;/  /%61dmin  /ADMIN
                /admin%20  /admin%09  /admin?  /admin#  /admin.json
headers         X-Original-URL  X-Rewrite-URL  X-Forwarded-For: 127.0.0.1
                X-Forwarded-Host  X-Custom-IP-Authorization  X-Real-IP
proxy trust     an ACL keyed on a header the edge does not strip
```
JWT: `alg:none` · RS256→HS256 confusion using the public key as the HMAC secret ·
`kid` traversal or injection · unverified `jku`/`x5u` · claim tampering · expired-token replay.

## SSRF

```
127.0.0.1 -> 127.1  2130706433  0177.0.0.1  0x7f.0.0.1  [::1]  [::ffff:127.0.0.1]
localhost -> localtest.me, a DNS record you control pointing at 127.0.0.1
redirect    your host 302s to the internal target (validators often check only the first URL)
parser gap  http://expected.com@internal/  http://internal#@expected.com
            http://expected.com:80\@internal/
scheme      file:// gopher:// dict:// ftp://
DNS rebind  a record that flips between resolution and connection
```
**Cloud metadata is out of scope by default** — see SKILL.md. Prove reachability against a
collaborator you control, or a harmless internal endpoint, and stop there.

## Rate limiting

Before concluding a limit exists, vary each keying dimension: `X-Forwarded-For` rotation ·
casing and trailing-slash variants of the path · a different verb · adding a cache-buster
parameter · HTTP/2 vs 1.1 · a fresh session per attempt · GraphQL aliasing or JSON batching to
pack many operations into one request.

A limit that only counts one dimension is not a limit. Stay bounded: ~15 requests is enough to
characterise a limit — you are testing whether it exists, not exhausting it.

---

## Defence recognition — know when to stop

Bypass work has diminishing returns. These say *stop and write it up honestly* rather than
*keep firing*:

- **Parameterised queries.** Every metacharacter is returned as literal data, timing is flat
  across all payload shapes, and errors are typed rather than syntactic. That is a safe sink.
- **Framework auto-escaping in the right context.** Output is entity-encoded in every context
  you can reach and the sink is not `innerHTML`/`dangerouslySetInnerHTML`.
- **Allowlist validation.** Input is rejected unless it matches a narrow pattern; the rejection
  is identical for every malformed value, from the application, not the edge.
- **Server-side identity.** The object identifier is derived from the session, not the request,
  so there is nothing to substitute.

Record these as **positive findings** — a client should be told which controls held, and it is
the difference between "we found nothing" and "we tested this and it is solid".

---

## What goes in the report

| Situation | Verdict |
|---|---|
| Bypass set worked, sink is safe | `Not Vulnerable` — name the control in positive findings |
| Edge blocked everything, app never reached | `Blocked at edge — application untested` |
| Bypass succeeded, behaviour confirmed | Candidate → Phase 13 gate |
| Bypass succeeded, behaviour ambiguous | `Potential` — hedged, never `Confirmed` |

The middle row matters most. A WAF in front of an untested application is an **assurance gap**,
not a clean result, and the client needs to know their assurance currently depends on the edge.
If the origin is reachable directly, test it there and say so.
