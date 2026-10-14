---
description: Extract and analyze iOS IPA, .app bundles, Mach-O binaries, .dylib, and .framework files using ipsw, rabin2 (radare2), Python plistlib, and Ghidra headless on Windows. Reverse engineer iOS apps, extract HTTP API endpoints (URLSession, Alamofire, Moya, AFNetworking, GraphQL, WebSocket), trace call flows from ViewControllers to network layer, analyze security patterns (ATS, cert pinning, keychain, jailbreak detection), deep-scan for cloud credentials (Firebase, AWS, GCP, Azure, Stripe), perform binary reversing with radare2/Ghidra scripts, fingerprint embedded third-party SDKs with CVE checking, and detect anti-tampering protections. Use when the user wants to extract, analyze, or reverse engineer iOS packages, find API endpoints, follow call flows, audit app security, scan for leaked secrets, identify SDKs, detect protections, or perform deep binary analysis.
trigger: reverse engineer iOS|extract IPA|analyze iOS|ipsw|class-dump|iOS reverse engineering|find iOS API endpoints|iOS security audit|decompile IPA|Mach-O analysis|swift-dump|iOS app analysis|scan iOS secrets|detect iOS SDKs|iOS protection detection
---

# iOS Reverse Engineering (Windows)

Extract and analyze iOS IPA files, .app bundles, Mach-O binaries, dynamic libraries, and frameworks using **ipsw** (blacktop/ipsw), **rabin2** (radare2), **Python plistlib**, and **Ghidra headless** on Windows. Trace call flows, analyze security patterns, deep-scan for cloud credentials, perform binary reversing, fingerprint SDKs, and detect protections. Works with both Swift and Objective-C applications.

**Plugin-root paths**: every `${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/...` reference below also works when the skill is installed at `~/.claude/skills/ios-reverse-engineering/` (no plugin wrapper). The scripts auto-resolve their own location via `_resolve-root.ps1` (they fall back to `$PSScriptRoot\..`), so they run correctly even if the env var is unset.

All scripts are PowerShell (`.ps1`) and run natively on Windows.

## Prerequisites

This skill requires **Python 3.8+** and **ipsw** to be installed. **radare2** and **Ghidra** are recommended for deeper analysis. Run the dependency checker:

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/check-deps.ps1"
```

If anything is missing:

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/install-dep.ps1" <dep>
```

## Workflow

### Phase 1: Verify and Install Dependencies

**Action**: Run the dependency check script.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/check-deps.ps1"
```

The output contains machine-readable lines:
- `INSTALL_REQUIRED:<dep>` — must be installed before proceeding
- `INSTALL_OPTIONAL:<dep>` — recommended but not blocking

**If required dependencies are missing** (exit code 1), install them:

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/install-dep.ps1" <dep>
```

The install script uses `scoop` → `winget` → `choco` → direct download (in that order). After installation, re-run `check-deps.ps1` to confirm. Do not proceed until all required dependencies are OK.

### Phase 2: Extract and Dump Classes

Use the extraction script to process the target file. Supports IPA, .app, Mach-O, .dylib, and .framework files.

**Action**: Run the extraction script.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/extract-ipa.ps1" [OPTIONS] <file>
```

Options:
- `-Output <dir>` — Custom output directory (default: `<filename>-analysis`)
- `-NoClassDump` — Skip class-dump (faster, metadata-only)
- `-Thin <arch>` — Extract specific architecture from fat binaries (e.g., `arm64`)
- `-SwiftDemangle` — Demangle Swift symbols

The script will:
1. Extract IPA archive (ZIP) using `Expand-Archive`
2. Locate `.app` bundle inside `Payload\`
3. Find main Mach-O binary via `Info.plist` → `CFBundleExecutable`
4. Run `ipsw class-dump` for ObjC headers
5. Run `ipsw swift-dump` for Swift headers
6. Extract `Info.plist` via Python `plistlib` → JSON
7. Extract entitlements via `ipsw macho info --ent`
8. List embedded frameworks
9. Extract string constants via `rabin2 -z`
10. Extract binary metadata via `rabin2 -I/-i/-l/-S/-s/-E`

### Phase 2.5: Decompile Hermes Bundle (React Native)

When the target is a **React Native app built with the Hermes engine**, the app's real logic is compiled to **Hermes bytecode** and ships as `main.jsbundle` inside the `.app` (it may also appear as `*.bundle`/`*.hbc`). The native ObjC/Swift layer is then mostly React Native + library framework code — so the API endpoints, secrets, storage and auth logic live in the JS bundle, **not** in class-dump output.

After Phase 2, `extract-ipa.ps1` automatically scans the extracted app, detects Hermes-encoded files via the 8-byte magic header (`c6 1f bc 03 c1 03 …`), and decompiles them back to JavaScript using **hermes-dec** — the same approach as the Android skill's Hermes phase.

For each Hermes bundle:
- Decompiled JavaScript is written next to the bundle as `<name>.decompiled.js`
- The original is backed up as `<name>.<ext>.orig` (use `-NoBackup` to skip)
- Plain JSC / asset bundles (not Hermes bytecode) are skipped

**To run manually** (e.g. after installing hermes-dec later, or to force re-run):

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/hermes-decompile.ps1" <analysis-dir-or-bundle> [-Force] [-NoBackup]
```

Prerequisites: **Python 3.8+** and **[hermes-dec](https://github.com/P1sec/hermes-dec)**. Set `HERMES_DEC_PATH` to the absolute path of `hbc_decompiler.py`, or install it with `install-dep.ps1 hermes-dec`. The decompiled output is register-based pseudocode (Hermes is a register VM — identifiers like `r0`, `r1` are expected) but is fully greppable and is the right input for the API-extraction (Phase 5) and secret (Phase 7) phases. Quick string/URL mining also works directly on `main.jsbundle` via `strings`/`rabin2 -z`.

### Phase 3: Analyze Structure

Navigate the extracted output to understand the app's architecture.

**Actions**:

1. **Read Info.plist** from `<output>/Info.plist.json`:
   - Bundle identifier (`CFBundleIdentifier`)
   - Minimum iOS version (`MinimumOSVersion`)
   - URL schemes (`CFBundleURLTypes`)
   - ATS settings (`NSAppTransportSecurity`)
   - Background modes (`UIBackgroundModes`)
   - Privacy usage descriptions

2. **Review entitlements** from `<output>/entitlements/`:
   - Keychain access groups, app groups
   - Push notification entitlements
   - Associated domains (universal links)

3. **Survey class-dump output** in `<output>/class-dump/`:
   - Identify ViewControllers — UI entry points
   - Look for `API`, `Network`, `Service`, `Client`, `Manager`, `Repository` classes
   - Identify architecture pattern (MVC, MVVM, VIPER, Coordinator)

4. **List embedded frameworks** in `<output>/frameworks/`:
   - Third-party frameworks (Alamofire, Firebase, etc.)
   - Custom frameworks with networking code

### Phase 4: Trace Call Flows

Follow execution paths from user-facing entry points down to network calls.

1. Start from entry points (main ViewController or AppDelegate)
2. Follow initialization chain (`didFinishLaunchingWithOptions`)
3. Trace user actions: ViewController → ViewModel → Service → API Client → URLSession/Alamofire
4. Map DI and service creation (Swinject, singletons)
5. Handle Swift name mangling using `swift-dump` output

See `${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/references/call-flow-analysis.md` for techniques.

### Phase 5: Extract and Document APIs

**Action**: Run the API search script.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/find-api-calls.ps1" <output>
```

Targeted searches:
```powershell
-URLSession           # URLSession patterns only
-Alamofire            # Alamofire/AFNetworking only
-GraphQL              # GraphQL operations
-WebSocket            # WebSocket connections
-Auth                 # Authentication patterns
-URLs                 # Hardcoded URLs
-SwiftConcurrency     # Combine/async-await
-Security             # Security patterns
-Context 3            # Lines of context
-Report report.md     # Markdown report
-DeDup                # Deduplicate results
```

Document each endpoint:
```markdown
### `METHOD /path`
- **Source**: `MyApp.APIService` (headers.h)
- **Base URL**: `https://api.example.com/v1`
- **Headers**: `Authorization: Bearer <token>`
- **Called from**: `LoginVC → LoginVM → AuthService → APIClient`
```

See `references/api-extraction-patterns.md` for the full template.

### Phase 6: Security Analysis

**Action**: Run security-focused scan.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/find-api-calls.ps1" <output> -Security -Context 3
```

Scan for: ATS exceptions, disabled cert pinning, exposed secrets, jailbreak detection, weak crypto, keychain misuse, debug artifacts, clipboard access.

### Phase 7: Cloud Credential Scan

**Action**: Run the deep secret scanner.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/deep-secret-scan.ps1" <output> -Report secrets-report.md
```

Targeted scans:
```powershell
-Firebase             # Firebase / Google
-AWS                  # AWS
-GCP                  # Google Cloud Platform
-Azure                # Azure
-Payments             # Stripe, PayPal, RevenueCat
-Messaging            # Twilio, SendGrid, Slack, OneSignal
-Analytics            # Sentry, Mixpanel, Amplitude, Segment
-JWT                  # JWT tokens
-Severity high        # Critical and high only
```

For each finding, classify: service type, client-safety, blast radius, false positive likelihood, validation steps, remediation.

See `references/cloud-secrets-patterns.md` for patterns and risk assessments.

### Phase 8: Deep Binary Reversing

**Action**: Run the reversing analysis.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/reversing-analyze.ps1" <binary> -Output <dir>
```

Options:
```powershell
-Quick                              # Functions + strings + imports only
-Secrets                            # Credential-handling code
-Network                            # Networking code
-Crypto                             # Crypto implementations
-Auth                               # Authentication logic
-Entropy                            # Packing/encryption detection
-Decompile "sym.objc.AuthService.login"    # Decompile specific function
-DecompilePattern "auth|login|token"       # Decompile matching functions
-XRefs "sym.imp.CCCrypt"                   # Cross-references
-CallGraph "sym.objc.NetworkManager"       # Call graph
-Tool ghidra                               # Force Ghidra headless
```

Ghidra headless scripts (in `scripts/ghidra/`):
- `DecompileAllFunctions.java` — Full or security-targeted decompilation
- `FindSecrets.java` — Credential detection in decompiled code
- `ExportAPICalls.java` — Network API symbol tracing
- `ExportCryptoUsage.java` — Crypto function analysis
- `ExportStringXrefs.java` — Categorized string cross-references

### Phase 9: SDK Fingerprinting

**Action**: Run SDK detection.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/detect-sdks.ps1" <output> -CheckCVEs -Report sdks-report.md
```

Options: `-Verbose`, `-Json`, `-CheckCVEs`

Detects 35+ SDKs across 17 categories: Networking, Analytics, Advertising, Authentication, Payments, Push, Maps, Social, Database, Cloud Storage, UI/UX, Security, Messaging, Crash Reporting, A/B Testing, Deep Linking, AR/ML.

See `references/sdk-fingerprinting.md` for the full database.

### Phase 10: Protection Detection

**Action**: Run protection detection.

```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/scripts/detect-protections.ps1" <output> -Report protections-report.md
```

Targeted:
```powershell
-Obfuscation          # iXGuard, SwiftShield, OLLVM, Arxan
-Debugger             # ptrace, sysctl, timing
-Injection            # __RESTRICT, DYLD, Substrate, Frida
-Integrity            # Code signing, App Attest, receipt
-Jailbreak            # Cydia, Sileo, sandbox, IOSSecuritySuite
-Encryption           # FairPlay DRM
-Binary <path>        # Direct binary analysis
```

Protection score: 0-20 (Unprotected → Heavily Protected).

See `references/anti-tampering-patterns.md` for patterns.

### Phase 11: Deep Security Assessment (Final)

After extraction, structure analysis, call-flow tracing, API extraction, and the
tool phases (7 secrets, 8 reversing, 9 SDKs, 10 protections) are complete, perform
a deep, research-level **mobile security assessment** on the **extracted output
directory only**. Do NOT re-open or re-extract the original IPA in this phase —
all scans, greps, and helper scripts operate on the already-extracted `<output>/`
tree (`class-dump/`, `swift-dump/`, `Info.plist.json`, `entitlements/`,
`strings/`, `frameworks/`, Ghidra/r2 decompiled output).

> 🔒 **BINDING DIRECTIVE — NON-NEGOTIABLE**
>
> The operating prompt for this phase lives at
> `${CLAUDE_PLUGIN_ROOT}/skills/ios-reverse-engineering/references/security-analysis-prompt.md`.
>
> This is a **STATIC-ONLY** assessment. No device, jailbreak, Frida, Burp, or live traffic.
>
> You MUST:
> 1. **Read that file in full** before producing any output for Phase 11.
> 2. **Follow it verbatim** — execute every section in order, do not skip, do not summarize, do not shortcut.
> 3. **Execute all phases** — Phase 0 (Target Intel incl. FairPlay `cryptid` state) → Phase 1 (Static, MASVS-mapped, all 8 categories with **Pass A helper scripts + Pass B manual end-to-end review**) → Phase 2 (Chaining).
> 4. **Exhaustiveness mandate** — helper scripts (Phases 7/8/9/10) are Pass A only. Pass B is mandatory manual review of the **full extracted tree** (every header, Swift type, decompiled function, plist key, entitlement, string). List **every single occurrence** of every issue class — no sampling, no truncation.
> 5. **Verification Proof Mandate (P1–P5)** — every confirmed finding requires: **P1** verbatim snippet with `file:line` (≥3 lines context); **P2** copy-paste extraction command (`rabin2`/`grep`/`Select-String`/`ipsw` that re-derives P1); **P3** decode proof for every encoded value (before→method→command→after, byte length); **P4** Secret-to-Endpoint Trace box for every hardcoded secret (literal site → hops → consumer call site → concrete HTTP METHOD + URL + header/body param); **P5** weaponized PoC (`curl`/`python`/deep-link) with every app-provided literal verbatim. **Missing any of P1–P5 → finding is DRAFT**, goes to the "Unverified Findings — Pass C required" appendix, NOT the Confirmed tracker.
> 6. **Report format — severity-ordered, numerically numbered (NOT MASVS-organized).** Order all findings strictly by severity: **Critical → High → Medium → Low → Info**. Number them **1, 2, 3, …** (no `F-1`/MASVS-grouping). Each finding is one block with: TITLE, SEVERITY, CVSS 3.1, CWE, PROOF STATUS, DESCRIPTION, AFFECTED EVIDENCE [P1], EXTRACTION COMMAND [P2], DECODE PROOF [P3 if encoded], SECRET-TO-ENDPOINT TRACE [P4 for secrets], ROOT CAUSE, EXPLOITATION STEPS, PoC [P5], IMPACT, CHAINS (which finding numbers, + which named chain in §5), REMEDIATION. MASVS/MASTG is used only as an *internal checklist of what to look for* — do **NOT** organize the report by MASVS and do **NOT** include a MASVS compliance matrix.
> 7. **Chaining — full step-by-step flow.** Every finding lists ≥2 chains by number. Then a dedicated **"Attack Chains — full flow"** section gives **≥5 named chains** (A, B, C…), each as a step-by-step flow: `START (entry/precondition) → STEP 1 → STEP 2 → … → IMPACT`, naming the finding number used at each hop and *how* it advances the attack. Do **NOT** include a Chain Cross-Reference Matrix.
> 8. **Persist the final report** to disk: `<output>/SECURITY-REPORT.md` with sections — Executive Summary (severity counts + overall risk), Methodology, **Findings Summary table (severity order, numeric #)**, **Detailed Findings (severity order, numeric #)**, **Attack Chains — full flow (≥5 named chains)**, Risk Heatmap, P0/P1/P2 Remediation Roadmap, Appendices (incl. discovered API surface + DRAFT/Unverified appendix). And `<output>/findings.json` (machine-readable: numeric `id`, `proof_status`, `proofs{p1..p5}`, `secret_traces[]`, `decode_proofs[]`, `chains_with[]`).

**Confirm authorization first.** If the target is not the user's own app, a CTF, a lab, or an authorized engagement, present PoCs as theoretical commands only — do not validate secrets against the live backend.

**iOS-specific FairPlay caveat.** If the main binary's `cryptid = 1` (App Store encrypted), only unencrypted regions (ObjC/Swift metadata, selectors, cstrings, imports) are readable — the `__TEXT` code pages are ciphertext. State this in Phase 0 and scope every finding accordingly; a decrypted dump is required to read compiled logic. Never claim to have read code that lives in an encrypted segment.

**React Native / Hermes apps.** If `main.jsbundle` (Hermes) is present, the real logic is in the decompiled JS (Phase 2.5 output `<name>.decompiled.js`) — treat that, plus `strings`/`rabin2 -z` on the bundle, as the primary evidence for API, secret, storage and auth findings.

**Areas that MUST be covered** (internal checklist — findings still appear in the report by severity, not grouped by these): hardcoded secrets; local storage (UserDefaults/Keychain/Core Data/AsyncStorage/MMKV/files/logs/pasteboard/snapshots/backup); crypto (CommonCrypto/CryptoKit/weak algos/hardcoded keys/weak RNG); auth (token storage/JWT/OAuth/biometric binding); network (ATS/pinning/cleartext/trust-eval bypass); platform (URL schemes/Universal Links/WebView+JS bridges/app groups/extensions); code quality (SQLi/path traversal/format string/unsafe NSKeyedUnarchiver/JS injection); resilience (jailbreak/anti-debug/anti-hook/integrity/FairPlay); privacy (purpose strings/IDFA+ATT/privacy manifest/PII).

The prompt at `references/security-analysis-prompt.md` is the binding spec — when in doubt, defer to it over this summary.

## Output

At the end of the workflow, deliver:

1. **Extracted app contents** in the output directory
2. **Architecture summary** — app structure, main classes, pattern used, frameworks
3. **API documentation** — all discovered endpoints
4. **Call flow map** — key paths from UI to network
5. **Security findings** — ATS, cert pinning, secrets, jailbreak detection, crypto
6. **Cloud credential report** — classified by service, severity, risk
7. **Deep binary analysis** — decompiled functions, cross-references, crypto
8. **SDK inventory** — all SDKs with versions, categories, CVEs
9. **Protection assessment** — anti-tampering score and findings
10. **Security assessment report** (Phase 11) — `SECURITY-REPORT.md` + `findings.json`: Executive Summary, Finding Tracker, detailed findings (strict P1–P5 format), ≥5 attack chain diagrams, Chain Cross-Reference Matrix, MASVS Compliance Matrix, and prioritized remediation roadmap

## References

- `references/setup-guide.md` — Windows tool installation guide
- `references/api-extraction-patterns.md` — Library-specific search patterns
- `references/call-flow-analysis.md` — Call flow tracing techniques
- `references/cloud-secrets-patterns.md` — Cloud credential patterns and risk
- `references/sdk-fingerprinting.md` — SDK fingerprint database
- `references/anti-tampering-patterns.md` — Protection patterns
- `references/reversing-tools-guide.md` — radare2/Ghidra command reference
- `references/security-analysis-prompt.md` — Phase 11 operating prompt: OWASP MASVS-aligned iOS security assessment with P1–P5 proofs, chaining, strict finding format, and full report structure

## Helper Scripts

| Script | Purpose |
|--------|---------|
| `check-deps.ps1` | Verify Python 3.8+, ipsw, radare2, Ghidra |
| `install-dep.ps1` | Install tools (scoop/winget/choco/direct) |
| `extract-ipa.ps1` | Extract IPA/app + class-dump + metadata + auto Hermes decompile |
| `hermes-decompile.ps1` | Decompile React Native Hermes `main.jsbundle`/`.hbc` to JS (hermes-dec) |
| `parse-plist.ps1` | Plist → JSON (binary + XML) |
| `find-api-calls.ps1` | API endpoint sweep (8 categories) |
| `deep-secret-scan.ps1` | Cloud credential scan (20+ providers) |
| `detect-sdks.ps1` | SDK fingerprinting (35+ SDKs) |
| `detect-protections.ps1` | Protection detection (score 0-20) |
| `reversing-analyze.ps1` | radare2/Ghidra binary analysis |
| `_resolve-root.ps1` | Shared path resolver |
