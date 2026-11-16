# Verification Protocol — Phase 13

**Purpose:** guarantee that every finding in the report is real, reproducible, and exploitable. A finding that cannot be reproduced by the client's own engineer is worse than no finding — it destroys report credibility.

Nothing enters `findings.json` until it passes this gate.

---

## THE NINE GATES

Every candidate must clear **all nine**. Record the result of each in the finding's `validation` object.

### Gate 1 — Reproduction
- Reproduced **at least twice**, independently.
- **At least one reproduction from a completely fresh session**: new token, new cookie jar, new client instance, cleared cache. This kills the "it only worked because of leftover state" class of false positive.
- **For every Critical and High, one of those reproductions must be performed by a different
  party** — `vapt-verifier`, not you. The same tester running the same command twice is
  repetition, not independence: same client, same jar, same environment assumptions, same blind
  spot. The verifier starts cold, executes only the recorded PoC and its control, and records
  `REPRODUCED` / `NOT-REPRODUCED` / `PARTIAL` / `BLOCKED` in STATE.md's `REPRODUCTION` section.
  A Critical or High reaching the report with no `REPRODUCTION` line has not cleared this gate,
  and a `NOT-REPRODUCED` one does not ship until the divergence is explained.
- Record `validation.reproductions` (integer) and `validation.fresh_session: true`.
- If it reproduces only once, or only from the original session, the verdict is **Potential**, not Confirmed.

### Gate 2 — Determinism
- Same input → same vulnerable behaviour, every time.
- For timing-based or race-based findings, determinism means *statistically reliable*: state the success rate you observed (e.g. "coupon applied twice in 7 of 10 bursts").
- Intermittent behaviour with no reliable trigger → **Potential**.
- Record `validation.deterministic` and, where relevant, `validation.success_rate`.

### Gate 3 — Control test (negative control)
The single most important gate. You must run a test that proves the observed behaviour is a **defect**, not the application working as designed.

| Finding type | Required control |
|---|---|
| IDOR / BOLA | Show the object belongs to another principal **and** that the sanctioned path denies access (or that no UI path exposes it to this actor) |
| Missing auth | Show a comparable endpoint on the same host **does** enforce auth (proves auth exists and this route escaped it), or show the response contains data the actor is not entitled to |
| Auth bypass | Show the normal path rejects the same request without the bypass element |
| **Passwordless / weak login** | Submit a **never-registered username**. If it authenticates too, the defect is not "no password for real users" — it is **arbitrary identity forgery**, which is materially worse and changes the finding's title, impact, and CVSS. Always run this before writing the finding up. |
| Injection | Show benign input produces behaviour X and payload produces behaviour Y, with a third "control payload" that should *not* trigger |
| Time-based blind | Alternate control and payload requests ≥3× each; report both medians |
| XSS | Show execution (alert/DOM mutation/callback), plus the response's `Content-Type` and any CSP |
| CORS | Show the reflected origin **and** `Access-Control-Allow-Credentials: true`, plus that the endpoint returns sensitive data |
| Rate limiting | Show N requests succeeding where a limit should exist, and name the security-relevant action being unbounded |
| Business logic | State the app's own intended flow (from UI/docs) and show the violation |
| Session not revoked | Capture token → perform revocation action (logout / password change) → replay the same token successfully |

Record `validation.control_test` describing exactly what you ran and observed.

### Gate 4 — Trust boundary named
Write one sentence: *"This crosses the boundary between \_\_\_ and \_\_\_."*
If you cannot name a boundary, it is not a vulnerability — it is an observation.

"The response differs" is not a boundary. "An unauthenticated caller reads a different tenant's PII" is.

Record `validation.trust_boundary`.

### Gate 5 — Impact proven or bounded
Either you demonstrated the impact, or you can derive it precisely from evidence you actually hold.

- **Proven:** you performed the impactful action safely on a test account. → status `Confirmed exploited`.
- **Bounded:** you proved the primitive (e.g. arbitrary `userId` accepted, returns full PII record) and reason to impact without executing it at scale. → status `Confirmed`.
- **Speculative:** you think it might lead somewhere. → **Potential**, hedged language only.

Never write "attacker can take over all accounts" unless you either did it on test accounts or proved every link of the chain.

### Gate 5a — Every reachability claim is tested, or labelled untested

The moment a finding says the disclosed thing is *useful against X* — "is a credential for X",
"enables an attack on X", "would let an attacker reach X" — **X's reachability has become part
of the finding**. Either probe X and record the result, or write plainly that X was not tested.

*This gate exists because an engagement wrote "this is a credential half for the hosting
control panel, SFTP and SSH" into a Medium finding and never checked whether any of the three
were reachable. All three were. It was a High, and the check was one command.*

Grep your own draft for: `would be useful`, `is a credential for`, `enables`, `could allow
access to`, `an attacker could then`. Each hit is an untested hypothesis wearing a finding's
clothes until you have evidence behind it.

Two honest outcomes, both acceptable:
- **Tested** → the evidence goes in, and the severity reflects what you actually found.
- **Not tested** → say so in `impact_bullets` and `risk_rationale`, and score the finding
  without the untested leg. Do not let a reader infer reach you never demonstrated.

### Gate 5b — A component finding states its reachability on THIS target

"Version X is installed and version X is vulnerable" is a bill-of-materials fact. It is not
yet a finding about this target. Before promotion, answer what the issue actually needs and
test that:

- **needs an account** — is registration open? is the login reachable?
- **needs a feature** — is it enabled? (comments, XML-RPC, uploads, a specific form)
- **needs a path** — is that endpoint gated, or reachable?

Whatever you find goes in the finding, **including when the answer helps the client**. On one
engagement four unauthenticated core issues applied; two were comment-based, and two requests
proved comments were closed and login-gated. That compensating control was worth as much to
the client as the finding.

If the advisory does not publish the vector, test the documented entry points for that class
and record reachability as **undetermined** — never as exploitable, never as safe.

*This gate exists because a component review otherwise produces a page of advisory titles with
no statement about whether any of them applies here: alarming, and informing nothing.*

### Gate 6 — False-positive killers cleared
Run the applicable checklist below. Record `validation.fp_checks` as a list of what you ruled out.

### Gate 7 — Evidence captured and sanitized
- Exact request (method, path, headers that matter, body) and exact response (status, relevant headers, body excerpt).
- Stored in `evidence/<finding-id>.md` or `evidence/<finding-id>.http` (`.http` preferred for
  Critical/High — it is the raw capture from `capture.py`, not a narrative write-up).
- **Sanitized**: no full credentials, no full tokens (`eyJ...REDACTED`), no API keys, no real customer PII beyond a masked field proving exposure, no unrelated records.
- Sufficient for a third party to reproduce without contacting you.
- **The evidence file must contain the exact string the finding claims** — the Set-Cookie line,
  the reflected payload, the differential response bytes, the leaked path. An evidence file
  that merely *exists* is not evidence; it must *contain* the observation. Grep the cited file
  for the finding's distinctive claim before promoting. A `Confirmed` finding whose evidence
  file does not contain its central assertion is the most dangerous false positive — it passed
  every gate except the one nobody ran.

**Evidence enforcement for Critical/High findings:**
- A Critical or High finding with `evidence_file: "N/A"` or pointing to a narrative `.md`
  instead of a `.http` capture is a **BLOCKING** validation failure. The narrative describes
  what you saw; the `.http` file proves it. Without the raw transcript, the verifier cannot
  reproduce, the adversary cannot challenge, and the client cannot verify.
- Exception: temporal findings where the original state is no longer reproducible. In this
  case, the "before" evidence may be narrative (recorded from memory), but the "after" capture
  (showing current state) MUST be a `.http` file. Document the exception explicitly.

### Gate 7b — Temporal finding integrity
When an endpoint changes state mid-assessment (was 200 now 401, or was unprotected now fixed):
- Both states MUST have their own evidence files: `evidence/<ID>-before.http` and
  `evidence/<ID>-post-change.http`.
- The finding MUST carry structured temporal fields:
  `state_before: { status, captured_at, evidence_file }` and
  `state_after: { status, captured_at, evidence_file }`.
- Status codes in the finding text MUST match the evidence files exactly. "Says 404 but
  evidence shows 401" is a factual error that damages the entire report's credibility.
- Mark the finding's remediation status as `Partially Fixed` or `Remediated During Assessment`
  with both timestamps visible.
- **Validation check:** grep the cited evidence files for the claimed status codes before
  promoting. A mismatch is a BLOCKING error.

### Gate 8 — Root cause identified
Not the symptom. "The endpoint returns other users' data" is a symptom. "Authorization is applied per-route rather than by default-deny middleware, and this route was added without the decorator" is a root cause.

Root cause drives remediation quality and reveals whether other endpoints share the defect — **always check whether the root cause affects siblings**, and say so in `affected_scope`.

### Gate 9 — Retest criteria written
A precise, testable statement of what "fixed" means. The client's engineer should be able to run it.

Good: *"`POST /apis/auth/changePasswordNew` returns 401 without a valid, unexpired, single-use reset token bound to the target account; the previously captured PoC request returns 401; and a reset performed through the sanctioned flow invalidates all existing JWTs for that user."*

Bad: *"Password reset should be secure."*

---

<a id="framework-dispatch-order"></a>
## FP KILLER — a status-code differential is only an oracle if you know the dispatch order

Two sibling endpoints returning different status codes *feels* like a clean A/B test. It is
one of the most reliable ways to manufacture a false High.

**WordPress REST, specifically.** An unauthenticated request returning
`400 rest_missing_callback_param` does **NOT** mean the permission check passed. In
`wp-includes/rest-api/class-wp-rest-server.php`, `dispatch()` calls
`WP_REST_Request::has_valid_params()` — which is what emits that error — and only afterwards
calls `respond_to_request()`, which is where `permission_callback` is invoked.
`respond_to_request()` also short-circuits on an existing `WP_Error`, so when validation fails
the permission callback **never executes at all**.

```
dispatch()            ->  has_valid_params()     ->  400 rest_missing_callback_param
respond_to_request()  ->  permission_callback()  ->  401 rest_forbidden
                          ^ runs SECOND
```

**To test authorization on a WordPress REST route, supply every required argument** so that
validation passes and the callback actually runs. Only the status returned *then* is evidence.

*This is written from a live miss: an engagement raised a High-severity missing-authorization
finding against a fully patched plugin on exactly this reasoning. It was disproved by supplying
the three required args — the route returned 401 — and by reading the plugin source, which
carried `current_user_can('manage_options')` on every route in the group.*

**The general rule.** Before using any status-code differential as an authorization oracle,
establish the framework's dispatch order from its source. Ask: *does this framework validate
input before or after it authorises?* Django REST, Laravel, Rails, ASP.NET and Express
middleware chains all order these differently, and some are configurable per route. An oracle
whose ordering assumption is unverified is not a control test — it is a guess with a status
code attached.

**Side benefit.** When a route group *does* share a permission callback, a route with required
arguments is the safest probe available: it lets you observe the gate without executing a
state-changing handler. Just confirm the ordering first, or the probe tells you nothing.

---

<a id="correction-sweep"></a>
## CORRECTION SWEEP — a withdrawn claim survives in the narrative fields

When a claim is **withdrawn, downgraded or hedged**, correcting the obvious fields is not
enough. The fields that carry the *verdict* are not the fields a client *reads aloud*.

*From a live engagement: a claim that a disclosed path segment "is the cPanel, FTP and SSH
login" was withdrawn as untested and corrected in seven fields — description, impact_bullets,
risk_rationale, counter_argument, executive_summary, limitations and remediation. It survived
in `attack_scenario` ("against that known-valid username") and in three kill-chain fields
("Attacker now holds a confirmed username rather than a guess"). The report simultaneously
said the inference was untested and that the attacker held a confirmed username. An adversary
review and two pipeline checkpoints all passed over it, because each was checking the fields
that carry the verdict.*

**On every correction, grep the whole engagement file for the claim's distinctive noun phrases**
and fix every hit. These are the fields that are routinely missed:

```
attack_scenario                      <- the single most-missed field
attack_chains[].steps[].label
attack_chains[].steps[].detail[]
attack_chains[].steps[].transition
attack_chains[].result
executive_summary.key_points[]
executive_summary.posture
risk_assessment.narrative
risk_assessment.factors[].note
positive_findings[].detail
phase_log[].note
functional_coverage[].note
```

`validate_findings.py` cannot catch this — it is narrative consistency, not structure. Nor can
an agent that was asked to review verdicts. It needs a deliberate sweep, and it takes one grep.

**A quoted instance is legitimate.** Text that *names the old wording in order to record the
correction* — "an earlier draft claimed X; this has been withdrawn" — should stay. Check the
framing, not just the string.

---

<a id="fp-killers"></a>
## THE OTHER FAILURE — giving up too early

The gates below stop you reporting something that is not there. They have a twin failure that
no gate catches: **calling a class clean because the first payload was blocked.**

> A class is `Not Vulnerable` when the underlying behaviour is absent — **not** when a filter
> answered 403. Work the relevant set in `references/bypass-techniques.md` first.

Before writing `Not Vulnerable` for any injection, traversal, XSS, auth-bypass or SSRF class,
establish **where** the block happened:

- **Edge / WAF** — generic block page, fast, identical across paths, no application template.
  The application behind it is **untested**. Record `Blocked at edge — application untested`.
  That is an assurance gap the client must be told about, not a clean result.
- **Application validation** — the app's own error. Work the bypass set; the sink may still be
  reachable.
- **Safe sink** — the payload arrives intact and simply does nothing. *This* is the real
  negative, and it belongs in positive findings with the control named.

A "Not Vulnerable" that has never distinguished these three is a guess wearing a verdict's
clothes.

---


### "Third-party integration: Tested" is rejected unless the hosts are named

A coverage row reading *Tested — vendor-hosted, observed to be referenced* asserts coverage and
delivers none. Before that row can say Tested it must name the host, state what data flows to
it, and state the client-side containment (SRI on the tag, CSP on the page). If the host is out
of scope, the row says **Out of Scope** with the reason — never Tested.

*An engagement shipped that exact sentence. The workflow behind it was the target's primary
business function, running on a vendor platform, with neither containment control present.*
See `references/recon-methodology.md#third-party-reconciliation`.

## FALSE-POSITIVE KILLERS

Never report a vulnerability merely because a scanner flagged it, a header is missing, a parameter reflects input, a version looks old, an endpoint exists, a cookie lacks an attribute, a port is open, or a technology was fingerprinted. Determine **actual security impact**.

### Reflection ≠ XSS
Rule out before reporting:
- Is the response `Content-Type` actually `text/html`? (JSON/plain text echo is not XSS)
- Is `X-Content-Type-Options: nosniff` set?
- Is the payload HTML-encoded, attribute-encoded, or JS-string-escaped in the output?
- Does a CSP block inline execution? Test with a CSP-compatible vector before dismissing *or* before claiming.
- Did you observe **actual execution** (dialog, DOM change, out-of-band callback) — not just presence in the body?
- Is the sink a DOM sink reached by attacker-controllable source?

### Missing security header ≠ vulnerability
A missing `X-Frame-Options` is only a finding if a **clickjacking-sensitive action exists** (state-changing, one-click, no confirmation). A missing CSP is Hardening unless you also have an XSS. Report headers as **Hardening / Informational** with the pairing explained, or elevate only with a demonstrated exploit path.

### Old version banner ≠ vulnerable
Establish reachability, applicability, configuration, and realistic exploitability (Phase 04's four tests). Distro backports frequently patch a "vulnerable" banner version. If you cannot verify, report as *Informational — version disclosure*, not as the CVE.

**Read this as "a banner is not sufficient", not as "do not look CVEs up".** The opposite error is just as real and is harder to notice, because it produces a clean report: an engagement that enumerated every component version precisely, verified the patch gap against the vendor API, passed every gate — and never consulted a vulnerability database, so it missed an unauthenticated code-execution issue in an active plugin that had been patched 18 days earlier. Do the lookup (`references/platform-playbooks.md#component-version-review`), then apply this killer to what it returns.

### Error message ≠ information disclosure finding
A generic 500 is not a finding. A **stack trace with file paths, framework versions, internal hostnames, or SQL fragments** is a Low/Informational finding. A SQL error that reveals injectability is part of the injection finding, not a separate one.

### Different response ≠ enumeration
For user enumeration, you must show a **consistent, distinguishable** signal (body, status, redirect, or timing with medians across ≥10 samples each) between existing and non-existing identities. Test with at least 2 known-existing and 2 known-non-existing values.

### Slow response ≠ time-based injection
Network jitter is real. Require alternating control/payload requests, ≥3 each, with a clear separation between medians (payload delay should approximate your requested delay, e.g. ~5s for `SLEEP(5)`), and a second delay value to confirm the delay *tracks your input*.

### Cached response ≠ live vulnerability
Add a cache-buster; check `Age`, `X-Cache`, `CF-Cache-Status`. A CDN-cached page showing another user's data *is* a finding (cache poisoning / caching of personalised content) — but you must prove the cache is the mechanism, not your own session.

### WAF block page ≠ endpoint behaviour
A 403 from the WAF is not the application's authorization. Distinguish WAF responses (generic block page, ray ID, different `Server`) from app responses.

### Accepted-but-ignored ≠ vulnerability
Mass-assignment probes that are **silently stripped** are a *positive* control, not a finding. Always verify the injected field actually persisted (re-read the object) before claiming mass assignment.

### 200 OK ≠ success
Many APIs return 200 with `{"error":true}`. Read the body. Conversely, a 500 on a malformed request is a robustness issue, not automatically an injection.

### Establish the empty-response baseline before claiming ANY data retrieval
The highest-value check in this list. Before reporting that you retrieved object X, request an
identifier that **cannot exist** (`999999`, a random UUID) and compare byte-for-byte.

```
target id      -> 200, 401 bytes
nonexistent id -> 200, 401 bytes   <-- identical: you retrieved NOTHING
other id       -> 200, 4351 bytes  <-- different: this one is real data
```

Endpoints routinely answer `200` with a header-only CSV, an empty `{"items":[]}`, or a
skeleton document for identifiers that do not resolve. Without the baseline, that empty
response is indistinguishable from a successful exfiltration, and "I received HTTP 200 with a
body" becomes a false data-breach claim in a client report.

Do the same for **enumeration** findings: if ids 1, 2, 53 and 54 all return byte-identical
responses, you have found a stub handler, not an IDOR.

Record the baseline in the finding's `control_test`. Where a legitimate object genuinely holds
no rows, say so explicitly rather than quietly counting it as a successful retrieval.

### Integrity token present ≠ integrity token enforced
A `cs=`, `hmac=`, `sig=` or similar parameter on a URL proves only that the developer emitted
one. Prove enforcement by testing three cases:

| Request | Expected if enforced |
|---|---|
| Correct object + its own token | Accepted |
| **Different object + the first object's token** | Rejected |
| Object with the token parameter removed entirely | Rejected |

If case 2 or 3 succeeds, the token is decorative and the endpoint is unprotected. If both are
rejected, record it as a **positive finding** — and if a sibling endpoint on the same page
carries no token at all, that inconsistency is itself the finding.

### Redirect ≠ open redirect
Confirm the destination is fully attacker-controlled to an external origin, and that it is reachable without authentication or with a plausible pretext. Same-origin redirects and allowlisted destinations are not findings.

### Self-XSS / self-IDOR
If the only victim is the attacker's own account with no delivery vector, it is Informational unless chained (e.g. with CSRF or a stored context).

### Dev/staging host
Only a finding if it is (a) publicly reachable, (b) in scope, and (c) presents real risk — weaker controls, real data, or shared credentials with production. State which.

---

## SELF-ADVERSARIAL PASS (required for Critical and High)

Before promoting, write the strongest possible argument that this is **not** a vulnerability:

- Is it a documented, intended feature?
- Is the "exposed" data actually public?
- Does it require a privilege the attacker cannot realistically obtain?
- Is it already mitigated by a control I haven't tested (WAF rule, edge auth, network ACL, MFA on the sensitive action)?
- Am I authenticated in a way I forgot about (browser session, cached cookie, proxy header)?
- Is the response a decoy/honeypot or a generic success that didn't actually do anything? **Verify state changed** — re-read the object, re-login with the new password, re-fetch the record.
- Could my own test setup explain this (shared account, leftover token, DNS pointing elsewhere)?

Only promote if the counter-argument fails against evidence you actually hold. Record it in `validation.counter_argument` along with why it fails.

**"Verify state changed" is the highest-value check.** A password-reset endpoint returning `{"success":true}` proves nothing. Logging in with the new password proves everything.

---

## VERDICT CLASSIFICATION

| Verdict | Criteria | Report placement |
|---|---|---|
| **Confirmed exploited** | All 9 gates + impact demonstrated end-to-end on authorized/test accounts | Detailed Findings, with exploit banner |
| **Confirmed** | All 9 gates + impact precisely bounded from held evidence | Detailed Findings |
| **Potential** | Behaviour observed, one or more gates unmet | Appendix — Unconfirmed Observations, with the standard caveat line |
| **Informational** | Real observation, no exploitable impact | Observations section |
| **Hardening** | Defence-in-depth improvement | Remediation roadmap (P3), not the vulnerability summary |
| **Not vulnerable** | Tested, control behaved correctly | Coverage table + Positive Findings |

Only `Confirmed exploited` and `Confirmed` appear in the **Vulnerability Summary** and drive the severity counts.

Standard caveat line for Potential findings, used verbatim:
> Potential issue identified; manual validation could not conclusively confirm exploitability.

---

## RETEST WORKFLOW

When the client returns for a retest:

1. Re-run the exact PoC from each finding's `poc` field, unchanged.
2. Evaluate against the finding's `retest_criteria`, not against a general impression.
3. Check for **regression by variant** — the root cause may have been patched on the reported endpoint only. Re-test the siblings listed in `affected_scope`.
4. Set `status` to `Fixed` / `Partially Fixed` / `Open` / `Risk Accepted`, add `retest_date` and `retest_notes`.
5. Rebuild the report — the builder renders retest status in the summary table.

---

<a id="completion-criteria"></a>
## COMPLETION CRITERIA

The assessment is not complete because nothing obvious was found. Every area below must have a recorded decision in `findings.json` → `functional_coverage[]` or `phase_log[]`:

- [ ] Attack surface enumerated (public / auth / privileged / admin / API / file / integration)
- [ ] **Host estate enumerated** — Certificate Transparency **and** a resolver hostname sweep,
      with a wildcard control (three random names must return NXDOMAIN). CT alone sees only
      names that were issued a certificate. Record hosts *found* as well as hosts *tested*;
      the gap between them is where the report's assurance ends, and the reader is entitled
      to see it.
- [ ] **Network service exposure assessed** — control panels, databases, file transfer, mail
      and orchestration ports, with a port you expect closed as the control. If there is no
      network artifact in `intel/`, the honest decision is *Not Tested*, never *Not
      Vulnerable*. On shared or cPanel hosting the control plane — not the CMS — owns the web
      root, the database and the mail.
- [ ] **Control-plane correlation performed** — if any panel is reachable, was the application
      checked for a disclosed account name (`/home/<account>/` in any error)? Disclosure plus a
      reachable panel is a materially more serious finding than either half alone.
- [ ] **Origin vs edge established** — is the target CDN-fronted? If so, everything tested was
      filtered by the edge, and that must be stated rather than implied. The CDN is never
      reported as mitigation. Any origin IP reached was confirmed client-owned first.
- [ ] **Route inventory extracted from the JS bundle** — mandatory for any SPA or JS-framework
      application. Record the count of routes found in the bundle versus the count visible in
      the rendered HTML. If you did not harvest and grep the chunks, Phase 03 is incomplete and
      every "Not Vulnerable" verdict downstream is unsupported, because you did not test the
      surface you never found.
- [ ] **Every discovered endpoint probed with OPTIONS** to establish its real method surface —
      a 405 to GET means the endpoint exists and takes another verb
- [ ] **Sibling endpoints enumerated** — on finding `/api/x`, enumerate `/api/x/*` from the
      bundle rather than assuming `/api/x` stands alone
- [ ] **Primary business workflow exercised end to end** (booking, checkout, enrolment,
      application, transfer — whatever the product actually does). Testing the login and the
      marketing pages is not testing the application. If the workflow was not exercised,
      business-logic coverage is zero and must be reported as such.
- [ ] Authentication
- [ ] Session management
- [ ] Authorization & access control (incl. multi-tenant isolation)
- [ ] Input validation (all injection classes applicable to the stack)
- [ ] Business logic
- [ ] Data protection (transport, storage, responses, cache, errors)
- [ ] API security (REST/GraphQL/WS as applicable)
- [ ] Security configuration
- [ ] Error handling
- [ ] Information disclosure
- [ ] File handling / upload
- [ ] Client-side security (DOM, storage, postMessage, third-party scripts)
- [ ] Third-party integrations
- [ ] Rate limiting & anti-automation
- [ ] Sensitive workflows (payment, provisioning, deletion, signing)
- [ ] Role separation (role matrix executed)
- [ ] Attack chains evaluated
- [ ] Positive findings recorded (controls that work — these belong in the report)

For each: `Tested` · `Not Vulnerable` · `Finding Identified` · `Not Applicable` · `Blocked / Requires Access` · `Out of Scope`.

Never silently skip. "Not tested — credentials for the Manager role were not provided" is a legitimate, professional entry. Omitting it is not.
