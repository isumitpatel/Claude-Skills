# Severity Assessment & CVSS 3.1 Scoring

Score with CVSS 3.1 **and** a business-aware risk rating. CVSS is the common language; business context is the judgement. Where the two disagree, report the CVSS vector honestly and explain the adjusted rating in `risk_rationale`.

**Do not inflate.** A theoretically severe issue with unrealistic prerequisites is scored down. A "medium" technical class that yields account takeover on *this* application is scored up — with the reasoning written out.

---

## CVSS 3.1 BASE VECTOR

`CVSS:3.1/AV:_/AC:_/PR:_/UI:_/S:_/C:_/I:_/A:_`

| Metric | Values | How to choose for web apps |
|---|---|---|
| **AV** Attack Vector | N / A / L / P | `N` for anything reachable over the internet. Do not use `N` for something requiring LAN access to an internal host. |
| **AC** Attack Complexity | L / H | `L` unless success depends on conditions outside the attacker's control (winning a race reliably, specific victim state, MITM position). Knowing an email address is **not** high complexity. |
| **PR** Privileges Required | N / L / H | `N` = no account. `L` = any registered user. `H` = admin/privileged. Be honest: if the app allows free self-registration, `L` is cheap but still `L`. |
| **UI** User Interaction | N / R | `R` for reflected XSS, CSRF, clickjacking. `N` for stored XSS that fires on a normal page view by an admin (justify in the rationale). |
| **S** Scope | U / C | `C` only when the vulnerable component and the impacted component have different security authorities — e.g. SSRF reaching internal services, XSS in a sandboxed iframe escaping to the parent origin, container escape. Cross-tenant data access within one app is usually `U` unless the tenant boundary is a distinct authority — state your reasoning either way. |
| **C/I/A** | N / L / H | `H` = total loss of that property for the impacted component. Reading one non-sensitive field is `L`. Reading all users' PII is `H`. |

### Common web patterns

| Finding | Typical vector | Base |
|---|---|---|
| Unauthenticated password reset → ATO | `AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H` | 9.8 |
| Unauthenticated IDOR exposing all users' PII | `AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N` | 7.5 |
| Auth bypass on social-login (no provider token validation) | `AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H` | 9.8 |
| Authenticated IDOR, cross-tenant read+write | `AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:N` | 8.1 |
| Authenticated IDOR, read only, single object | `AV:N/AC:L/PR:L/UI:N/S:U/C:L/I:N/A:N` | 4.3 |
| Vertical privilege escalation to admin | `AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H` | 8.8 |
| SQLi, authenticated, data read | `AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:L/A:N` | 8.5 |
| Stored XSS hitting admins | `AV:N/AC:L/PR:L/UI:R/S:C/C:H/I:H/A:N` | 9.0 |
| Reflected XSS | `AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N` | 6.1 |
| SSRF reaching internal services | `AV:N/AC:L/PR:L/UI:N/S:C/C:H/I:L/A:N` | 8.5 |
| JWT not revoked on logout | `AV:N/AC:H/PR:N/UI:N/S:U/C:H/I:H/A:N` | 7.0 |
| Username enumeration | `AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N` | 5.3 |
| No rate limiting on auth endpoint | `AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:L/A:N` | 5.3 |
| Weak / absent password policy | `AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:L/A:N` | 5.3 |
| CORS reflection + credentials on sensitive API | `AV:N/AC:L/PR:N/UI:R/S:C/C:H/I:N/A:N` | 7.4 |
| Excessive JWT lifetime (96h) with no revocation | `AV:N/AC:H/PR:N/UI:N/S:U/C:L/I:L/A:N` | 4.8 |
| Dev/staging backend publicly exposed | `AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:L/A:N` | 5.3 |
| Version banner / stack trace disclosure | `AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N` | 5.3 → rate **Low** |
| NoSQL operator injection, no auth bypass achieved | `AV:N/AC:H/PR:L/UI:N/S:U/C:L/I:N/A:N` | 3.1 |
| Race condition returning 500 (no state corruption) | `AV:N/AC:H/PR:N/UI:N/S:U/C:N/I:L/A:L` | 4.2 |

These are anchors, not answers. Derive your own vector from the evidence and state it.

---

## SEVERITY BANDS

| Severity | CVSS | Meaning |
|---|---|---|
| **Critical** | 9.0 – 10.0 | Full compromise of accounts, data, or system. Trivially exploitable, no or minimal prerequisites. Requires immediate action. |
| **High** | 7.0 – 8.9 | Significant compromise of confidentiality/integrity, or privilege escalation. Realistic attack with modest prerequisites. |
| **Medium** | 4.0 – 6.9 | Meaningful security weakness with limited direct impact, or serious impact behind non-trivial prerequisites. |
| **Low** | 0.1 – 3.9 | Minor weakness, hardening gap, or disclosure with limited practical value. |
| **Informational** | 0.0 | No direct security impact; observation or best-practice note. Does not enter the vulnerability summary. |

---

## BUSINESS-CONTEXT ADJUSTMENT

CVSS base is context-free. Adjust the **reported severity** (not the vector) when the business context clearly demands it, and always justify in `risk_rationale`.

**Adjust up when:**
- The data is regulated (health, financial, identity documents) or subject to breach-notification duties
- The application is the company's core product / revenue path
- The exposed function carries legal weight (contract signing, approvals, payment authorisation)
- The finding is a link in a validated chain that reaches Critical impact
- Exploitation is undetectable with current logging
- The affected population is the entire user base rather than a subset

**Adjust down when:**
- Prerequisites are genuinely unrealistic (needs admin *and* a MITM position *and* a victim action)
- A compensating control materially blocks exploitation (verified, not assumed)
- The exposed data is already public
- The attack is self-targeting with no delivery vector
- Impact is limited to the attacker's own tenant/account

Cap the adjustment at one band, and never adjust up on speculation.

---

## LIKELIHOOD × IMPACT (heatmap inputs)

Every finding needs `likelihood` and `impact` for the risk heatmap.

**Likelihood**
| Value | Criteria |
|---|---|
| **High** | No prerequisites, no user interaction, trivially automatable, publicly reachable |
| **Medium** | Requires an account, some knowledge (a valid email/ID), or a common user action |
| **Low** | Requires privileged access, a race window, MITM, or an unusual victim action |

**Impact**
| Value | Criteria |
|---|---|
| **Critical** | Full account/system/tenant compromise; mass data exposure |
| **High** | Significant data exposure, privilege escalation, or integrity loss |
| **Medium** | Limited data exposure or partial control bypass |
| **Low** | Minor disclosure or hardening gap |

The report groups findings into three exploitation tiers:
- **Tier 1** — Trivial, no prerequisites, complete compromise
- **Tier 2** — Trivial or low-cost, partial compromise
- **Tier 3** — Configuration & defence-in-depth

---

## CHAIN SCORING

Score each finding on its **own** merit. Then score the chain separately in the Kill Chain section.

- A Medium enumeration flaw stays Medium even though it feeds a Critical chain — but its `risk_rationale` must state the chain contribution, and `chains_with` must reference the partners.
- The chain's aggregate severity is described narratively in the Kill Chain and Executive Summary, not by inflating a component finding's CVSS.
- Only claim the chain's end state if **every link was independently validated**. Otherwise use hedged language: *"provides a path toward"*, *"could potentially lead to"*, *"combined with X, materially increases the impact of Y"*.

---

## SCORING DISCIPLINE

1. Derive the vector from evidence you hold, not from the vulnerability class name.
2. Write the vector into the finding — a bare number is not defensible.
3. If base score and reported severity differ, say so explicitly and why.
4. Never assign Critical without demonstrated or precisely-bounded full compromise.
5. Never assign High to a missing header, a version banner, or a cookie attribute in isolation.
6. When genuinely uncertain between two bands, choose the lower and explain the uncertainty. Under-calling is recoverable; over-calling costs the report its credibility.

---

## CVSS 4.0 (Optional — use when client requires it)

CVSS 4.0 was released by FIRST in November 2023. It replaces the single base score with a
nomenclature that reflects which metric groups were used:
`CVSS-B` (base only), `CVSS-BE` (base + environmental), `CVSS-BT` (base + threat),
`CVSS-BTE` (all three). Unless the client specifies otherwise, compute `CVSS-BT` — base
metrics plus the Exploit Maturity (E) threat metric, which replaces the 3.1 Temporal group.

**Default:** CVSS 3.1 remains the primary scoring system for this skill. Use 4.0 only when
the client explicitly requests it, or when the report maps to a compliance framework that
mandates 4.0. When both are reported, list the 3.1 vector first.

### New and changed base metrics

| Metric | 3.1 equivalent | Values | Web-app guidance |
|--------|---------------|--------|------------------|
| **AV** Attack Vector | Same | N / A / L / P | Unchanged |
| **AC** Attack Complexity | Same | L / H | Unchanged |
| **AT** Attack Requirements | *New* — splits prerequisites from AC | N / P | `N` = no special conditions. `P` = depends on deployment (specific config, race window, victim state). A self-registration requirement is still `AT:N`. |
| **PR** Privileges Required | Same | N / L / H | Unchanged |
| **UI** User Interaction | Same but three values | N / P / A | `N` = none. `P` = passive (victim visits a page). `A` = active (victim must take a deliberate action like approving a prompt). Reflected XSS = `P`; CSRF requiring form submit = `P`; social-engineering the victim to paste a payload = `A`. |
| **S** Scope | Removed | — | Replaced by splitting C/I/A into Vulnerable and Subsequent system impacts. |
| **VC / VI / VA** Vulnerable system | Replaces C/I/A when S=U | N / L / H | Impact on the component that contains the vulnerability. |
| **SC / SI / SA** Subsequent system | Replaces C/I/A when S=C | N / L / H | Impact on systems beyond the vulnerable component. SSRF reading internal services: `VC:N/VI:N/VA:N/SC:H/SI:L/SA:N`. |

### Supplemental metric group

Optional metrics that do not change the score but enrich the advisory. Include them when the
evidence supports it — they appear in the vector string after `/S:` prefix.

| Metric | Values | When to set |
|--------|--------|-------------|
| **S** Safety | N / P | `P` (present) only when exploitation can cause physical safety harm (IoT, medical, industrial). Rare in web VAPT. |
| **AU** Automatable | N / Y | `Y` when exploitation needs no human decision per target — wormable, scriptable mass exploitation. Most web vulns = `Y` for injection/auth bypass, `N` for targeted social engineering. |
| **R** Recovery | A / U / I | `A` = automatic. `U` = user intervention. `I` = irrecoverable. Data deletion without backup = `I`. |
| **V** Value Density | D / C | `D` = diffuse (each success yields limited value). `C` = concentrated (one success yields high value — e.g., admin ATO, database dump). |
| **RE** Provider Urgency | L / M / H / C | How urgently the vendor should address it. Set only when advising the developer team. |
| **U** User (consumer) Urgency | — | Removed in final 4.0 spec; `RE` replaces it. |

### Threat metric

| Metric | Values | Guidance |
|--------|--------|---------|
| **E** Exploit Maturity | X / A / P / U | `X` = not defined (default). `A` = attacked (in the wild). `P` = PoC exists. `U` = unreported. For custom application findings, leave `X` unless a public exploit exists for the underlying class on this stack. |

### Common web patterns — CVSS 4.0 vectors

| Finding | CVSS 4.0 vector | CVSS-BT |
|---------|-----------------|---------|
| Unauth password reset → ATO | `AV:N/AC:L/AT:N/PR:N/UI:N/VC:H/VI:H/VA:H/SC:N/SI:N/SA:N/E:X` | 9.3 |
| Unauth IDOR exposing all users' PII | `AV:N/AC:L/AT:N/PR:N/UI:N/VC:H/VI:N/VA:N/SC:N/SI:N/SA:N/E:X` | 8.7 |
| Auth IDOR, cross-tenant read+write | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:H/VA:N/SC:N/SI:N/SA:N/E:X` | 8.4 |
| Vertical privesc to admin | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:H/VA:H/SC:N/SI:N/SA:N/E:X` | 8.7 |
| SQLi, authenticated, data read | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:L/VA:N/SC:N/SI:N/SA:N/E:X` | 7.1 |
| Stored XSS hitting admins | `AV:N/AC:L/AT:N/PR:L/UI:P/VC:N/VI:N/VA:N/SC:H/SI:H/SA:N/E:X` | 8.2 |
| Reflected XSS | `AV:N/AC:L/AT:N/PR:N/UI:P/VC:N/VI:N/VA:N/SC:L/SI:L/SA:N/E:X` | 5.1 |
| SSRF reaching internal services | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:N/VI:N/VA:N/SC:H/SI:L/SA:N/E:X` | 7.1 |
| Username enumeration | `AV:N/AC:L/AT:N/PR:N/UI:N/VC:L/VI:N/VA:N/SC:N/SI:N/SA:N/E:X` | 6.9 |
| No rate limiting on auth | `AV:N/AC:L/AT:N/PR:N/UI:N/VC:L/VI:L/VA:N/SC:N/SI:N/SA:N/E:X` | 6.3 |
| CORS reflection + credentials | `AV:N/AC:L/AT:N/PR:N/UI:P/VC:N/VI:N/VA:N/SC:H/SI:N/SA:N/E:X` | 7.1 |

### Key scoring differences from 3.1

1. **Scope is gone.** Instead of `S:C`, model impact on the subsequent system with `SC/SI/SA`.
   A finding that was `S:C` in 3.1 has non-None subsequent-system metrics in 4.0.
2. **Attack Requirements split from Complexity.** A race condition is `AC:H/AT:N` (complex
   technique, no deployment prereq). A config-dependent vuln is `AC:L/AT:P`.
3. **User Interaction has three levels.** Reflected XSS moves from `UI:R` to `UI:P` (passive —
   victim just visits). Social engineering requiring a deliberate action = `UI:A`.
4. **Scores shift.** The same vulnerability often scores 0.5–1.5 points differently between
   3.1 and 4.0. Do not adjust to match — report both vectors honestly when dual-scoring.
5. **No Temporal group.** Exploit Maturity (E) is the only retained temporal-like metric,
   now in the Threat group.
