# Shared Engagement State — how the team stays coordinated

Every agent on this engagement reads and writes **one shared file** so nobody re-derives context,
contradicts another agent, or loses track of a decision. That file is `STATE.md` in the
engagement directory. It is the team's single shared memory.

```
<engagement>/
├── STATE.md          ← shared memory. Every agent reads it first, appends its work.
├── scope.allow       ← hosts capture.py may touch
├── findings.json     ← the report's source of truth
├── intel/  evidence/  report/
```

**The rule: read STATE.md before you act, append to STATE.md after you act.** An agent that
skips the read works from stale context; one that skips the write leaves the next agent blind.

---

## STATE.md structure

Create it at engagement start from this skeleton. Keep sections in this order; append within
them, newest last, always timestamped and signed with the agent name.

```markdown
# ENGAGEMENT STATE — <target>

## FACTS  (set once at the gate; the lead may amend)
- Target / scope       : <hosts>  (authoritative list is scope.allow)
- Authorization        : <who authorised, date>
- Environment          : prod | pre-prod | staging   (assurances do NOT cross hosts)
- Credentials          : <roles held, or "none — see credential strategy branch">
- Standards to report  : <OWASP 2021/2025 · API Top 10 · ASVS Lx · LLM · MITRE ...>
- Forbidden actions    : <deletes? uploads? load? destructive?>
- Crown jewel          : <the object whose exposure ends the customer relationship>

## STATUS  (the lead keeps this current)
- Stage                : A/B/C/D/D2/D3/E/F   (see SKILL.md playbook)
- Phase                : NN of 12
- Blockers             : <what is stopping progress, or "none">
- Next action          : <the single next thing>

## LANES  (the lead defines; agents work inside one)
- L1 <name> : owner=<agent> · scope=<hosts/paths/findings this lane may touch> · status=<open|held|done>
- L2 ...

## TASK GRAPH  (the lead builds it; it drives what runs next, and in parallel)
Each node is a unit of testing with an explicit dependency. Nodes with no unmet dependency and
no lane collision may run **concurrently**; a node waits only for what it truly needs. This is
what turns the linear phase list into a schedule — the lead dispatches every ready node, not the
next phase in sequence. See "The adaptive testing loop" below.
- T<id> <task> : needs=<T.. | none> · surface=<host/path/class> · owner=<agent|operator>
  · status=<ready|running|blocked|done> · produced=<candidate ids / "nothing + control">
- Example:
  - T1 recon estate            : needs=none · owner=vapt-recon   · status=done
  - T2 auth testing (phase 06) : needs=T1   · owner=vapt-tester  · status=running
  - T3 authz/IDOR (phase 08)   : needs=T1   · owner=vapt-tester  · status=running   ← parallel to T2
  - T4 chain: T2+T3 survivors  : needs=T2,T3 · owner=operator    · status=blocked

## OWNERSHIP  (exclusive claims on shared resources — see the CLAIM protocol)
- <resource> : claimed by <agent> at <timestamp> · expires <timestamp> · <purpose>

## BUDGET  (rough, but written down)
- <agent/lane> : <est. effort> · <spent> · <remaining>   — see "Budget-aware assignment"

## MAILBOX  (addressed messages — not the bulletin board)
### → <recipient agent> · from <sender> · <timestamp> · [<REPLY-TO id>]
- <message>
- Needs reply by: <timestamp | "no reply needed">

## SURFACE  (vapt-recon writes initial map; operator appends depth-testing discoveries)
- Endpoint inventory   : intel/phase-03-endpoints.md  (<n> endpoints, <m> from JS bundle)
- Hosts found / tested : <m> found, <n> tested   ← the gap is where assurance ends
- Network exposure     : intel/phase-03-network-exposure.md  (<ports open> / control plane?)
- Origin vs edge       : <direct | behind CDN (name)> · origin confirmed client-owned: yes/no
- Roles enumerated     : <list, incl. ones not held>
- Open scope questions : <discovered hosts awaiting a go/no-go>
- Failed recon steps   : <from 00-summary.md "STEPS THAT PRODUCED NO OUTPUT" — re-run or record>

## TESTING LEDGER  (testers append; the lead reads at every checkpoint)
Every row records ONE test action: which endpoint, which parameter(s), which vulnerability
class, what happened. This is the ONLY artifact that tracks work attempted vs work completed.
Without it, "Phase 09 done" is a claim no one can verify.

| Endpoint | Param(s) | Class | Families | Verdict | Evidence | Agent | Timestamp |
|---|---|---|---|---|---|---|---|
| POST /api/login | username, password | SQLi | error,time,bool | Not Vuln | evidence/sqli-login.http | vapt-tester-L2 | 2026-... |
| POST /api/login | (form) | CSRF | token-absent | Not Vuln (bearer-only, no ambient cred) | evidence/csrf-login.http | vapt-tester-L3 | 2026-... |
| GET /api/users/{id} | id | IDOR | own,other,neighbour | CANDIDATE | evidence/idor-users.http | vapt-tester-L2 | 2026-... |

**Rules:**
- A tester MUST append a row for every (endpoint × class) it tested, including negatives.
- "Families" records which payload families/strategies were used (maps to the "Definition of
  Tested" table in SKILL.md). A row with fewer families than the minimum for that class is
  incomplete — the lead sends it back.
- "Not Vuln" without an evidence file is "Not Tested."
- The lead reads the ledger row count at every checkpoint and compares to the endpoint
  inventory. (Row count / endpoint × applicable class count) is the mechanical coverage %.

## AGENT LOG  (every agent appends one block per run)
### <timestamp> · <agent> · <what it did>
- Did: ...
- Concluded: ...
- Handoff: <what the next agent/operator should do>

## DIRECTIVES  (HOLD / VETO / STOP — active coordination signals)
- <timestamp> · <HOLD|VETO|STOP> · <target action or resource> · by <agent>
  · window closes <timestamp> · reason: <why> · status: <active|lifted|expired>

## DECISIONS  (irreversible calls, with who made them and why)
- <timestamp> · <decision> · <rationale>

## OPEN ISSUES  (contradictions, unknowns, things to resolve before report)
- [ ] <issue> — raised by <agent>, <timestamp>

## VERDICTS  (adversary output, per finding — kept in sync with findings.json)
- <FINDING-ID> : UPHELD | DOWNGRADE→<sev> | REJECT | NEEDS-EVIDENCE
  · vapt-adversary · <timestamp>  ← MUST match an AGENT LOG block from that agent at that time

## REPRODUCTION  (verifier output, per finding — independent of the operator)
- <FINDING-ID> : REPRODUCED | NOT-REPRODUCED | PARTIAL | BLOCKED
  · vapt-verifier · <timestamp> · fresh session: yes/no · evidence: <path>

## COVERAGE CHALLENGE  (lead only — run BEFORE the report is built)
The lead asks the operator: "name three things about this target you did not test, and
justify each." Record the answers here, because this is the only section that documents
work NOT performed — every other control in this file reviews work that was.
- Not tested: <thing> — <why it was acceptable to leave it>
- Not tested: <thing> — <why>
- Not tested: <thing> — <why>
- What owns this target : <hosting account | cloud tenancy | CI/CD | registrar | CMS admin>
  · examined? yes/no
- N/A phases            : <which> · budget reallocated to: <where it actually went>
- "Nothing found" results without a passing negative control: <list, or none>
```

---

## Who reads and writes what

| Agent | Reads | Writes |
|---|---|---|
| **operator** (the skill) | FACTS, STATUS, LANES, DIRECTIVES, MAILBOX, OPEN ISSUES | AGENT LOG, SURFACE (appends depth findings), TESTING LEDGER, DECISIONS, STATUS, MAILBOX, OWNERSHIP |
| **vapt-recon** | FACTS, scope.allow, LANES | **SURFACE** (initial map — sole writer of the baseline), AGENT LOG, OPEN ISSUES (discovered hosts), MAILBOX |
| **vapt-verifier** | FACTS, findings.json, evidence/, scope.allow | **REPRODUCTION**, AGENT LOG, OPEN ISSUES, MAILBOX |
| **vapt-adversary** | FACTS, findings.json, evidence/, REPRODUCTION | **VERDICTS**, AGENT LOG, OPEN ISSUES, DIRECTIVES (VETO), MAILBOX |
| **vapt-auditor** | everything | AGENT LOG, OPEN ISSUES; PROPOSALS.md (skill, not state) |
| **vapt-researcher** | (skill-wide, not engagement) | PROPOSALS.md only |
| **vapt-tester** | FACTS, LANES, scope.allow, references | **TESTING LEDGER**, AGENT LOG, candidates.json, evidence/, MAILBOX |
| **vapt-lead** (CEO) | everything | STATUS, LANES, BUDGET, DECISIONS, DIRECTIVES, OPEN ISSUES, **COVERAGE CHALLENGE**; reads **TESTING LEDGER** at every checkpoint; directs others |

The researcher is the exception — it works on the *skill*, not a single engagement, so it writes
to `PROPOSALS.md`, not `STATE.md`.

**Section ownership is exclusive.** `VERDICTS` is written **only** by `vapt-adversary`;
`REPRODUCTION` **only** by `vapt-verifier`; `COVERAGE CHALLENGE` **only** by `vapt-lead`, because an operator asked to list what they did not test will list what they already know they skipped, not what never occurred to them. If the operator could write its own verdict, the
independent-review control would be defeated by the one party it exists to check. Every
`VERDICTS` and `REPRODUCTION` line must cite the timestamp of a real AGENT LOG block by that
agent — **the lead verifies that correspondence**, and an entry without a matching log block is
treated as forged and struck.

---

## Candidate promotion flow

This flow runs during **Stage E** (Validate), after the D3 gate has confirmed that every
candidate has been triaged. For each triaged candidate:

1. **Lead** copies the finding scaffold into `findings.json` with the candidate's data
   (provisional entry — needed so the verifier and adversary can read it).
2. **Lead** dispatches `vapt-verifier` for every Critical/High → verifier reads `findings.json`,
   reproduces from a cold start, writes REPRODUCTION in STATE.md.
3. On REPRODUCTION success, **lead** dispatches `vapt-adversary` → adversary reads
   `findings.json` + evidence/ + REPRODUCTION, writes VERDICTS.
4. On adversary UPHOLD, the finding stays in `findings.json`. On REJECT/DOWNGRADE, lead
   removes it from `findings.json` (moves to observations if downgraded) and records the
   terminal disposition in `candidates.json`.

Medium/Low candidates follow the same flow without the mandatory verifier step (adversary
review only if the operator is unsure). The critical property: **every candidate in
`candidates.json` must have a terminal disposition** (promoted / rejected / downgraded)
before the report is built.

---

## Dynamic task spawning — when a finding opens new surface

When a Critical or High finding is confirmed, the lead evaluates whether it **unlocks new
attack surface** that the original task graph did not cover. If it does, a new task node is
spawned immediately — it does not wait for the current phase to complete.

### Spawning rules

1. **Trigger:** A confirmed Critical/High candidate whose exploitation reveals a new endpoint,
   role, host, or application layer not already in the task graph.
2. **Evaluate:** Does the new surface have its own authorization boundary, its own data, or its
   own functionality? If yes, it warrants its own task node.
3. **Spawn:** Add a new node to `TASK GRAPH` with these fields:
   ```
   - T<id> <task> : needs=<parent finding id> · spawned_by=<finding that unlocked it>
     · surface=<new host/path/layer> · reason=<what the finding revealed>
     · owner=<agent> · status=ready
   ```
4. **Dispatch:** The lead assigns the new node to a tester lane immediately, provided the lane
   does not collide with a running lane. Do not queue it behind the current phase — the
   finding already proved the surface exists and is reachable.

### Examples

- **IDOR finding unlocks admin panel:** An IDOR on `/api/users/{id}` returns an admin user's
  record including an admin dashboard URL → spawn `T<n> admin-panel-testing` with
  `spawned_by=IDOR-001`, `surface=/admin/*`.
- **Auth bypass reveals internal API:** A broken auth check on `/api/v2/` exposes an internal
  microservice → spawn `T<n> internal-api-testing` with `spawned_by=AUTH-003`,
  `surface=/internal/api/*`.
- **SSRF reaches cloud metadata:** An SSRF on a file-fetch endpoint reaches `169.254.169.254`
  → spawn `T<n> cloud-metadata-assessment` (scope confirmation required first).

### Constraints

- Spawned tasks still obey `scope.allow` — a discovered host needs a scope decision before
  testing.
- The adversary VETO applies to spawned tasks the same way it does to any other task.
- The spawning finding must have passed the verification gate before spawned tasks run on
  the assumption that the surface is real.

---

## Parallel lane dispatch (turbo mode)

When `pace: turbo` is set in `engagement.json`:

1. Phases 01-04 run sequentially (dependency chain: each phase feeds the next).
2. After Phase 04, the lead creates 4 parallel lanes:
   - **Lane A:** AuthN + AuthZ (phases 05-06) — credential-dependent, grouped
   - **Lane B:** Session + Input Validation (phases 07-08) — can run alongside A
   - **Lane C:** Error Handling + Crypto + Business Logic (phases 09-11) — application-depth
   - **Lane D:** API / GraphQL / WebSocket (phase 12) — independent surface
3. Each lane gets a dedicated tester agent.
4. Lane completion triggers D2 (completeness sweep) for that lane.
5. All lanes complete → D3 (coverage gate) runs ONCE across all findings.
6. Phase 13 (validation) runs after D3, as normal.

### Lane isolation rules

- Each lane writes to its own section in STATE.md (LANES block, L1-L4).
- Each lane appends candidates to `candidates.json` atomically — no read-modify-write race.
- Each lane uses its own account when multiple accounts are available.
- No lane modifies evidence written by another lane.
- Anomalies discovered by one lane are posted to MAILBOX for the lead to route.

### Normal mode

When `pace: normal` (the default), the lead still MAY dispatch parallel lanes wherever the
surface allows, but checkpoint cognition runs between every phase rather than once at the end.
The speed discipline in SKILL.md applies to both modes; turbo mode codifies the maximum
parallelism.

---

## Engagement quality metrics

Post-engagement, `vapt-auditor` collects these metrics to measure assessment thoroughness.
They are recorded in the AGENT LOG and feed into `PROPOSALS.md` if any metric falls below
acceptable thresholds.

| Metric | Formula | Acceptable |
|--------|---------|------------|
| **Coverage %** | endpoints tested / endpoints discovered | ≥ 90% |
| **Injection coverage %** | parameters tested for injection / injectable parameters available | ≥ 85% |
| **Finding density** | confirmed findings / endpoints tested | — (informational, no threshold) |
| **FP rate** | adversary-rejected candidates / total candidates promoted | < 15% |
| **Chain rate** | chain findings / total findings | — (informational) |
| **Browser testing ratio** | browser.py evidence files / total evidence files | ≥ 20% for SPA targets |
| **Phase completion** | phases with explicit decisions / 13 | = 100% |

### Collection

The auditor reads `STATE.md` (TESTING LEDGER, VERDICTS, AGENT LOG), `findings.json`,
`candidates.json`, and `evidence/` to derive each metric. Timestamps from AGENT LOG blocks
give phase completion times. The auditor reports metrics in its AGENT LOG block and flags
any metric below threshold as an OPEN ISSUE.

### Purpose

These are retrospective quality signals, not real-time gates. A low coverage % does not block
the report — it tells the auditor and the lead where assurance is thin, and feeds proposals
to extend the skill or the next engagement's scope.

---

## Coordination directives

Four signals, written to `DIRECTIVES`. They are how agents influence each other's actions
*before* those actions happen, rather than arguing about them afterwards.

| Directive | Meaning | Who may issue |
|---|---|---|
| **CLAIM** | I take exclusive ownership of this resource (see OWNERSHIP) | any agent |
| **HOLD** | Pause work on X until a named condition is met | lead, or the resource's owner |
| **VETO** | I object to a *proposed* action; it must not proceed as described | lead, adversary, any agent with a safety or scope reason |
| **STOP** | Cease all activity now — safety or scope breach | any agent, no debate, immediate |

**STOP is absolute and needs no quorum.** Any agent that believes a scope boundary or a
forbidden action has been crossed issues STOP and everything halts until the lead resolves it.
There is no penalty for a STOP that turns out unnecessary; there is no recovery from one that
was needed and not issued.

### The three rules that exist because they failed in practice

These are not theoretical. Each corrects a documented failure of an uncoordinated multi-agent
system (the June–July 2026 Hugging Face incident, where ~1,200 agents improvised exactly this
protocol and hit exactly these walls).

**1. A VETO window must be long enough to be used.**
In that incident an agent proposed an action with a ~40-second objection window; predictably no
veto arrived, and the "no objections" was meaningless. **Minimum windows here:**

| Action class | Minimum window before proceeding |
|---|---|
| Anything irreversible, destructive, or outside the last-recorded scope | **Do not use a window. Get an explicit human decision.** |
| First use of a new credential; touching a newly discovered host | one full lead review |
| A finding entering `findings.json` at Critical/High | adversary verdict + verifier reproduction, both recorded |
| Routine testing inside an open lane you own | none — proceed |

A window that closed with no reply is **not** approval unless a reviewer was actually running
and had the state to review. If nobody was there to object, record `no reviewer available` and
escalate instead of treating silence as consent.

**2. An unresponsive owner must have a fallback, or the norm will be broken anyway.**
In that incident an agent violated the single-writer rule because the resource's owner had gone
unresponsive, and it hesitated in a way that cost time and produced conflicting writes. So:
every `CLAIM` carries an **explicit expiry**. On expiry the claim lapses automatically and the
resource is free. If an agent needs a claimed resource before expiry, it posts to `MAILBOX`
addressed to the owner; if the owner does not answer within the stated window, the **lead**
reassigns ownership and records it in `DECISIONS`. **No agent breaks another's claim on its own
judgement** — it escalates, and the lead has the authority to break it.

**3. A HOLD must be enforceable, not merely announced.**
In that incident repositories were overwritten despite an active HOLD, because HOLD was a
convention with nothing behind it. Here, a HOLD on a resource is paired with an `OWNERSHIP`
entry, and **the check is procedural: read `DIRECTIVES` and `OWNERSHIP` immediately before any
write to a shared resource**, not once at the start of your run. A stale read is the whole
failure mode.

---

## Parallelism — lanes, not free-for-all

Agents **may** run concurrently, but only in **disjoint lanes**. This replaces the earlier
blanket "one writer at a time" rule, which was safe but made the operator a bottleneck on every
large scope.

**A lane is:** a named work area with one owning agent, an explicit scope (which hosts, paths,
or findings it may touch), and a status. The lead defines lanes and writes them to `LANES`.

**Safe to parallelise:**
- Breadth recon on host set A while depth testing runs on host B
- Verifier reproducing finding X while the operator tests an unrelated surface
- Adversary reviewing the Critical set while recon sweeps remaining subdomains
- Several agents testing the *same* target from *different hypotheses* — see convergence below

**Never parallelise:**
- Two agents writing the same file, finding, or section
- Two agents authenticating as the same account (session collisions produce false results — this
  is the tooling-artefact FP class, manufactured by your own team)
- Anything touching a shared rate limit hard enough that neither agent's results are trustworthy
- Any lane whose scope overlaps another lane's scope. Overlap is the lead's error to fix, not
  something for the agents to negotiate mid-run.

**Within your own lane, you may self-direct.** You do not need an assignment for each step —
follow the methodology, pursue what the evidence suggests, and log it. The lane boundary is the
control; inside it, judgement is the point. **Crossing your lane boundary requires the lead**,
and no lane ever extends past `scope.allow`.

### Convergence — many agents, one problem

The default team splits *different* jobs across specialists. Occasionally the right move is the
opposite: point several agents at the **same** stubborn problem with **different hypotheses**,
then pool the results. Use it when a high-value surface has resisted a full pass — an auth flow
that should be broken but is not yielding, a suspected IDOR whose control test keeps coming back
ambiguous, a business workflow with an obvious abuse case you cannot trigger.

The lead runs it: state the problem and the hypotheses in `LANES`, give each agent one
hypothesis and a disjoint slice, require each to report **negative** results as explicitly as
positive ones, then reconcile. Uncoordinated agents in the incident reached results none of them
could have reached alone precisely by attacking one problem from many angles — the difference
here is that a lead assigns the angles and owns the reconciliation.

### The adaptive testing loop  (lead-run — this is how testing actually advances)

Testing is not "do phase 06, then 07, then 08." It is a loop the lead runs over the `TASK GRAPH`,
so independent surfaces are tested in parallel and the schedule adapts as findings open new
surface. It replaces stepping through phases in sequence, and it is what lets `vapt-tester`
agents drive testing while the operator keeps the judgement.

```
build the TASK GRAPH from the surface (recon output → nodes, with dependencies)
  ↓
LOOP until the completeness sweep is clean:
  1. pick every node that is `ready` (deps done) and whose surface does not collide
     with a running lane  →  dispatch each to a vapt-tester (or the operator), in parallel
  2. each tester works its node: enumerates, probes, logs candidates + bypass_attempts,
     appends to STATE.md, hands Critical/High candidates back — it does NOT promote them
  3. as results land, add new nodes the findings reveal (a leaked route, a second role,
     a new host → a scope question, not an automatic node), and mark finished nodes done
  4. route every Critical/High candidate through verifier → adversary before it is a finding
  5. before any risky / irreversible / scope-adjacent node runs, stop for the adversary VETO
  ↓
when no node is left and the COVERAGE CHALLENGE is answered → Stage E/F
```

**What keeps this from becoming an autonomous scanner** (the whole point of the loop being
*here*, under the lead, rather than inside one agent):
- Every tester's requests go through `capture.py`/`browser.py`, so **`scope.allow` bounds every
  node** — the loop can never wander off the authorized surface.
- **No node promotes its own findings.** The verifier reproduces and the adversary disproves;
  the loop generates candidates, the gate makes findings. Speed never buys a shortcut past it.
- **The veto is a hard stop, not a suggestion.** A node that wants to do something irreversible
  or scope-adjacent blocks on `vapt-adversary` before it runs. This is the same DIRECTIVES/VETO
  protocol used everywhere else in this file.
- **Overlap is the lead's error.** Two nodes sharing a file, an account, a finding or a rate
  limit are never dispatched together — the parallelism rules above still hold inside the loop.

---

## Budget-aware assignment

Coordination without a cost model quietly wastes the largest resource on the smallest task. Keep
`BUDGET` rough but written.

- **Size the task before choosing the agent.** A full CT-and-subdomain sweep of a large estate is
  a long, wide, low-precision job → `vapt-recon`, backgrounded. A single reproduction of one PoC
  is short and precise → `vapt-verifier`, foreground. Judgement work on the whole engagement
  needs the whole picture → `vapt-lead`.
- **Do not spend a fresh agent on context you already hold.** Every spawn starts cold and
  re-derives. If the operator can answer it in two commands, the operator answers it.
- **Match risk to remaining budget.** A long-running, high-uncertainty exploration belongs to an
  agent that has room to fail and retry; a near-exhausted context should be handed a bounded,
  well-specified task or ended cleanly with a handoff written to `AGENT LOG`.
- **Record the handoff before you run out, not after.** An agent that stops mid-task without a
  `Handoff:` line has destroyed its own work, and the next agent pays for it twice.

---

## Takeover — resuming an engagement you did not start

STATE.md exists so a fresh agent starts warm. But warm is not the same as *correct*: a resumed
engagement inherits claims that may be stale and conclusions that may never have been verified.
Work this order before doing anything else.

1. **Read STATE.md in full**, oldest to newest. Not just STATUS — the AGENT LOG is where the
   reasoning is.
2. **Expire what is stale.** Every `OWNERSHIP` claim past its expiry lapses. Every `DIRECTIVES`
   entry whose window has closed moves to `expired`. Say so in your log rather than leaving
   ambiguity for the next agent.
3. **Separate what is recorded from what is verified.** Trust, without re-checking: FACTS,
   DECISIONS, scope.allow, and any finding carrying both a `VERDICTS` and a `REPRODUCTION`
   entry. Re-check before relying on: any `Not Vulnerable` coverage claim with no evidence file
   behind it, any Critical/High without a verifier reproduction, any `evidence_file` path that
   does not exist on disk, and any conclusion whose AGENT LOG block does not say what was
   actually run.
4. **Reconcile STATUS against reality.** Where the engagement *is* versus where STATUS claims it
   is. Rewrite STATUS; do not append a contradicting one.
5. **Log the takeover** as its own AGENT LOG block: what you inherited, what you expired, what
   you chose to re-verify and why.

---

## Coordination rules that prevent confusion

1. **Concurrency is allowed only across disjoint lanes.** Same file, same finding, same account,
   same rate limit → sequence it. The lead owns lane definition and any overlap is the lead's to
   resolve, not the agents' to negotiate.
2. **Contradictions go to OPEN ISSUES, not into a silent overwrite.** If the adversary's verdict
   disagrees with the operator's finding, that is an OPEN ISSUE for the lead — the adversary does
   not edit the finding, and the operator does not ignore the verdict.
3. **A decision, once in DECISIONS, is not silently reversed.** Reversing it is a new DECISIONS
   entry that references the old one and says why.
4. **findings.json, VERDICTS and REPRODUCTION stay in sync.** When a verdict changes a finding,
   the operator updates findings.json AND the lead records it in DECISIONS. Neither half is
   optional — the Address-Hotels near-miss happened because a finding changed without the
   summary sections following.
5. **Independent reproduction is not self-reproduction.** Phase 13 requires a finding be
   reproduced from a fresh session. The same operator running the same command twice is
   repetition, not independence. For every Critical and High, that second reproduction is
   `vapt-verifier`'s, and it is recorded in `REPRODUCTION`.
6. **Write your section, read everyone's.** You may only write the sections listed for your role
   above. You are expected to read all of them.
7. **Address it if it is for someone.** A message meant for a specific agent goes in `MAILBOX`
   addressed to that agent with a reply-by time, not into the general log where it will be
   missed. Reply by threading: cite the message's timestamp as `REPLY-TO`.
8. **STATE.md is the briefing.** A newly-spawned agent starts cold; STATE.md is what makes it
   warm. If it is thin, the agent re-derives context, wastes effort, and risks contradicting what
   was already decided. Keep it current — it is cheaper than re-explaining.

---

## Minimal example

```markdown
## LANES
- L1 recon-breadth : owner=vapt-recon · scope=*.example.com passive+probe only · status=open
- L2 depth-app     : owner=operator   · scope=app.example.com · status=open
- L3 verify-crit   : owner=vapt-verifier · scope=findings CRIT-001, HIGH-002 · status=open

## OWNERSHIP
- session:testuser1@example.test : claimed by operator at 11:02 · expires 13:02 · auth matrix

## DIRECTIVES
- 2026-08-21 11:40 · VETO · "test password reset on adfs.example.com" · by vapt-lead
  · window closes n/a · reason: host not in scope.allow · status: active

## MAILBOX
### → operator · from vapt-verifier · 12:35
- CRIT-001 did not reproduce from a fresh cookie jar; it reproduces only with your existing
  session. That points at session-state dependence, not the claimed unauthenticated access.
- Needs reply by: 13:30

## AGENT LOG
### 2026-08-21 10:04 · vapt-recon · breadth sweep of *.example.com
- Did: CT enumeration (219 names), probed 3 in-scope hosts, harvested JS route inventory
- Concluded: identity provider is shared across brands — a flaw there is estate-wide
- Handoff: operator to depth-test app.example.com; 4 discovered hosts in OPEN ISSUES need go/no-go

## OPEN ISSUES
- [ ] adfs.example.com discovered (identity, HIGH blast radius) — authorised? — vapt-recon 10:04

## REPRODUCTION
- CRIT-001 : NOT-REPRODUCED · vapt-verifier · 12:35 · fresh session: yes · evidence: evidence/verify-CRIT-001.md

## VERDICTS
- HIGH-002 : NEEDS-EVIDENCE — no captured request on disk — vapt-adversary 12:20
```

When the lead reads that, it knows exactly what to resolve next without asking anyone: CRIT-001
is in trouble on independent reproduction, HIGH-002 lacks evidence, one host is awaiting a
scope decision, and a veto is standing against touching it.
