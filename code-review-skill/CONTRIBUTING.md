# Contributing to AI Code Review Guide

Thank you for your interest in contributing! This document provides guidelines for contributing to this Claude Code Skill project.

## Claude Code Skill Development Standards

This project is a Claude Code Skill; contributors should follow the standards below.

### Directory structure

```
code-review-skill/
├── SKILL.md                    # Required: main file (always loaded)
├── README.md
├── CONTRIBUTING.md
├── LICENSE
├── reference/                  # On-demand language/framework guides
│   ├── react.md                # React 19 / Next.js / TanStack Query v5
│   ├── vue.md                  # Vue 3.5 Composition API
│   ├── angular.md              # Angular 17+, Signals, Standalone, RxJS
│   ├── svelte.md               # Svelte 5 / SvelteKit, runes, SSR boundary
│   ├── rust.md                 # Ownership, async, unsafe, cancellation
│   ├── typescript.md           # Type safety, generics, strict mode
│   ├── nestjs.md               # NestJS DI, modules, Guards/Pipes, DTOs
│   ├── python.md               # Type hints, async, testing
│   ├── django.md               # Django / DRF, N+1, serializers, async views
│   ├── fastapi.md              # FastAPI, Depends, Pydantic v2, async
│   ├── java.md                 # Java 17/21, Spring Boot 3, virtual threads
│   ├── kotlin.md               # Kotlin / Android, coroutines, Flow, Compose
│   ├── go.md                   # Error handling, goroutines, context
│   ├── csharp.md               # C# / .NET 8, async, EF Core, ASP.NET Core
│   ├── php.md                  # PHP 8.x, types, PDO, security, Composer
│   ├── c.md                    # Memory safety, UB, error handling
│   ├── cpp.md                  # RAII, move semantics, exception safety
│   ├── qt.md                   # Object model, signals/slots, GUI perf
│   ├── css-less-sass.md        # Variables, responsive, performance
│   ├── architecture-review-guide.md  # SOLID, anti-patterns, coupling
│   ├── performance-review-guide.md   # Web Vitals, N+1, complexity
│   ├── security-review-guide.md      # OWASP Top 10, JWT, validation
│   ├── security-taint-rules.md       # Java/.NET Source->Sink->Sanitizer taint rules
│   ├── common-bugs-checklist.md      # Quick-reference bug patterns
│   ├── code-quality-universal.md      # Language-agnostic quality anti-patterns
│   └── code-review-best-practices.md # Communication & process
├── assets/                     # Templates and quick reference
│   ├── review-checklist.md
│   ├── pr-review-template.md
│   └── taint-rules/            # Raw SAST rule files (Java + .NET)
└── scripts/
    └── pr-analyzer.py          # PR complexity analyzer
```

### Frontmatter standards

SKILL.md must contain YAML frontmatter:

```yaml
---
name: skill-name
description: |
  Functional description. Trigger conditions.
  Use when [specific use case].
allowed-tools: ["Read", "Grep", "Glob"]  # optional: restrict tool access
---
```

#### Required fields

| Field | Description | Constraints |
|------|------|------|
| `name` | Skill identifier | lowercase letters, digits, hyphens; max 64 chars |
| `description` | Functionality and activation conditions | max 1024 chars; must contain "Use when" |

#### Optional fields

| Field | Description | Example |
|------|------|------|
| `allowed-tools` | Restrict tool access | `["Read", "Grep", "Glob"]` |

### Naming conventions

**Skill name rules:**
- Use only lowercase letters, digits, and hyphens (kebab-case)
- Max 64 characters
- Avoid underscores or uppercase letters

```
✅ Correct: code-review-skill, typescript-advanced-types
❌ Wrong:   CodeReview, code_review, TYPESCRIPT
```

**File naming rules:**
- reference files use lowercase: `react.md`, `vue.md`
- multi-word files use hyphens: `common-bugs-checklist.md`

### Description guidelines

The description must contain two parts:

1. **Functional statement**: specifically what the Skill can do
2. **Trigger condition**: starts with "Use when", describing when to activate

```yaml
# ✅ Correct example
description: |
  Provides comprehensive code review guidance for React 19, Vue 3, Rust,
  TypeScript, Java, Python, and C/C++.
  Helps catch bugs, improve code quality, and give constructive feedback.
  Use when reviewing pull requests, conducting PR reviews, establishing
  review standards, or mentoring developers through code reviews.

# ❌ Wrong example (too vague, missing the trigger condition)
description: |
  Helps with code review.
```

### Progressive Disclosure

Claude loads supporting files only when needed, not all at once.

#### File-responsibility split

| File | Load timing | Content |
|------|----------|------|
| `SKILL.md` | Always loaded | Core principles, quick index, when to use |
| `reference/*.md` | On demand | Detailed language/framework guides |
| `assets/*.md` | When explicitly needed | Templates, checklists |
| `scripts/*.py` | When explicitly directed | Tool scripts |

#### Content-organization principles

**SKILL.md** (within ~200 lines):
- Brief: 2-3 sentences on the purpose
- Core principles and methodology
- Language/framework index table (links to reference/)
- When to use this Skill

**reference/*.md** (detailed content):
- Complete code examples
- All best practices
- Review checklist
- Edge cases and pitfalls

### File reference standards

When referencing other files in SKILL.md:

```markdown
# ✅ Correct: use Markdown link format
| **React** | [React Guide](reference/react.md) | Hooks, React 19, RSC |
| **Vue 3** | [Vue Guide](reference/vue.md) | Composition API |

See the [React Guide](reference/react.md) for the full guide.

# ❌ Wrong: using code-block format
Refer to the `reference/react.md` file.
```

**Path rules:**
- Use relative paths (relative to the Skill directory)
- Use forward slashes `/`, not backslashes
- No `./` prefix needed

### Conventions

**Severity:** review comments use the labeling scheme from "Technique 4" in SKILL.md — three tiers from red to green indicating priority:

- 🔴 `[blocking]` - must be fixed before merge
- 🟡 `[important]` - should be fixed; open to discussion if you disagree
- 🟢 `[nit]` - optional improvement, doesn't block the merge

When adding a reference guide, reuse this labeling; don't invent equivalent names (such as critical/warning/suggestion).

**Language policy:** all guides are written in **English**. When adding or editing content, write in English and keep each file internally consistent.

---

## Types of Contributions

### Adding support for a new language

1. Create a new file in the `reference/` directory (e.g. `go.md`)
2. Follow this structure:

```markdown
# [Language] Code Review Guide

> A short description, one sentence on what's covered.

## Table of Contents
- [Topic 1](#topic-1)
- [Topic 2](#topic-2)
- [Review Checklist](#review-checklist)

---

## Topic 1

### Subtopic

```[language]
// ❌ Bad pattern - explain why it's bad
bad_code_example()

// ✅ Good pattern - explain why it's good
good_code_example()
```

---

## Review Checklist

### Category 1
- [ ] Check item 1
- [ ] Check item 2
```

3. Add a link to the index table in `SKILL.md`
4. Update the statistics in `README.md`

### Adding framework patterns

1. Make sure you reference the official documentation
2. Include version numbers (e.g. "React 19", "Vue 3.5+")
3. Provide runnable code examples
4. Add corresponding checklist items

### Improving existing content

- Fix spelling or grammar errors
- Update outdated patterns (note the version change)
- Add edge-case examples
- Improve the clarity of code examples

---

## Code Example Standards

### Format requirements

```markdown
// ❌ Problem description - explain why this is bad
problematic_code()

// ✅ Recommended approach - explain why this is better
recommended_code()
```

### Quality standards

- Examples should be based on real scenarios, avoid contrived ones
- Show both the problem and the solution
- Keep examples concise and focused
- Include necessary context (import statements, etc.)

---

## Submission Process

### Issue reports

- Use GitHub Issues to report problems or suggestions
- Provide a clear description and examples
- Tag the relevant language/framework

### Pull Request process

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/add-go-support`
3. Make your changes
4. Commit (see the commit format below)
5. Push to your fork: `git push origin feature/add-go-support`
6. Create a Pull Request

### Commit message format

```
type: short description

Detailed explanation (if needed)

- Specific change 1
- Specific change 2
```

**Types:**
- `feat`: new feature or new content
- `fix`: bug fix
- `docs`: documentation-only change
- `refactor`: refactoring (no behavior change)
- `chore`: maintenance work

**Example:**
```
feat: add Go code review guide

- Add reference/go.md
- Cover error handling, concurrency, interface design
- Update the SKILL.md index table
```

---

## Skill Design Principles

### Single responsibility

Each Skill focuses on one core capability. This Skill focuses on **code review** and should not expand into:
- Code generation
- Project initialization
- Deployment configuration

### Version management

- Note the framework/language version in reference files
- When updating, describe the version change in the commit
- Outdated content should be updated rather than deleted (unless fully obsolete)

### Content quality

- Every recommendation should have a basis (official docs, best practices)
- Avoid subjective preferences (such as code style); focus on objective issues
- Prioritize common pitfalls and security issues

---

## FAQ

### Q: How do I test my changes?

Copy the modified Skill to the `~/.claude/skills/` directory, then test it in Claude Code:
```bash
cp -r code-review-skill ~/.claude/skills/code-review-skill
```

### Q: Should I update SKILL.md or a reference file?

- **SKILL.md**: only modify the index table or core principles
- **reference/*.md**: add/update specific language or framework content

### Q: How do I handle outdated content?

1. Note the version change (e.g. "React 18 → React 19")
2. Keep the old-version content (if some users still use it)
3. Update the related items in the checklist

---

## Questions

If you have any questions, feel free to ask in GitHub Issues.
