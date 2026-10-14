# Dynamic client-side testing — the headless-browser leg

`capture.py` sees the wire. It never runs the page. An entire class of web vulnerability
lives *after* the response leaves the server — in the JavaScript that the browser then
executes — and none of it is visible to a request/response transcript:

- **DOM-based XSS** — the payload never appears in the server's response; a client-side sink
  (`innerHTML`, `document.write`, `eval`, `location`, a framework template) builds it from
  `location.hash`, `location.search`, `postMessage`, `localStorage` or an XHR body.
- **Clickjacking** — whether a page can be framed is decided by the browser applying
  `X-Frame-Options` / CSP `frame-ancestors`. You can read the headers, but the proof is
  whether a real browser *renders it framed*.
- **Client-side redirect / DOM open-redirect** — `location = untrusted`.
- **SPA routes and runtime endpoints** — routes and API calls that exist only once the bundle
  has run. `recon.sh` harvests static JS; the browser shows what actually gets *called*.
- **Rendered-state evidence** — a defacement, a rendered stored XSS, a UI-level logic state
  that a raw HTTP body does not convey. This is also the visual proof (`.png`) a report needs.

`scripts/browser.py` is that leg. It loads the page in headless Chromium (Playwright), runs its
JavaScript, and records what the browser actually did. It keeps the two rules the whole
toolchain keeps, plus one that is specific to client-side proof.

## Rule 1 — scope, before the browser is even opened

`browser.py` calls the **same** `scope.allow` loader as `capture.py`, and it does so *before*
importing Playwright. An out-of-scope host is refused with **exit code 3**, browser installed
or not. Widen `scope.allow` only when the authorization actually widened.

## Rule 2 — evidence, every time

Every action writes into `evidence/`:
- `<id>.json` — a structured record: navigation status, session used, verdict, exec markers.
- `<id>.png` — a full-page screenshot (visual, human-verifiable proof).
- `<id>.dom.html` — the post-JavaScript DOM.

Cite the artifact in the finding's `validation.evidence_file`, exactly as with `capture.py`.

## Rule 3 — execution is the proof, not reflection

This is the discipline that separates a real DOM-XSS finding from a false one, and it is
enforced mechanically. Before any page script runs, `browser.py` installs instrumentation
that hooks `alert`/`confirm`/`prompt`, captures `console`/`pageerror`/native `dialog` events,
and exposes a **benign** marker, `window.__vapt_xss__('tag')`, that a proof payload calls to
record that it executed. Nothing in the instrumentation is destructive — you are proving
execution, not causing damage.

The `domxss` action then returns one of three verdicts:

| Verdict | Meaning | Exit |
|---|---|---|
| **EXECUTED** | the payload's script actually ran in the browser — finding-grade proof | 0 |
| **REFLECTED-ONLY** | the payload string is in the DOM but did not execute — **not a finding** | 1 |
| **NOT-REFLECTED** | the payload is absent from the rendered DOM | 1 |

"A payload reflecting is not a finding" is the skill's standing rule for XSS. Here it is a
machine verdict: REFLECTED-ONLY never becomes a report entry on its own.

## Actions

```bash
# Visual evidence + post-JS DOM
python scripts/browser.py shot --id INFO-01-home 'https://target/'

# Runtime surface (one page): links, forms, and the fetch/XHR endpoints the bundle called
python scripts/browser.py render --id RECON-spa 'https://target/app' --jar evidence/jar

# Whole reachable surface: scope-bounded authenticated crawl (GET-only, never submits forms)
python scripts/browser.py crawl --id RECON-crawl 'https://target/' \
    --jar evidence/jar --max-pages 40 --max-depth 3

# DOM-XSS: does the payload EXECUTE, or merely reflect?
python scripts/browser.py domxss --id HIGH-03-domxss \
    'https://target/search#q=<img src=x onerror=window.__vapt_xss__(%27x%27)>CANARY' \
    --inject CANARY

# Clickjacking: does a real browser render the target framed? (inspect the .png)
python scripts/browser.py frame --id MED-07-clickjack 'https://target/account'
```

Use a unique string as `--inject` and include it in the payload, so the tool can distinguish
"present in the DOM" (reflection) from "ran" (execution).

**`crawl` is surface mapping, not testing.** It walks only in-scope links, records
out-of-scope links without visiting them (feed those to the third-party reconciliation, see
`recon-methodology.md`), skips logout-like links so an authenticated session survives, and
enumerates every form with its field names **without submitting any** — form submission is a
test you drive deliberately, never a side effect of mapping. Its `<id>.json` is the runtime
counterpart to `recon.sh`'s static route harvest: the endpoint table, but of what the app
*actually reached* while running. Like all recon output it is raw intel, never a finding.

## Authenticated DOM testing

`browser.py` reads the LWP cookie jar `login.py` writes (`evidence/jar` by default) and loads
those cookies into the browser context, so DOM testing runs *as the authenticated user*.
Establish the session with `login.py` first, then point `browser.py` at the same `--jar`.

## How this puts us ahead of an autonomous scanner

A scanner that drives a browser auto-validates its own finding and then trusts itself. This
skill does not. `browser.py --clean` runs in a **fresh browser context with the jar ignored** —
which is exactly how `vapt-verifier` reproduces a candidate from a genuinely fresh session, and
how `vapt-adversary` tries to disprove it. The automation gives us the same client-side reach a
scanner has; the verification gate is what a scanner does not have. Run the discovery pass with
the session, then re-run the survivor with `--clean` before it is allowed near the report.

See also: `methodology.md` Phase 09 (Input Validation — DOM XSS), `payloads.md` (XSS context
table), `validation-protocol.md` (the reproduction gate), and the `vapt-verifier` /
`vapt-adversary` agent briefs.
