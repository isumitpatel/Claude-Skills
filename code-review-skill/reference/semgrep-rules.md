# Semgrep Rules (All Languages) — Reference Knowledge Base

Static-analysis rules from the [Semgrep Community rules registry](https://github.com/semgrep/semgrep-rules),
bundled with this skill under `assets/semgrep-rules/`. **2,000+ rules across 25+ languages and
frameworks.**

These are used **as a reference knowledge base, not by running the Semgrep tool.** During review,
read/grep the relevant rule YAML to learn the concrete dangerous patterns and their fixes, then
check the diff against them by hand. (You do **not** need the `semgrep` CLI installed.)

Pairs with the [Security Review Guide](security-review-guide.md), the [Security Taint Rules
(Java/.NET)](security-taint-rules.md), and the per-language guides.

> **License:** the bundled rules are under the **Semgrep Rules License v1.0**
> (`assets/semgrep-rules/LICENSE`). Fine for local/internal review reference.

## How to use during review

For the language under review, treat the matching rule directory as a checklist of known issues:

1. **Find relevant rules** for the concern you're reviewing.
   ```bash
   # security rules for the language being reviewed
   ls assets/semgrep-rules/python/**/security/ 2>/dev/null

   # rules about a specific concern (SSRF, deserialization, SQLi, XSS, ...)
   grep -rl "ssrf\|deserial\|sql-injection\|xss" assets/semgrep-rules/java/
   ```
2. **Read the rule** to learn the exact pattern + remediation it encodes.
   ```bash
   sed -n '1,40p' assets/semgrep-rules/java/lang/security/audit/sqli/jdbc-sqli.yaml
   ```
3. **Check the diff by hand** for that pattern. If the changed code matches a rule's `pattern`,
   raise it as a finding — quoting the rule's `message` (the fix) and `metadata` (CWE/OWASP).

Use it to **broaden coverage** beyond the per-language guide: when you're unsure what to look for
in, say, a Ruby or Terraform change, the bundled rules are the catalogue of what commonly goes wrong.

## Coverage map (bundled rule counts)

| Language / Framework | Rules | Path |
|----------------------|-------|------|
| Terraform / HCL | ~364 | `assets/semgrep-rules/terraform/` |
| Python | ~337 | `assets/semgrep-rules/python/` |
| Generic (language-agnostic) | ~257 | `assets/semgrep-rules/generic/` |
| YAML / configs | ~185 | `assets/semgrep-rules/yaml/` |
| JavaScript | ~173 | `assets/semgrep-rules/javascript/` |
| Java | ~126 | `assets/semgrep-rules/java/` |
| AI / LLM frameworks | ~126 | `assets/semgrep-rules/ai/` |
| Ruby | ~95 | `assets/semgrep-rules/ruby/` |
| Go | ~78 | `assets/semgrep-rules/go/` |
| PHP | ~64 | `assets/semgrep-rules/php/` |
| C# | ~52 | `assets/semgrep-rules/csharp/` |
| Solidity | ~50 | `assets/semgrep-rules/solidity/` |
| Dockerfile | ~37 | `assets/semgrep-rules/dockerfile/` |
| TypeScript | ~30 | `assets/semgrep-rules/typescript/` |
| Scala | ~27 | `assets/semgrep-rules/scala/` |
| OCaml | ~24 | `assets/semgrep-rules/ocaml/` |
| Apex (Salesforce) | ~18 | `assets/semgrep-rules/apex/` |
| Package managers (lockfiles) | ~16 | `assets/semgrep-rules/package_managers/` |
| C | ~16 | `assets/semgrep-rules/c/` |
| Kotlin | ~14 | `assets/semgrep-rules/kotlin/` |
| Rust | ~10 | `assets/semgrep-rules/rust/` |
| Elixir | ~7 | `assets/semgrep-rules/elixir/` |
| HTML | ~6 | `assets/semgrep-rules/html/` |
| Bash | ~6 | `assets/semgrep-rules/bash/` |
| Clojure | ~5 | `assets/semgrep-rules/clojure/` |
| Swift | ~4 | `assets/semgrep-rules/swift/` |
| JSON | ~4 | `assets/semgrep-rules/json/` |

Plus cross-cutting packs: `problem-based-packs/` (curated security packs like insecure-transport,
command-injection, XSS) and `trusted_python/`. Within each language, rules are grouped under
`security/` (audit + vuln), `correctness/`, `best-practice/`, `performance/`, and `maintainability/`.

## Anatomy of a Semgrep rule (so you can read one)

```yaml
rules:
  - id: jdbc-sqli                       # the rule id to cite on a finding
    languages: [java]
    severity: ERROR                     # ERROR / WARNING / INFO
    message: >                          # what to tell the author (and the fix)
      Detected a formatted string in a SQL statement... use a prepared statement.
    metadata:
      cwe: ["CWE-89: SQL Injection"]
      owasp: ["A03:2021 - Injection"]
      category: security
    patterns:                           # the code shape to look for
      - pattern: $STMT.executeQuery("..." + $X)
```

Key fields to read: **`pattern`/`patterns`** (the code shape to look for in the diff),
**`message`** (the finding + remediation), **`severity`**, and
**`metadata.cwe`/`owasp`/`category`** (to group and prioritize the finding).

## Mapping Semgrep severity → this skill's labels

| Semgrep `severity` + category | Skill label |
|-------------------------------|-------------|
| `ERROR` in a `security/` rule (injection, RCE, auth bypass, secrets) | 🔴 `[blocking]` |
| `WARNING` security / hardening / `audit` rules | 🟡 `[important]` |
| `correctness` / `best-practice` / `performance` | 🟡 `[important]` or 🟢 `[nit]` (judge impact) |
| `maintainability` / style | 🟢 `[nit]` |

Always confirm a finding is real before reporting it (a rule pattern can over-match) — state the
**rule id it came from, the file:line, and the fix**, and de-duplicate against what the language
guide already flagged.

## Updating the bundled rules

The bundle is a shallow snapshot. To refresh:

```bash
cd assets/semgrep-rules && git pull --depth 1
```
