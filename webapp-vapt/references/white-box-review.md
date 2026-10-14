# White-box branch — testing with the source in hand

Fire this branch **whenever the client provides source code, a repository, or a container
image** — as an addition to the black-box work, never a replacement for it. Black-box proves a
bug is reachable and exploitable from outside; white-box tells you *where to aim* and finds the
multi-step chains a black-box tester would need luck to stumble on. The strongest engagements
run both and let each correct the other: the source names a sink, the running app confirms it
fires.

This is an **AI-native** branch. There is no bundled SAST binary to run. You read the code the
way a senior reviewer does — following data, not grepping for banned functions — and every
suspicion you raise is then **confirmed against the running target** through the normal tools
(`capture.py`, `browser.py`) and logged as a candidate through the normal gate. A source finding
that cannot be reached or fired on the live target is a *code-quality note*, not a vulnerability;
say which one it is.

## The rule that makes this worth doing: trace, do not pattern-match

A grep for `eval(` or `os.system(` finds strings. It does not find vulnerabilities, because it
cannot tell attacker-controlled input from a constant. The technique that finds real,
remotely-exploitable bugs — the one Vulnhuntr demonstrated — is **taint-tracing the whole chain
from a remote entry point to a dangerous sink, across files**:

1. **Enumerate the sources** — every place remote input enters: route/controller handlers,
   request params/body/headers/cookies, uploaded file names and contents, webhook and queue
   payloads, values read back out of a database that a user earlier wrote (second-order).
2. **Enumerate the sinks** — every place input becomes dangerous: SQL/ORM raw queries, command
   execution, file path construction, `innerHTML`/template rendering, deserialization,
   redirect/`Location`, SSRF-capable fetchers, `eval`/dynamic import, auth/authorization
   decisions.
3. **Reconstruct the path between them.** Follow the tainted value through function calls, across
   files, through the framework's middleware, into helpers. Recursively pull in each definition
   you need until the entry-to-sink chain is complete or you can prove it is broken by a
   sanitiser, a parametrised query, an encoder, or an access-control check that actually runs.
4. **Judge the sanitiser, do not assume it.** A call named `sanitize()` or `escape()` proves
   nothing until you read it. Ask what it does (block/strip/escape/replace), what it matches,
   and — the decisive question — *where it decodes relative to where it inspects*. Most real
   bypasses are that parser differential. See `bypass-techniques.md`.
5. **Confirm on the running target.** Turn the chain into a request and fire it through
   `capture.py`/`browser.py`. Reproducible on the live app → candidate for the gate. Reachable
   in theory but blocked in practice → record why, and whether the block is the application or an
   edge control.

## Classes this branch is uniquely good at

- **Multi-step / second-order chains** — input stored in step 1, rendered or executed in step 3,
  through code the black-box tester never sees connected. This is the class black-box misses.
- **IDOR / broken object authorization** — the source shows exactly which handlers check
  ownership and which trust the ID. Read the authorization middleware and find the routes that
  skip it.
- **Mass assignment** — the model's bindable fields vs the fields the form exposes.
- **SSRF and deserialization** — the fetcher/deserializer and whether the caller controls it.
- **Secrets and logic in code** — hardcoded credentials, keys, internal hosts, and
  security-relevant rules sitting in the source or in a system prompt (see `standards-mapping.md`
  LLM07). Anything security-relevant *in* the source is a finding regardless of exploitability.

## What this branch does NOT change

- **Scope and authorization are unchanged.** Reading source does not authorize touching a host;
  every live confirmation still goes through `scope.allow`.
- **The gate is unchanged.** A source-derived candidate still needs the verifier and the
  adversary before it is a finding. "The code clearly does X" is a hypothesis, not a proof.
- **Non-destructive is unchanged.** Confirm reachability with a benign probe; do not exploit
  destructively just because the source says you could.

## Reporting

State for every white-box finding: the source location (file:line), the traced chain
(source → sink, naming the intermediate hops), and the **live confirmation** (the evidence file
from the running target). If a chain is real in code but unreachable/blocked live, report it at
the reduced severity that reflects the missing reachability, and say what blocks it. Map to the
same OWASP/WSTG/ASVS taxonomy as any other finding — the source is how you found it, not a
separate category.

See also: `methodology.md` (the phase whose class you are tracing), `bypass-techniques.md`
(judging a sanitiser), `validation-protocol.md` (the gate every candidate clears).
