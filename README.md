# Claude-Skills

A personal collection of custom [Claude Code](https://claude.com/claude-code) skills.

Each top-level folder is a self-contained skill. Its `SKILL.md` holds the instructions and
`description`/`trigger` frontmatter that Claude Code uses to decide when to load it.

## Skills

| Skill | What it does |
|-------|--------------|
| [`webapp-vapt`](./webapp-vapt) | Senior-level web application VAPT / penetration test of any domain, URL, or API — OWASP WSTG + a 13-phase framework, a mandatory exploit-verification gate (only reproducible, exploitable findings reach the report), and a publication-grade HTML deliverable. |
| [`android-reverse-engineering`](./android-reverse-engineering) | Decompile Android APK / XAPK / JAR / AAR with jadx and Fernflower/Vineflower, auto-decompile React Native Hermes bundles, extract HTTP API endpoints (Retrofit, OkHttp, Volley), and trace call flows from UI to the network layer. |
| [`ios-reverse-engineering`](./ios-reverse-engineering) | Extract and analyze iOS IPA / `.app` / Mach-O / `.dylib` / `.framework` with ipsw, rabin2 (radare2), plistlib, and Ghidra headless on Windows — API extraction, call-flow tracing, security-pattern audit, secret scanning, SDK fingerprinting, and protection detection. |
| [`code-review-skill`](./code-review-skill) | Comprehensive, multi-language code-review guidance (React 19, Vue 3, Angular 17+, Svelte 5, Rust, TypeScript, Java, PHP, Python, Django, Go, C#/.NET, Kotlin, Swift, NestJS, C/C++, …) with a bundled set of semgrep rules. |
| [`android-reverse-engineering-skill`](./android-reverse-engineering-skill) | Claude Code plugin/marketplace packaging of the Android reverse-engineering skill (by Simone Avogadro) — install it as a plugin rather than dropping the bare skill folder in place. |

## Install

Clone the repo and copy the skill(s) you want into your Claude Code skills directory:

```bash
git clone https://github.com/isumitpatel/Claude-Skills.git
cp -r Claude-Skills/webapp-vapt ~/.claude/skills/
```

Claude Code picks up any skill under `~/.claude/skills/<name>/SKILL.md` automatically.
Several of these skills also run as Claude Code plugins — see each skill's own docs for
plugin-root (`${CLAUDE_PLUGIN_ROOT}`) paths.

## ⚠️ Authorized use only

`webapp-vapt`, `android-reverse-engineering`, and `ios-reverse-engineering` are offensive /
reverse-engineering security tools. Use them only against applications, domains, and binaries
you own or are **explicitly authorized** to test.
