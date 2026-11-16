# Credential Strategy — what to do with, and without, credentials

The single decision that shapes an entire engagement, and the one most often got wrong.
Roughly 80% of a typical application's attack surface sits behind authentication. How you
handle credentials determines whether you test that surface or leave it dark.

**Read this at Stage A, before testing anything.** Decide the branch, record it in
`scope.limitations`, and let it shape the whole engagement.

---

## The first question is always the same

Whatever you were handed, ask: **what identities can I legitimately obtain, and how many
distinct ones do I need?**

- Horizontal access-control testing needs **two** accounts of the same role.
- Vertical escalation testing needs **two different** privilege levels.
- Almost everything else needs **one**.

If you have fewer than you need, your next job is to acquire more *before* you start testing —
not to shrug and report the gap. Reporting "authorization not tested — one account supplied"
when self-registration was open the whole time is a failure of the assessment, not a
limitation of it.

---

## Auth mechanism discovery — before any authenticated request

Once you have any form of credential (token, session, cookie), your next job is to discover
the exact auth mechanism BEFORE sending test requests. **Do not assume `Authorization: Bearer`.**

**Procedure:**
1. Examine a REAL successful authenticated request from the intercepting proxy (Burp history,
   mitmproxy log, ZAP history). Find one that returned 200 with data.
2. Extract:
   - **Header name** carrying the token — look for anything JWT-shaped or session-shaped.
     Common non-standard names: `Sessionid`, `X-Auth-Token`, `X-Access-Token`, `Token`,
     `Api-Key`, `X-Session`, `Session-Token`, `Auth-Token`.
   - **Header value format** — `Bearer <jwt>`, `Token <jwt>`, bare token, `Basic <b64>`,
     or a completely custom format.
   - **Companion headers** — every non-standard header on the same request. Common:
     CSRF tokens (`X-Security-Csrf-Token`, `X-CSRF-Token`, `X-XSRF-TOKEN`),
     system flags (`Sys`, `X-Ts-Ajax-Request`), request IDs.
   - **Cookies required** — WAF session cookies (F5 `TS*`, Akamai `ak_*`), CSRF cookies,
     application session cookies, tracking cookies (ADRUM, AppDynamics).
3. Record in `engagement.json` under `technology.auth_mechanism`:
   ```json
   {
     "header": "Sessionid",
     "format": "Bearer <JWT>",
     "companions": ["Sys: BROWSER", "X-Ts-Ajax-Request: true", "X-Security-Csrf-Token: <value>"],
     "cookies": ["TS0135a2b5", "TS0135a2b5028"]
   }
   ```
4. Test: send a request with ALL headers → 200. Remove the auth header → 401. This confirms
   the mechanism is correctly identified.

**Gate:** do not send authenticated test requests until this is recorded. Custom auth headers
return 401 identical to expired-token errors, making misdiagnosis invisible.

---

## Branch by what you were given

### No credentials at all

Do **not** jump straight to black-box unauthenticated testing. First spend real effort trying
to *become* authenticated, exactly as an attacker would:

1. **Self-registration** — is signup open? Register two accounts. Grey-box branch unlocked.
2. **Social / OAuth signup** — can you create an account through Google/Apple/Facebook/SSO
   without an invite?
3. **The application's own auth weaknesses as an entry** — if Phase 06 finds an auth bypass or
   a passwordless login (as on the APEX targets), that *is* your credential. Use it to reach
   the authenticated surface, within scope and safely.
4. **Password reset to capture** — can reset take over an existing account (host-header
   poisoning, predictable token, response leaking the token)? If so you have an authenticated
   session — but this touches a real user, so get per-instance approval and disclose it.
5. **Default credentials** — on any admin panel or product identified in Phase 04.
6. **Credentials in the client** — grep the JS bundle and config for hardcoded credentials,
   API keys, or test accounts. (Phase 03 JS harvest.)
7. **Invite / referral abuse** — can an invitation flow be driven to create an account?

Only once you have exhausted these do you commit to **pure black-box**. Then the target surface
is: unauthenticated endpoints, the auth surface itself, guest/anonymous flows, public APIs, JS
mining, OSINT, and the discovery of authenticated endpoints you cannot yet reach (record them
as `Not Accessible — no credentials` so the report shows what was left dark).

#### Test the login form anyway — this is not optional

**No credentials makes the AUTHENTICATED SURFACE unreachable. It does not make the LOGIN FORM
untestable.** The login form is unauthenticated attack surface, and it is the single most
attacked endpoint on any application. Every item below is testable with no account at all, and
each produces either a finding or a reportable positive:

| Test | What a failure looks like |
|---|---|
| **Rate limiting / lockout** | N consecutive failures with no throttle, no lock, no delay |
| **Captcha** | none present, or present but not enforced server-side |
| **Username enumeration** | error text, status, body length or timing differs by account |
| **SQL injection / auth bypass** | payload response differs from a benign control |
| **CSRF on the login POST** | missing or forged token accepted |
| **Default credentials** | any pair accepted |
| **Credential transmitted insecurely** | form posts over HTTP, or cookies lack Secure |
| **Password reset reachable from here** | a reset flow you did not find elsewhere |

**And check whether the site publishes its own usernames.** A missing rate limit is usually
mitigated by the attacker not knowing who to attack. If the login accepts an email address and
the contact, staff or team pages publish addresses on the organisation's domain, that mitigation
is gone — and it is gone because of the site's own content. Grep the crawled pages for
`@<domain>` before you score a rate-limiting finding.

#### Doing this without locking out real staff

Lockout testing is the one place where a careless test causes the outage it is looking for.
The safety boundaries forbid locking out a live account; these are the bounds that let you test
anyway:

- **Rate-limit testing uses a NONEXISTENT address only.** Most frameworks key the throttle on
  (credential, IP), so any lock that occurs lands on an account that does not exist. Never use a
  plausible real username for the volume test.
- **Default-credential testing is bounded per username** — three passwords each is enough to
  cover the obvious pairs and stays under a typical five-attempt threshold. No dictionary, no
  iteration, one pass.
- **Do not run password attempts against addresses you found published on the site.** Those are
  real accounts. Establish the finding from its two halves separately — unlimited attempts,
  demonstrated against an address that cannot exist, and published candidate usernames, read
  from the site's own pages — and say in the finding that you did not combine them.
- **Record a control after the volume test**: fetch the login page again and confirm it still
  answers normally. Without it you cannot distinguish "no throttle" from "the edge silently
  dropped everything".

**Report the result either way.** "Twelve default pairs rejected" and "no throttle across twenty
failures" are both findings-grade outputs. Default credentials appear at item 5 above as a route
to *becoming* authenticated; when that route fails, the attempt is still a test you performed and
it belongs in the report.

**Report honestly.** If you could not obtain an account and registration was closed, state that
the authenticated surface was untested and quantify it: "N authenticated endpoints identified
from the JS bundle, none reachable without credentials."

### One credential set

You can test authentication, session, and *vertical* checks upward, but **horizontal**
access control needs a second same-role identity.

1. Try to obtain a second account yourself (self-registration). If you can, you now have the
   two-account branch — take it.
2. If you genuinely cannot, horizontal authorization is **untested**. Say so explicitly in the
   report — never let a single-account engagement imply that cross-user access was checked and
   found safe. It was not checked.
3. Everything else proceeds normally: the full authenticated surface, session management,
   input validation behind auth, business logic, the API surface with a real session.

### Two or more accounts, same role

The **two-account matrix is mandatory**, not optional. This is the core of access-control
testing and the source of most high-value findings. Skipping it when two accounts were supplied
is the most common way a real IDOR reaches production unreported.

For every object the application exposes:
```
Capture the request as account A (owner).
Replay it as account B (non-owner), changing ONLY the identity.
Replay it with NO session.
Expected: B and anonymous both get 401/403 with no data.
Anything else is a candidate.
```
Run it across every verb (GET/POST/PUT/PATCH/DELETE) and every object identifier location
(path, query, body, header, JWT claim). Test the **write** side too — it is frequently weaker
than the read side.

### Multiple roles (e.g. user + manager + admin)

Two-account matrix **plus** the vertical escalation matrix. For each pair of adjacent
privilege levels, take the lower role's session and attempt every higher-role function:
```
Function          Anon    User    Manager   Admin
View own          401     200     200       200
View any          401     403?    200       200      <- test every cell
Admin function    401     403?    403?      200      <- the 403? cells are the findings
```
The interesting cells are where a lower role reaches a higher-role function. Capture the
privileged request, replay it downward.

### When a supplied credential fails

A credential the client provided that does not authenticate is not a limitation to accept
silently — it is a blocker to resolve during the testing window.

1. **Record the failure verbatim** — exact username, exact error, timestamp.
2. **Attempt all plausible variations** — case, domain prefix (`domain\user` vs `user@domain`),
   URL encoding, with and without the domain context header if multi-tenant.
3. **If still failing, RAISE to the operator/client within the testing window.** A non-working
   credential is not a limitation to record at the end; it is reporting that the engagement's
   inputs are incomplete. Name what depends on it: "the Technician credential does not
   authenticate — vertical privilege escalation (Manager ↔ Technician), role-specific IDOR, and
   cross-role workflow testing are blocked until a working credential is supplied."
4. **If unresolved, record in `scope.limitations`** that the role is UNTESTED and name every
   test class that depends on it. A single-account engagement where two roles were supplied is
   a degraded engagement, not a normal one — the coverage gap goes in the report, not in a
   footnote.

### Admin / privileged credentials

You can review configuration, user management, and the true blast radius — but the safety bar
rises sharply. An admin session makes destructive actions trivial and often irreversible.

- Do not exercise destructive admin functions (delete-all, reset, bulk operations) even to
  "prove" them — describe the capability from the interface and the API surface instead.
- Use the admin view to *understand* the authorization model, then test whether lower roles can
  reach the same functions — that is the finding, not the admin's own legitimate access.
- Treat everything an admin session can reach as in-scope for **reading** only unless the client
  explicitly authorises state changes.

---

## Multi-tenant applications

Orthogonal to role. If the application is multi-tenant, you need two accounts in **different
tenants** as well as two in the same tenant. Cross-tenant isolation is a distinct boundary from
same-tenant horizontal access, and a far more serious finding when it breaks. Ask for a second
tenant explicitly if only one was provided.

---

## Credentials you FIND rather than are given

Passive recon routinely surfaces live secrets: a key in a JS bundle or source map, a token in a
public repository or paste, an `.env` in an exposed directory, a credential in a CI log, a
service account in a mobile app bundle, an API key in a Postman collection or Swagger example.
Treat every one as a candidate finding with a **specific handling procedure** — this is the step
most often improvised, and improvising it is how an engagement crosses a line.

**1. Establish it is real before anything else.** A rotated or fake key is an informational
observation, not a finding. But *validation is itself a request against a live system*, so:

- Validate against the **provider's own identity/introspection endpoint**, never by performing
  a business action. `GET /user`, `/me`, `whoami`, `sts:GetCallerIdentity`, a token
  introspection endpoint, an OAuth `tokeninfo`. One request. Read-only. It answers both "is it
  live" and "what is it".
- If the credential belongs to a **third party** (a cloud provider, a SaaS, a payment gateway)
  rather than the client, you are about to authenticate to infrastructure that is not in your
  authorization. **Do not.** Report the exposure and its inferred scope from the credential's
  own format and surrounding context, and let the client validate it. The SAFETY BOUNDARIES
  rule against touching third-party infrastructure is not suspended because you found a key.

**2. Bound the scope; do not exercise it.** The finding is *"this credential is live and grants
X"*. Determine X from the introspection response, the key's own prefix/format, the documentation
for that provider, and where it was found — not by enumerating what it can reach. Listing
buckets, reading records or calling privileged APIs to "measure impact" is exploitation of data
you were not authorized to touch, and it is not needed: a `GetCallerIdentity` naming a
production role is already a Critical.

**3. Do not use it to extend the engagement.** A found credential does not widen scope. If it
opens a host or system the authorization does not name, that is the *"more estate than the
authorization covers"* situation in `SKILL.md` — present it, get an explicit decision, and keep
testing the authorized target meanwhile.

**4. Handle it as a live secret in your own artefacts.** Store only a fingerprint in
`evidence/` — provider, first/last four characters, where found, validation timestamp, and the
introspection response with identifiers redacted. Never the full secret, in any file that
reaches the report. `validate_findings.py` fails the build on unsanitized secrets; that gate is
there for exactly this.

**5. Tell the client immediately, out of band.** A live production credential is not a report
finding to be delivered in three weeks. Notify during the engagement, record the notification
time in Appendix D, and note in the finding whether it had been revoked by retest.

**Severity.** Score by what the credential *is*, not by how you found it. A live production
credential exposed to unauthenticated parties is Critical almost regardless of the individual
permission set, because exposure duration is usually unbounded and unknowable — say that in the
risk reasoning rather than discounting for "we did not confirm it could do much".

---

## Record the decision

In `scope.limitations`, state in one sentence which branch you took and why, for example:
- "Two same-role member accounts supplied; two-account horizontal matrix executed in full."
- "No credentials supplied and self-registration closed; authenticated surface (N endpoints)
  identified but not reachable, and is recorded as Not Accessible throughout."
- "One account supplied; a second could not be obtained, so horizontal authorization is
  untested and no assurance is offered over cross-user access."

A reader must be able to see, from the report alone, exactly how much of the authenticated
surface the assessment actually reached.
