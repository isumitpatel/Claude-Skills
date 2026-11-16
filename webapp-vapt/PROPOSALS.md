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

---

## [AUDIT-20261016-1] attack_chains[].steps[].ref fields are not validated against finding IDs — a post-adversary renumbering shipped 10+ wrong cross-references in the kill chain section

**Severity:** Critical
  (caused wrong cross-references in a client-facing report section: the kill chain shows
  chain steps labelled "SQLi on corpId" pointing at MEDIUM-001, which is actually the CORS
  finding. A client engineer following the chain will read the wrong finding. This is the
  same class as AUDIT-20260821-1 — a renumber left dangling references — but in a section
  that check does not cover.)
**Source:** FABeAccess CCD Portal VAPT — discovered during auditor walk of attack_chains refs.
**Gap:** `validate_findings.py`'s existing referential-integrity check (AUDIT-20260821-1,
  merged) covers `executive_summary`, `timeline`, `risk_assessment`, `remediation`, and
  `functional_coverage`. It does NOT cover `attack_chains[].steps[].ref`. So after the
  adversary downgraded 3 Criticals to High and 2 Highs to Medium — requiring a full ID
  renumber — the attack_chains refs were not updated and no validator caught it.
**Evidence:** Grep of `attack_chains[].steps[].ref` in findings.json shows 10+ wrong refs:
  - Chain "Supply Chain": ref "HIGH-006" labelled "page-source.com" — HIGH-006 is GCIFID, should be HIGH-003
  - Chain "Supply Chain": ref "MEDIUM-002" labelled "Static nonce" — MEDIUM-002 is Next.js CVEs, should be HIGH-002
  - Chain "SQLi to Database": ref "MEDIUM-001" labelled "Boolean-blind SQLi" — MEDIUM-001 is CORS, should be HIGH-001
  - Chain "CORS + JWT": ref "MEDIUM-002" labelled "Static nonce XSS" — should be HIGH-002
  - Chain "Info Disclosure": ref "MEDIUM-001" labelled "SQLi on corpId" — should be HIGH-001
  - Chain "CVE Auth Bypass": ref "MEDIUM-001" labelled "Patched BOLA" — should be HIGH-004/005
  - Chain "Dual Supply-Chain": ref "HIGH-006" labelled "page-source.com" — should be HIGH-003
  - Chain "Dual Supply-Chain": ref "LOW-006" labelled "AppDynamics RUM" — LOW-006 is Azure AD App ID leak
  - Chain "Network Proximity": ref "MEDIUM-001" labelled "SQLi" — should be HIGH-001
  These wrong refs render the report's kill chain section factually incorrect.
**Proposed change:** `scripts/validate_findings.py` — extend the existing `check_references`
  function to also scan `attack_chains[].steps[].ref` for every entry. Any ref that does not
  match a finding ID in `findings[]` is a BLOCKING error (same severity as phantom refs in
  executive_summary). Additionally: when the adversary or any review causes an ID renumber,
  add to the correction sweep checklist (validation-protocol.md#correction-sweep) an explicit
  line: "attack_chains[].steps[].ref — every chain step must point to a finding that still
  exists under that ID."
**Risk of this change:** Minimal. The existing check_references infrastructure handles this
  pattern; extending it to attack_chains is ~10 lines. On engagements with no chains, the
  check is a no-op. Could false-positive if a chain intentionally references an observation
  or intel item by a non-finding ID — but the current schema defines `ref` as a finding ID,
  so this would itself be a schema error.
**Status:** MERGED — implemented in validate_findings.py: attack_chains steps[].ref validated against finding_ids (BLOCKING error on mismatch)

---

## [AUDIT-20261016-2] PoC auto-generation produces syntactically invalid commands — 8 of 24 findings have non-reproducible PoC fields in the client report

**Severity:** High
  (a client engineer attempting to reproduce 8 findings from the report will encounter
  malformed URLs that cannot be executed. This undermines the report's core value proposition:
  independent reproducibility.)
**Source:** FABeAccess CCD Portal VAPT — discovered during auditor report-quality check.
**Gap:** When a finding scaffold is populated hastily (or by template expansion), the `poc`
  field sometimes receives a concatenation of the host URL and the endpoint/description
  without a space or proper path separator. The skill's finding scaffold shows `poc` as a
  required field with a minimum of 40 characters, but `validate_findings.py` only checks
  length and presence — not whether the content is a syntactically valid command or request.
**Evidence:** 8 findings have malformed PoC fields where the hostname is concatenated directly
  with the HTTP method or a description string:
  - HIGH-005: `curl -sk https://fabeaccess-cert.bankfab.comGET /rcdorch/routings`
  - MEDIUM-003: `curl -sk https://fabeaccess-cert.bankfab.comALL state-changing endpoints`
  - MEDIUM-005: `curl -sk https://fabeaccess-cert.bankfab.comSession management`
  - MEDIUM-008: `curl -sk https://gcnweb-cert.bankfab.comALL pages`
  - LOW-002: `curl -sk https://fabeaccess-cert.bankfab.comGET /api/health`
  - LOW-003: `curl -sk https://gcnweb-cert.bankfab.comALL responses`
  - LOW-005: `curl -sk https://gcnweb-cert.bankfab.comALL pages`
  - LOW-009: `curl -sk https://fabeaccess-cert.bankfab.comGET /`
  None of these are executable as written.
**Proposed change:** `scripts/validate_findings.py` — add a WARNING check on `poc` fields:
  if the field starts with `curl` or contains `https://`, validate that every URL in the
  string is syntactically valid (scheme://host/path, no letters directly abutting the
  hostname without a `/`). Pattern: flag any match of
  `https?://[a-zA-Z0-9.-]+\.(com|net|org|io|[a-z]{2})[A-Z]` (hostname immediately followed
  by an uppercase letter, which is never a valid URL). Text: "HIGH-005 poc contains a
  malformed URL (hostname concatenated with method/text) — not reproducible as written."
  Also add to `SKILL.md` finding scaffold comment on `poc`: "must be a command or
  request that executes as-is — if it contains a URL, the URL must be syntactically valid."
**Risk of this change:** The regex heuristic may false-positive on intentionally odd URLs
  (e.g., a host whose path starts with a capital letter like `/Login`). Keep as WARNING.
  On well-formed PoC fields, the check is silent. Adds ~15 lines.
**Status:** MERGED — implemented in validate_findings.py check_finding(): WARNING when poc contains hostname-concatenated-with-uppercase pattern

---

## [AUDIT-20261016-3] Adversary correction sweep was incomplete — "404 to 401" fix applied in some fields but not all, contradicting the verifier's own evidence in the same report

**Severity:** High
  (the report simultaneously says an endpoint "now returns 401 (auth added)" in one field
  and "Endpoint now 404" in another field of the same finding. A client reading both will
  not know which is true. This is the exact class that PROPOSAL 2026-09-17-C was merged to
  prevent — a withdrawn or corrected claim surviving in narrative fields the sweep missed.)
**Source:** FABeAccess CCD Portal VAPT — adversary OPEN ISSUE flagged "CRIT-001 + HIGH-002
  factual error: findings say 'now 404' but VERIFY-CRIT001-run1.http and
  VERIFY-HIGH002-run1.http both show 401." Correction was partially applied.
**Gap:** The adversary's correction sweep instruction (PROPOSAL 2026-09-17-C, merged as
  validation-protocol.md#correction-sweep) lists the fields to sweep. But the operator
  corrected `affected_scope` on HIGH-001 to "401" while leaving `counter_argument` on the
  same finding as "Endpoint now 404". HIGH-004's `affected_scope` and `description` still
  say "now 404" when the verifier evidence file (VERIFY-HIGH001-run1.http per pre-renumber
  naming) shows 401. HIGH-005's `affected_scope` says "Now 404" vs verifier 401.
  The merged correction-sweep rule exists; it was not followed, and no tool enforces it.
**Evidence:**
  - HIGH-001 `counter_argument`: "Endpoint now 404 but underlying query vulnerability
    likely persists." — verifier evidence: 401, not 404.
  - HIGH-004 `affected_scope`: "Corporate directory data. Now 404." — adversary VERDICTS:
    "endpoint returns 401 (auth added)".
  - HIGH-005 `affected_scope`: "UAE bank routing database. Now 404." — adversary VERDICTS:
    "endpoint returns 401 (auth added)".
  - HIGH-006 says 404 — this one IS correct per verifier (HIGH-003 original, endpoint removed).
**Proposed change:** `scripts/validate_findings.py` — when STATE.md VERDICTS exist and
  contain a factual correction (pattern: "findings say X but evidence shows Y"), scan the
  corresponding finding in findings.json for the OLD value. If found, emit a BLOCKING error:
  "HIGH-001 counter_argument still says '404' but VERDICTS corrected this to '401' — the
  correction sweep is incomplete." This is mechanically detectable because the adversary
  records both the wrong value and the right one.
  Alternatively (lighter): add to validation-protocol.md#correction-sweep an explicit
  checklist step: "After applying each adversary correction, grep the ENTIRE finding object
  for the old value. Every hit is a field the sweep missed."
**Risk of this change:** The validator parsing STATE.md VERDICTS for factual corrections is
  heuristic and fragile (free-text parsing). The lighter alternative (a checklist line) is
  more robust but depends on the operator following it — which is exactly what failed here.
  Take the lighter option and accept that some will still be missed; the auditor catches the
  rest.
**Status:** PROPOSED

---

## [AUDIT-20261016-4] COVERAGE CHALLENGE has no fallback when vapt-lead is absent — D3 gate item 7 was structurally impossible on this engagement

**Severity:** Medium
  (the COVERAGE CHALLENGE is a D3 exit gate requirement: "the lead must ask the operator to
  name three things about this target that were NOT tested." On this engagement no vapt-lead
  was dispatched. The challenge was recorded as "awaiting vapt-lead at pre-report checkpoint"
  and never completed. This means the single most human-judgment-dependent quality control
  in the whole methodology — the one that catches silent omissions no other control can — was
  skipped because the agent that owns it did not exist.)
**Source:** FABeAccess CCD Portal VAPT — STATE.md COVERAGE CHALLENGE section reads
  "(awaiting vapt-lead at pre-report checkpoint)".
**Gap:** The skill assigns the coverage challenge exclusively to vapt-lead (step 23c item 7
  and the checkpoint cognition section). When the team is stood up incompletely — vapt-lead
  missing but vapt-verifier, vapt-adversary and vapt-chain-researcher present — no other
  agent inherits the challenge. The D3 gate has 7 items; items 1-6 are quantitative and can
  be checked by any agent or the operator; item 7 is qualitative and requires someone to
  play devil's advocate. On a no-lead engagement, items 1-6 can pass and item 7 silently
  does not happen.
**Evidence:** STATE.md shows 6 agents ran (vapt-recon, operator, vapt-verifier, vapt-adversary,
  vapt-chain-researcher, plus the operator). No vapt-lead AGENT LOG block exists. COVERAGE
  CHALLENGE is the only section that is explicitly "awaiting" an agent — every other section
  was completed by the agents that did run.
**Proposed change:** `SKILL.md` step 23c item 7 — add a fallback: "If vapt-lead was not
  dispatched, the operator MUST run the coverage challenge themselves before the D3 gate
  closes. Record 'Coverage challenge run by operator (no lead dispatched)' and the three
  named untested surfaces. The challenge is the gate item, not the agent — if the agent is
  absent, the gate still applies." Also in `scripts/validate_findings.py`: if STATE.md
  COVERAGE CHALLENGE section is empty or contains "awaiting", warn: "Coverage challenge
  not completed — D3 gate item 7 is open."
**Risk of this change:** The operator self-challenging is weaker than a lead challenging
  the operator (the lead exists because self-review is unreliable). But a self-challenge
  that names three untested surfaces is strictly better than no challenge at all. The
  validator parsing STATE.md for a specific section is heuristic — keep as WARNING.
**Status:** MERGED — implemented in SKILL.md D3 gate item 7 (COVERAGE CHALLENGE fallback for solo engagements)

---

## [AUDIT-20261016-5] TESTING LEDGER had 10 rows for a 50-endpoint engagement — the D3 exit gate's parameter-coverage check was structurally impossible

**Severity:** Medium
  (the testing ledger is "the ONLY artifact that tracks work attempted vs work completed" per
  the skill. With 10 rows for ~50 endpoints across 16 mandatory vulnerability classes, the
  claimed "85% coverage (unauthenticated)" in assets and "10 of 12 phases completed" in
  coverage is unverifiable. The D3 exit gate's question 1 — "parameter coverage >= 80%?" —
  cannot be answered because the denominator (parameters available) and the numerator
  (parameters tested from the ledger) are both absent from the record.)
**Source:** FABeAccess CCD Portal VAPT — STATE.md TESTING LEDGER has exactly 10 rows.
  endpoints-inventory.md lists ~50 endpoints across 8 microservices.
**Gap:** The skill mandates "a tester MUST append a row for every (endpoint x class) it
  tested, including negatives" (engagement-state.md). This was not done — only findings and
  a few key tests were logged, not negatives. The result: everything that was tested and
  found clean is invisible. The skill also says "a claimed coverage number with no ledger
  entries behind it is treated as zero" — by that standard, this engagement's tested
  coverage outside the 10 recorded rows is zero.
  The root cause is that the ledger was created during the mid-engagement restructure (AGENT
  LOG 10:00 "Created testing ledger from existing work") by backfilling FROM findings, not
  forward-logging DURING testing. By the time the restructure happened, testing was already
  15-20% complete per the operator's own estimate, and retroactive ledger population never
  catches the negatives.
**Evidence:**
  - STATE.md TESTING LEDGER: 10 rows, all CANDIDATE (finding-grade results only, no
    "Not Vuln" rows).
  - intel/endpoints-inventory.md: ~50 endpoints, ~35 unauthenticated or partially accessible.
  - 10 rows / (35 endpoints x ~5 applicable classes) = ~6% ledger coverage.
  - evidence/ contains 37 .http files showing tests that have NO ledger row (e.g.,
    SQLI-01/02/03 for LOV entityType, SSRF-01, RESET-01/02, A5-omniapprovals — all tested,
    none in the ledger).
**Proposed change:** Two changes:
  1. `SKILL.md` execution loop — add: "The TESTING LEDGER is populated DURING testing, not
     after. A mid-engagement restructure that backfills from findings will capture positives
     and miss every negative, which is exactly the coverage the ledger exists to prove."
  2. `scripts/validate_findings.py` (with `--engagement-dir`) — advisory: if STATE.md
     TESTING LEDGER row count < (coverage.endpoints_enumerated x 3), warn: "Testing ledger
     has N rows for M enumerated endpoints — ledger may be incomplete." The multiplier 3 is
     conservative (not all 16 classes apply to every endpoint) but catches gross
     under-population like 10 rows for 50 endpoints.
**Risk of this change:** The validator parsing STATE.md is heuristic. The multiplier is
  arbitrary and will false-positive on targets with few applicable classes (e.g., a static
  site with 20 endpoints but only header/config classes applicable). Keep as WARNING. The
  execution-loop wording is low-risk guidance.
**Status:** MERGED — implemented in validate_findings.py check_process_artifacts() GAP 2 (testing ledger completeness: ERROR when rows < 30% of endpoints_enumerated)

---

## [AUDIT-20261016-6] browser.py never used on a Next.js SPA — no DOM XSS testing, no runtime endpoint observation, no SPA crawl performed

**Severity:** Medium
  (the target is a Next.js SPA on both hosts — the exact class of application where browser.py's
  runtime observation is most valuable and where DOM-based XSS is most likely. MEDIUM-008
  documents User-Agent reflection in a meta tag and __NEXT_DATA__ — a potential DOM XSS vector
  that was never tested for execution because browser.py domxss was never run. The skill
  mandates "browser.py domxss against every sink that reflects URL/query/postMessage data into
  the DOM" (step 18e). Additionally, step 6a mandates "RUN the app and observe the requests it
  actually makes" — but no runtime crawl was performed, so the endpoint inventory was built
  entirely from static extraction and manual curl exploration.)
**Source:** FABeAccess CCD Portal VAPT — glob of evidence/ shows no browser.py outputs
  (no .dom.html files, no .png screenshots, no browser-*.json verdict files). grep of
  STATE.md for "browser.py" returns zero matches.
**Gap:** The skill mandates browser.py for DOM XSS testing (step 18e), SPA runtime observation
  (step 6a), and clickjacking testing (implicit via references/browser-testing.md). None of
  these were performed. The engagement instead relied entirely on curl-based testing, which
  by definition cannot detect DOM-based XSS (curl does not execute JavaScript) and cannot
  observe the runtime requests a Next.js SPA makes after hydration.
  This is not a new gap in the skill text — steps 6a and 18e are clear. It is an execution
  gap that no validator currently catches.
**Evidence:**
  - evidence/ directory: 67 files, zero browser.py outputs (no .dom.html, .png, or
    browser-*.json files).
  - MEDIUM-008 (User-Agent reflection): verdict "Confirmed" with encoding bypass not
    demonstrated — browser.py domxss would have produced a definitive EXECUTED/REFLECTED-ONLY
    verdict.
  - endpoints-inventory.md: built from JS bundle extraction + manual curl. Step 6a's gate
    says "the endpoint table is built primarily from observed runtime traffic" — this was not
    met.
  - functional_coverage: no "DOM XSS" row exists.
**Proposed change:** `scripts/validate_findings.py` — advisory: if any `assets[].note`
  contains "Next.js" or "SPA" or "React" or "Angular" or "Vue" AND evidence/ contains zero
  files matching `*.dom.html` or `*domxss*` or `browser-*`, warn: "SPA detected but no
  browser.py evidence found — DOM XSS testing (step 18e) and runtime endpoint observation
  (step 6a) may have been skipped." Also add to `functional_coverage` template a mandatory
  "DOM-based XSS" row for any SPA target.
**Risk of this change:** The asset-note parsing is brittle (free-text). Could false-positive
  on a target where browser.py was genuinely inapplicable (server-rendered, no client-side
  routing). Keep as WARNING. The functional_coverage row is low-risk and makes the coverage
  decision explicit.
**Status:** MERGED — implemented in SKILL.md step 18e (SPA gate: browser.py mandatory on SPAs, zero evidence = incomplete) and methodology.md SPA adaptive branch

---

## [AUDIT-20261016-7] Two self-verification regexes are narrower than the valid content they check — false positives in the agent roster and solo-engagement checks

**Severity:** Low
  (both are false positives, not false negatives — they over-report rather than hide a real
  gap, so the immediate cost is a misleading WARNING rather than a missed defect. But a
  validator that cries wolf on a genuinely well-run, multi-agent engagement teaches operators
  to dismiss its warnings on sight, which is exactly the habit that lets a real gap through
  later. This is the same failure shape as AUDIT-20260917-1, in a different regex.)
**Source:** vapt-pipeline, post-report checkpoint, FABeAccess CCD Portal VAPT
  (IAPP-FAB-FABEACCESS-2026). Found while running the standard toolchain-health step
  (`verify_skill.py`, then `validate_findings.py --fix`) — both fired a warning that did not
  survive a root-cause check against the actual files.
**Gap:** Two independent regexes are narrower than the valid content they are meant to match:
  1. `scripts/verify_skill.py` line 57: `listed = set(re.findall(r'`(vapt-[a-z]+)`', skill))`.
     The character class `[a-z]+` excludes the hyphen, so it cannot capture any agent name
     with a second word. `vapt-chain-researcher` is named in SKILL.md's agent table (with
     backticks, matching the intended pattern) and in three more places in prose, but the
     regex only captures `vapt-chain` from it — so the agent is reported as "exists but is
     not named in SKILL.md" even though it plainly is, every time `verify_skill.py` runs.
  2. `scripts/validate_findings.py`'s solo-engagement detector (added per AUDIT-20260929-6 +
     AUDIT-20261008-5): `re.finditer(r"(?:^|\n)\s*(?:AGENT|Actor|Lane)\b[:\s]+(\S+)",
     state_text)`. This only matches a line that starts (after whitespace only) with the
     literal word `AGENT`, `Actor`, or `Lane`, followed by `:`/whitespace and one token. A
     STATE.md that records the team via a `## LANES` section (bullet rows like
     `- L1 recon-breadth : owner=vapt-recon · ...`) and an `## AGENT LOG` section (entries
     headed `### <date> · <agent> · <description>`) — both valid, already-documented
     conventions elsewhere in this same skill — satisfies neither branch of the regex: the
     section headers are preceded by `#`/`##` (not whitespace), and "LANES"/"L1" don't match
     `Lane\b`/`AGENT\b` as whole-word literals. A six-agent engagement with a dated log entry
     for each agent is reported as having "no AGENT/Actor/Lane lines."
**Evidence:**
  - `verify_skill.py` output: `[!] agent vapt-chain-researcher exists but is not named in
    SKILL.md` — while `grep -n "vapt-chain-researcher" SKILL.md` returns 5 hits, including
    the full agent-dispatch-table row at SKILL.md:1483 with the name in backticks.
  - `validate_findings.py --fix` output: `[!] team: STATE.md shows no AGENT/Actor/Lane
    lines... Record a solo_justification...` — while this engagement's STATE.md has
    `## LANES` (6 lanes, each `owner=vapt-*`) and `## AGENT LOG` with 8 dated entries from 6
    distinct named agents (operator, vapt-recon, vapt-chain-researcher,
    independent-reproducer, vapt-adversary, vapt-auditor) — the opposite of solo.
**Proposed change:**
  1. `verify_skill.py` line 57 — change `vapt-[a-z]+` to `vapt-[a-z-]+`. One-character fix;
     the convention of hyphenated multi-word agent slugs is already used elsewhere in the
     skill, this regex just never accounted for it.
  2. `validate_findings.py` solo-engagement detector — before falling back to "no agent
     lines," also check for (a) a `## LANES` section with 2+ distinct `owner=` values, or
     (b) a `## AGENT LOG` / `### ... · <agent> · ...` section with 2+ distinct agent tokens
     in the header position. Treat either as first-class evidence of a team, not just the
     literal `AGENT:`/`Actor:`/`Lane:` line prefix the regex currently requires.
**Risk of this change:** Both are narrowing-to-correctness fixes with no behavior change for
  the case each check exists to catch (a genuinely un-rostered agent file, or a genuinely
  solo/undocumented engagement still fire correctly). The `verify_skill.py` fix cannot
  introduce a false negative — `[a-z-]+` still only matches lowercase-and-hyphen slugs. The
  `validate_findings.py` broadening parses more free text (`owner=` values) and could
  under-fire if a third STATE.md convention emerges later; acceptable because this check is a
  WARNING, not a blocking gate.
**Status:** MERGED — (1) verify_skill.py: regex fixed `vapt-[a-z]+` → `vapt-[a-z-]+`; (2) validate_findings.py: solo detector now also parses `owner=` in LANES and `### date · agent ·` in AGENT LOG, plus upgraded to BLOCKING (GAP 17 in check_process_artifacts)

---

## 2026-10-16 — proposals from engagement IAPP-FAB-FABEACCESS-2026 (fabeaccess-cert.bankfab.com)

Six proposals raised by gaps discovered during the FAB Bank FABeAccess CCD module VAPT.
Target: corporate banking portal (Next.js SPA + API Gateway + F5 BigIP ASM WAF + PostgreSQL/CockroachDB).
24 findings (0C, 6H, 9M, 9L). Authenticated testing via CIBA OAuth2 flow with custom `Sessionid` header.

### [AUDIT-20261016-1] Auth header discovery must be mandatory before any authenticated testing — custom header wasted 30+ minutes

**Severity:** High
**Source:** FABeAccess VAPT — the application uses `Sessionid: Bearer <JWT>` instead of the
standard `Authorization: Bearer <JWT>`. All authenticated requests using `Authorization`
returned 401 "Invalid token" — identical to expired/missing token errors, making diagnosis
impossible without examining captured traffic. 30+ minutes wasted before discovering the
correct header from Burp proxy history.
**Gap:** The skill mandates JWT testing (methodology.md Phase 07 JWT specifics), credential
strategy (credential-strategy.md), and even documents required companion headers (engagement
gate). But nowhere does it say: **before sending your first authenticated request, examine a
REAL successful authenticated request from the intercepting proxy to discover the exact header
name, format, and companion headers.** The assumption that `Authorization: Bearer` is the auth
header is baked into every example and every test script.
**Evidence:**
- `memory/feedback_auth-testing-gaps.md` Gap 1: "Always examine a REAL authenticated request
  from Burp proxy history BEFORE sending authenticated test requests."
- 30+ minutes of valid tokens sent in wrong header, all returning 401
- `engagement.json` credentials field initially said "none supplied" even after CIBA was working
**Proposed change:** Add to SKILL.md Stage D step 15 (Authentication), immediately after
"If you have no credentials, test the login FORM anyway":

```
15a. **Auth header discovery — mandatory before any authenticated request.**
Before sending your FIRST authenticated test request, extract the exact auth mechanism
from a REAL successful authenticated request in the intercepting proxy:
- The header NAME carrying the token (not always `Authorization` — apps use `Sessionid`,
  `X-Auth-Token`, `X-Access-Token`, `Token`, `Api-Key`, custom names)
- The header VALUE format (`Bearer <jwt>`, `Token <jwt>`, bare token, `Basic <b64>`)
- ALL companion headers required (CSRF tokens, session cookies, custom flags like `Sys`,
  `X-Ts-Ajax-Request`)
- Cookie requirements (F5/WAF session cookies, CSRF cookies, tracking cookies)
Document in engagement.json under a new `technology.auth_mechanism` object:
  `{ "header": "Sessionid", "format": "Bearer <JWT>", "companions": [...], "cookies": [...] }`
Gate: do not send authenticated test requests until this is recorded.
```

Also add to `references/credential-strategy.md` a new section "Auth mechanism discovery"
with the procedure and common non-standard header names.
**Risk of this change:** Adds one mandatory step to authenticated testing. The step is fast
(examine one proxy request, ~30 seconds) and prevents a class of failure that wastes 30+
minutes. Net positive even on the first engagement.
**Status:** MERGED — implemented in SKILL.md step 15a (auth header discovery gate) and credential-strategy.md (auth mechanism discovery section)

### [AUDIT-20261016-2] Session-driven vs param-driven endpoint classification missing — SQLi/IDOR testing wasted on session-driven endpoints

**Severity:** Medium
**Source:** FABeAccess VAPT — 4 of 6 authenticated endpoints ignore URL parameters entirely
and read user identity from JWT session claims (`sub`, `gis`). SQLi and IDOR testing on URL
params was irrelevant for these endpoints — the server never saw the injected values.
**Gap:** The methodology tests every parameter for injection (step 18c) and every identifier
for IDOR (step 17b), but never asks: **does this endpoint actually USE this parameter, or does
it read the value from the session?** On session-driven endpoints, URL-param SQLi is testing
nothing, and IDOR is structurally impossible (the identifier comes from a signed JWT, not the
request). No current step catches this.
**Evidence:**
- `STATE.md` authenticated SQLi assessment: "4 out of 6 authenticated endpoints returned
  identical data whether corpId/userId was correct, wrong, or contained quotes. They read
  the value from JWT sub/gis claims, not the URL."
- `memory/feedback_auth-testing-gaps.md` Gap 6: "Before running SQLi on a URL param, test if
  the endpoint USES that param by sending a known-wrong value."
**Proposed change:** Add to `references/methodology.md` Phase 09 (Input Validation), before
the injection sweep (step 18c):

```
### Endpoint parameter classification — mandatory before injection testing

Before testing a parameter for injection, determine if the endpoint actually USES it:

**Differential test:**
1. Send request with param=VALID_VALUE → record response (baseline)
2. Send request with param=XXXINVALID_GARBAGE → record response
3. Compare:
   - DIFFERENT response = param-driven → proceed with injection testing
   - IDENTICAL response = session-driven → the endpoint reads from the session
     (JWT claims, server-side session), not the URL param. Skip injection testing
     on THIS param (it is untestable from the URL). Document as "session-driven,
     param ignored" in the testing ledger.

For session-driven endpoints, injection testing must target the SESSION MECHANISM
instead: JWT claim manipulation, session cookie tampering, or the authentication
flow that sets the session values.

Record the classification in the testing ledger alongside the injection verdict.
A "no SQLi found" on a session-driven endpoint is "not tested", not "not vulnerable."
```

Also add a `param_classification` field to the testing ledger schema: `param-driven` |
`session-driven` | `mixed` | `unknown`.
**Risk of this change:** Adds a classification step before injection. Could cause a tester to
skip param testing too eagerly. Mitigate by requiring the differential test as evidence, not
just assumption. Small increase in per-endpoint effort (one extra request).
**Status:** MERGED — implemented in methodology.md Phase 09 (endpoint parameter classification section)

### [AUDIT-20261016-3] Token lifetime management and test batching not addressed — tokens expired mid-test repeatedly

**Severity:** Medium
**Source:** FABeAccess VAPT — JWT has 5-minute lifetime (exp-iat=300s). First token expired
while still being analyzed. Subsequent tokens expired mid-test because tests were not batched
to fit within the token window. No skill guidance exists for short-lived token management.
**Gap:** methodology.md Phase 07 mentions "Token lifetime — long-lived access tokens (>1h) are
a real finding" but never addresses the operational challenge of TESTING with short-lived
tokens. Step 14e addresses client-side encryption harnesses but not auth token management.
For a 5-minute JWT window, the tester must:
- Decode and document the lifetime immediately on first capture
- Pre-script all tests before obtaining a token
- Execute the batch within the window
- Have a token-refresh mechanism ready
None of this is in the skill.
**Evidence:**
- `memory/feedback_auth-testing-gaps.md` Gap 2: "Decode JWT immediately on first capture.
  Document exp - iat as token_lifetime_seconds."
- Multiple tokens expired during the engagement before tests could complete
**Proposed change:** Add to SKILL.md Stage D, after step 14e (client-side encryption harness):

```
14f. **Build a token-management harness when auth tokens are short-lived.**
If profiling reveals access tokens with lifetime < 10 minutes (JWT exp-iat, or session
timeout observed empirically), you CANNOT test interactively — the token expires before
a manual test sequence completes. Build a reusable harness that:
- Obtains a fresh token (via the discovered auth flow: CIBA, OAuth, login form, refresh token)
- Immediately executes a pre-scripted batch of tests
- Handles token refresh mid-batch if needed
- Logs all results with the token's iat/exp window

**Procedure on first token capture:**
1. Decode immediately: extract exp, iat, compute lifetime
2. Record token_lifetime_seconds in engagement.json
3. If < 600s: write all test requests as a script BEFORE obtaining the next token
4. Run the script immediately on token acquisition
5. Save the harness in the engagement directory as scripts/auth-test-batch.py

Gate: if token lifetime < 10 min and you have no working harness, authenticated
testing is not efficient — you are testing one request per token, which is
operationally unsustainable for a full parameter sweep.
```
**Risk of this change:** Adds operational guidance that is only relevant for short-lived tokens.
Could be seen as too prescriptive for engagements with long-lived tokens. Keep it conditional
on lifetime < 10 min. Moderate length increase.
**Status:** MERGED — implemented in SKILL.md step 14f (token management harness)

### [AUDIT-20261016-4] Intercepting proxy traffic mining not mandated — critical endpoint/header discovery source ignored

**Severity:** High
**Source:** FABeAccess VAPT — the intercepting proxy (Burp) held 6219 entries of real
application traffic. This was the ONLY reliable source for:
- The correct auth header name (`Sessionid` not `Authorization`)
- All required companion headers (CSRF token, F5 cookies, Sys header)
- Real authenticated endpoints actually called by the application
- Token format and lifetime
- The difference between param-driven and session-driven endpoints
None of this was obtainable from static analysis, JS bundle extraction, or documentation.
**Gap:** The skill mandates runtime observation (step 6a: "Drive the app and capture live
traffic") and mentions "the proxy's HTTP history is a complete runtime endpoint log — mine it"
but does not have a structured procedure for MINING the proxy history. Step 6a focuses on
driving the app yourself; it does not address the case where the user/operator is already
using the application through the proxy and generating traffic.
**Evidence:**
- `STATE.md` OPEN ISSUES: "No capture.py evidence — all evidence is narrative markdown"
- Auth header discovery came from Burp history, not from any skill-mandated step
- Endpoint classification came from examining Burp traffic patterns
**Proposed change:** Add to `references/methodology.md` Phase 03, after the runtime
observation sub-step (6a), a new sub-step:

```
6b. **Mine the intercepting proxy history — the richest runtime source.**
If an intercepting proxy is in the channel (Burp, mitmproxy, ZAP), its history
IS the runtime observation the previous step demands. Before writing the endpoint
inventory (step 11), pull the COMPLETE proxy history and extract:

1. **Every unique (method, host, path) tuple** — this is the runtime endpoint table
2. **Auth mechanism** — the exact header name and format on authenticated requests
   (often NOT Authorization — look for custom headers carrying JWTs/tokens)
3. **Required companion headers** — every non-standard header present on successful
   authenticated requests (CSRF, session, WAF cookies, custom flags)
4. **Response patterns** — which endpoints return data vs auth errors, status codes,
   response sizes (these reveal param-driven vs session-driven behavior)
5. **Token lifecycle** — where tokens are issued, refreshed, and how long they live

**Procedure:**
- Check total count first: get_proxy_http_history(count=1) → read total
- Pull latest entries: offset = total - 50
- Filter for in-scope hosts only
- Export a deduplicated endpoint list to intel/proxy-endpoints.md
- Cross-reference against the JS-extracted endpoint list — the DELTA is the
  runtime-only surface that static analysis missed

Gate: if a proxy is in the channel and you did not mine it, the endpoint
inventory is incomplete by definition — the proxy saw requests the JS harvest
cannot.
```
**Risk of this change:** Assumes an intercepting proxy is available. Not all engagements use
one (some are API-only with curl). Keep it conditional on proxy presence. Adds a step that is
high-value when applicable and zero-cost when not.
**Status:** MERGED — implemented in SKILL.md step 6b (proxy traffic mining)

### [AUDIT-20261016-5] Banking/financial workflow testing branch missing — maker-checker and transaction integrity untested

**Severity:** Medium
**Source:** FABeAccess VAPT — the crown jewel is "corporate banking customer session +
money-movement workflow (maker/checker approval chain)" per STATE.md. The skill has no
banking-specific testing branch. The maker/checker workflow was accessed (details endpoint
returned data) but never EXERCISED end-to-end. No transaction integrity, double-spend,
approval bypass, or step-skipping tests were performed.
**Gap:** Step 19 says "exercise the primary workflow end to end" and step 19a lists
"parameter tampering, step skipping, race conditions, boundary values, workflow abuse" — but
these are generic. Banking workflows have specific attack patterns:
- Maker creates transaction → Checker approves → execution. Can the maker approve their own?
- Can a checker modify the transaction during approval?
- Double-submit: submit the same approval twice in parallel
- Amount tampering between creation and approval
- Negative/zero amount handling
- Currency conversion rounding exploitation
- Maker-checker role separation bypass (same user as both)
- Bulk approval without individual review
- Transaction replay after approval
None of these are in any adaptive branch.
**Proposed change:** Add a new adaptive branch in `references/methodology.md#adaptive-branches`:

```
### Banking / financial workflow  ← fires on payment, transfer, approval, or maker-checker flows

**Trigger:** any workflow involving money movement, transaction approval, maker-checker
separation, or financial authorization.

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
**Risk of this change:** Adds a domain-specific branch. Could be seen as outside the generic
web VAPT scope. However, banking is a very common VAPT target, and this branch only fires
when the trigger is present. Other domain branches (file upload, password reset, SSO) already
exist at this specificity level.
**Status:** MERGED — implemented in methodology.md (banking/financial workflow adaptive branch)

### [AUDIT-20261016-6] WAF fingerprinting and per-vendor bypass strategy not structured — F5 BigIP ASM bypass was ad-hoc

**Severity:** Medium
**Source:** FABeAccess VAPT — F5 BigIP ASM WAF blocks: `()`, `AND`, `OR`, `UNION`, `SELECT`,
`--`, `#`, `pg_sleep`, `||`, `CASE WHEN` patterns. The WAF fingerprinting and bypass strategy
was entirely ad-hoc — no structured approach to identify what the WAF blocks, model its rules,
or systematically find gaps.
**Gap:** `references/bypass-techniques.md` has excellent generic bypass methodology ("model the
filter, do not recite a list") and mentions WAF-specific content in Phase 09 step 18b. But:
1. No WAF FINGERPRINTING procedure — how to identify which WAF product is in use
2. No per-vendor KNOWN BYPASS patterns — each WAF has known weaknesses
3. No structured WAF-rule-discovery procedure — how to systematically determine what the WAF
   blocks (character-level, keyword-level, pattern-level)
4. The distinction between "WAF blocked it" and "application blocked it" is mentioned (step 18b:
   "edge block / application validator / genuinely safe sink") but no procedure to distinguish them
**Evidence:**
- `STATE.md` TESTING LEDGER: SQLi bypass was trial-and-error against F5 BigIP ASM
- WAF fingerprinted from `Server: BigIP` header and `TS*` cookies — not from a structured step
- No evidence of systematic WAF rule discovery (what chars/keywords/patterns are blocked)
**Proposed change:** Add to `references/bypass-techniques.md`, at the top before the per-class
sections:

```
## WAF fingerprinting and rule discovery — do this before any bypass attempt

### Step 1: Identify the WAF product
Signals (check all, cross-reference):
- Response headers: Server, X-CDN, X-Powered-By, Via, X-Cache, X-Iinfo, X-Sucuri-ID
- Cookie names: TS* (F5 BigIP), __cfduid/cf_clearance (Cloudflare), visid_incap_* (Imperva),
  AWSALB* (AWS WAF/ALB), ak_bmsc (Akamai)
- Block page signatures: unique HTML/text on 403/406/429 responses
- Response timing: WAF blocks are typically faster than app-level blocks
- Header order: WAFs sometimes reorder or add headers

### Step 2: Determine block vs pass boundaries (systematic)
For each injection class you plan to test:
1. Send ONE character at a time: ' " ; ( ) | & = < > / \ - + # @ ! * %
   Record: which chars trigger a block (403/406/reset), which pass
2. Send keywords one at a time: SELECT, UNION, AND, OR, FROM, WHERE, INSERT,
   UPDATE, DELETE, DROP, EXEC, SCRIPT, ALERT, ONERROR, IFRAME
   Record: which keywords trigger a block
3. Test context sensitivity: does the WAF block the keyword everywhere or only
   in specific positions (query param, header, body, path)?
4. Test encoding: URL-encode, double-encode, Unicode, hex, mixed case
   Record: which encodings bypass the keyword block

### Step 3: Model the WAF rule in one sentence
"The F5 BigIP ASM blocks [these chars] and [these keywords] in [this context],
inspects after [single/no] URL-decode, and does NOT inspect [body/headers/cookies]."

### Step 4: Derive the bypass from the model
- NOT from a public bypass list — from YOUR tested model
- Change one variable at a time, with a benign control
- If the WAF is between you and the app, test whether the origin is reachable
  directly (origin discovery from recon) — a direct-origin request bypasses
  the entire WAF

### Known vendor weaknesses (starting points, not bypasses):
- **F5 BigIP ASM**: JSON body often less inspected than query params; encoding
  chains (double URL-encode, Unicode normalization); parameter pollution across
  content types; comment injection in SQL keywords
- **AWS WAF**: rule groups are opt-in — missing rules are common; payload length
  limits (>8KB may not be inspected); body inspection limited to first 8KB
- **Cloudflare**: managed rules updated frequently but custom rules often have
  gaps; Workers can bypass WAF; certain content-types not inspected
- **Akamai**: Kona Site Defender has different sensitivity levels; JSON key names
  often not inspected; multipart body handling varies
- **Imperva**: SecureSphere vs Cloud WAF have different rule sets; certain HTTP
  methods not inspected; chunked encoding handling varies
```
**Risk of this change:** Vendor-specific content ages quickly. Keep it as "starting points"
not definitive bypasses, and emphasize the model-the-filter approach over the vendor list.
The structured fingerprinting and rule discovery procedure is the high-value part.
**Status:** MERGED — implemented in bypass-techniques.md (WAF fingerprinting section) and methodology.md (WAF characterization per-vendor table)

## [AUDIT-20261016-8] No "Auth Mechanism Discovery" step — non-standard auth headers cause wasted effort and wrong test configurations

**Severity:** High
  (caused authenticated tests to use the wrong header format on this engagement;
  operator documented 8 process gaps from the delayed discovery)
**Source:** FABeAccess VAPT — auth header is `Sessionid: Bearer <JWT>`, not `Authorization:
Bearer <JWT>`. Discovered only after initial report was built, when operator captured CIBA
login flow via Burp proxy history at ~13:45 on day 2.
**Gap:** The skill's credential-strategy.md assumes standard OAuth/Bearer/Cookie auth patterns.
There is no step that mandates capturing the actual auth mechanism from browser traffic before
beginning authenticated testing. Step 6a mentions "runtime observation" but does not name auth
header discovery as a specific deliverable.
**Evidence:** STATE.md agent log ~13:45 entry: "Discovered auth header is `Sessionid: Bearer
<JWT>` (NOT `Authorization`)." engagement.json credentials field was updated with: "Auth header:
Sessionid (not Authorization). JWT RS256 lifetime 300s. Required companion headers: Sys,
X-Ts-Ajax-Request, X-Security-Csrf-Token, TS0135a2b5/028 cookies." memory/feedback_auth-
testing-gaps.md documents 8 specific process failures from this.
**Proposed change:** SKILL.md step 6a or new step 6b: "Before authenticated testing, capture
the actual auth mechanism from browser traffic: (1) auth header name, (2) token format and
storage location, (3) companion headers (CSRF, custom), (4) token lifetime and refresh, (5)
required cookies. Record in engagement.json `credentials` field. This step is mandatory even
when the standard Bearer/Cookie pattern seems obvious — enterprise apps routinely use
non-standard header names."
Also: references/credential-strategy.md, new section "Auth Mechanism Discovery" with the
specific checklist.
**Risk of this change:** Adds ~5 lines to SKILL.md and a short section to credential-strategy.md.
Minimal bloat. Could create a false sense that auth discovery is always complex; on most targets
it is `Authorization: Bearer`. The risk is low because the step is cheap (one Burp proxy capture)
and the failure mode it prevents is expensive (all authenticated tests misconfigured).
**Status:** MERGED — duplicate of AUDIT-20261016-1; already implemented in SKILL.md step 15a, step 6b, and credential-strategy.md auth mechanism discovery section

## [AUDIT-20261016-9] No banking/financial-specific business logic test cases — crown jewel workflow untested on a banking portal

**Severity:** High
  (the engagement's stated crown jewel, "money-movement workflow (maker/checker approval chain)",
  was never exercised. The most valuable surface on the target went entirely untested.)
**Source:** FABeAccess VAPT — functional_coverage shows maker/checker "Tested" but only for
SQLi on corpId and generic endpoint probing. The actual approval workflow (create check ->
submit for approval -> approve -> execute) was never exercised even after CIBA auth was obtained.
**Gap:** Step 19a lists generic business-logic tests (parameter tampering, step skipping, race
conditions). But for a financial application, transaction integrity, double-spend, maker-checker
bypass, negative amounts, and workflow state manipulation are standard test cases that the skill
does not name. The generic list does not prompt an operator to test the financial workflow
specifically.
**Evidence:** functional_coverage "Maker/Checker Approvals" row: "Auth tested: maker/checker/
details (200 with data, INPUT VALIDATION on corpId), workflow/getWorkflow (500 broken). SQLi
negative. Session-driven." Payment Processing: "Not Accessible — No payment endpoints accessible
even with auth." The approval workflow itself — the thing the application exists to do — was
never driven through its states.
**Proposed change:** references/methodology.md#adaptive-branches: new "Banking / Financial
Application" branch with 10 mandatory tests: transaction amount tampering, duplicate submission,
maker-checker bypass, workflow step skip, currency manipulation, batch operation abuse, reference
number prediction, approval state manipulation, multi-session race, partial transaction rollback.
Trigger: "target handles money movement, approvals, payments, or financial instruments."
**Risk of this change:** Adds a specialized branch that only fires on financial targets. Could
lead to scope creep if the operator applies it too broadly. The trigger condition should be
narrow. On non-financial targets the branch is invisible. Adds ~30 lines to methodology.md.
**Status:** MERGED — duplicate of AUDIT-20261016-5; already implemented in methodology.md banking/financial workflow adaptive branch

## [AUDIT-20261016-10] Temporal findings have no structured documentation protocol — mid-assessment endpoint changes caused factual errors in the report

**Severity:** Medium
  (three findings in the shipped report say "404" where evidence shows "401"; the adversary
  caught it but the operator's correction sweep was incomplete)
**Source:** FABeAccess VAPT — rcdorch endpoints changed from 200 to 401/404 during the
assessment window. HIGH-004 steps_to_reproduce says "now 404" while evidence/verify-HIGH001.md
and verify-HIGH002.md independently show 401. The pipeline agent confirmed these errors are
live in the built report (OPEN ISSUES: "BLOCKING — AUDIT-20261016-3 confirmed still unapplied").
**Gap:** The skill has no protocol for documenting endpoint state changes during an assessment.
No structured "before/after" evidence pair is required. No warning against ambiguous language
like "now 404" without specifying exactly which status code was observed and when.
**Evidence:** OPEN ISSUES in STATE.md: "CRIT-001 + HIGH-002 factual error: findings say 'now
404' but VERIFY-CRIT001-run1.http and VERIFY-HIGH002-run1.http both show 401." Also: "HIGH-004
Credentials:true claim contradicted by evidence."
**Proposed change:** SKILL.md execution loop: add after "Log every candidate": "When an endpoint
changes state during the assessment: (1) immediately capture the new state via capture.py as
evidence/<ID>-post-change.http, (2) record the exact timestamp, (3) in the finding add
state_before and state_after fields with status codes and evidence paths, (4) never use
imprecise language like 'now 404' — specify the exact code with evidence. A temporal finding
without a before/after evidence pair is an unverifiable claim."
**Risk of this change:** Adds ~10 lines to the execution loop. Could create extra work when
endpoints flap rapidly. The protocol should handle "observed multiple times in different states"
gracefully. Low risk overall — the failure mode it prevents (factual errors in the report) is
more expensive than the documentation overhead.
**Status:** MERGED — implemented in SKILL.md execution loop (temporal findings protocol) and validation-protocol.md Gate 7b (temporal finding integrity)

## [AUDIT-20261016-11] candidates.json dismissed array empty despite multiple "not vulnerable" verdicts — negative results are unauditable

**Severity:** Medium
  (a "not vulnerable" verdict with no dismissed candidate behind it is indistinguishable from
  "not tested" — the auditor cannot verify coverage claims)
**Source:** FABeAccess VAPT — candidates.json `dismissed` array is empty `[]`. STATE.md records
"SSRF (NOT vuln)" with evidence/SSRF-01-entitytype-url.http. Authenticated SQLi sweep found
"ZERO new SQL injection vulnerabilities" across ~10 endpoints. None of these negative results
appear in candidates.json.
**Gap:** The skill says candidates.json holds "everything you looked at, which is what makes a
'Not Vulnerable' verdict auditable" (SKILL.md line 1591). Step 23c-Q5 says "every candidate
must have a triage decision." But there is no enforcement that negative test results produce
dismissed candidates. The validate_findings.py script does not check dismissed array content.
**Evidence:** candidates.json: `"dismissed": []`. phase_log phase 8: "SSRF (NOT vuln)".
STATE.md agent log ~13:45: "ALL unauthenticated endpoints on both hosts — all NOT injectable."
These are at least 15 negative verdicts with no corresponding dismissed candidates.
**Proposed change:** SKILL.md execution loop: after "Log every candidate to candidates.json":
add "Also log negative results as dismissed candidates with bypass_attempts, so 'Not
Vulnerable' is auditable. A class with no candidate (promoted or dismissed) is an untested
class." validate_findings.py: add a WARNING when candidates.json dismissed is empty on an
engagement with more than 3 findings.
**Risk of this change:** Increases the bookkeeping burden during testing. On a large engagement
with hundreds of parameters, logging every negative result is expensive. Mitigate by allowing
class-level dismissed entries rather than requiring per-parameter entries.
**Status:** MERGED — implemented in SKILL.md execution loop (dismissed candidate logging mandate)

## [AUDIT-20261016-12] No mandatory capture.py evidence enforcement for High/Critical findings — narrative evidence accepted where .http transcripts are required

**Severity:** Medium
  (the nine-gate requirement for "exact request and response in evidence/" is not mechanically
  enforced; 3 High findings have no .http capture of the original vulnerable state)
**Source:** FABeAccess VAPT — HIGH-004/005/006 (BOLA findings) evidence is narrative markdown
(evidence/bola-rcdorch.md) with no .http transcript of the original 200 response. The adversary
noted: "no original response capture exists; 85KB size claim is unverified."
**Gap:** Gate 7 says "Raw evidence stored — the exact request and response in evidence/." But
validate_findings.py only checks that evidence_file exists or is "N/A" — it does not verify
the file is an .http transcript rather than a narrative summary.
**Evidence:** evidence/bola-rcdorch.md is a 3507-byte narrative file. The original 200 response
that proves the BOLA was never captured as .http evidence.
**Proposed change:** validate_findings.py: for High and Critical findings, check that
evidence_file ends in .http. If it ends in .md or is "N/A", emit a BLOCKING error for Critical
and a WARNING for High. Exception: findings with status "Partially Fixed" where the original
state is no longer reproducible — these should have an explicit note.
**Risk of this change:** Temporal findings genuinely cannot produce .http evidence for the
original state if it changed before capture. Also, some absence-class findings (like "no CSRF
tokens") show a normal response. The check should differentiate exploitation-class from
absence-class findings.
**Status:** MERGED — implemented in validation-protocol.md Gate 7 (evidence enforcement for Critical/High) and Gate 7b (temporal finding integrity)

## [AUDIT-20261016-13] WebSocket surface declared in CSP but never tested — skill has no WSS testing step

**Severity:** Low
  (the CSP includes ws:/wss: directives indicating WebSocket support, but no WebSocket testing
  was performed. On this engagement no WebSocket traffic was observed, so impact may be zero.)
**Source:** FABeAccess VAPT — CSP connect-src includes `ws: wss:` on gcnweb-cert.
No WebSocket endpoints were probed. WSTG-CLNT-10 (WebSocket security) was not tested.
**Gap:** The skill's Phase 12 (API Security) and the WSTG/API checklist do not include
WebSocket-specific test cases.
**Evidence:** CSP from evidence/CSP-01-wildcard-login.http: connect-src includes `ws: wss:`.
No evidence/* files test WebSocket endpoints.
**Proposed change:** references/methodology.md#phase-12: add "WebSocket Surface" subsection.
When CSP declares ws:/wss: or runtime traffic shows WebSocket upgrades: (1) identify ws
endpoints, (2) test auth on upgrade, (3) test origin validation, (4) test message injection,
(5) test CSWSH. If no ws traffic observed despite CSP declaration: note as "declared but not
observed."
**Risk of this change:** Adds a subsection that fires rarely. Most web applications do not
use WebSockets. Minimal bloat. The trigger is specific enough to avoid false activation.
**Status:** MERGED — implemented in methodology.md Phase 12 (WebSocket testing subsection)

## [AUDIT-20261016-14] Browser storage (localStorage/sessionStorage) never inspected on SPA — JWT storage location unknown, affects session finding severity

**Severity:** Low
  (the engagement could not determine where JWTs are stored client-side, which affects the
  severity assessment of CORS and session findings)
**Source:** FABeAccess VAPT — Next.js SPA on both hosts. MEDIUM-005 (no logout) and the CORS
chain analysis both depend on understanding where JWTs are stored. The storage location was
never verified.
**Gap:** The skill's Phase 07 covers cookie attributes but does not name localStorage/
sessionStorage/IndexedDB inspection as a mandatory step for SPAs.
**Evidence:** No evidence/* file inspects browser storage. MEDIUM-005 does not say where tokens
are stored. The CORS chain assumes JWT can be stolen via XSS but does not verify the storage
mechanism makes this possible.
**Proposed change:** references/methodology.md#phase-07: add "SPA Session Storage Inspection"
subsection. After cookie attribute check: inspect localStorage, sessionStorage, IndexedDB for
tokens, PII, and sensitive data. Verify persistence after logout. Record storage location in
the JWT/session finding.
**Risk of this change:** Requires browser.py execution or manual DevTools inspection. Adds ~8
lines to methodology.md. Low risk.
**Status:** MERGED — implemented in methodology.md Phase 07 (browser storage inspection subsection)

## [AUDIT-20261105-1] verify_skill.py reads a per-engagement artifact path in SKILL.md prose as a broken skill-internal link

**Severity:** Low
  (a false-positive ERROR in the skill's own integrity gate — not a client-facing defect, but
  it means `verify_skill.py`'s "blocking for the skill" signal is currently wrong and would be
  ignored or misdiagnosed by whoever runs it next)
**Source:** mizmiz VAPT engagement, final pipeline checkpoint (vapt-pipeline agent),
2026-11-05. `python scripts/verify_skill.py` reported:
`BROKEN REFERENCE: scripts/auth-test-batch.py does not exist (referenced by SKILL.md)`.

**What's actually there:** SKILL.md step 14f ("Build a token-management harness when auth
tokens are short-lived") instructs, in prose: *"(5) save the harness as
`scripts/auth-test-batch.py` in the engagement directory."* This is a naming convention for a
per-**engagement** deliverable (the harness the tester builds for that specific target), not a
pointer to a file that should exist inside the skill's own `scripts/` directory. The mizmiz
engagement built an equivalent harness under different names
(`scripts/auth_harness.py`, `scripts/crypto_harness.py` in the engagement directory) — a
legitimate methodology variation, not a defect — and `verify_skill.py` still flags the SKILL.md
sentence itself as a broken link because its reference scanner appears to treat any
`scripts/...`-shaped token in prose as a skill-internal path.

**Impact:** Every future run of `verify_skill.py` against this skill will show one ERROR that
is not fixable (the file is never meant to exist in the skill repo) and not actually broken.
An operator who sees "ERRORS (1)" every single time will eventually stop reading the error
line carefully — exactly the alarm-fatigue failure mode this skill's integrity gate exists to
prevent.

**Proposed fix (pick one):**
1. Reword SKILL.md step 14f(5) to avoid a bare `scripts/<name>.py`-shaped token, e.g. *"save
   the harness in the engagement's own `scripts/` directory (not this skill's `scripts/`)"* —
   removes the false match without changing methodology.
2. Teach `verify_skill.py`'s reference scanner to skip `scripts/...`-shaped tokens that appear
   inside a sentence containing "engagement directory" / "engagement's own" — more general,
   catches future instances of the same pattern.

**Risk of this change:** Cosmetic/detector-only; does not change any tested methodology. Low
risk either way.
**Status:** OPEN — raised by vapt-pipeline, 2026-11-05

---

## [AUDIT-20261105-1] Adversary DOWNGRADE/NEEDS-EVIDENCE verdicts must be resolved before report delivery

**Severity:** Critical
  (caused two findings with disputed evidence/severity to ship in a client deliverable)
**Source:** Mizmiz VAPT (IAPP-MIZMIZ-VAPT-2026-001) — adversary review produced NEEDS-EVIDENCE on CRITICAL-001 and DOWNGRADE-to-High on CRITICAL-002. Neither verdict was actioned. Report delivered with both as Critical.
**Gap:** The skill mandates `vapt-adversary` dispatch and records VERDICTS in STATE.md, but Stage E exit gate only checks that VERDICTS *exist* — not that DOWNGRADE/REJECT/NEEDS-EVIDENCE verdicts have been *resolved*. An adversary that says "this evidence is broken" is currently equivalent to an adversary that says "UPHELD" in terms of what the gate lets through.
**Evidence:** STATE.md VERDICTS section: `CRITICAL-001 | NEEDS-EVIDENCE | adversary` and `CRITICAL-002 | DOWNGRADE High | adversary`. Report ships both as Critical. findings.json counter_argument field records the adversary objections but no resolution. pipeline-health-report.json blocking_for_report lists both.
**Proposed change:** In SKILL.md Stage E exit gate (after the Mandatory Agent Dispatch Gate table), add:

```
**Adversary resolution gate.** For every VERDICTS entry that is NOT `UPHELD`:
- DOWNGRADE → finding severity adjusted to the adversary's recommendation, OR
  the lead records a written override with specific evidence addressing the
  adversary's objection. The override and the adversary's objection both appear
  in the finding's validation.counter_argument field.
- NEEDS-EVIDENCE → the cited evidence gap is filled with new testing, OR the
  finding is removed/downgraded to observation. A finding that the adversary
  says lacks evidence cannot ship as Confirmed.
- REJECT → the finding is removed from findings.json and moved to observations
  or closed_without_finding with the adversary's reasoning.

No finding with an unresolved non-UPHELD adversary verdict proceeds to Stage F.
```

**Risk of this change:** Adds a blocking gate that could delay report delivery if adversary raises late objections. Mitigation: the lead can override with documented reasoning — the gate requires resolution, not agreement. In this engagement, the adversary was correct on both counts (pipeline report confirms evidence gaps), so the gate would have improved the deliverable.
**Status:** MERGED 2026-11-05 — adversary resolution gate added to SKILL.md Stage E exit gate

---

## [AUDIT-20261105-2] browser.py SPA gate must be mechanically enforced at D3, not just documented

**Severity:** Critical
  (React SPA engagement with zero DOM testing — entire client-side attack surface untested)
**Source:** Mizmiz VAPT — target is a React SPA (Vite build, 24 lazy-loaded chunks). ZERO browser.py evidence files in the entire engagement (no PNG, no .dom.html, no domxss JSON). The skill already says "A SPA engagement with zero browser.py evidence files is an incomplete assessment" (step 18e) but this was not caught by any gate.
**Gap:** The SPA gate in step 18e is a prose statement ("non-negotiable") with no mechanical enforcement. Step 23c (D3 coverage gate) checks parameter coverage, class verdicts, anomalies, and coverage challenge — but does not check for browser.py evidence when the target is an SPA. A prose instruction that says "mandatory" but has no gate that blocks on its absence is advice, not a gate.
**Evidence:** `ls evidence/ | grep -iE "browser|domxss|crawl|render|\.png$|\.dom\."` returns zero results. Target technology recorded as "React SPA (Vite build, lazy-loaded route chunks)" in engagement.json. DISMISSED-002 (stored XSS) tested only via HTTP — no DOM rendering check.
**Proposed change:** In step 23c (D3 coverage gate), add check 8:

```
8. **SPA browser gate (when technology.frontend contains SPA/React/Angular/Vue/
   Next/Nuxt/Svelte).** At least one `browser.py domxss` evidence file AND at
   least one `browser.py render` or `browser.py crawl` evidence file must exist
   in `evidence/`. If zero: Stage D continues with browser.py dispatch. A SPA
   engagement cannot pass D3 without DOM testing evidence.
```

Also add to `validate_findings.py`: when `engagement.technology.frontend` matches an SPA framework, warn if zero `browser-*` or `domxss-*` files exist in `evidence/`.

**Risk of this change:** Requires browser.py (Playwright/Chromium) to be available, which may fail in some CI/sandboxed environments. Mitigation: the check should degrade to a WARNING (not blocking) when browser.py itself is not installable, with a mandatory `scope.limitations` entry recording the gap. The SPA gate already exists as prose — this proposal only makes it mechanical.
**Status:** MERGED 2026-11-05 — check 8 added to SKILL.md D3 gate; SPA gate added to validate_findings.py check_process_artifacts

---

## [AUDIT-20261105-3] --skip-gate in build_report.py delegate defeats the entire validation pipeline

**Severity:** Critical
  (report delivered while validation gate reported FAILED with 2 blocking violations)
**Source:** Mizmiz VAPT — scripts/build_report.py in the engagement directory hardcodes `--skip-gate`, causing every report build to bypass Phase 13 validation. pipeline-health-report.json confirms: "build_report.py delegate runs with --skip-gate, so every build bypasses the Phase 13 gate that currently FAILS."
**Gap:** The skill provides an escape hatch (`--skip-gate`) for development but does not prohibit its use in production engagements. The delegate script in the engagement directory hardcodes it. There is no check in the audit trail that records whether the gate was skipped.
**Evidence:** engagement scripts/build_report.py delegates to the skill's builder with --skip-gate. pipeline-health-report.json `validate_findings.py` check: "Gate result FAILED: 2 blocking, 5 warnings." findings.json `coverage.validation_status: "PASSED"` — FALSE.
**Proposed change:**
1. In SKILL.md step 30, add: "`--skip-gate` is for development/debugging only. If used in a delivered engagement, the report cover and `scope.limitations` must state 'Validation gate bypassed — findings may contain unresolved issues.' The auditor treats any `--skip-gate` usage in a delivered report as a Critical process finding."
2. In `scripts/build_report.py`, add: when `--skip-gate` is used, inject a visible banner at the top of the HTML report: "DRAFT — validation gate bypassed" and set `coverage.validation_status` to `"BYPASSED"` in the output metadata.
3. In `validate_findings.py`, add: when the report HTML exists and is newer than findings.json AND the validation gate failed, output "REPORT STALE OR GATE-SKIPPED" as a blocking violation.

**Risk of this change:** Removes an escape hatch that is genuinely useful during iterative development. Mitigation: the change does not remove --skip-gate; it makes its use visible (banner, metadata) and auditable. Development builds still work; production deliverables are marked.
**Status:** MERGED 2026-11-05 — --skip-gate rule strengthened in SKILL.md Stage F; removed from engagement build_report.py

---

## [AUDIT-20261105-4] D3 coverage gate must block on zero open anomalies — not just document it

**Severity:** Critical
  (7 unresolved anomalies at report delivery, including 2 with financial impact potential)
**Source:** Mizmiz VAPT — ANO-01 through ANO-07 ALL listed as UNRESOLVED/UNTESTED/CANDIDATE in STATE.md at the time of report delivery. D3 gate check 4 says "Zero open anomalies" but the gate was not enforced. ANO-04 (wallet race condition = UNTESTED, not disproven) and ANO-06 (gift price tampering = UNRESOLVED) have potential Critical-class financial impact.
**Gap:** D3 gate check 4 is already in the skill (step 23c). The gap is enforcement — the gate was bypassed along with `--skip-gate` on the report builder. The anomaly protocol worked (anomalies were logged, hypotheses recorded), but the resolution step was skipped. This is an execution gap compounded by the --skip-gate tooling gap (AUDIT-20261105-3).
**Evidence:** STATE.md ANOMALIES section: 7 entries, all UNRESOLVED/UNTESTED/CANDIDATE. TRACKER.json D3_gate: "status: completed, notes: All candidates triaged, 12 dismissed" — does not mention anomaly resolution. pipeline-health-report.json: "13 unresolved anomaly markers in STATE.md."
**Proposed change:** In `validate_findings.py`, add a check: parse STATE.md for `## ANOMALIES` section, count entries not marked as `RESOLVED` or `could not resolve because`. If count > 0, emit a BLOCKING violation: "N unresolved anomalies in STATE.md — D3 gate check 4 fails." This makes the anomaly gate mechanical, not just prose.

**Risk of this change:** Requires validate_findings.py to parse STATE.md (currently it only reads findings.json). Adds a cross-file dependency. Mitigation: the parse is simple (regex for `### ANO-` blocks + check for `RESOLVED` or `could not resolve`). The alternative — leaving anomaly resolution as prose — has now demonstrably failed on a production engagement.
**Status:** MERGED 2026-11-05 — anomaly resolution check upgraded to BLOCKING in validate_findings.py (regex for ### ANO- blocks + RESOLVED check)

---

## [AUDIT-20261105-5] IDOR testing must include a self-query control before cross-user claims

**Severity:** High
  (HIGH-002 false positive shipped to verifier because tester did not compare with own-user baseline)
**Source:** Mizmiz VAPT — Tester queried /user/makhfi/status?userId=<s2-UUID> as s1, received data, and reported it as cross-user IDOR. The endpoint ignores the userId parameter and always returns the authenticated user's own data. A self-query (userId=<s1-UUID>) would have shown identical data, instantly disproving the IDOR.
**Gap:** Step 17b mandates "Own-object + other-user's-object + neighbouring-ID + different-type-ID" but does not explicitly require comparing the cross-user result against the own-user baseline. The implicit assumption is that the tester knows the difference between their own data and someone else's — but on privacy-focused features (Makhfi), the data structure is unfamiliar and the tester may not recognize their own data.
**Evidence:** evidence/verifier-HIGH-002.json: 4-cell cross-query matrix proves endpoint ignores userId. evidence/idor-makhfi-status.json: original test where s1 data (MAKHFI5TROY) was misidentified as s2 cross-user data.
**Proposed change:** In step 17b, after "test another principal's identifier (horizontal)", add:

```
**Mandatory IDOR control: before claiming cross-user access, query YOUR OWN
identifier with the same request structure.** Compare the cross-user response
against your own-user response field by field. If both return identical data
(especially on object fields like usernames, subscription IDs, or display names),
the endpoint likely ignores the identifier parameter and returns session-scoped
data. This control catches the most common IDOR false positive: a parameter that
is accepted but not processed.
```

**Risk of this change:** Adds one sentence to step 17b. Minimal skill bloat. The verifier's 4-cell matrix method is more thorough, but a simple self-query comparison catches 80% of this false positive class with one extra request.
**Status:** MERGED 2026-11-05 — mandatory IDOR self-query control added to SKILL.md step 17b

---

## [AUDIT-20261105-6] Network-layer and DNS-estate coverage must be a required functional_coverage row

**Severity:** High
  (AWS infrastructure with ALB, S3, CloudFront, IVS entirely unexamined at network layer)
**Source:** Mizmiz VAPT — Zero port scanning. No network-exposure artifact. No DNS enumeration. No subdomain sweep. functional_coverage records "Network / Infrastructure Exposure: Out of Scope" with note "Web application assessment — network/infrastructure testing excluded per scope." But scope.in_scope includes both hosts, and the scope pattern is "host + chained" which authorizes probing chained infrastructure.
**Gap:** The skill has step 4c ("Look below HTTP") and step 14a (N/A budget reallocation), but functional_coverage can record "Out of Scope" without triggering any gate check. The coverage accounting section lists many required rows but "Network Layer" is not one of them. A tester can write "Out of Scope" and no validator objects.
**Evidence:** functional_coverage row "Network / Infrastructure Exposure: Out of Scope." No port scan artifacts. No DNS/subdomain artifacts. No intel/00-summary.md. Pipeline report: "No phase-02 hostname sweep, port scan or path-scan artifacts in intel/."
**Proposed change:** In COVERAGE ACCOUNTING, add to the functional_coverage required rows:

```
"Network / DNS Exposure" — mandatory row. Decision must be one of:
- Tested (with intel/<host>/phase-03-network-exposure.md reference)
- Not Tested (reason: CDN-fronted / cloud-managed / operator declined)
- Out of Scope (only when scope explicitly excludes infrastructure)
A "Not Tested" or "Out of Scope" decision on this row triggers a warning in
validate_findings.py when the target resolves to non-CDN infrastructure.
```

Also add to `validate_findings.py`: if no functional_coverage row contains "Network" or "DNS" or "Infrastructure", emit a warning.

**Risk of this change:** Forces a conscious decision about network testing on every engagement. For CDN-fronted targets (like this one, partially), the decision is legitimately "Not Tested (CDN-fronted)" — but it must be recorded, not silently omitted. On shared hosting / direct-origin targets, this would catch the exact gap this engagement demonstrates.
**Status:** MERGED 2026-11-05 — Network/DNS Exposure mandatory row added to SKILL.md COVERAGE ACCOUNTING; validate_findings.py already had network/infrastructure row warning

---

## [AUDIT-20261105-7] Injection parameter coverage ratio must be recorded and gated mechanically

**Severity:** High
  (4/50+ writable parameters tested = 8% coverage while "no injection found" verdict issued)
**Source:** Mizmiz VAPT — Input validation testing covered only bio and fullName fields on POST /user/user/profile. DISMISSED-001 through DISMISSED-006 all test the same 2-4 parameters. STATE.md checkpoint says "Only bio/fullName tested (4 params out of estimated 50+ writable params)." functional_coverage says "Input Validation (Injection): Not Vulnerable."
**Gap:** Step 18c already says "a 'no injection found' verdict is only valid with a recorded tested-vs-available parameter count." But validate_findings.py does not enforce this. The parameter coverage ledger in COVERAGE ACCOUNTING is described but has no mechanical check. A tester who tests 4 parameters and writes "Not Vulnerable" passes every current gate.
**Evidence:** DISMISSED-001 through DISMISSED-006: all test bio/fullName on /user/user/profile. No other parameters tested for injection. functional_coverage "Input Validation (Injection): Not Vulnerable" with no parameter count. TESTING LEDGER has 1 row for injection: "Profile bio | bio | SQLi/XSS/SSTI | Injection | NOT VULN".
**Proposed change:** In `validate_findings.py`, add a check when functional_coverage contains "Injection: Not Vulnerable" or "Injection: Tested":
1. Count DISMISSED entries with class="Injection" — extract unique endpoints.
2. Compare against endpoints_enumerated from coverage.
3. If unique-injection-tested-endpoints / endpoints_enumerated < 0.3 (30%), emit WARNING: "Injection tested on N of M endpoints (X%). Step 18c requires recorded tested-vs-available count."

This does not block — it warns — because some endpoints genuinely have no injectable parameters. But the warning surfaces the gap for the auditor and lead.

**Risk of this change:** May produce false warnings on targets where most endpoints are read-only GETs with no injectable parameters. Mitigation: the threshold is 30% (low), and it is a warning not a blocker. The tester can annotate the warning with "N endpoints have no writable parameters — effective coverage is X/Y."
**Status:** MERGED 2026-11-05 — injection ratio check added to validate_findings.py check_process_artifacts; step 18c threshold qualification added to SKILL.md

---

## [AUDIT-20261105-8] WebSocket event authorization testing must have a coverage artifact

**Severity:** Medium
  (60+ WebSocket events with ~90% untested for authorization while "Tested" verdict issued)
**Source:** Mizmiz VAPT — Target has 2 WebSocket endpoints (socket/, gameplay-socket/) with 60+ event types including moderation events (ban, mute, add:moderator, delete:moderator). 37 WebSocket evidence files cover basic auth testing (connection-level: no-token, valid-token, invalid-token, wrong-origin). Event-level authorization testing was NOT performed. functional_coverage says "WebSocket Security: Tested ... representative sample tested."
**Gap:** The skill's adaptive branch for WebSocket mentions event authorization but does not mandate a coverage artifact. A tester can test connection-level auth (which is trivial) and report "Tested" without testing event-level authorization (which is where the bugs are).
**Evidence:** STATE.md: "WebSocket event authorization is ~90% untested (60+ events)." Evidence files WS-01 through WS-10 test connection auth only. LIVE-TC11 files test some moderation endpoints via HTTP but not via WebSocket events. Functional_coverage: "WebSocket Security: Tested ... Full event-by-event authorization testing was not exhaustive."
**Proposed change:** In `references/methodology.md` WebSocket section (or in SKILL.md step 21 under API security), add:

```
**WebSocket event coverage artifact.** For targets with WebSocket endpoints,
produce intel/phase-12-websocket-events.md listing:
- Every distinct event type observed or extracted from JS
- For each event: tested for connection-auth / event-auth / cross-user / no-auth
- Verdict per event

A functional_coverage "WebSocket Security: Tested" verdict is only valid when
this artifact exists and covers >= 80% of discovered event types. Connection-level
auth testing alone does not satisfy the coverage requirement.
```

**Risk of this change:** WebSocket event enumeration can be labor-intensive (60+ events in this case). The 80% threshold may force testing of low-value events. Mitigation: the tester can mark low-value events as "N/A — read-only broadcast" with a reason. The artifact forces the conscious decision, not the testing of every event.
**Status:** MERGED 2026-11-05 — WebSocket event coverage artifact requirement added to SKILL.md COVERAGE ACCOUNTING

---

## [AUDIT-20261105-9] STATE.md TASK GRAPH and LANES must be updated during testing, not just at setup

**Severity:** Medium
  (entire STATE.md coordination structure stale — TASK GRAPH, LANES, BUDGET all show initial values at report delivery)
**Source:** Mizmiz VAPT — TASK GRAPH shows T02-T16 as ready/blocked (never updated to completed). LANES show status=ready/blocked. BUDGET shows spent=0 for all lanes. OWNERSHIP shows expired timestamps. Only 3 AGENT LOG entries exist (lead, verifier, adversary) — no tester AGENT LOG entries despite extensive testing.
**Gap:** The skill's engagement-state.md reference defines STATE.md structure and update rules, but there is no gate that checks STATE.md was kept current. The pipeline agent checks STATE.md health at the end but cannot distinguish "never updated" from "correctly shows all complete." A STATE.md that was set up at Stage A and never touched again until Stage F looks identical to one that was maintained — except the AGENT LOG and task status fields are stale.
**Evidence:** STATE.md TASK GRAPH: all tasks ready/blocked. LANES: all ready/blocked. BUDGET: all spent=0. pipeline-health-report.json: "TASK GRAPH shows T02-T16 ready/blocked, LANES ready/blocked, BUDGET spent=0, OWNERSHIP expired... none updated after testing."
**Proposed change:** In `validate_findings.py` or `vapt-pipeline`, add a consistency check:
1. If TRACKER.json shows `D_test: completed` but STATE.md TASK GRAPH has zero tasks marked `done` or `completed`, emit WARNING: "TASK GRAPH not updated during testing — coordination trail is unreliable."
2. If AGENT LOG has zero tester entries but findings exist, emit WARNING: "No tester AGENT LOG entries — testing trail is reconstructed, not contemporaneous."

**Risk of this change:** Adds STATE.md parsing to the pipeline check. Low risk — the check is advisory (WARNING), not blocking. The real risk is that enforcing STATE.md updates adds overhead during fast-paced testing. Mitigation: the minimum update is one line per task completion ("T02: done") — the overhead is negligible compared to the audit trail value.
**Status:** MERGED 2026-11-05 — TASK GRAPH staleness and tester AGENT LOG checks added to validate_findings.py

---

## [AUDIT-20261105-10] Primary business workflow must be named and tracked as a D3 gate check

**Severity:** Medium
  (live streaming + gifting = the platform's raison d'etre, exercised only at surface level)
**Source:** Mizmiz VAPT — Target is a "TikTok-like live video streaming platform." The primary business workflow is: user goes live -> viewers join -> viewers send gifts (coins) -> streamer receives diamonds -> cash out via PayPal. This workflow was NEVER exercised end-to-end for business logic testing. Live streaming was tested for some IDOR (LIVE-TC series) but not for business logic (price tampering, race conditions, step skipping). Wallet race condition (ANO-04) explicitly UNTESTED.
**Gap:** Step 19 says "exercise the primary workflow end to end — This is not optional." Step 4 says "Write down what the application is for in one sentence." The skill connects these conceptually but D3 gate (step 23c) does not check that the named workflow was actually exercised. A tester can name the workflow at Stage A and never test it, and no gate catches the gap.
**Evidence:** STATE.md OBJECTIVE names the crown jewel ("wallet/gifting financial operations"). CHECKPOINT COGNITION §6 ranks "Wallet Gift Race Condition" as HIGH priority. ANO-04: "race test FAILED due to token expiry, NOT a valid negative result." ANO-06: "Gift price tampering — need comparison with catalog price." Both UNRESOLVED at delivery.
**Proposed change:** In step 23c (D3 coverage gate), add check 9:

```
9. **Was the primary business workflow exercised end-to-end?** The workflow
   named at step 4 must have TESTING LEDGER rows covering: (a) the happy path
   completed, (b) price/quantity/ID tampering, (c) step skipping,
   (d) race condition test (or explicit "could not test because X").
   Testing login, registration and profile management is not testing the
   application — it is testing the doorway.
```

**Risk of this change:** Subjective — "primary business workflow" requires judgment to identify. Some targets have ambiguous workflows. Mitigation: the workflow was already named at step 4. The gate only checks that what was named was also tested. If the tester named the wrong workflow, that is a step 4 failure, not a step 23c false positive.
**Status:** MERGED 2026-11-05 — check 9 (primary workflow gate) added to SKILL.md D3 coverage gate step 23c

---

## [AUDIT-20261105-11] engagement.json must not be left as an unfilled template when findings.json has data

**Severity:** Low
  (engagement.json shows phases_done=0, endpoints=0, hosts_tested=0 while findings.json has 12/12 phases and 76 endpoints)
**Source:** Mizmiz VAPT — engagement.json has `phase_log: []`, `coverage.phases_done: 0`, `coverage.endpoints_enumerated: 0`, `assets: []`, `reallocation: ""`. findings.json has the real values. The report builder reads findings.json so the report is unaffected, but any tool reading engagement.json sees zero coverage.
**Gap:** Step 2 says "Seed engagement.json from the template" but no step says "keep engagement.json current." The two-file architecture (engagement.json for scope/metadata, findings.json for findings and coverage) creates a sync hazard. Pipeline report identified this but it was not resolved.
**Evidence:** pipeline-health-report.json: "engagement.json is an unfilled template: phase_log=[], coverage all 0 ... findings.json holds the real values."
**Proposed change:** In `validate_findings.py`, add: if engagement.json exists and `coverage.phases_done == 0` while findings.json has findings, emit WARNING: "engagement.json coverage not populated — stale template." This is a reminder, not a blocker.

Alternatively, consider deprecating the coverage fields in engagement.json and making findings.json the single source of truth for all coverage data (it already is in practice).

**Risk of this change:** Minimal. The warning is advisory. The larger question (single vs dual source of truth) is an architectural decision beyond this proposal's scope.
**Status:** MERGED 2026-11-05 — engagement.json staleness warning added to validate_findings.py

---

## [AUDIT-20261105-12] Negative controls must be evidenced for recon steps, not assumed

**Severity:** Medium
  (no NXDOMAIN / closed-port / random-404 controls recorded for any enumeration step)
**Source:** Mizmiz VAPT — Step 4b mandates "3 random names NXDOMAIN before a hostname sweep counts; >=1 closed port before any OPEN does; a random path 404 before a directory scan does." Zero negative control evidence exists. Pipeline report: "no NXDOMAIN / closed-port / random-404 control to verify; 'no X found' claims for these steps cannot be checked from artifacts."
**Gap:** Step 4b describes the requirement but validate_findings.py does not check for it. The pipeline agent checks and reports it as a WARNING but the warning has no teeth — it does not block the gate. On a target with wildcard DNS (GoDaddy wildcard cert was noted), every hostname "resolves" and any sweep result is void.
**Evidence:** GoDaddy wildcard cert on *.mizmiz.com noted in STATE.md. Zero negative control artifacts. Pipeline report: "No phase-02 hostname sweep, port scan or path-scan artifacts in intel/."
**Proposed change:** In `validate_findings.py`, add: if intel/ directory exists and contains hostname-sweep or path-scan results, check for a companion negative-control file (e.g., `intel/<host>/negative-controls.json` with NXDOMAIN/closed-port/404 entries). If results exist without controls, emit WARNING: "Enumeration results without negative controls — results may be void (wildcard/catch-all)."

Also in step 4b, add: "Record negative controls in `intel/<host>/negative-controls.json`. Without this file, downstream tools cannot distinguish real results from wildcard responses."

**Risk of this change:** Adds a file to create during recon. Marginal overhead. The real risk is that recon.sh would need updating to produce this file automatically — that is a script change, not a skill change, and should be proposed to the script maintainer separately.
**Status:** MERGED 2026-11-05 — negative controls recording requirement added to SKILL.md step 4b

---

## PROP-013 — Automatic candidate promotion for VULNERABLE evidence — closing the finding gap

**Severity:** Process — Critical
**Source:** IAPP-MIZMIZ-VAPT-2026-001 engagement retrospective
**Gap:** The engagement collected 1041 evidence files and produced 37 VULNERABLE verdicts, yet
only 16 findings were created — a 43% promotion rate. Over half of all confirmed-vulnerable
evidence never became a candidate, let alone a finding. The gap has five root causes:
(1) no automatic candidate creation when evidence reaches verdict=VULNERABLE; the operator must
manually create each candidate, and under time pressure many are silently dropped;
(2) no-auth sweep evidence showing HTTP 200 OK on protected endpoints does not auto-generate
candidates with category `missing-authentication`;
(3) header and configuration analysis results (missing security headers, misconfigurations)
remain as evidence-only observations and are never promoted to findings at appropriate severity;
(4) PLAUSIBLE evidence is silently dismissed instead of being moved to observations with a
retest caveat;
(5) IDOR/BOLA findings across multiple endpoints are grouped too aggressively — 10 distinct
IDOR endpoints with different data types and operations were collapsed into 1 finding, hiding
the true scope of the access-control failure.
**Evidence:**
- 1041 evidence files produced during the engagement
- 37 evidence files with verdict=VULNERABLE
- 16 findings created in findings.json
- 43% promotion rate (16/37) — 21 confirmed-vulnerable evidence items never became findings
- No-auth sweep: multiple endpoints returned HTTP 200 OK without authentication; no candidates
  generated for the class `missing-authentication`
- Header findings: security header analysis completed but results stayed in evidence/ with no
  corresponding candidates or findings
- PLAUSIBLE evidence: items with verdict=PLAUSIBLE silently dropped — no observation, no retest
  note, no dismissed entry
- IDOR grouping: 10 IDOR endpoints exposing different data types (user profiles, streams,
  wallets, moderation actions) collapsed into a single finding, misrepresenting the scope
**Proposed change:** Add five rules to `SKILL.md` in the candidate triage / D3 gate / execution
loop sections:

1. **Auto-candidate for VULNERABLE evidence.** Every evidence file with verdict=VULNERABLE MUST
   generate a candidate entry in `candidates.json`. The operator MUST NOT skip this step. If the
   execution loop produces a VULNERABLE verdict, the next action is writing the candidate — not
   continuing to the next test. This is the mechanical form of "nothing confirmed-vulnerable is
   silently dropped."

2. **No-auth sweep → candidate.** No-auth sweep evidence showing HTTP 200 OK on an endpoint
   that should require authentication MUST each generate a separate candidate with category
   `missing-authentication`. A batch of 200-OK no-auth results is not one finding — each
   endpoint may expose different data and carry different impact.

3. **Header/config findings promotion.** Security header analysis results (missing headers,
   misconfigurations such as missing `Strict-Transport-Security`, `X-Content-Type-Options`,
   `Content-Security-Policy`, or permissive CORS) MUST generate findings at appropriate severity,
   not remain as evidence-only observations. An evidence file that documents a security gap is
   not a finding until it enters `candidates.json` and clears the gate.

4. **PLAUSIBLE → observations.** Evidence with verdict=PLAUSIBLE MUST be moved to the
   `observations` array in `findings.json` with a retest caveat ("could not confirm
   exploitability within the testing window — retest recommended"), never silently dismissed.
   A PLAUSIBLE verdict is not a negative — it is an unfinished test that the client should know
   about.

5. **Individual IDOR/BOLA reporting.** IDOR/BOLA findings across multiple endpoints MUST be
   reported individually when endpoints expose different data or perform different operations.
   Grouping is only permitted for truly identical behaviour on the same data type (e.g., three
   `/users/{id}` variants that all return the same user-profile JSON). Ten endpoints exposing
   user data, stream data, wallet balances, and moderation controls are ten findings, not one —
   the severity, impact, and remediation differ for each.

**Risk of this change:**
- **False positive inflation.** Mandatory candidate creation for every VULNERABLE verdict could
  increase the candidate count substantially. On a target with many low-severity header issues,
  this could produce a large number of Low findings that dilute the report's signal. Mitigation:
  the nine-gate pipeline, verifier, and adversary still filter — the rule adds candidates, not
  findings. Also, header findings can be legitimately grouped by class (all missing headers in
  one finding) as long as each header type is named.
- **Report bloat from individual IDOR reporting.** Reporting 10 IDOR endpoints individually
  increases report length. Mitigation: the report builder can group them visually under a
  "Broken Access Control" heading while keeping them as separate findings for severity and
  remediation tracking. The alternative — one finding that says "IDOR exists somewhere" — is
  worse for the client.
- **PLAUSIBLE → observations creates unverified entries.** An observation the client cannot act
  on (no PoC, no confirmed exploit) has limited value. Mitigation: the retest caveat makes the
  status explicit. An observation is better than silence — silence means the tester never looked.
**Status:** PROPOSED
