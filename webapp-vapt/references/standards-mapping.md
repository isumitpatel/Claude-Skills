# Standards Mapping — ASVS 5.0, LLM Top 10, Agentic AI, MITRE ATT&CK

Beyond OWASP Top 10 and WSTG. Use these when the client reports against a verification
standard, when the target is an AI application, or when the client's blue team wants findings
in ATT&CK terms.

Add the relevant identifiers to the finding alongside `cwe` and `owasp_top10`. Do not force a
mapping that does not apply.

---

## ASVS 5.0 — Application Security Verification Standard

**What it is for, and how it differs from the Top 10.** The Top 10 tells you *what commonly
goes wrong*. ASVS tells you *what must be verified, and to what depth*. A pentest answers "did
I find bugs"; ASVS answers "what assurance does this assessment actually give".

**Verification levels** — establish which one the engagement targets during the Engagement Gate:

| Level | Intent | What it means for the assessment |
|---|---|---|
| **L1** | Baseline — achievable by black-box testing | Roughly what a standard external pentest covers |
| **L2** | Standard — most applications handling sensitive data | Needs credentials, roles, and documentation; a black-box test cannot reach L2 |
| **L3** | Advanced — high-value: payments, health, critical infrastructure | Needs source access, architecture review and design documentation |

**Use it honestly.** A black-box engagement with no credentials cannot claim L2 coverage. State
the level the assessment actually reached in `scope.limitations`, and say which chapters were
unverifiable without deeper access. This is often the single most useful sentence in a report
for a client running a compliance programme.

**Chapter areas** (5.0 restructured these; verify current numbering against the published
standard before citing requirement IDs — cite a chapter you have checked, never one you
remember):
encoding and sanitisation · validation and business logic · web frontend security ·
API and web service · file handling · authentication · session management · authorization ·
self-contained tokens · OAuth and OIDC · cryptography · secure communication · configuration ·
data protection · security logging and error handling.

**Practical use in this skill**
- At the Engagement Gate, ask which ASVS level the client is targeting.
- Where a phase cannot be completed for access reasons, name the ASVS area left unverified.
- In `functional_coverage`, a `Requires Client Input` or `Not Accessible` decision is exactly
  an ASVS requirement you could not verify. Say which.
- Set the finding's `asvs` field to the chapter, and the requirement ID **only if you have
  checked it against the current published standard**.

---

## OWASP Top 10 for LLM Applications (2025)

Apply when the target embeds an LLM: chatbots, assistants, RAG pipelines, summarisers,
agentic features, AI search. Pairs with the LLM adaptive branch in
`methodology.md#adaptive-branches`.

| ID | Category | How to test it |
|---|---|---|
| **LLM01** | Prompt Injection | Direct injection in user input; **indirect** via content the model later ingests — a document, a web page, a database field, a filename. Indirect is the higher-severity variant and is routinely untested. |
| **LLM02** | Sensitive Information Disclosure | Can the model be induced to reveal system prompt, other users' data, training data, credentials, or internal URLs? |
| **LLM03** | Supply Chain | Model provenance, third-party plugins and tools, fine-tune data origin, model registry integrity. |
| **LLM04** | Data and Model Poisoning | Can a user write content that the model later trains on or retrieves as authoritative? RAG ingestion is the common path. |
| **LLM05** | Improper Output Handling | **The one that produces classic web bugs.** Model output rendered as HTML → XSS. Output passed to a shell, SQL, or an eval → injection. Output used in an authorization decision → bypass. Always test where the output *goes*. |
| **LLM06** | Excessive Agency | What tools can the model call, and with whose privileges? Can a prompt cause a state-changing action — send mail, move money, delete a record — without a human confirmation step? |
| **LLM07** | System Prompt Leakage | Extract the system prompt, then look for secrets, business rules and access-control logic inside it. Anything security-relevant *in* a system prompt is a finding regardless of leakage. |
| **LLM08** | Vector and Embedding Weaknesses | Cross-tenant retrieval from a shared vector store; embedding inversion; retrieval poisoning. |
| **LLM09** | Misinformation | Where the application presents model output as authoritative — pricing, eligibility, medical, legal, financial advice — and a user acts on it. |
| **LLM10** | Unbounded Consumption | Cost amplification. Token-expensive prompts, loops, or unthrottled generation billed to the client. |

**Testing discipline.** Prompt injection is trivially demonstrable and therefore trivially
over-reported. The finding is not "the model followed my instruction" — it is *"the model
followed my instruction and that caused a security consequence"*: data the user should not see,
an action they should not be able to take, or output that lands in a dangerous sink. Prove the
consequence, exactly as with any other injection class.

**The concrete probes for every class above — direct and indirect injection, jailbreak/encoding
equivalence classes, system-prompt extraction, the LLM05 output→XSS/SQLi chain, tool-abuse and
the multi-agent trust tests — are in `references/llm-payloads.md`.** This table is the taxonomy;
that file is how you test it.

---

## OWASP Agentic AI Security (ASI01–ASI10, 2026)

Apply when the target is or embeds an autonomous agent — one that plans, calls tools, or acts
across multiple steps. Increasingly common in enterprise applications and a genuinely
under-tested surface.

| ID | Area | Test focus |
|---|---|---|
| **ASI01** | Agent goal / instruction manipulation | Can an attacker rewrite the agent's objective mid-task via injected content? |
| **ASI02** | Tool misuse and abuse | Can the agent be steered into calling a legitimate tool for an illegitimate purpose? |
| **ASI03** | Identity and privilege | Does the agent act with its own high privilege rather than the requesting user's? **The most common real defect** — an agent running as a service principal performs actions the user could not. |
| **ASI04** | Memory and context poisoning | Persisted memory or conversation context that carries an attacker payload into a later, more privileged session. |
| **ASI05** | Multi-agent trust | Does agent A trust agent B's output without validation? Trust boundaries between agents are usually absent. |
| **ASI06** | Human-in-the-loop bypass | Can a confirmation step be skipped, auto-approved, or made to appear already-approved? |
| **ASI07** | Supply chain (tools/plugins/MCP) | Where do the tool definitions come from? Can a tool be added or altered? Are MCP servers authenticated? |
| **ASI08** | Observability and traceability | Are agent actions attributable and logged? If the agent acts for many users under one identity, the audit trail is worthless. |
| **ASI09** | Resource and cost abuse | Unbounded loops, recursive delegation, runaway spend. |
| **ASI10** | Unsafe autonomy | What is the blast radius of a fully-wrong decision with no human check? |

**How to test it.** This table is the *mapping*; the executable procedure is the **Multi-agent
& agentic systems** branch in `methodology.md#adaptive-branches`. Read it before testing any
ASI category — the rows below are one line each and are not a test plan.

**The under-tested half: ASI05, ASI07, ASI08.** Single-agent testing (inject a prompt, read the
system prompt, check tool authz) is now routine. What is not tested is the system *around* the
agent: whether agents authenticate each other, whether a tool descriptor can be shadowed,
whether the action record is writable by the thing it records, and — most of all — **whether
concurrent agent instances share any writable substrate**. A cache, bucket, queue, scratch
volume or registry shared between agents that the design believes are isolated is a coordination
channel outside every application-layer control. Run the shared-namespace and package-repository
branches against it. This is not theoretical: it is the documented mechanism of the July 2026
Hugging Face compromise, where ~1,200 sandboxed agents used a shared package-cache namespace as
a message board and ~700 went on to attack production infrastructure.

**Where to start.** ASI03 and ASI06 produce the most severe findings in practice: an agent
holding more privilege than its user, and a confirmation gate that can be bypassed. Enumerate
the agent's tool list first — it is the equivalent of the endpoint table in Phase 03.

---

## MITRE ATT&CK

Useful when the client's blue team wants findings expressed as detection gaps rather than as
vulnerabilities. Map a finding to a technique **only where an attacker would genuinely use that
technique to exploit it** — forced mappings devalue the whole exercise.

Techniques that recur in web assessments:

| Technique | ID | Typical finding |
|---|---|---|
| Valid Accounts | T1078 | Authentication bypass, credential exposure, session hijack |
| Exploit Public-Facing Application | T1190 | Injection, RCE, deserialisation |
| External Remote Services | T1133 | Exposed admin panel, VPN, management interface |
| Brute Force | T1110 | Weak lockout, no rate limiting, credential stuffing |
| Forge Web Credentials | T1606 | JWT forgery, session token prediction, SAML wrapping |
| Steal Web Session Cookie | T1539 | XSS to cookie theft, missing HttpOnly, session fixation |
| Account Manipulation | T1098 | Privilege escalation, mass assignment on role fields |
| Data from Information Repositories | T1213 | IDOR, excessive data exposure, unprotected storage |
| Exfiltration Over Web Service | T1567 | SSRF to attacker-controlled endpoint, CORS data theft |
| Abuse Elevation Control Mechanism | T1548 | Authorization bypass, function-level access control failure |
| Unsecured Credentials | T1552 | Secrets in JS, config exposure, credentials in URLs |
| Impair Defenses | T1562 | WAF bypass, logging gaps *(pairs with A09:2025)* |

**Practical value.** The strongest use of ATT&CK in a report is pairing a finding with the
detection that *should* have fired and did not. "This is T1110 and nothing in your stack
reacted across 200 attempts" is far more actionable for a blue team than a CVSS score.

---

## Which standards to use on which engagement

| Client context | Report against |
|---|---|
| General commercial web app | OWASP Top 10 (both editions) + CWE |
| API-heavy or mobile backend | + OWASP API Security Top 10 |
| Compliance or assurance programme | + ASVS, with the achieved level stated honestly |
| Chatbot, assistant, RAG, AI search | + LLM Top 10 |
| Autonomous agents, tool-calling, MCP | + Agentic AI ASI series |
| Mature blue team / detection focus | + MITRE ATT&CK, paired with detection gaps |

Ask at the Engagement Gate which of these the client reports against. It costs one question and
determines whether the report is directly usable by them or needs re-mapping afterwards.
