# Skill Improvement Proposals

Written by `vapt-auditor` (post-engagement) and `vapt-researcher` (continuous).
**Nothing here is applied automatically.** A human reviews, then merges into the skill and
records the change in `CHANGELOG.md`.

## Why proposals rather than direct edits

A skill that edits itself can degrade silently. One bad proposal merged unreviewed corrupts
every future engagement, and the failure is invisible — the skill still runs, it just stops
finding things. Review is the control.

## Reviewing a proposal

1. Does the evidence actually support the gap? (Audit proposals must cite this engagement;
   research proposals must cite a primary source.)
2. Read **Risk of this change** honestly. Most proposals lengthen the skill, and length costs
   load time and operator attention during a live engagement.
3. Would a tester following the current skill genuinely miss this? If they would already catch
   it, reject.
4. Is it proportionate? A technique that applies to one framework in one configuration is a
   footnote, not a section.

On merge: set `**Status:** MERGED <date>` and add a `CHANGELOG.md` line.
On reject: set `**Status:** REJECTED <date> — <reason>`. Keep it; rejected proposals stop the
same item being re-raised every cycle.

---

<!-- proposals are appended below -->

## [AUDIT-20260821-1] Summary sections go stale when findings are added in a later pass — validator does not enforce finding-ID referential integrity

**Severity:** Critical
  (a wrong/misleading client deliverable: the executive summary omits the single
  highest-rated finding and cites a finding ID that does not exist)
**Source:** Address Hotels VAPT — the deep-discovery findings (HIGH-002, LOW-002) were
bolted onto `findings.json` by an ad-hoc script (`patch2.py`, "Add the findings from the
complete-discovery pass") that updated `findings[]`, `functional_coverage`, `phase_log`
and `disclosure` but never touched `executive_summary`, `timeline`, or `risk_assessment`.
The report was then rebuilt and delivered with a stale summary.
**Gap:** Nothing regenerates the hand-authored summary blocks after late findings are
added, and `validate_findings.py` cross-checks finding IDs only for `attack_chains` and
`chains_with` (lines 238-254, 358-363) — never for `executive_summary.at_a_glance`,
`timeline`, `risk_assessment`, `remediation`, or `functional_coverage`. So a phantom ID
and a missing High both pass the gate.
**Evidence:**
- `executive_summary.at_a_glance` lists HIGH-001, MEDIUM-001, MEDIUM-002, **LOW-001**.
  There is no LOW-001 finding — the real lows are LOW-002 and LOW-003. The plaintext-
  redirect finding was renumbered LOW-001→LOW-003 in `findings[]` but every reference to
  it (`at_a_glance`, `risk_assessment`, `functional_coverage` note, `remediation` P2) still
  says LOW-001. Confirmed: "LOW-001" is a phantom reference in 4 top-level sections.
- **HIGH-002** (CVSS 7.5, `status: "Confirmed exploited"`, the highest-scored and only
  fully-exploited finding — the unauthenticated discount-code oracle) is **absent from
  `at_a_glance`, the `narrative`, the `timeline`, and every `risk_assessment` tier.** It
  appears only in the detailed-findings array. The delivered report (`report/…-001.html`
  line 460, "Findings at a Glance") therefore shows one High to an executive reader while
  the severity gauge the builder derives from `findings[]` shows two.
- `validate_findings.py` returned `PASSED` / 0 blocking on this file.
**Proposed change:** `scripts/validate_findings.py` — add a `check_references(data, rep)`
called from `main()` after `check_coverage`:
- Build `finding_ids` (already available at line 350). Regex `(?:CRITICAL|HIGH|MEDIUM|LOW)-\d{3}`
  over the JSON of `executive_summary`, `timeline`, `risk_assessment`, `remediation`, and
  `functional_coverage`. Any ID matched there but absent from `finding_ids` is a **BLOCKING**
  error ("references finding 'LOW-001' which does not exist — a renumber left a dangling
  reference").
- For each finding with severity in {critical, high}, if its ID is not present in
  `executive_summary.at_a_glance[].id`, emit a **WARNING** ("HIGH-002 is not in
  at_a_glance — every High/Critical should appear in the executive highlights").
Also `SKILL.md` Playbook step 28: append one line — *"If any finding was added, removed or
renumbered after the executive summary was first drafted, regenerate `at_a_glance`,
`narrative`, `timeline` and the risk tiers from the final finding set. The summary is
written last, never first."*
Optionally (stronger, lower editorial control): have `build_report.py` **derive** the
at-a-glance list from `findings[]` (top items by severity) instead of reading a hand-
authored field, so it cannot desync — at the cost of the curated one-line wording the
current field allows.
**Risk of this change:** `at_a_glance` may legitimately be a curated subset on a large
engagement, so "High missing from at_a_glance" must stay a WARNING, not blocking — only the
phantom-ID check is unambiguous enough to block. Deriving at_a_glance in the builder would
remove editorial nuance some testers want. Adds ~30 lines to the validator and a small
amount of run time. Net: high value, low downside if the missing-High half stays a warning.
**Status:** MERGED 2026-08-21 - see CHANGELOG.

## [AUDIT-20260821-2] Step 11 endpoint-inventory gate is advisory only — no artifact was produced, yet the engagement reached a clean report

**Severity:** High
**Source:** Address Hotels VAPT — the endpoints behind the top finding (HIGH-002,
`/api/booking/validate-code`) were discovered only on a second, user-prompted JS-harvest
pass (17:58, after the first report was already built at ~17:32).
**Gap:** `SKILL.md` step 11 says *"Record the endpoint table in `intel/phase-03-endpoints.md`.
Gate: do not proceed until this table exists."* — but nothing verifies it. There is no
enforcement, so an incomplete endpoint inventory silently invalidates every downstream
"Not Vulnerable" / "Not Applicable" API decision. The recently-added step 6 (multi-page
harvest) and methodology line 119 ("repeat per major page — chunks differ") close the
*guidance* gap; the *enforcement* gap remains.
**Evidence:** `intel/` contains scattered harvest files (`chunks.txt`, `chunks-all.txt`,
`js-all.txt`, `mbjs.txt`) but **no `phase-03-endpoints.md` and no `phase-03-js-endpoints.md`**
— neither the operator-authored table nor `recon.sh`'s own output. The consolidated endpoint
inventory the gate demands was never created, and the report built and passed anyway. The
22-chunk landing-page harvest missed 7 route chunks (incl. validate-code, hotels, calendar-
prices, manage-booking) that the 29-chunk 11-page harvest found.
**Proposed change:** Pick the lightest option that adds a real backstop:
- Preferred (no filesystem coupling): require a machine-readable count in `findings.json` —
  `coverage.endpoints_enumerated` (int) — and have `validate_findings.py` **warn** if it is
  absent or zero, with text tying it to step 11. This forces the operator to have counted the
  surface and makes the number auditable.
- Or: give `validate_findings.py` an optional `--engagement-dir` and **warn** if
  `intel/phase-03-endpoints.md` is missing.
Either way, add a sentence to `SKILL.md` step 11 that the endpoint count must be echoed into
`coverage` so the gate is visible in the deliverable.
**Risk of this change:** Filesystem coupling (option 2) makes the validator less portable and
can nag on genuinely tiny targets; an operator can fabricate a number to silence option 1.
Keep it a WARNING, not blocking, so it prompts rather than obstructs. Marginal added length.
**Status:** MERGED 2026-09-09 - validate_findings.py now warns when coverage.endpoints_enumerated is absent or zero. Took the preferred (no filesystem coupling) option.

## [AUDIT-20260821-3] `recon.sh` harvests JS chunks from the landing page only; SPA route-differentiated chunks needed a hand-rolled multi-page harvest that the first pass skipped

**Severity:** Medium
**Source:** Address Hotels VAPT — the highest finding (HIGH-002) and a Low (LOW-002) came
entirely from route chunks that the landing page never loads.
**Gap:** `scripts/recon.sh` (JS harvest, lines 279-317) fetches chunks from the single page
it downloads and writes `phase-03-js-endpoints.md`; it never crawls sibling pages. The tool's
own secret-scan comment warns about *authenticated vs unauthenticated* bundle size but not
about *route-to-route* chunk differences. The multi-page harvest is left entirely to manual
step 6 — and manual step 6 was the exact thing that got skipped on the first pass.
**Evidence:** Landing page = 22 chunks; 11-page harvest = 29 unique chunks (recorded in the
phase-03 phase_log note). The 7-chunk delta contained `/api/booking/validate-code`,
`/api/booking/hotels`, `/api/booking/calendar-prices`, `/api/booking/maintenance`,
`/api/manage-booking`, `/api/ube-tier-benefits`. The operator produced this by hand
(`chunks.txt`→`chunks-all.txt`, `mb.html`, `js-all.txt`); `recon.sh`'s own output file is
absent from `intel/`, i.e. the shipped harvest did not fit and was bypassed.
**Proposed change:** `scripts/recon.sh` — accept an optional page-list file argument (one path
per line) and, when given, fetch each page, union their chunk sets, and report **per-page
chunk counts plus the new-chunk delta** at the bottom of `phase-03-js-endpoints.md`
("page /en/manage-booking introduced 4 chunks not seen on / …"). Absent the argument, also
auto-add a small default set of common workflow paths (`/`, `/search`, `/booking`,
`/manage-booking`, `/account`) that 404 harmlessly when they do not exist. Cap total pages
(e.g. 15) to bound traffic.
**Risk of this change:** Crawling adds time and traffic to what is meant to be a fast
collection pass, and on a huge sitemap could pull noise; the page cap and opt-in argument
contain that. The default workflow-path guesses may 404 on many targets (cheap, but adds log
lines). Does not apply to non-SPA targets, where it is wasted effort — hence keep the
multi-page union behind the page-list arg and only guess a tiny default set.
**Status:** MERGED 2026-09-09 - recon.sh JS harvest is now multi-page (page-list arg $3, else sitemap, else a default set, capped at 15) and reports the per-page chunk delta. Also added a require_output assertion so a 0-byte harvest is announced instead of passing silently.

## [AUDIT-20260821-4] No mechanical flag when a two-account matrix is owed; the credential-strategy record sentence was omitted despite two same-role accounts

**Severity:** Medium
**Source:** Address Hotels VAPT — two member accounts (9738318735, 2036996461) were supplied,
but the horizontal-authorization matrix was run only on day two (Aug 21 09:5x), ~16 hours
after the first pass and after the first report build.
**Gap:** `credential-strategy.md` (merged from this engagement) now says the two-account matrix
is "mandatory, not optional" and step 17 orders it in phase 08 — the *guidance* gap is closed.
But nothing verifies it happened, and the strategy's own "record the branch in
`scope.limitations`" step was itself skipped here, showing the record is easy to omit.
**Evidence:** `scope.limitations` frames authorization as *"Phase 7 … is partially covered …
no object identifier was available"* and never records the mandated branch sentence ("Two
same-role member accounts supplied; two-account horizontal matrix executed in full") — even
though `phase_log` and `positive_findings` show the matrix *was* run. The reader is left with
a weaker statement than the work supports, and there is no check that would have caught a
genuine skip.
**Proposed change:** `scripts/validate_findings.py` — if `role_matrix.roles` lists two or more
identities of the same role (or a future `scope.credentials_count` ≥ 2 same-role), **warn**
unless `functional_coverage` contains a horizontal-authorization row with a decision in
{Tested, Not Vulnerable, Finding Identified}. Text: "two same-role accounts recorded but no
horizontal-authorization coverage decision — the two-account matrix may have been skipped."
**Risk of this change:** Depends on the engagement encoding account count in a machine-readable
field the current template does not guarantee, so it may misfire (two *different* roles read
as two same-role) or never fire (roles free-text). Keep it a WARNING and gate strictly on
`role_matrix` having ≥2 same-role entries to limit false positives. This is the weakest of the
four proposals and may reasonably be rejected as over-prescription now that the guidance and
playbook ordering exist — raised because the record sentence was still skipped in practice.
**Status:** MERGED 2026-09-09 - implemented in a narrower, more robust form than proposed. Rather than parsing role_matrix for same-role accounts (which the proposal itself flagged as false-positive-prone), validate_findings.py now warns whenever functional_coverage contains NO horizontal / cross-user authorization row at all. Every engagement owes that decision, testable or not.

## [RESEARCH-20260821-A] Terminal-state check catalogue (from iAppSecure web-vapt skill)
**Severity:** Medium
**Source:** reference skill web-vapt.zip (iAppSecure) — 221-check catalogue in checks.json
**Class:** Their skill tracks every check in a machine-readable catalogue to a *terminal state*
(pass/fail/na/blocked) and refuses to render until all are resolved. Mine uses prose checklists
+ functional_coverage decisions, which a human can silently skip.
**Current coverage:** PARTIAL — wstg-api-checklist.md lists the checks; functional_coverage
records decisions; but nothing enforces per-check terminality mechanically.
**Proposed change:** optional — add a machine-readable checks catalogue and have
validate_findings.py warn when a catalogue check has no recorded decision. Weigh against the
skill's manual-first philosophy; the value is completeness enforcement, the cost is bureaucracy.
**Risk of this change:** could push the operator toward checkbox-testing over judgement, the
exact failure the skill warns against. Adopt only the enforcement, not the box-ticking mindset.
**Status:** DEFERRED 2026-09-09 - terminal-state check catalogue. Partially superseded: the completion check and the new lead coverage challenge cover the intent for now. Revisit if an engagement misses a finding that a formal terminal-state catalogue would have caught.

## [RESEARCH-20260821-B] Platform playbooks (WordPress/APEX/etc → adaptive branches)
**Severity:** Low
**Source:** reference skill — references/05-platform-playbooks.md maps WordPress specifics to check IDs
**Class:** A per-platform quick-reference (WordPress, Oracle APEX, common SPAs) mapping platform
tells to the exact tests to run. Mine has an APEX branch and scattered WordPress knowledge but
no clean platform→test index.
**Current coverage:** PARTIAL — methodology.md has an Oracle APEX branch; WordPress was handled
ad hoc during the U By Emaar engagement.
**Proposed change:** add a `references/platform-playbooks.md` distilling the WordPress and APEX
work already done, plus a stub for adding others. Cheap, high-recall for common stacks.
**Risk of this change:** playbooks age as platforms change; keep them short and tell-driven, not
version-specific.
**Status:** MERGED 2026-09-09 - added references/platform-playbooks.md with WordPress, generic cPanel/shared-hosting and SPA playbooks, wired into the SKILL.md reference table and the new static-site branch.

## [RESEARCH-20260821-C] Screenshot / image evidence (from reference skill evidence_image.py)
**Severity:** Low
**Source:** reference skill — scripts/evidence_image.py, to_pdf.py
**Class:** Their skill captures image evidence and can render to PDF. Mine is HTTP-transcript
only and HTML-only.
**Current coverage:** GAP — no image evidence, no PDF export.
**Proposed change:** optional. HTTP transcripts are stronger and more reproducible than
screenshots for most web findings, so this is low priority; add only if a client requires PDF
or visual evidence for UI-level findings (clickjacking, stored XSS render).
**Risk of this change:** screenshots invite un-reproducible "trust the picture" findings; keep
the transcript as the primary evidence and images as supplementary only.
**Status:** RESOLVED 2026-09-23 — the headless-browser leg landed as `scripts/browser.py`
(Playwright/Chromium), method in `references/browser-testing.md`. It delivers the screenshot
evidence this item asked for (`shot`, and a `.png` on every `domxss`/`frame`) **and** closes the
larger dynamic gap it was blocking: DOM-based XSS, clickjacking and SPA runtime-endpoint
discovery, none of which `capture.py` can see. The stated risk — "trust the picture" findings —
is handled by the EXECUTED / REFLECTED-ONLY / NOT-REFLECTED verdict: a screenshot is never the
proof on its own; execution in the browser is, and the transcript/verdict remains primary. The
`--clean` fresh-context mode keeps the finding inside the verification gate rather than letting
the tool self-validate.

---

## PROPOSAL 2026-09-17-A — recon.sh CDN guard failed to detect Imperva, causing a third-party scan

**Status:** MERGED 2026-09-18
**Severity:** caused a scope violation against a non-client asset, and produced a void result that a less careful operator would have reported as findings
**Found during:** BN-VAPT-2026-001 (bloomnurseries.ae)

### What happened
`scripts/recon.sh` network-exposure step port-scanned `45.60.12.107`. That address is
Imperva Incapsula edge infrastructure, not the client's. SKILL.md states the guard
"detects a CDN from the CNAME chain, resolver output, PTR and response headers, and refuses
to scan." It did not fire, despite **three** independent signals being present at scan time:

1. `www.bloomnurseries.ae` CNAME -> `obrcsop.ng.impervadns.net`
2. Every HTTP response carried `X-CDN: Imperva`
3. `45.60.0.0/16` is Imperva Incapsula registered space

### Why it also produced a bad result
The sweep reported 13 ports OPEN: 21, 25, 3306, 6379, 2082, 2083, 2086, 2087, 2095, 2096,
8080, 8443, 9200. A single host serving cPanel + WHM + Redis + Elasticsearch + MySQL is the
classic middlebox-answers-everything signature. The existing control ("at least one closed
port required") PASSED — 22, 5432 and 27017 reported closed — so the control did not catch
it either. An operator trusting both the guard and the control would have written
"unauthenticated Redis and Elasticsearch exposed" into a client report. Both would have been
fabricated findings against a third party's infrastructure.

### Proposed changes
1. **Fix the guard's detection inputs.** Check the CNAME chain for known CDN suffixes
   (`impervadns.net`, `incapdns.net`, `cloudflare.net`, `akamaiedge.net`, `fastly.net`,
   `cloudfront.net`, `azurefd.net`) and check response headers for `X-CDN`, `X-Iinfo`,
   `Server: cloudflare`, `X-Amz-Cf-Id`. Any hit -> refuse and say which signal fired.
2. **Add a known-CDN netblock list** as a backstop for when DNS and headers are unavailable.
3. **Strengthen the port-scan control.** "At least one closed port" is too weak. Require that
   the OPEN set be *plausible for one host*: flag as VOID when mutually implausible service
   classes appear together (control panel + database + search + mail + file transfer), since
   that pattern means a proxy is answering rather than a host.
4. **Make the guard fail closed.** If CDN status cannot be determined, do not scan; require
   the operator to decide.
5. **SKILL.md wording.** The current text states the guard "enforces the first row
   automatically", which invites exactly the trust that failed here. It should say the guard
   is best-effort and that the operator must independently confirm address ownership before
   any scan.

---

## PROPOSAL 2026-09-17-B — document the WordPress REST 400-vs-401 oracle as a known-invalid technique

**Status:** MERGED 2026-09-18
**Severity:** caused a High-severity false positive that reached candidate stage; would have
reached a client report had the source not been read
**Found during:** BN-VAPT-2026-001 (bloomnurseries.ae)

### What happened
An unauthenticated `POST /wp-json/wpcf7r/v1/update-license` returned
`400 rest_missing_callback_param`, while sibling routes in the same plugin returned `401`.
This was read as proof that the route's `permission_callback` was absent — a Missing
Authorization finding against a *fully patched, current* plugin version (3.2.9).

It was wrong. In `wp-includes/rest-api/class-wp-rest-server.php`:

```
dispatch()            line 1062 -> has_valid_params()   line 1114   (emits 400)
respond_to_request()  line 1237 -> permission_callback  line 1259
```

Required-parameter validation runs **before** the permission callback. A 400 therefore proves
only that arguments were missing and says nothing at all about authorization. Supplying all
three required args so the permission callback actually executed returned `401 rest_forbidden`.

### Why this is worth documenting
The inverted oracle is seductive precisely because it *looks* like a rigorous control test —
sibling routes in the same namespace returning different codes feels like a clean A/B. It is
also a technique an operator will reach for on any REST framework, and the correct answer is
framework-specific.

### Proposed changes
1. Add to `references/validation-protocol.md#fp-killers` a WordPress REST entry:
   *"A 400 `rest_missing_callback_param` does NOT indicate a passed permission check. WP
   validates required args in `dispatch()` before `respond_to_request()` invokes
   `permission_callback`. To test authorization, supply ALL required args and observe the
   status. Only a 200/403/401 with valid args is informative."*
2. Add to `references/platform-playbooks.md` under WordPress, next to the existing REST-route
   guidance, the same rule plus the safe general pattern: **to probe a permission gate without
   executing a state-changing handler, prefer a route in the same registration group that has
   required args — but verify your framework evaluates permission before argument validation,
   because WordPress does not.**
3. Add a general line to `references/validation-protocol.md`: *"Before using a status-code
   differential as an authorization oracle, establish the framework's dispatch order from its
   source. An oracle whose ordering assumption is unverified is not a control test."*

---

## [AUDIT-20260917-1] `verify_skill.py`'s anchor check is dead code for any multi-word anchor — escape-order bug makes the fallback regex unmatchable  **[MERGED 2026-09-18]**

**Severity:** Low (self-check integrity, not client-facing — but it means the anchor
verification step has been silently non-functional and could hide a genuinely broken
`references/…#anchor` link behind a false-positive warning that operators learn to ignore)
**Found during:** BN-VAPT-2026-001 (bloomnurseries.ae) pipeline checkpoint — `verify_skill.py`
raised `SKILL.md: anchor #what-to-do-when-everything-comes-back-clean not found in
advanced-techniques.md`. The heading `## What to do when everything comes back clean` exists
verbatim in `references/advanced-techniques.md`; the anchor is real and the link is not broken.

### Root cause
`scripts/verify_skill.py` lines 73-75:
```python
found = (f'id="{anchor}"' in body
         or re.search(r'^#{1,6}\s+.*' + re.escape(anchor.replace('-', '[ -]')),
                      body, re.I | re.M))
```
`anchor.replace('-', '[ -]')` inserts the literal 7-character sequence `[ -]` (intended as a
"hyphen-or-space" character class) at every hyphen, and only *then* is the whole string passed
through `re.escape()`. `re.escape` (Python 3.7+) escapes the brackets and hyphen it was just
handed, turning the intended character class into an unmatchable literal:
```python
>>> re.escape('what-to-do'.replace('-', '[ -]'))
'what\\[\\ \\-\\]to\\[\\ \\-\\]do'
```
No real Markdown heading will ever contain the literal text `what[ -]to[ -]do`, so this
fallback regex cannot match *any* multi-word anchor, ever. It happens to have caused only one
visible warning across the whole skill because every other `references/*.md#anchor` target
(`phase-01`, `adaptive-branches`, `fp-killers`, `kill-chain`, `completion-criteria`,
`finding-schema`, `a09-integrity`) is backed by an explicit `id="…"` tag in the target doc,
which matches on the *first* branch of the `or` and never reaches the broken regex.
`advanced-techniques.md` is the only reference file whose linked anchor relies on inferred
heading-slugification rather than an explicit id, which is what exposed the bug.

### Why this matters beyond one false warning
The check currently cannot distinguish a correct multi-word anchor from a genuinely broken one
— both produce the same warning via the same unmatchable regex. An operator who has seen this
warning before (correctly, as noise) will learn to skip past it, which is exactly the condition
under which a real dangling anchor would also go unnoticed.

### Proposed changes
1. Fix the escape order in `verify_skill.py`: escape each hyphen-delimited word individually,
   then join with the flexible-separator pattern, e.g.
   `sep = r'[\s-]+'; pat = sep.join(re.escape(w) for w in anchor.split('-'))`.
2. Add `id="what-to-do-when-everything-comes-back-clean"` to the corresponding heading in
   `references/advanced-techniques.md` (or any heading reached only by inferred slug, going
   forward) so the check has a stable target independent of slugification heuristics — the
   pattern the other reference docs already follow.
3. Add one self-test to the skill's own CI/verify step: assert the fallback regex matches a
   known-good multi-word anchor before trusting its "not found" verdict on anything else.


### ADDENDUM to PROPOSAL 2026-09-17-A — exact root cause, traced at code level

A pipeline check traced the precise mechanism of the CDN-guard failure. Two of the guard's
four inputs are blind for an apex target, and the one signal that *did* fire is filtered out
before the keyword check ever sees it:

1. **The header allow-list omits the only headers that named the CDN.** `recon.sh` (~line 310)
   builds `$CHAIN` partly from
   `curl -sI | grep -iE '^(server|via|x-cache|cf-ray|x-amz-cf-id|x-akamai|x-served-by):'`.
   Imperva announces itself with **`X-CDN: Imperva`** and **`X-Iinfo:`** — neither is in that
   list. The keyword loop on ~line 314 *does* contain "imperva", but the string never reaches
   it. **Fix: add `x-cdn|x-iinfo|x-sucuri-id|x-azure-ref|x-fastly-request-id` to the allow-list**,
   or drop the allow-list entirely and keyword-match the whole header block.
2. **The CNAME signal is apex-blind.** The scanned host was the apex `bloomnurseries.ae`, which
   has no CNAME of its own — only `www` CNAMEs to `obrcsop.ng.impervadns.net`. `dig CNAME` on
   the apex returns nothing. **Fix: when the target is an apex, also resolve `www.<target>` and
   any host from the certificate SANs, and fold those chains into `$CHAIN`.**
3. The PTR on 45.60.12.107 did not contain a matching string either, so the fourth input was
   also silent.

This makes the earlier "fail closed" recommendation concrete: with three of four inputs
silent on a textbook Imperva target, **absence of a CDN signal must not be read as absence of
a CDN**. The guard should refuse to scan unless it can positively establish the address is
NOT a shared edge.


---

## PROPOSAL 2026-09-17-C — a withdrawn or downgraded claim must be swept across the narrative fields, not just the obvious ones

**Status:** MERGED 2026-09-18
**Severity:** a withdrawn claim survived in a client-facing section after the finding had been corrected; caught only by a manual sweep after two agent reviews had already passed
**Found during:** BN-VAPT-2026-001 (bloomnurseries.ae)

### What happened
MEDIUM-002's claim that a disclosed path segment was "the cPanel, FTP and SSH login" was
withdrawn as untested. The correction was applied to `description`, `impact_bullets`,
`risk_rationale`, `validation.counter_argument`, `executive_summary`, `scope.limitations` and
`remediation` — seven fields. It was NOT applied to:

- `attack_scenario` — still read *"against that known-valid username ... the username is
  confirmed rather than guessed"*
- `attack_chains[].steps[].label` / `.detail[]` / `.transition` — still read *"Attacker now
  holds a confirmed username rather than a guess"*
- `attack_chains[].result`

So the report simultaneously said, in the finding body, that the inference was untested, and in
the kill chain, that the attacker holds a confirmed username. **Both an adversary review and two
pipeline checkpoints passed over this**, because each was checking the fields that carry the
verdict, not the fields that carry the story. `validate_findings.py` cannot see it either — it
is narrative consistency, not structure.

### Why it is worth a rule
The narrative fields are precisely the ones a client reads and quotes. A withdrawn claim that
survives in `attack_scenario` or in a kill-chain step is more damaging than one left in
`technical_details`, because it is the version that gets repeated in a meeting.

### Proposed changes
1. Add to `references/validation-protocol.md` a short **"Correction sweep"** subsection: when a
   claim is withdrawn, downgraded or hedged, grep the WHOLE engagement file for the claim's
   distinctive noun phrases and fix every hit. Name the fields that are routinely missed:
   `attack_scenario`, `attack_chains[].steps[].label`, `.detail[]`, `.transition`,
   `attack_chains[].result`, `executive_summary.key_points`, `risk_assessment.factors[].note`,
   `positive_findings[].detail`, `phase_log[].note`.
2. Add to `scripts/validate_findings.py` a **non-blocking WARNING** check: for each finding whose
   `risk_rationale` or `counter_argument` contains withdrawal language (`withdrawn`, `retracted`,
   `NOT established`, `could not be tested`, `not demonstrated`), scan that finding's
   `attack_scenario` and any `attack_chains` step referencing its `id` for unhedged assertive
   verbs (`is the`, `holds a confirmed`, `proves`, `gives the attacker`). Emit a warning naming
   both locations. This cannot decide correctness — it only points at the pair of sentences a
   human must reconcile, which is exactly the gap the agents could not close.
3. Add to `vapt-adversary`'s brief an explicit instruction to check `attack_scenario` and the
   kill-chain steps against the finding's own hedging, since in this engagement it reviewed the
   verdict fields thoroughly and did not reach these.


---

## [OPER-20260921-1] The skill forbids the wrong way to handle component versions and never names the right one

**Status:** MERGED 2026-09-21
**Severity:** caused a wrong finding in a client report — a High was missed entirely
**Raised by:** operator, after the requester asked "agar ye wordpress he to tune wpscan wale db dekh liye"

### What happened

BN-VAPT-2026-002 was built, validated 0/0, and delivered as a 7-finding report with no
High. The requester then asked whether the WPScan database had been checked. It had not.

Checking it produced **HIGH-001: CVE-2026-80439**, an unauthenticated arbitrary shortcode
execution issue in Redirection for Contact Form 7. The installed version was 3.2.9; the
affected range is 2.2.7–3.2.10; the fix (3.2.11) had been public for 18 days. It also
promoted the WordPress core finding from Low to Medium, because "behind on patches" and
"eighteen published vulnerabilities apply, four unauthenticated" are different statements.

The report had passed every gate. Nothing in the skill asks for this check.

### Why the skill caused it

`references/platform-playbooks.md` says two things, both correct:

> "These are **tell-driven, not version-driven**: a version banner is not a finding, and a
> version is not a test plan."

> "Version-specific CVE lists age badly and belong in the research feed, not here."

Both are right. A static CVE list inside a skill file rots, and a version banner alone is
not a finding. But between those two correct prohibitions the skill never says *"so look the
version up against a live vulnerability database at test time."* It rules out the wrong
method and never names the right one, and an operator following it faithfully lands exactly
where this engagement landed: precise version enumeration, a verified patch gap, and no idea
what actually applies.

`grep -riE 'wpscan|NVD|vulnerability database|CVE lookup|advisory'` over the whole skill
returns nothing outside CHANGELOG prose.

### Four sub-lessons the engagement produced

1. **One database is not enough.** An NVD keyword search for `wpcf7-redirect` returned four
   entries, newest affecting <= 2.9.2 — all already patched in 3.2.9. A clean result. The
   issue that applied was only on WPScan.
2. **Compare against the published affected RANGE, not against "is it the latest".** 3.2.9
   is not the latest, but that is not what makes it vulnerable; sitting inside 2.2.7–3.2.10
   is.
3. **The page HTML is not the component inventory.** A 90-slug readme.txt sweep found two
   plugins absent from the homepage, one of which (`wps-hide-login`) was the mechanism
   hiding the login page.
4. **A component with no public feed is a declared gap, not a clean result.** WonderPlugin
   Grid Gallery 19.5.1 is commercial, has no readme, and appears in no public database. No
   statement can be made about it in either direction.

### Also worth encoding: a summary got a version comparison backwards

A vulnerability-database summary asserted that Stop User Enumeration 1.7.7 was affected by a
bypass fixed in 1.7.3, reasoning that "any version below 1.7.3 including 1.7.7" was
vulnerable. 1.7.7 is later than 1.7.3. Running the published technique against the live
installation settled it in five requests. **A version verdict from a summary is a candidate;
the test is the result.**

### Merged as

- `SKILL.md` — new playbook step 14d (Stage C), and a reference-table pointer.
- `references/platform-playbooks.md` — new `#component-version-review` section, and the
  "Adding a playbook" note completed so it points at the live-lookup step instead of ending
  on the prohibition.
- `references/validation-protocol.md` — gate 5b, so a component finding cannot pass without
  a reachability decision.

---

## [OPER-20260921-2] The no-credentials branch routes the operator into declaration mode and past the login form

**Status:** MERGED 2026-09-21
**Severity:** caused a wrong finding in a client report — a High was missed and the phase was declared untested
**Raised by:** operator, after the requester asked "tum ko ye kyu nahi mila https://www.brightoncollegedubai.ae/admin/login"

### What happened

BCD-VAPT-2026-001 was delivered with five findings and no High. It had FOUND /admin/login —
the URL appears in four places in the report — and recorded:

> Login / authentication — **Not Accessible**: "/admin/login renders but no credentials were
> available. Authentication logic, lockout and password policy are UNTESTED."

The admin panel was written up as a positive: "correctly gated".

Not one request was ever sent to the login form.

Testing it afterwards produced **HIGH-001**: twenty consecutive failed logins with no throttle,
no lockout, no progressive delay and no captcha, response times flat at ~0.7s, with a passing
control afterwards. And a chain: the login accepts "Username or Email", and the school's own
contact page publishes three real @brightoncollegedubai.ae addresses — so the condition that
normally makes unlimited password attempts impractical is absent, because of the site's own
content.

It also produced four reportable positives that the first pass could not have had: twelve
default credential pairs rejected, no SQLi or auth bypass on the login, CSRF enforced, and no
username-enumeration oracle.

### Why the skill caused it

The content exists. `methodology.md` line 435-436 asks for account lockout and "rate limiting
on login — per IP, per account, and per IP+account". `credential-strategy.md` line 44 lists
default credentials. Neither was reached.

`credential-strategy.md` → **"No credentials at all"** is the branch that fires, and it is
shaped to end in declaration:

- Seven numbered items, all framed as ways to **become authenticated**. Item 5, default
  credentials, is an *acquisition route* — if it fails you move on, and nothing says to record
  the attempt, its bounds, or its result.
- Then: *"Only once you have exhausted these do you commit to pure black-box. Then the target
  surface is: unauthenticated endpoints, **the auth surface itself**, guest/anonymous flows…"*
  — "the auth surface itself" is four words inside a seven-item list, with no expansion, no
  checklist, and no pointer to the Phase 06 lines that do the work.
- Then two paragraphs in bold about **reporting the gap honestly**, with a worked example of
  how to quantify what was left dark.

An operator following it faithfully does the acquisition attempts, finds none available, and
lands in declaration mode — which is exactly where this engagement landed. The branch never
draws the distinction that matters:

> **No credentials makes the AUTHENTICATED SURFACE unreachable. It does not make the LOGIN
> FORM untestable.** The login form is unauthenticated attack surface, and it is the single
> most attacked endpoint on any application.

### Safety rule the engagement surfaced, which the skill does not state

Testing default credentials and lockout against a real account can **lock out live staff**.
The skill forbids "locking out a live account" in its safety boundaries but never says how to
test lockout without doing so. The method used here:

- Rate-limit testing uses a **nonexistent** address only — any lock that occurs affects an
  account that does not exist.
- Default-credential testing is bounded to **three passwords per username**, so a real account
  cannot be pushed past a typical five-attempt threshold.
- Password attempts against **published real addresses are not made at all**; the finding is
  established from its two halves separately.

### Merged as

- `references/credential-strategy.md` — the no-credentials branch gains an explicit,
  non-skippable **"Test the login form anyway"** section before the reporting paragraphs, the
  distinction stated in one line, and the lockout-safety bounding rules.
- `SKILL.md` — Stage D step 15 amended so the missing-auth sweep names the login form.

---

## [OPER-20260921-3] recon.sh emits "feed back into Phase 01" and nothing in the skill requires the feed-back

**Status:** MERGED 2026-09-21
**Severity:** caused a wrong finding in a client report — the target's primary business workflow was reported as covered when it runs on an untested third party
**Raised by:** operator, after the requester asked about `bcaa.isams.cloud` and the admissions file upload

### What happened

BCD-VAPT-2026-001 recorded third-party integrations as **Tested**, with the note:

> "HubSpot forms and iSAMS widgets are loaded. Both are vendor-hosted; neither was probed
> beyond observing that they are referenced."

That is not a test, and it never established WHICH hosts. Following the reference produced:

    apiRootUrl: "https://bcd.isams.cloud:443/api/Rest/1.0/"
    <script iw-id="isams-widgets" src=https://bcd.isams.cloud:443/api/widgets/isams-widgets.min.js>

The admissions application — the site's primary business workflow, handling children's and
parents' data — **does not run on the client's application at all**. It is a vendor widget
injected into the school's page, with **no Subresource Integrity**, on a page with **no
Content-Security-Policy**, posting applicant data to the vendor's API. `bcd.isams.cloud` and
the sibling school's `bcaa.isams.cloud` resolve to the same Cloudflare addresses, so the
platform is multi-tenant.

The report claimed coverage of a workflow it had never reached.

### Why the skill caused it

`scripts/recon.sh` line 736 emits:

```
## Hostnames referenced from JavaScript (feed back into Phase 01)
```

and the BCD run duly listed `isams.brightoncollege.net` in that section. **The instruction is
printed in the artifact and nothing in the skill requires it to be acted on.** There is no
gate, no checklist line, and no validator check. `grep -rn 'feed back into Phase 01'` matches
only the script that prints it.

`recon-methodology.md` Stage 5 has one bullet — *"Third-party scripts loaded into the page —
each is a supply-chain dependency, and the CSP tells you which are permitted to execute"* —
whose own mechanism fails here, because this target has no CSP. The bullet offers no fallback.

### The deeper lesson

**"Third-party integration" is not a coverage decision.** Writing *Tested — vendor-hosted,
observed to be referenced* is a non-answer that reads as coverage. Each third-party host needs
four answers: which host, what data flows to it, is it in scope, and if not, what containment
does the client have (CSP, SRI) over code that executes on their origin.

The scope conclusion here was also the right one and is worth encoding: a multi-tenant SaaS
platform cannot be tested on the client's say-so, because a test reaches infrastructure shared
with organisations that are not party to the engagement. That is a second, independent reason
on top of "the authorisation does not name the vendor".

### Merged as

- `references/recon-methodology.md` — Stage 5's bullet expanded into **#third-party-reconciliation**:
  every host in the JS hostname list is resolved to a row (in scope / out of scope / not the
  client's), with the four questions and the containment check.
- `SKILL.md` — Stage B step 11 gate extended: the endpoint table is not complete until every
  third-party host is reconciled.
- `references/validation-protocol.md` — added to the completion criteria that "third-party
  integration: Tested" is rejected unless the hosts are named and their data flow stated.

## [OPER-20260926-1] The skill is a checklist that can be "completed" without the human thinking that finds bugs
**Status:** MERGED 2026-09-26 — see CHANGELOG.

**Evidence (this engagement).** A three-host bank assessment (bankmuscat.om, meethaq.om, gtseapp.bankmuscat.com) ran end to end, validated PASSED, and produced one Medium — while, in the same recorded intel:
- the authenticated GTS trade-finance application (the crown jewel) was marked `Requires Credentials` and never attempted — no registration, no OTP flow, no JS-reconstructed login, no login-form testing;
- the mandated step-14d component-CVE lookup was skipped, though the SharePoint 2013/2016 CVE-2019-0604 RCE endpoint `/_layouts/15/Picker.aspx` returned 200 and the WebSphere host carries an unauth-deserialization CVE class (CVE-2025-36038);
- `browser.py` was never run against the AngularJS 1.8.2 SPA;
- every API endpoint returned `405` and it was logged as "REST base differs" and abandoned unresolved.

**Gap.** The skill had all the *content* (every class is covered) but no *operating doctrine*. The playbook is a linear A→F stage list, and the coverage verdicts `Requires Credentials` / `Not Applicable` / `Not Accessible` / `Out of Scope` are free to write. So the highest-value surface is exactly the one that gets skipped under effort pressure, mandated depth steps that are "described but not enforced" get dropped, and an unexplained observation has nowhere to live so it is discarded — which is where the bug was.

**Change (merged).** Added `## THE OPERATING DOCTRINE — think like a human, not a checklist` right after ROLE: seven habits that reframe the engagement as goal-driven and possibility-led. Wired three of them into enforcement: the ANOMALIES ledger + "no phase closes on an open anomaly" (execution loop), "attempt before you declare" (Coverage Accounting), and a `validate_findings.py` advisory warning on any high-value function skipped with no acquisition attempt on record.

**Risk of this change.** Adds ~55 lines to SKILL.md's top — load-time and attention cost during a live engagement. Mitigated by placing it as doctrine (read once, governs all phases) rather than repeating it per phase, and by making the enforcement advisory (warn, not block) so it nudges rather than obstructs. A stricter future version could block on a high-value skip with no attempt, but that risks false positives on genuinely unreachable surface, so it stays a warning for now.

## [OPER-20260926-2] capture.py follows redirects — corrupts 302-based evidence and bypasses scope on the redirect target
**Status:** MERGED 2026-09-26 — see CHANGELOG.

**Evidence (this engagement).** MEDIUM-001's negative controls (/_api/web/siteusers, /_api/web/RoleAssignments) return 302 -> /Pages/notauthorized.aspx. Captured through capture.py they came back as HTTP 200, ~169 KB — the followed notauthorized.aspx HTML page — not the 302. Raw `curl` without -L showed the true 302. Both vapt-adversary (OPEN ISSUE: controls asserted but mis-evidenced) and vapt-verifier (DIVERGENCE #2: "capture.py/urllib follows 302 redirects, returned the final 200 HTML") caught this independently in the same engagement.

**Gap.** `urllib.request.build_opener()` includes HTTPRedirectHandler by default, and scope is validated only on the initial URL. Two consequences: (1) EVIDENCE INTEGRITY — any 302/301/307/308-based finding is recorded as the final 200, so an access-control denial or an open-redirect target is mis-captured; (2) SCOPE SAFETY — a redirect to an out-of-scope host (a CDN, a third party, another tenant) is followed and fetched, defeating the scope.allow guarantee capture.py exists to provide. The skill's own text says "a redirect is a new scope decision" — the tool violated it.

**Change (merged).** capture.py no longer follows redirects by default; a custom HTTPRedirectHandler returns None so the 3xx is recorded verbatim (status + Location) via the existing HTTPError path. Added an opt-in `--follow` flag. Verified on the live target: siteusers now records HTTP 302 + Location, data endpoints still 200.

**Risk of this change.** Any existing workflow that relied on capture.py auto-following (e.g. capturing the final page after a login redirect) must now pass --follow. This is the safer default and matches the skill's scope doctrine; the flag preserves the old behaviour where genuinely needed.

## [PIPE-20260926-1] recon.sh is not host-namespaced and does not reliably truncate output on Windows/Git-Bash — multi-host engagements silently lose and corrupt prior hosts' phase-02/03/04 intel

**Severity:** Critical
  (a false-coverage-claim risk in a client deliverable: `findings.json` phase_log marks
  phases 2-4 "Completed" across all three hosts with no per-host caveat, while the raw
  artifacts that would back that claim for two of the three hosts no longer exist on disk
  — this is precisely the "empty artifact indistinguishable from a broken tool" failure
  mode the pipeline-health check exists to catch.)
**Source:** vapt-pipeline, full-engagement checkpoint, Bank Muscat VAPT
  (E:/WEB AutoMation/vapt-bankmuscat), 2026-09-26.
**Gap:** `recon.sh` takes exactly one target per invocation (`bash recon.sh <target-domain>
[engagement-dir] ...`) and writes to fixed filenames with no host segment in the path
(`INTEL="$ENGDIR/intel"`; every phase writes to e.g. `"$INTEL/phase-02-dns.md"`). A
three-host engagement necessarily invokes it three times against the same `$ENGDIR`, so
the second and third invocations each overwrite every phase-02/03/04/11 file and
`00-summary.md` written by the previous host's run. `verify_skill.py` and
`validate_findings.py` have no visibility into `intel/` at all, so neither catches this —
the JSON gate passes cleanly regardless of what did or did not survive on disk.
**Evidence:**
- `intel/00-summary.md` header reads "Recon Summary — www.meethaq.om" and every
  phase-02/03/04/11 file in `intel/` (12 of 13 phase files) reflects only
  `www.meethaq.om` content — there is no surviving file anywhere in the engagement
  containing a clean, complete phase-02/03/04 pass for `www.bankmuscat.om` (the primary/
  focus host) or a JS-harvest/tech-profile pass for `www.meethaq.om` distinct from its own
  final overwrite. `intel/recon-gts.log` and `intel/recon-meethaq.log` (stdout captures
  created by whoever invoked the script, not by the script itself) are the only surviving
  proof three separate runs happened at all; no `recon-bankmuscat.log` equivalent exists,
  so there is no way to confirm the bankmuscat run didn't hit a silent no-output step of
  its own.
- Beyond simple overwrite, the redirection does not always cleanly truncate on this
  Windows/Git-Bash host when a later, shorter write follows an earlier, longer one — 3
  files contain byte-level splices of stale content:
  - `intel/phase-02-dns.md` line 5: `Name:    gtseapp.bankmuscat.com` appears under a
    `# DNS — www.meethaq.om` header; its `## MX` section contains SOA-format output for
    *both* `bankmuscat.com` and `meethaq.om` concatenated mid-line
    (`default TServer:  dns.google` — two fragments run together with no line break).
  - `intel/phase-02-hostname-sweep.md` line 11 cuts off mid-word
    (`FOUND ftp.bankmusc`) and lines 14-15 splice `...already h` directly into
    `FOUND ns1.bankmuscat.com` on one line — an older, longer SCOPE WARNING block was not
    fully overwritten by a shorter later run.
  - `intel/phase-03-network-exposure.md` lines 42-43 end
    `...is a materially more serious finding than either alone.\n alone.` — a trailing
    fragment of a longer prior write survives past the new content's true end.
- The one phase-03-network-exposure.md that did survive intact (labelled
  `gtseapp.bankmuscat.com`, IP 85.154.45.31) shows FTP/SSH/SMTP/MySQL/PostgreSQL/Redis/
  MongoDB/cPanel(2082) all OPEN — the exact "control panel AND database AND mail all open
  on one host" pattern the script's own embedded warning text calls a proxy-answering-for-
  everything signature to be treated as VOID pending confirmation of whose hardware
  85.154.45.31 actually is. This was never dispositioned in `findings.json` (not in
  `ANOMALIES`, `functional_coverage`, or `scope.limitations`) — a plausible real finding or
  a plausible false positive, left silently unresolved because the artifact that would let
  anyone notice it belongs to no clearly-identified, cross-checked host.
**Proposed change:**
- `scripts/recon.sh` — namespace all output under a per-target subdirectory:
  `INTEL="$ENGDIR/intel/$TARGET"` (with `$TARGET` already sanitized of scheme/path at line
  25), so re-running against a second or third host in the same engagement dir cannot
  touch the first host's files. Update `00-summary.md`'s own path and the
  `intel/recon-*.log` convention (if the wrapper/caller keeps one) to match.
- `scripts/recon.sh` — regardless of namespacing, add an explicit `: > "$FILE"` (or
  equivalent truncate) immediately before each `{ ... } > "$FILE" 2>&1` block, or open
  each file with `printf '' > "$FILE"` first, so a shorter write can never leave a longer
  prior write's tail bytes in place — the redirection alone is not reliably truncating on
  at least this Windows/Git-Bash environment.
- `scripts/verify_skill.py` or `scripts/validate_findings.py` — consider a light advisory
  check: if `findings.json.scope.in_scope` lists more than one host, warn if `intel/`
  contains only one set of phase-02/03/04 files (no host-segmented subdirectories and no
  per-host filename markers), since that is now a detectable signature of this exact
  failure mode.
**Risk of this change:** Namespacing intel by host is a low-risk, purely additive path
change — any downstream script or human habit that currently reads `intel/phase-XX-*.md`
directly for a single-host engagement is unaffected (falls back to one subdirectory);
multi-host engagements must update to read `intel/<host>/phase-XX-*.md`. The explicit
truncate is defensive and has no behavioral downside. The advisory multi-host check should
stay a warning, not blocking, since a deliberately single-summary engagement (or one that
namespaces some other way) would otherwise false-positive.
**Status:** MERGED 2026-09-26 — recon.sh host-namespaced under intel/<host-slug>/; see CHANGELOG 2026-09-26.

---

## PROP-20260929-1 — Enumerate distinct application contexts / path prefixes from the FULL JS, not just endpoints

**Source engagement:** VAPT-IPORTAL-20260929 (192.168.4.101 — FAB iBANKING / iPortal local prod-replica)
**Severity:** could cause a wrong finding in a client report (an entire high-value application was initially reported as un-enumerated / the surface implicitly claimed complete).

**The gap:** SKILL.md Stage B step 6 mandated JS route-inventory extraction but was satisfied by a
light grep of the login page's referenced scripts. That surfaced individual endpoints but MISSED
that `/iportalweb/entl/js/common/common.js` referenced an entire second application context on the
same host — `/EntlWeb/`, an entitlement-administration backend exposing `EntlServlet?EVENT_ID=
ALL_CUST_PROFILES`, `SearchServlet` (SEARCH_USER_BY_USERID / SEARCH_CORPORATE_BY_GCIF /
SEARCH_CUSTOMER_SETUP_BY_CIF / …) and the `/EntlWeb/jsp/entl/*SearchPage.jsp` pages. This is the
crown-jewel admin surface. On the first pass the operator concluded the engagement with only the
`/iportalweb/` login surface tested; the second context was found only after the user pushed
("kuch miss to nahi hua"). The existing step 11b reconciles third-party *hosts* from JS, but a
same-host different *context* (path prefix) falls through that net.

**Change applied (SKILL.md step 6a, new) — framework-agnostic AND runtime-first:** The core lesson is
that a modern app's endpoints cannot be read out of source — they are built at runtime (config-fetched
base URLs, concatenated paths, lazy chunks, server-templated values), so static grep finds literals and
misses the rest. The rule: RUN the app and enumerate the surface from **requests actually observed** —
`browser.py render`/`crawl` for headless runtime capture, and/or the intercepting proxy's HTTP history
as a complete runtime endpoint log — re-run authenticated once a session exists. Static extraction (full
JS/CSS/HTML/CSP/robots/sitemap/redirects) is demoted to *hints and roots to go exercise*, not the answer.
Everything observed+hinted is reduced to distinct application ROOTS = (host, leading path segment[s]) and
each root is RUN as its own app. The step-11 endpoint table is built primarily from observed traffic.
Deliberately NOT tied to any stack — the `/EntlWeb/` miss is only the illustrative failure story; the
rule is "exercise the app, watch the wire, let observed requests define the surface" for SPA / PHP / Node
/ .NET / Java / Rails alike.

**Risk of this change:** Low, additive. Lengthens Stage B slightly; the gate ("every context root
listed with a probe result") is mechanical and cheap. No downside for single-context targets (the
set is simply size 1).

**Follow-up (not yet done, candidate for a future proposal):** add a mechanical check — a helper or
a `validate_findings.py` advisory — that greps the harvested JS in `intel/` for distinct `/<ctx>/`
prefixes and warns if any is absent from the endpoint table. A rule a script can enforce beats a
rule the operator must remember.

**Status:** MERGED 2026-09-29 — applied to SKILL.md step 6a with operator (human) authorization during the driving engagement.

---

## PROP-20260929-2 — Comprehension gate: understand every module/functionality/JS before testing; full coverage mandatory

**Source engagement:** VAPT-IPORTAL-20260929 (operator directive during engagement).
**Severity:** could cause under-coverage / a "clean" verdict on an un-understood app.

**The gap:** The skill enumerated a surface and began testing what was visible, without a hard
"understand the whole application first" gate. Operator's directive, generalised: *for ANY host —
first fully understand the app (navigate every module, every functionality, every JS at runtime),
THEN assess, and everything must be covered.* Nothing enforced that Stage D (testing) waits until a
complete, runtime-exercised module/script map exists with an explicit coverage decision per module.

**Change applied (SKILL.md step 11c, new — framework-agnostic):** A COMPREHENSION GATE at the end of
Stage B. Before Stage D you must have, recorded in intel/ and reconciled with functional_coverage:
(1) a module/feature map built by actually EXERCISING every reachable module at runtime; (2) every
script processed (what each contributes, which roots/endpoints it drives, client-side logic held);
(3) a narration of the end-to-end flow and trust boundaries. Gate: Stage D does not begin until every
module and script has an entry and an explicit functional_coverage decision — coverage = every module
reached a decision, not "nothing obvious found". Tied to doctrine habits 2 and 3. Not stack-specific.

**Risk of this change:** Low, additive; front-loads effort that the methodology already implies but
did not gate. Slightly lengthens Stage B. No downside on small targets (map is short).

**Status:** MERGED 2026-09-29 — applied to SKILL.md step 11c with operator (human) authorization during the driving engagement.

---

## PROP-20260929-3 — browser.py: add --proxy so proxy-only-reachable targets can be driven at runtime

**Source engagement:** VAPT-IPORTAL-20260929.
**The gap:** The target was reachable ONLY through an intercepting proxy (internal host, no direct route). browser.py launched Chromium with no proxy option, so the runtime leg (render/crawl/domxss/frame) could not reach such a target at all — exactly the targets where runtime capture matters most.
**Change applied:** Added `--proxy http://host:port` to browser.py; when set it launches Chromium with `proxy={"server": ...}` and records it in the evidence JSON. `ignore_https_errors=True` was already set, so the proxy's CA is tolerated. Scope is still enforced on the URL host first. Generic and additive; no effect when the flag is absent.
**Payoff on this engagement:** the runtime frame PoC (browser-verified clickjacking + the negative control) and the discovery that the animationdemo page discloses the full authenticated module map came from this — impossible with curl.
**Status:** MERGED 2026-09-29 — applied to scripts/browser.py with operator authorization.

---

## PROP-20260929-4 — build_report.py: embed screenshot PoC images inline (base64) so a reader SEES the evidence

**Source engagement:** VAPT-IPORTAL-20260929 (operator: "screenshot to PoC me add kar — mujhe kaise pata chalega kya ho raha hai").
**The gap:** The report rendered `evidence` only as a text path. Visual findings (clickjacking, a leaked UI, a rendered DOM-XSS) were invisible to the reader — they had to open loose PNG files that don't travel with the self-contained HTML. A screenshot the reader cannot see is not evidence to them.
**Change applied:** Added a per-finding `screenshots` field (list of path strings or {path, caption}) and `embed_images()` in build_report.py, which base64-embeds each image as an inline `<img>` in a new "Screenshot Evidence" section. Paths resolve against the findings.json directory (new BASE_DIR global). Missing/oversized files degrade to a visible note, not a build break. Keeps the report self-contained.
**Payoff on this engagement:** the browser-verified clickjacking (framed page + empty-frame control) and the unauthenticated module-map disclosure are now visible directly in the report.
**Risk:** Low, additive; only grows the file when screenshots are present (a 6 MB/image guard prevents runaway size). Findings without the field render exactly as before.
**Status:** MERGED 2026-09-29 — applied to scripts/build_report.py with operator authorization.

---

## PROP-20260929-5 — build_report.py: lines() must treat a string as one item (a bare-string list field rendered one <li> per character)

**Source engagement:** VAPT-IPORTAL-20260929 (operator spotted the Remediation list rendering "D","o","." ... one character per numbered item).
**The gap:** finding_card renders `remediation` via ol() and `defense_in_depth` via ul(), both expecting a LIST. When a finding set either as a plain string, the shared `lines()` helper iterated the string character-by-character, producing one list item per character. A silent, purely-cosmetic corruption the validator did not catch and the builder did not guard.
**Change applied:** `lines()` now wraps a `str`/`bytes` input in a single-element list before filtering, so ol()/ul()/paras() render one item for a string and per-element for a list — every caller is protected centrally. (The engagement's own findings were also corrected string->list.)
**Follow-up candidate:** validate_findings.py could warn when a finding's `remediation`/`defense_in_depth`/`impact_bullets`/`steps_to_reproduce` is a string where a list is expected — catch it at the gate, not the eye.
**Risk:** none — strictly more forgiving; list inputs behave exactly as before.
**Status:** MERGED 2026-09-29 — applied to scripts/build_report.py with operator authorization.

---

## PROP-20260929-6 — recon-methodology.md: close reconftw-scale gaps + add a coverage backstop the operator reconciles against

**Source engagement:** VAPT-IPORTAL-20260929 (operator: "recon me abhi bhi bahut gap he", ref: github.com/six2dez/reconftw).
**The gap:** Recon was recorded "Completed" while several genuine, high-value techniques were never done, and the methodology had no explicit backstop to reconcile against (unlike the 13 phases vs the WSTG checklist). Comparing to reconftw's ~90 techniques surfaced real absences: URL harvesting from archives + active crawl and gf-pattern candidate CLASSIFICATION (the recon->testing bridge); named WAF fingerprinting; tech/favicon-hash fingerprint + surface screenshots for visual triage; GraphQL introspection / gRPC reflection / WebSocket depth; automated JS endpoint+secret extraction and sourcemap reconstruction; and OSINT breadth (GitHub secret dorking, cloud-bucket enum, M365/Azure tenant, exposed API specs).
**Change applied (references/recon-methodology.md):**
- New 4.10 — archive+crawl URL harvesting, then classify into vuln-candidate buckets (gf-patterns); de-dup by pattern; internal-IP archive half marked N/A.
- 3.4 strengthened — name the WAF/edge product (cookie/blockpage signatures) to pick the right bypass class and label edge-blocks honestly.
- New 3.4a — tech + favicon-hash fingerprint and screenshot-every-root visual triage.
- 4.5 — automated JS endpoint/secret extraction (jsluice/xnLinkFinder) + sourcemapper; feed roots back to SKILL step 6a.
- 4.6 — GraphQL introspection, gRPC reflection, WebSocket handshake; a recovered spec IS the surface.
- New "Recon coverage backstop" section — a reconftw-mapped checklist grouped by phase, every row needing a decision (done or `N/A because X`) before a recon phase may be recorded Completed. N/A rows for internal/single-IP are marked as such.
**Risk:** Adds length to the reference (not the always-loaded SKILL.md). Mitigated by keeping it a reconcile-against checklist with explicit N/A guidance so small/internal targets don't get dragged through inapplicable internet-recon steps.
**Status:** MERGED 2026-09-29 — applied with operator authorization; reference file, not SKILL.md core.

---

## PROP-20260929-7 — Make "run as a company" (the full agent team) the DEFAULT operating model, established at Stage A

**Source engagement:** VAPT-IPORTAL-20260929 (operator: "ye gap kyu — jab koi host mile to sab as company run hona chahiye"; surfaced after the engagement ran entirely solo and missed criticals a peer tool found).
**The gap:** The skill defined an 8-agent team but framed it as checkpoint helpers in a section at the BOTTOM of SKILL.md. Nothing at Stage A established that an engagement IS a team operation by default, so the engagement ran solo in a single thread — leaving `vapt-tester` (parallel exploitation lanes) and `vapt-recon` (breadth) entirely unused, and coverage thin. Solo-by-omission was the actual default; it should be the justified exception.
**Change applied (SKILL.md Stage A):** Added an explicit lead-in ("an engagement runs as a COMPANY, not a solo operator") plus a new step 0 "Stand up the team (default)" that dispatches the roster as parallel lanes at Stage A (lead defines lanes; recon runs breadth in parallel; N testers drive disjoint lanes in Stage D; pipeline every checkpoint; verifier→adversary gate every Crit/High; auditor after). Solo is now the recorded exception for trivial targets only. Where the harness forbids auto-spawning agents, the operator must ASK once at Stage A rather than silently default to solo.
**Risk:** Low for the skill text; operationally it increases agent usage (cost/parallelism) — mitigated by the "trivial target = solo, recorded" exception and by lanes being disjoint (no shared file/finding/account/rate-limit per engagement-state.md).
**Follow-up candidate:** a mechanical check (pipeline/auditor) that flags an engagement whose STATE.md shows only one actor across all lanes.
**Status:** MERGED 2026-09-29 — applied to SKILL.md Stage A with operator authorization.

---

## [AUDIT-20260929-1] A `Confirmed` finding whose cited evidence file does not contain the claimed observation passes every gate

**Severity:** Critical
  (a bank report shipped a `Confirmed` finding — `reproductions:2`, `fresh_session:true`,
  `control_test` filled — whose central artefacts existed in NO evidence file; only an
  independent adversary grep caught it. This is the "false coverage claim in a client report"
  class, at finding level.)
**Source:** VAPT-IPORTAL-20260929 — surfaced by `vapt-adversary` (round 2), not by the gate or
  the validator. LOW-003 was authored, validated PASSED and marked `Confirmed` before any
  evidence of the claim existed.
**Gap:** Phase 13 gate 7 and `validate_findings.py` verify that a finding's `evidence` file
  *exists*; nothing verifies it *contains the behaviour the finding claims*. So a finding can
  assert `Set-Cookie: JSESSIONID … Secure; HttpOnly` and `LoginCookie=LOGIN` while citing a
  capture that contains neither, and clear the whole gate. The validation object's own claims
  (`reproductions`, `control_test`, `success_rate`) are free text and are never cross-checked
  against the artefact they summarise.
**Evidence:** LOW-003's sole cited evidence at validation time was `SECHDR-01-cookies-headers.http`,
  which the adversary's whole-engagement grep showed contained only the third-party
  `ADRUM_BTa` cookie — no `JSESSIONID` and no `LoginCookie` Set-Cookie line anywhere. The
  finding nonetheless carried `verdict: CONFIRMED, reproductions: 2, fresh_session: true` and a
  fully-written `control_test`. It shipped in a bank deliverable and was only re-captured
  (`LOW-003-cookies.http`, curl -i) after the adversary flagged NEEDS-EVIDENCE. `validate_findings.py`
  returned PASSED / 0 blocking throughout.
**Proposed change:** `scripts/validate_findings.py` — add an advisory (WARNING) content check
  callable with `--engagement-dir`: for every `Confirmed`/`Confirmed exploited` finding, read
  the cited `evidence` file(s) and confirm that at least the finding's `endpoint` host/path and
  the single most distinctive noun phrase from `technical_details`/`exploit_banner` appear in
  the transcript. Emit "LOW-003 is Confirmed but its evidence file contains neither the endpoint
  nor the claimed cookie/header string — the artefact may not support the verdict." Also add one
  line to `references/validation-protocol.md` gate 7: *"The evidence file must contain the exact
  string the finding claims (the Set-Cookie line, the reflected payload, the differential
  bytes). An evidence file that merely exists is not evidence."* And add to the `vapt-adversary`
  brief the explicit "grep every Confirmed finding's claim against its own evidence file" step
  that caught this — so it is doctrine, not luck.
**Risk of this change:** A generic string match will false-positive when the operator legitimately
  paraphrases (redaction, byte offsets, binary evidence like PNGs); must stay a WARNING keyed on
  the endpoint + one phrase, not a blocking exact-match, or it will nag on well-evidenced
  findings. Adds filesystem coupling to the validator (needs `--engagement-dir`) and ~40 lines.
  Cannot check screenshot-only findings meaningfully. Net: high value — this is the exact class
  the verification gate exists to prevent, and it slipped through on a bank report.
**Status:** MERGED 2026-10-10 — evidence content check added to validation-protocol.md Gate 7.

---

## [AUDIT-20260929-2] `capture.py` (urllib) does not record `Set-Cookie` response headers — cookie-attribute findings cannot be evidenced with the shipped tool

**Severity:** High
  (the shipped evidence tool silently dropped the exact data a session/cookie finding needs, so
  the operator either ships an unsupported `Confirmed` finding (see AUDIT-20260929-1) or
  hand-rolls `curl -i` outside the scope-enforcing tool.)
**Source:** VAPT-IPORTAL-20260929 — the LOW-003 evidence gap traced directly to this; the
  finding note states "the earlier cap.py/urllib capture SECHDR-01 did not record Set-Cookie
  headers (urllib did not surface them)."
**Gap:** `capture.py` builds its transcript from urllib's response headers. Whatever the cause
  (header folding, the redaction pass stripping `Set-Cookie`, or `HTTPMessage` handling of
  repeated headers), the shipped tool did not write the `Set-Cookie` lines to `evidence/`. The
  operator had to fall back to `curl -i` — a tool that does NOT enforce `scope.allow`. So the
  one class of finding that is *entirely* about response-header attributes (Secure/HttpOnly/
  SameSite) cannot be evidenced by the tool the skill mandates for evidence.
**Evidence:** `SECHDR-01-cookies-headers.http` (produced by `cap.py`) contained only
  `ADRUM_BTa`; the JSESSIONID and LoginCookie `Set-Cookie` lines the finding claims appear only
  in `LOW-003-cookies.http`, captured later with raw `curl -i`. The adversary confirmed via
  whole-engagement grep that no `cap.py` transcript recorded these cookies.
**Proposed change:** `scripts/capture.py` — (1) record every response header verbatim including
  repeated `Set-Cookie` lines (iterate `response.getheaders()` / `msg.get_all('Set-Cookie')`
  rather than a dict that collapses duplicates); (2) exempt cookie *attribute names*
  (`Secure`, `HttpOnly`, `SameSite`, `Path`, `Expires`, `Domain`) from redaction — redact only
  the cookie *value*, since the attributes are the whole point of a session-hardening finding;
  (3) add a one-line self-test to `scripts/benchmark.py` asserting a response with two
  `Set-Cookie` headers is captured with both, attributes intact. Document in the Tooling section
  that cookie findings are captured by `capture.py`, not by falling back to `curl -i`.
**Risk of this change:** Un-redacting cookie attributes must be surgical — the cookie *value* is
  a secret and must still be redacted; a sloppy fix could leak a live session token into
  `evidence/`. Repeated-header capture is low-risk and strictly more faithful. ~15 lines plus a
  benchmark case.
**Status:** MERGED 2026-10-10 — capture.py: Set-Cookie attribute redaction preserves attrs; duplicate header collapse fixed (dict() → .items()).

---

## [AUDIT-20260929-3] Nothing forces the crown-jewel-reachability question up front — an all-Low report over a 100%-untested crown jewel nearly shipped, and the "get us credentials" escalation happened only after two rounds

**Severity:** High
  (the engagement spent its entire budget on the unauthenticated perimeter and produced an
  all-Low deliverable while the stated objective — an authenticated banking session / money
  movement / cross-customer data — was never reachable with the inputs on hand; the residual is
  honestly labelled `Medium-Unknown`, but the client got low-severity hardening over the
  surface that actually holds the risk.)
**Source:** VAPT-IPORTAL-20260929 — the honest conclusion "the likely-critical surface is
  AUTHENTICATED (IDOR on 12 EVENT_IDs, authenticated Salary/WPS/bulk upload, role bypass) and is
  UNREACHABLE without credentials" was reached only at the END of round 2, after the operator
  pushed repeatedly and a peer tool (XBOW) reportedly found 3 Criticals we did not.
**Gap:** Doctrine habit 4 ("attempt before you declare") and step 12/12a (name the crown jewel)
  exist, and credential-strategy has an acquisition tree — but nothing makes the operator, at
  threat-model time, answer in one line: *"is the crown jewel reachable with the credentials and
  channel I actually have? If NO, this engagement cannot meet its stated objective, and that is a
  scope escalation to raise NOW, not a limitation to record at the end."* The Stage-A gate
  explicitly says "settle once, do not re-ask" — which is right for most things but here
  suppressed the single highest-value question (a one-time "the crown jewel is entirely behind
  auth and I have no creds — supply an admin + 2 customer accounts, or accept a perimeter-only
  scope?"). Asking that is not re-asking a settled item; it is reporting that the objective is
  unreachable with the current inputs.
**Evidence:** `scope.limitations` records FOUR crown-jewel-blocking gaps (authenticated authz,
  authenticated upload, origin-behind-WAF injection, network-scan-blocked). Every one was
  discovered and escalated late; `functional_coverage` shows ~11 high-value banking modules all
  `Requires Credentials`. `residual_risk: "Medium-Unknown — driven entirely by untested
  surface"`. The whole banking objective in STATE.md ("obtain an authenticated banking session →
  access another customer's data / move money") was never testable with the supplied inputs, and
  this was not surfaced as a blocking scope question at Stage A or Stage C.
**Proposed change:** `SKILL.md` Stage C — add step 12b (or extend 12a): *"State whether the crown
  jewel is reachable with the credentials and network channel you actually hold. If it is not —
  the objective sits behind an auth gate you cannot pass, or an origin/port your channel cannot
  reach — RAISE IT ONCE to the operator as a scope escalation before spending the budget on the
  perimeter: name exactly what access would make the objective testable (e.g. an admin + two
  same-role customer accounts; a route to the origin behind the WAF; raw-TCP to the host). An
  all-Low/clean report delivered over an admittedly-untested crown jewel is a coverage failure,
  not a result — the reachability escalation is the exception to 'do not re-ask'."* Add a
  `validate_findings.py` advisory: if the threat-model crown jewel maps to functions all marked
  `Requires Credentials`/`Not Accessible` AND no credential/access escalation is recorded in
  `scope.limitations`, warn.
**Risk of this change:** Tension with the anti-interruption doctrine — must be scoped tightly to
  "the OBJECTIVE is unreachable," not "some surface needs creds," or it re-introduces the
  interruption the gate was designed to remove. On engagements deliberately scoped as
  perimeter-only, the escalation is a single recorded note, not a blocker. Risk of the validator
  warning misfiring if the crown jewel isn't machine-linkable to coverage rows — keep it advisory.
**Status:** MERGED 2026-10-10 — SKILL.md step 12b crown-jewel reachability check added.

---

## [AUDIT-20260929-4] The network CHANNEL to the target is not captured at the gate, so channel-imposed coverage holes are discovered per-phase instead of declared up front

**Severity:** Medium
**Source:** VAPT-IPORTAL-20260929 — the target was reachable ONLY through an intercepting proxy
  that pins the upstream to 443. This foreclosed raw-TCP port scanning, non-443 services,
  OPTIONS/TRACE (the proxy answered with its own page — anomaly A3), and direct-TLS assessment.
  Each was discovered mid-engagement and written up as a separate `Not Accessible` coverage row.
**Gap:** The Stage-A gate intake table captures target, scope, auth, environment, credentials,
  intensity, forbidden, standards, window — but NOT *how the target is reachable and what that
  channel prevents you from testing*. On a proxy-only / jump-host / VPN-only target, the channel
  itself is a coverage-determining fact: it silently converts whole test classes to "Not
  Accessible." Discovering that per-phase (and resolving anomaly A3 about OPTIONS/TRACE returning
  the proxy's own page) is wasted motion, and risks a channel artefact being mistaken for target
  behaviour.
**Evidence:** `scope.limitations` lists four channel-derived holes (HTTP methods via the proxy,
  TLS terminates at the proxy, origin-behind-WAF, network-layer pinned to 443). ANOMALIES A3
  records OPTIONS/TRACE "returned Burp's own page (proxy intercepts) — NOT target behaviour",
  resolved as a limitation after investigation. The port-scan negative control failed because
  invented port 9999 echoed 443 — a channel property that voided the entire port sweep.
**Proposed change:** `SKILL.md` Stage A gate intake table — add a `channel` row: *"how the target
  is reached (direct | intercepting proxy | jump host | VPN), and what that channel forecloses —
  raw-TCP/non-443 ports, OPTIONS/TRACE if the proxy intercepts them, direct-TLS handshake,
  origin-vs-edge. Record the foreclosed classes as `Not Accessible (channel)` in
  `functional_coverage` at intake, not per-phase."* One line in `references/recon-methodology.md`
  noting that a proxy that answers identically on every CONNECT port voids the port sweep by
  definition (negative-control-fails-by-construction), so it is `Blocked`, never `Not Vulnerable`.
**Risk of this change:** Small addition to the gate; on directly-reachable targets the row is
  "direct — no channel constraints" and costs one line. Minor risk of over-declaring "Not
  Accessible" up front and then not revisiting if a better channel appears — mitigate with
  "re-open if a raw-TCP/origin path is later provided."
**Status:** MERGED 2026-10-10 — SKILL.md Stage A gate intake table: `channel` row added.

---

## [AUDIT-20260929-5] `recon.sh` has no proxy mode, so a proxy-only target gets no automated HTTP-surface recon — and loses the `00-summary.md` / `require_output` / negative-control silent-failure backstop entirely

**Severity:** Medium
**Source:** VAPT-IPORTAL-20260929 — the target was reachable only via `http://127.0.0.1:8080`,
  so `recon.sh` (which uses direct `dig`/`nslookup`/`openssl`/`curl`) could not run. All recon
  was done manually with `cap.py`/`curl --proxy`. Consequence flagged by `vapt-pipeline`: the
  engagement has no `intel/00-summary.md`.
**Gap:** `recon.sh` is where the skill's silent-failure protections live — `require_output()`
  per step, the *STEPS THAT PRODUCED NO OUTPUT* section, and the per-enumeration negative
  control (wildcard for hostname sweeps, closed port for port sweeps, 404 baseline for content
  discovery). When the tool can't reach the target, ALL of that machinery is bypassed and recon
  reverts to ad-hoc manual work whose completeness nothing checks. Here the substance happened
  to be in STATE.md, so nothing was actually silent — but that was operator diligence, not a
  guarantee the skill provided.
**Evidence:** No `intel/00-summary.md` exists (pipeline checkpoint item 6). The HTTP-layer
  collection steps `recon.sh` performs (headers, `.well-known`, `robots.txt`, `sitemap.xml`,
  common paths, method sweep, multi-page JS harvest, tech fingerprint) are all proxy-routable and
  were instead done by hand across RECON-01..19 and STATE.md, with no consolidated summary or
  require_output assertions.
**Proposed change:** `scripts/recon.sh` — accept an optional `--proxy http://host:port` and
  thread it into the `curl` calls for the HTTP-layer steps (headers, paths, methods, JS harvest,
  well-known, favicon), so proxy-only targets still get `00-summary.md`, `require_output` and the
  negative-control baseline for content discovery. Steps that cannot traverse an HTTP proxy (DNS,
  TLS handshake, raw-TCP port scan) are recorded explicitly as `Blocked (proxy channel)` in the
  summary — which is exactly the AUDIT-20260929-4 declaration, produced mechanically.
**Risk of this change:** DNS/TLS/port steps genuinely cannot go through an HTTP CONNECT proxy, so
  the proxy mode is partial by nature — must clearly mark those as Blocked rather than silently
  skipping, or it re-creates the false-coverage risk it is meant to close. Adds `--proxy` plumbing
  to many curl invocations (mechanical but touches several lines). Low behavioural risk when the
  flag is absent.
**Status:** MERGED 2026-10-10 — recon.sh: --proxy flag added; DNS/TLS/port-scan steps recorded as "Blocked (proxy channel)"; HTTP-layer curl calls route through the proxy; summary lists blocked steps.

---

## [AUDIT-20260929-6] No mechanical detector for a solo engagement that should have been a team — the solo→team escalation happened only because the operator pushed

**Severity:** Medium
**Source:** VAPT-IPORTAL-20260929 — this is PROP-20260929-7's own un-done follow-up. The
  engagement ran solo, produced 4 Low, missed the entire `/EntlWeb/` context and skipped the
  component-CVE review; the full team (recon + 4 tester lanes + adversary) was stood up only
  after the operator pushed repeatedly and cited a peer tool's 3 Criticals.
**Gap:** PROP-7 made "run as a company" the *default* in SKILL.md Stage A, which is the right
  guidance fix. But nothing *detects* when it did not happen. On this engagement the guidance
  (had it existed) would still have depended on the operator to stand up the team; the actual
  escalation was operator-driven. A guidance default with no backstop repeats the exact failure
  mode the skill has hit before (a merged-but-unenforced rule silently skipped).
**Evidence:** STATE.md shows a single actor from engagement start through the first report build
  and the second (deep-enumeration) pass — the TEAM DISPATCH block begins only after "Operator
  authorized full team, end-to-end re-assessment." The first report (4 Low) was built and
  validated PASSED solo.
**Proposed change:** `scripts/validate_findings.py` or `vapt-pipeline` — an advisory check: parse
  STATE.md AGENT LOG blocks; if only one distinct actor appears across all lanes AND the target is
  not recorded as a justified-trivial solo exception (`engagement.json` `solo_justification`),
  warn: "engagement ran solo — 'run as a company' is the default; record a solo justification or
  stand up the team." Add a matching `solo_justification` field to `findings.example.json`.
**Risk of this change:** Parsing STATE.md AGENT LOGs is heuristic and can misfire on genuinely
  trivial single-page targets — hence a WARNING plus an explicit opt-out field, not blocking.
  Could nag on legitimately solo work; the opt-out field keeps it a one-time acknowledgement.
**Status:** MERGED 2026-10-10 — validate_findings.py: WARNING when STATE.md shows ≤1 actor and no solo_justification in engagement.json; solo_justification field added to findings.example.json.

---

## [AUDIT-20260929-7] Component / known-CVE review (step 14d) has no `functional_coverage` row and no mechanical check — it was skipped entirely on the solo pass

**Severity:** Medium
**Source:** VAPT-IPORTAL-20260929 — the solo pass fingerprinted the stack (Ext JS, jQuery,
  AppDynamics) but never did the mandated step-14d component-CVE lookup; it was run only as
  round-2 LANE-3, which pinned Ext JS 3.4.0 (EOL) and confirmed no reachable Struts CVE.
**Gap:** Step 14d (component-version review) is merged doctrine (OPER-20260921-1), but there is
  no `functional_coverage` row that records the *decision* "component CVE review — done /
  none-reachable / could-not-verify," and no validator check that a target with fingerprinted
  versioned components produced one. So a skipped 14d (the exact failure that once missed an
  unauthenticated-RCE High) produces no artifact and no warning. Here the miss was benign (EOL
  status only), but the class is the one that historically hid a real High.
**Evidence:** `functional_coverage` (22 rows) has NO component/CVE-review row; the Ext JS 3.4.0
  EOL result lives only as an `observations[]` entry. Phase 04 profiled versioned components; the
  coverage table does not reflect whether they were CVE-reviewed. On the solo pass the review did
  not happen at all and nothing flagged its absence.
**Proposed change:** `scripts/validate_findings.py` — advisory: if `phase_log` phase 04 is
  `Completed` and any component with a version string is recorded, warn unless
  `functional_coverage` contains a row whose function matches `component|CVE|known.vuln|
  outdated` with a decision. Add a template `Component / known-CVE review` row to
  `findings.example.json`. One line in `SKILL.md` step 14d: "record the outcome as a
  `functional_coverage` row, not only as an observation."
**Risk of this change:** Regex-matching a coverage-row name is brittle (free-text function
  names); keep it a WARNING. On targets with no fingerprintable components it should stay silent —
  gate it on "a versioned component was recorded." Minor added length.
**Status:** MERGED 2026-10-10 — SKILL.md step 14d functional_coverage row mandate + validate_findings.py component/CVE review WARNING check.

---

## [AUDIT-20260929-8] No staleness guard between the report HTML and `findings.json` — a stale deliverable missing two findings and the entire team round was one manual check away from shipping

**Severity:** Medium
  (the HTML on disk at delivery time contained 0 of LOW-005/LOW-006 and none of the LANE-2/3/4/
  recon material — a materially under-reported client deliverable; caught only because
  `vapt-pipeline` manually compared mtimes.)
**Source:** VAPT-IPORTAL-20260929 — `vapt-pipeline` checkpoint, BLOCKING directive item 1.
**Gap:** `build_report.py` writes the HTML whenever it is run, and nothing detects that a report
  on disk predates the `findings.json` it claims to render. When findings are added in a later
  pass (here, the whole team round after the first solo report), the stale HTML silently
  under-reports. No tool guards this; it relied on the pipeline agent noticing a timestamp.
**Evidence:** `report/VAPT-IPORTAL-20260929.html` mtime 16:34 predated `findings.json` mtime
  17:47 and the entire team dispatch; grep confirmed 0 hits for LOW-005/LOW-006 in the delivered
  HTML. Pipeline had to raise "rebuild before this goes to the client."
**Proposed change:** `scripts/validate_findings.py` (with `--engagement-dir`) or a check in
  `build_report.py` — if `report/<ID>.html` exists and its mtime is older than `findings.json`,
  emit a BLOCKING error: "report HTML is older than findings.json — rebuild before delivery."
  Cheap, unambiguous, mechanical. Optionally have `build_report.py` embed the `findings.json`
  content hash in an HTML comment and validate it matches on the final check.
**Risk of this change:** mtime comparison is robust but can false-positive if files are copied/
  restored out of order (mtime not preserved) — the content-hash variant is more reliable but
  needs both tools to agree on the hash. Low downside; blocking is justified because the failure
  is a wrong deliverable.
**Status:** MERGED 2026-10-10 — validate_findings.py: BLOCKING report-staleness check (report HTML mtime < findings.json mtime).

---

## [AUDIT-20260929-9] On an all-Low report the executive `at_a_glance` completeness check never fires, so a finding can be silently omitted from the summary

**Severity:** Low
**Source:** VAPT-IPORTAL-20260929 — `executive_summary.at_a_glance` lists LOW-001..004 and omits
  LOW-005 (HPP), even though `findings[]` has five Lows and the narrative prose does mention it.
**Gap:** The AUDIT-20260821-1 fix warns when a *Critical/High* is missing from `at_a_glance`, by
  design (the field may be a curated subset on a large engagement). But on a report with no
  Crit/High, that warning can never fire, so an all-Low report's executive glance can omit
  findings with nothing to catch it. For a five-finding report the at_a_glance IS the finding
  list an executive reads; omitting one is an under-report, not curation.
**Evidence:** `findings.json` `at_a_glance` has 4 entries (LOW-001/002/003/004); `findings[]` has
  5 (…005). Validator returned PASSED.
**Proposed change:** `scripts/validate_findings.py` — when the report has no Critical/High
  finding AND total findings ≤ a small threshold (e.g. 8), warn if `at_a_glance` does not cover
  every finding ID. Above the threshold, keep the current curated-subset behaviour.
**Risk of this change:** Some testers deliberately curate even a small at_a_glance; keep it a
  WARNING, not blocking. The threshold is arbitrary and may need tuning. Minor.
**Status:** MERGED 2026-10-10 — validate_findings.py: WARNING when all-Low/Medium ≤8 findings and at_a_glance omits any finding ID.

---

## [AUDIT-20261008-1] 457 GraphQL operations discovered, 2 tested for injection — no systematic parameter sweep exists in the skill for encrypted-transport GraphQL APIs

**Severity:** Critical
  (caused a false coverage claim: the engagement report implies input validation testing was
  performed while 455 of 457 discovered operations were never sent an injection payload. On a
  target whose primary attack surface IS its GraphQL API, this is equivalent to testing the
  login page and declaring the application secure.)
**Source:** ESAM Green CAFM VAPT — the user asked why comprehensive SQLi across all GraphQL
  parameters was not done. The answer: nothing in the skill mandates it, and the operator
  followed the skill.
**Gap:** The skill's Phase 09 (Input Validation) and Phase 12 (API Security) say "test every
  endpoint from step 11" but provide no mechanical guidance for a GraphQL target with
  hundreds of operations behind an encrypted transport layer. `references/methodology.md`'s
  GraphQL adaptive branch covers introspection, alias amplification, batch, and depth limits
  — structural tests. It does NOT say: "for every query/mutation that accepts a String
  parameter, send at least one SQLi, one NoSQLi and one SSTI probe and record the result."
  The encryption layer (AES-encrypted combat parameter wrapping every query) made manual
  testing painful, so the operator tested 2 operations and stopped. The skill has no
  "decrypt-wrap-send-decrypt" automation guidance for encrypted-transport APIs.
**Evidence:**
  - `intel/js/ops_schema.json` — 457 operations extracted from JS bundles.
  - `evidence/sqli_test_results.json` — 2 operations tested (challenge.userName,
    getAllFilesFromMultiplePaths.filePaths). Zero interesting results.
  - `evidence/sqli_mega_scan.json` — `total_ops: 0, total_tested: 0`. The "mega scan"
    tested nothing.
  - `evidence/injection-deep-results.json` — 10 SQLi payloads against one parameter
    (all 400 Bad Request). No parameter-level sweep.
  - STATE.md Phase 09: "Limited (encrypted API)". Phase 12: "Partial (encrypted query
    limitation)".
  - ESAM-031 (Informational) claims "deep testing" of 8 attack vectors with trivial
    payload counts (9 SSTI, 10 cmd injection, 3 XXE) across what appears to be 2-3
    operations, not 457.
**Proposed change:**
  1. `references/methodology.md#phase-09` — add a subsection: *"Encrypted-transport
     API sweep: when the API wraps queries in a client-side encryption layer whose keys
     are known (a CWE-321 condition), build a replay harness that encrypts payloads
     using the extracted keys, sends them, and decrypts responses. Test every String
     parameter of every discovered operation with at least one probe per injection class
     (SQLi time-based, error-based; NoSQLi; SSTI; command injection). Log each as
     tested-clean or candidate. The harness is an engagement artifact, not throwaway."*
  2. `references/methodology.md#adaptive-branches` GraphQL branch — add: *"If
     introspection is disabled but operations are enumerated from JS bundles, the
     operation list IS the endpoint table. Every operation with a String/ID/Int
     parameter owes an injection probe — 'encrypted so I could not automate it' is a
     tool gap, not a coverage decision."*
  3. `SKILL.md` Stage D step 18 — add one line: *"On a GraphQL target, 'every endpoint'
     means every operation with injectable parameters, not a sample of two."*
**Risk of this change:** On a 457-operation target this is hundreds of requests per injection
  class — could be noisy and trigger rate limiting or WAF blocks. Mitigate with throttling
  and by prioritising operations that handle user-controlled business data (jobs, users,
  assets, files) over read-only metadata queries. Adds ~15 lines across two reference files.
  The real risk is that operators treat the automated sweep as coverage when a time-based
  blind SQLi needs careful baseline comparison — the sweep generates candidates, not verdicts.
**Status:** MERGED 2026-10-10 — methodology.md: "Encrypted-transport API sweep" subsection added; SKILL.md step 18 GraphQL every-operation line added.

---

## [AUDIT-20261008-2] engagement.json phase_log and functional_coverage never populated — the coverage gate was structurally bypassed

**Severity:** Critical
  (the report claims methodology coverage while the machine-readable coverage record is
  entirely empty. `validate_findings.py` cannot have passed on this file in any meaningful
  way — the engagement's own quality gate was non-functional.)
**Source:** ESAM Green CAFM VAPT — discovered during audit.
**Gap:** The skill mandates coverage accounting in Step 28 ("every function and every OWASP
  category gets an explicit decision") and `validate_findings.py` warns on missing coverage.
  But the operator never populated `findings.json` with `phase_log`, `functional_coverage`,
  `coverage`, `positive_findings`, `executive_summary`, `risk_assessment`, `attack_chains`,
  `remediation`, or `disclosure`. The file contains only `_meta`, `findings[32]`, and
  `observations[3]`. STATE.md has an informal phase status table that was never transferred
  to the canonical file. The engagement.json has a phase_log where every phase is still
  "Pending" or "In Progress" with empty notes. The skill says "findings.json is THE single
  source of truth for the report" — here it is an incomplete artifact that cannot drive
  `build_report.py` or pass `validate_findings.py`.
**Evidence:**
  - `findings.json`: `functional_coverage: [], phase_log: [], coverage: null,
    positive_findings: [], attack_chains: [], executive_summary: {}, risk_assessment: {},
    remediation: {}, disclosure: {}` — all empty.
  - `engagement.json`: every phase "Pending" or "In Progress", `phases_done: 0`,
    `endpoints_enumerated: 0`, `coverage: "0%"`, `validation_status: "NOT_STARTED"`.
  - No `intel/phase-03-endpoints.md` exists — the Step 11 gate artifact is missing.
**Proposed change:** This is an operator-execution failure, not a skill-text gap — the skill
  already mandates all of these. But the failure suggests the enforcement is too weak:
  `validate_findings.py` should BLOCK (not warn) when `phase_log` is empty or all-Pending,
  when `functional_coverage` has zero rows, and when `coverage.phases_done` is 0 on a file
  with findings. A file with 32 findings and zero coverage decisions is structurally invalid.
  Add to `SKILL.md` Step 29: *"A findings.json with findings but no coverage accounting
  cannot produce a report. Do not attempt to build until both exist."*
**Risk of this change:** Making these BLOCKING rather than WARNING could halt a legitimate
  in-progress engagement where the operator has not yet reached Step 28. Gate it on the
  presence of findings (if findings exist, coverage must exist) to avoid false positives
  during early phases. Low downside — this is the exact class of "empty artifact
  indistinguishable from a broken tool" the skill warns about.
**Status:** MERGED 2026-10-10 — validate_findings.py: BLOCKING check when findings exist but coverage accounting (phase_log + functional_coverage) is empty.

---

## [AUDIT-20261008-3] Two-account authorization matrix impossible when one credential fails — no escalation protocol exists

**Severity:** High
  (the engagement had two supplied accounts — Manager and Technician — but the Technician
  account never authenticated. The two-account matrix from Step 17 was structurally
  impossible, and vertical privilege escalation testing was untested. This was recorded as
  ANOMALY-1 and resolved as "account likely doesn't exist in staging" but never escalated
  as a scope gap.)
**Source:** ESAM Green CAFM VAPT — Technician credential "supportmech@emaar / Emaar@Cafm"
  returned "Request is incomplete" across all variations.
**Gap:** `references/credential-strategy.md` mandates the two-account matrix and says it is
  "not optional." But when a supplied credential fails, neither the skill nor the strategy
  says what to do: escalate to the client for a working credential? Record as a blocking
  scope limitation? Proceed with single-account testing and disclose? The operator here
  resolved the anomaly and proceeded with one account, but the consequence — that vertical
  privilege escalation (Manager to Technician and vice versa) is entirely untested — was
  never recorded as a scope limitation in engagement.json or findings.json.
**Evidence:**
  - STATE.md ANOMALY-1: "Technician credentials ... all variations return 'Request is
    incomplete'. RESOLVED: Account likely does not exist in staging environment."
  - STATE.md Phase 08: "Limited (encrypted API)". No mention that it was limited because
    only one account worked.
  - `scope.limitations` in engagement.json: "Two roles supplied: Manager and Technician.
    No Admin/Super-Admin credentials available — that vertical escalation is UNTESTED
    above Manager level." — mentions the MISSING admin role but does NOT mention that the
    Technician role ALSO did not work, making ALL vertical escalation untested.
**Proposed change:** `references/credential-strategy.md` — add a subsection: *"When a
  supplied credential fails: (1) Record the failure and the error verbatim. (2) Attempt
  all plausible variations (case, domain prefix, encoding). (3) If still failing, RAISE
  to the operator/client within the testing window — a non-working credential is not a
  limitation to record at the end, it is a blocker to resolve now. (4) If unresolved,
  record in scope.limitations that the role is UNTESTED and name every test class that
  depends on it (vertical privesc, role-specific IDOR, cross-role workflow). A single-
  account engagement where two were supplied is a degraded engagement, not a normal one."*
**Risk of this change:** Adds a mid-engagement escalation, which the gate doctrine tries to
  minimize. But a non-working credential is not a re-ask — it is reporting that an input
  the client provided is broken. One escalation early is cheaper than an untested vertical
  escalation surface. Minor added length to credential-strategy.md.
**Status:** MERGED 2026-10-10 — credential-strategy.md: "When a supplied credential fails" escalation protocol added.

---

## [AUDIT-20261008-4] BOLA found on one operation (listAllRoles) but never extended to the other 456 — no systematic IDOR/BOLA sweep exists for GraphQL

**Severity:** High
  (ESAM-013 proved cross-domain BOLA on listAllRoles. The finding itself states "the same
  BOLA pattern likely affects other parameterized queries." That hypothesis was never tested.
  On a multi-tenant CAFM system with 457 operations handling jobs, users, assets, buildings,
  service requests, documents, and alarms, every domain-parameterized query is a candidate.
  The engagement found the class and then stopped.)
**Source:** ESAM Green CAFM VAPT — ESAM-013 cross-domain BOLA discovered on listAllRoles.
  No further BOLA testing on other operations is evidenced.
**Gap:** The skill (Step 17, Phase 08) mandates authorization testing but does not say: "when
  you find a BOLA pattern, sweep every operation that accepts the same parameter class
  (domain, userId, tenantId, buildingId) to establish the SCOPE of the vulnerability." The
  finding was written as a single-operation issue when it is almost certainly a systemic
  access-control architecture flaw. The difference between "one query leaks cross-tenant
  roles" and "every query leaks cross-tenant everything" is the difference between a Medium
  and a Critical.
**Evidence:**
  - ESAM-013: "the same BOLA pattern likely affects other parameterized queries" — stated
    in the finding but never tested.
  - `evidence/privilege-escalation-results.json`: only listAllRoles tested for cross-domain.
    Other operations like getJobFilter, getUserFilter, getAlarmConsoleInitialData returned
    "400: Bad Request" — likely encryption-related failures, not actual authorization tests.
  - No evidence of BOLA testing on jobs, users, assets, service requests, documents, or
    alarm operations.
**Proposed change:** `references/methodology.md#phase-08` — add: *"When a BOLA/IDOR pattern
  is confirmed on one operation, establish its scope: test every operation that accepts the
  same parameter class (domain, tenant, user ID, object ID). The finding severity depends on
  scope — a single leaky query is Medium; a systemic tenant-isolation failure is Critical.
  On a GraphQL target, grep the operation list for every query/mutation that takes the
  confirmed-vulnerable parameter name and test each."*
**Risk of this change:** On a large API this could be hundreds of requests per parameter —
  similar rate/noise concerns as AUDIT-20261008-1. Mitigate by prioritising operations that
  return sensitive data (users, PII, financial). Adds ~5 lines to methodology.md. The real
  risk is the operator treating the sweep as proof of absence when some operations may
  require specific input formats that cause false negatives — the sweep generates candidates,
  and the skill's existing "each candidate must be verified" gate handles this.
**Status:** MERGED 2026-10-10 — methodology.md: GraphQL-specific BOLA sweep subsection added.

---

## [AUDIT-20261008-5] No team was stood up — engagement ran solo with no verifier, adversary, or parallel tester on a 457-operation target

**Severity:** High
  (SKILL.md Stage A step 0 — merged 2026-09-29 — mandates "run as a company" by default.
  This engagement was initiated 2026-10-07, eight days after that merge. No team was stood
  up. No AGENT LOG blocks from vapt-verifier, vapt-adversary, vapt-pipeline, vapt-recon,
  or vapt-lead exist in STATE.md. Every Critical and High finding shipped without
  independent reproduction or adversarial review.)
**Source:** ESAM Green CAFM VAPT — STATE.md shows "Lanes: Operator: Full assessment, all
  phases" — a solo engagement with no justification recorded.
**Gap:** This is the exact failure PROP-20260929-7 was written to prevent. The rule exists
  but was not followed, and the mechanical detector proposed in AUDIT-20260929-6 was never
  merged (Status: PROPOSED). The engagement produced 6 Criticals and 11 Highs with zero
  independent verification. Several of these (ESAM-029 JWT bypass, ESAM-032 MQTT
  exploitation) are high-stakes claims that could be false positives without independent
  reproduction.
**Evidence:**
  - STATE.md LANES section: "Operator: Full assessment, all phases" — no other agents.
  - No REPRODUCTION lines in STATE.md.
  - No VERDICTS lines in STATE.md.
  - findings.json has no `validation` objects on any finding.
  - The "run as a company" rule was merged 2026-09-29; this engagement started 2026-10-07.
**Proposed change:** Escalate AUDIT-20260929-6 from PROPOSED to priority merge: the advisory
  check in `validate_findings.py` that warns when STATE.md shows a single actor and no
  `solo_justification` is recorded. Additionally: `validate_findings.py` should BLOCK when
  any Critical or High finding lacks a `validation.independent_reproduction` field — this is
  the mechanical enforcement of Phase 13 gate 1 ("two independent reproductions, one from
  a fresh session") that currently has no script backing.
**Risk of this change:** The STATE.md parser is heuristic (acknowledged in AUDIT-20260929-6).
  The validation.independent_reproduction block is new schema — existing engagements would
  need migration. Keep the STATE.md check as WARNING and the missing-reproduction-on-
  Crit/High as BLOCKING — a Critical without independent reproduction is the exact failure
  the verification gate exists to prevent.
**Status:** MERGED 2026-10-10 — validate_findings.py: BLOCKING when any Critical/High lacks validation.independent_reproduction; solo detector WARNING merged via AUDIT-20260929-6.
