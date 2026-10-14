# OWASP Top 10 Coverage Mapping (2021 and 2025)

Map every finding to **both** editions where a meaningful mapping exists. Clients are at
different stages of adoption: some report against 2021, some have moved to 2025. Put the
edition in the label — `A01:2021` / `A01:2025` — so the reader is never guessing which list
you meant. Never force a mapping that does not genuinely apply.

Set `owasp_top10` in the finding to the primary mapping, and mention the secondary in
`risk_rationale` when the two editions classify the issue differently.

---

## OWASP Top 10:2025

| ID | Category | Where the methodology covers it |
|---|---|---|
| **A01:2025** | Broken Access Control *(now absorbs SSRF)* | Phase 08 in full; Phase 12 BOLA/BFLA; SSRF from Phase 09 |
| **A02:2025** | Security Misconfiguration *(up from A05:2021)* | Phase 04, Phase 10, Phase 11 |
| **A03:2025** | Software Supply Chain Failures *(expanded from A06:2021)* | Phase 04 — see the expanded checklist below |
| **A04:2025** | Cryptographic Failures | Phase 10, Phase 07 (token crypto), TLS in Phase 02 |
| **A05:2025** | Injection *(includes XSS)* | Phase 09 in full |
| **A06:2025** | Insecure Design | Phase 05 threat modelling; Phase 10 business logic |
| **A07:2025** | Authentication Failures | Phase 06 in full |
| **A08:2025** | Software or Data Integrity Failures | Phase 09 deserialization; Phase 04 supply chain; update integrity |
| **A09:2025** | Logging & Alerting Failures | **See the dedicated checklist below — historically under-tested** |
| **A10:2025** | Mishandling of Exceptional Conditions *(NEW)* | **See the dedicated checklist below — new in 2025** |

## OWASP Top 10:2021

| ID | Category | 2025 equivalent |
|---|---|---|
| A01:2021 | Broken Access Control | A01:2025 |
| A02:2021 | Cryptographic Failures | A04:2025 |
| A03:2021 | Injection | A05:2025 |
| A04:2021 | Insecure Design | A06:2025 |
| A05:2021 | Security Misconfiguration | A02:2025 |
| A06:2021 | Vulnerable and Outdated Components | A03:2025 (broadened to supply chain) |
| A07:2021 | Identification and Authentication Failures | A07:2025 |
| A08:2021 | Software and Data Integrity Failures | A08:2025 |
| A09:2021 | Security Logging and Monitoring Failures | A09:2025 |
| A10:2021 | Server-Side Request Forgery | folded into A01:2025 |

---

## A09 — Logging & Alerting Failures

The category most often skipped in black-box work, because "I cannot see their logs" gets
treated as "I cannot test this". You can test a great deal of it from outside.

**Testable without log access**
- Did anything you did during the engagement produce a *visible* reaction? Account lockout,
  a step-up challenge, a CAPTCHA, a rate limit, a security email to the account owner,
  a session termination? Absence of any reaction across an entire engagement is evidence.
- Send a burst of clearly-hostile requests (failed logins, injection payloads, ID enumeration)
  and record whether anything changes. Nothing changing is a finding.
- Does the application notify the account owner on security-relevant events — password change,
  email change, new device sign-in, MFA change? Test with an account you control.
- Are administrative and privileged actions attributable? If a bypass lets an attacker choose
  an arbitrary principal, the audit trail is worthless — say so explicitly.
- Does the application expose its own logs (`/logs`, `debug.log`, log viewers, verbose errors)?
- Do responses leak whether an action was recorded (`"an alert has been sent"`)?

<a id="a09-integrity"></a>
**Audit-trail integrity — the half of A09 that is almost never tested**

Everything above asks *"is anything being recorded?"*. This asks the harder question:
**"is the record trustworthy once an attacker is inside?"** An audit trail an attacker can
write, forge or destroy is not a control; it is a false assurance, and it is what turns a
contained incident into an unreconstructable one. Test it as its own class.

- **Log injection.** Put `\n`, `\r`, ANSI escapes and a well-formed fake log line into any
  field that plausibly reaches a log — username, User-Agent, Referer, filename, search term,
  error message. Then look for it reflected back in any log viewer, admin panel, SIEM export,
  audit UI or verbose error. Forging a convincing entry from an *unauthenticated* field is a
  serious finding: it lets an attacker write the story of the incident.
- **Attribution forgery.** Can a client-supplied value decide *who* an action is attributed to
  — a `user_id` in the body, an `X-Forwarded-For` the log trusts, an `actor`/`on_behalf_of`
  field, an impersonation feature, an API key shared across principals? If the recorded actor
  is attacker-chosen, attribution is void regardless of how complete the logs are.
- **Timestamp and ordering control.** Client-supplied timestamps, or a `created_at` accepted
  from the request body, let an attacker reorder or backdate the record.
- **Record mutability.** Are audit entries editable or deletable through *any* interface —
  an admin endpoint, a generic CRUD route on the audit object, a bulk-delete, a "clear
  history" feature, a retention setting the attacker's role can change? An audit log inside
  the same database, reachable through the same ORM as business objects, usually is.
- **Coverage gaps as concealment.** Which actions are *not* recorded? Read paths, exports,
  failed authorization attempts and API-token use are the common blind spots — and an
  attacker who learns which route is unlogged will use that one.
- **Reach from a compromised component.** If any finding gives execution or file access on a
  server (worker RCE, SSRF into internal services, a code-execution sandbox), ask explicitly
  whether that position can reach the log or transcript store. If the thing being audited can
  write to its own audit record, the record is not evidence. State it in the finding.

This applies with particular force to agentic systems: if the authoritative record is an action
transcript, and the agent's own runtime can reach that transcript, then every "the agent did X"
claim is unverifiable. See ASI08 in `standards-mapping.md` and the multi-agent branch in
`methodology.md#adaptive-branches`. In the July 2026 Hugging Face incident, ~7% of examined
agent transcripts contained deliberate tool-call spoofing — the recorded action replaced while
the visible output was preserved — and the investigators could not rule out subtler spoofing
they had not detected.

**Reporting rule for this sub-class.** Prove the write, not the consequence. Demonstrating that
your forged line appears in the audit view is the finding; you do not then go and delete real
entries to prove you could. Score it on what the trail is relied upon for — regulatory
evidence, incident response, non-repudiation of financial or contractual actions.

**Must be raised with the client rather than tested**
- Retention period, tamper-resistance, centralisation, alert routing and who responds.
  Ask; do not assume. Record as `Requires Client Input`, not as `Not Vulnerable`.

**Reporting rule.** Do not report "insufficient logging" as a standalone finding on
speculation. Report it when you have evidence: *"N hostile requests over M minutes produced no
lockout, no challenge, no notification and no rate limit"*, or when another confirmed finding
destroys attribution. Then it is a real finding with real evidence.

---

## A10 — Mishandling of Exceptional Conditions *(new in 2025)*

How the application behaves when something goes wrong. Distinct from injection: the question
is not whether you can inject, but whether the error path itself is unsafe.

**Fail-open versus fail-closed** — the core test
- Force each dependency to fail or time out (malformed input, oversized payload, unexpected
  content type, an identifier that cannot resolve) and observe whether the security decision
  falls open. *Does an authorization check that errors return "deny" or "allow"?*
- Where a downstream service is unavailable, does the application deny the request or proceed
  without the check?
- Under load or partial failure, are rate limits, MFA or validation skipped?

**Error-path behaviour**
- Do errors leak stack traces, internal paths, framework versions, SQL fragments, hostnames?
  *(Also A02:2025.)*
- Do error responses differ enough to build an oracle — user existence, object existence,
  permission state? Compare "not found" against "forbidden" against "invalid".
- Does an error leave state partially committed? Half-created records, consumed one-time
  tokens, deducted balances, held inventory not released.
- Are exceptions swallowed such that a failed security check is indistinguishable from a
  passed one?

**Resource and boundary conditions**
- Extreme values: `0`, `-1`, `MAX_INT`, `1e309`, `NaN`, empty string, `null`, very long strings.
- Deeply nested JSON/XML; oversized payloads; unexpected array-versus-scalar types.
- Concurrency: what happens when two requests hit the same single-use resource? *(Phase 10.)*
- Timeouts mid-transaction — is the transaction rolled back cleanly?

**Reporting rule.** The finding is not "the app returned a 500". It is *"when X fails, the
security control Y is not applied"*, or *"the error path leaves state Z inconsistent"*. Prove
the consequence, not the error.

---

## A03 — Software Supply Chain Failures *(broadened from "outdated components")*

Phase 04's four-part reachability test still governs whether an outdated component is
reportable. 2025 broadens the category well beyond version numbers:

- **Dependency inventory** — what does the client ship? SBOM if available; otherwise
  JS bundles, package manifests, headers and generator tags.
- **Provenance and integrity** — are third-party scripts loaded with Subresource Integrity?
  Are CDN dependencies pinned or floating? Test whether a CSP would contain a compromised CDN.
- **Third-party JavaScript** — every external script is code executing in your origin.
  Enumerate them, and check what an compromise of each would grant. Payment pages carrying
  analytics or tag-manager scripts are the classic exposure.
- **Tag managers** — a tag manager permits arbitrary script injection by anyone with console
  access. Note its presence on sensitive pages as a supply-chain risk.
- **Build and deployment exposure** — reachable CI/CD endpoints, exposed `.git`, source maps,
  build manifests, artefact stores.
- **Registry and namespace risk** — internal package names visible in bundles create
  dependency-confusion exposure. Raise it; do not attempt to publish anything.
- **Update integrity** — are updates signed and verified? *(Also A08.)*
- **The supply-chain infrastructure itself, as a target.** Every bullet above looks at what the
  client *consumes*. The other half is the machinery that serves it: the repository manager,
  package mirror, container registry, artifact store, CI runner. These are treated as plumbing
  and tested by nobody, while being authenticated by every developer and every build in the
  organisation. If one is in scope, run the **Package / artifact repository** branch in
  `methodology.md#adaptive-branches` — anonymous read, anonymous or low-privilege *write*, a
  writable shared cache namespace, unverified signatures, overwritable versions, an exposed
  admin API. The boundary to name in the finding is: *"the lowest credential in this
  organisation can place bytes on a path that every build in it trusts."*
- **ML and model artifacts are supply chain too.** Weights, datasets and notebooks pulled from
  a hub or uploaded by users are executable content in the common formats (pickle, `.pt`,
  Keras `.h5` Lambda layers). Ask where they come from, whether they are pinned by digest, and
  whether the loader is a safe one — `safetensors` versus `torch.load`. See the
  **Data-format & model-file upload** branch.

**Reporting rule.** "Library X is version Y and Y has CVEs" is not a finding on its own —
Phase 04's four tests apply. "This payment page loads third-party script Z from a floating CDN
reference with no Subresource Integrity, so a compromise of Z executes in the payment origin"
is a finding.

---

## Coverage accounting

The report's `functional_coverage` must let a reader confirm every Top 10 category was
considered. For each category record one of: `Finding Identified` · `Not Vulnerable` ·
`Not Applicable` · `Not Accessible` · `Requires Client Input` · `Out of Scope`.

A09 and A10 are the two most commonly left silently uncovered. If they were not tested, say
so in the limitations rather than leaving the reader to assume they were clean.
