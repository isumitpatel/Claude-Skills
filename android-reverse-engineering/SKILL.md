---
description: Decompile Android APK, XAPK, JAR, and AAR files using jadx or Fernflower/Vineflower. Reverse engineer Android apps, extract HTTP API endpoints (Retrofit, OkHttp, Volley), and trace call flows from UI to network layer. Use when the user wants to decompile, analyze, or reverse engineer Android packages, find API endpoints, or follow call flows. 中文触发词：反编译APK、安卓逆向、提取API、分析安卓应用、反编译安卓、逆向工程、追踪调用链、提取接口
trigger: decompile APK|decompile XAPK|reverse engineer Android|extract API|analyze Android|jadx|fernflower|vineflower|follow call flow|decompile JAR|decompile AAR|Android reverse engineering|find API endpoints|反编译APK|安卓逆向|提取API|分析安卓应用
---

# Android Reverse Engineering

Decompile Android APK, XAPK, JAR, and AAR files using jadx and Fernflower/Vineflower, trace call flows through application code and libraries, and produce structured documentation of extracted APIs. Two decompiler engines are supported — jadx for broad Android coverage and Fernflower for higher-quality output on complex Java code — and can be used together for comparison. After decompilation the workflow automatically detects React Native **Hermes bytecode bundles** (`.bundle`/`.hbc`) and decompiles them back to JavaScript using `hermes-dec`.

**Plugin-root paths**: every `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/...` reference below also works when the skill is installed at `~/.claude/skills/android-reverse-engineering/` (no plugin wrapper). If the env var is unset, scripts auto-resolve their own location.

## Prerequisites

This skill requires **Java JDK 17+** and **jadx** to be installed. **Fernflower/Vineflower** and **dex2jar** are optional but recommended for better decompilation quality. Run the dependency checker to verify:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/check-deps.sh
```

On Windows (PowerShell):
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/check-deps.ps1"
```

If anything is missing, follow the installation instructions in `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/setup-guide.md`.

## Workflow

### Phase 1: Verify and Install Dependencies

Before decompiling, confirm that the required tools are available — and install any that are missing.

**Action**: Run the dependency check script.

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/check-deps.sh
```

On Windows (PowerShell):
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/check-deps.ps1"
```

The output contains machine-readable lines:
- `INSTALL_REQUIRED:<dep>` — must be installed before proceeding
- `INSTALL_OPTIONAL:<dep>` — recommended but not blocking

**If required dependencies are missing** (exit code 1), install them automatically:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/install-dep.sh <dep>
```

On Windows (PowerShell):
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/install-dep.ps1" <dep>
```

The install script detects the OS and package manager, then:
- Installs without sudo when possible (downloads to `~/.local/share/`, symlinks in `~/.local/bin/`)
- Uses sudo and the system package manager when necessary (apt, dnf, pacman)
- If sudo is needed but unavailable or the user declines, it prints the exact manual command and exits with code 2 — show these instructions to the user

**Windows notes**: The PowerShell install script uses `winget`, `scoop`, or `choco` (in that order). If none are available, it downloads directly to `%USERPROFILE%\.local\share\` and adds the directory to the user's PATH. After running `install-dep.ps1`, the PATH is persisted but the current terminal session may not see it. The `check-deps.ps1` and `decompile.ps1` scripts automatically refresh PATH from the user environment, so re-running them will find newly installed tools without restarting the terminal.

**For optional dependencies**, ask the user if they want to install them. Vineflower and dex2jar are recommended for best results.

After installation, re-run `check-deps.sh` to confirm everything is in place. Do not proceed to Phase 2 until all required dependencies are OK.

### Phase 2: Decompile

Use the decompile wrapper script to process the target file. The script supports three engines: `jadx`, `fernflower`, and `both`.

**Action**: Choose the engine and run the decompile script. The script handles APK, XAPK, JAR, and AAR files.

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/decompile.sh [OPTIONS] <file>
```

On Windows (PowerShell):
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/decompile.ps1" [OPTIONS] <file>
```

For **XAPK** files (ZIP bundles containing multiple APKs, used by APKPure and similar stores): the script automatically extracts the archive, identifies all APK files inside (base + split APKs), and decompiles each one into a separate subdirectory. The XAPK manifest is copied to the output for reference.

**Split/bundled APK detection**: Some APKs are actually bundle wrappers — the outer APK contains `base.apk` plus `split_config.*.apk` files inside its resources directory. When this happens, jadx will decompile the thin wrapper and produce very few Java files. The decompile scripts automatically detect this (≤10 Java files + inner APKs present) and re-decompile `base.apk` into an `<output>/base/` subdirectory. Config-only splits (ABI, language, density) are skipped. The main decompiled source will be in `<output>/base/sources/`.

Options:
- `-o <dir>` — Custom output directory (default: `<filename>-decompiled`)
- `--deobf` — Enable deobfuscation (recommended for obfuscated apps)
- `--no-res` — Skip resources, decompile code only (faster)
- `--engine ENGINE` — `jadx` (default), `fernflower`, or `both`
- `--smali` / `-Smali` — Run a second pass with apktool to emit ground-truth smali (useful when jadx output has many warnings)
- `--threads N` / `-Threads N` — Override jadx thread count
- `--escape-unicode` / `-EscapeUnicode` — jadx unicode escaping
- `--respect-access` / `-RespectAccess` — jadx `--respect-bytecode-access-modifiers`

**Engine selection strategy**:

| Situation | Engine |
|---|---|
| First pass on any APK | `jadx` (fastest, handles resources) |
| JAR/AAR library analysis | `fernflower` (better Java output) |
| jadx output has warnings/broken code | `both` (compare and pick best per class) |
| Complex lambdas, generics, streams | `fernflower` |
| Quick overview of a large APK | `jadx --no-res` |

When using `--engine both`, the outputs go into `<output>/jadx/` and `<output>/fernflower/` respectively, with a comparison summary at the end showing file counts and jadx warning counts. Review classes with jadx warnings in the Fernflower output for better code.

For APK files with Fernflower, the script automatically uses dex2jar as an intermediate step. dex2jar must be installed for this to work.

See `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/jadx-usage.md` and `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/fernflower-usage.md` for the full CLI references.

### Phase 2.5: Decompile Hermes Bytecode Bundles (React Native)

When the target app is a React Native app built with the Hermes engine, the JavaScript bundle is compiled to Hermes bytecode and ships as `resources/assets/index.android.bundle` (or `*.hbc`). After Phase 2, `decompile.sh` / `decompile.ps1` automatically scan the output, detect Hermes-encoded files via the 8-byte magic header (`c6 1f bc 03 c1 03 00 00`), and decompile them back to JavaScript using **hermes-dec**.

For each Hermes bundle detected:
- Decompiled JavaScript is written next to the bundle as `<name>.decompiled.js`
- The original binary is renamed to `<name>.<ext>.orig` (backup; use `--no-backup` to skip)
- Plain-text JSC bundles are skipped (they're already readable JavaScript)

**To run manually** on a previously decompiled APK (e.g., after installing hermes-dec later):

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/hermes-decompile.sh <output-dir>
```

On Windows (PowerShell):
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/hermes-decompile.ps1" <output-dir>
```

Options:
- `--force` / `-Force` — overwrite existing `.decompiled.js` output
- `--no-backup` / `-NoBackup` — delete the original instead of keeping `.orig`

Prerequisites: **Python 3.8+** and **[hermes-dec](https://github.com/P1sec/hermes-dec)** must be installed. Set `HERMES_DEC_PATH` to the absolute path of `hbc_decompiler.py`, or place hermes-dec at one of the searched locations (see `references/hermes-decompile.md`).

The decompiled output is register-based pseudocode (not pretty JavaScript) — Hermes is a stack/register VM, so identifiers like `r0`, `r1`, and computed-goto state machines are expected. The output is fully searchable with grep and is the right input for the API extraction phase. See `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/hermes-decompile.md` for the full reference.

### Phase 3: Analyze Structure

Navigate the decompiled output to understand the app's architecture.

**Actions**:

1. **Read AndroidManifest.xml** from `<output>/resources/AndroidManifest.xml`:
   - Identify the main launcher Activity
   - List all Activities, Services, BroadcastReceivers, ContentProviders
   - Note permissions (especially `INTERNET`, `ACCESS_NETWORK_STATE`)
   - Find the application class (`android:name` on `<application>`)

2. **Survey the package structure** under `<output>/sources/`:
   - Identify the main app package and sub-packages
   - Distinguish app code from third-party libraries
   - Look for packages named `api`, `network`, `data`, `repository`, `service`, `retrofit`, `http` — these are where API calls live

3. **Identify the architecture pattern**:
   - MVP: look for `Presenter` classes
   - MVVM: look for `ViewModel` classes and `LiveData`/`StateFlow`
   - Clean Architecture: look for `domain`, `data`, `presentation` packages
   - This informs where to look for network calls in the next phases

### Phase 4: Trace Call Flows

Follow execution paths from user-facing entry points down to network calls.

**Actions**:

1. **Start from entry points**: Read the main Activity or Application class identified in Phase 3.

2. **Follow the initialization chain**: Application.onCreate() often sets up the HTTP client, base URL, and DI framework. Read this first.

3. **Trace user actions**: From an Activity, follow:
   - `onCreate()` → view setup → click listeners
   - Click handler → ViewModel/Presenter method
   - ViewModel → Repository → API service interface
   - API service → actual HTTP call

4. **Map DI bindings** (if Dagger/Hilt is used): Find `@Module` classes to understand which implementations are provided for which interfaces.

5. **Handle obfuscated code**: When class names are mangled, use string literals and library API calls as anchors. Retrofit annotations and URL strings are never obfuscated.

See `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/call-flow-analysis.md` for detailed techniques and grep commands.

### Phase 5: Extract and Document APIs

Find all API endpoints and produce structured documentation.

**Action**: Run the API search script for a broad sweep.

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/find-api-calls.sh <output>/sources/
```

On Windows (PowerShell):
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/find-api-calls.ps1" <output>/sources/
```

The script accepts either `<output>/` or `<output>/sources/` — it auto-detects and scans both code and resources. Coverage:

- **Code** (`.java`, `.kt`, `.smali`) — Retrofit, OkHttp, Volley
- **Resources** (`.xml`, `.json`, `.properties`, `.yaml`, `.gradle`, `.env`, `.txt`) — hardcoded URLs in `strings.xml`, `assets/`, BuildConfig
- **Hermes JS** (`.decompiled.js` from Phase 2.5) — `fetch()`, `axios`, `XMLHttpRequest`, `LoadConstString` URLs
- **Modern frameworks** — GraphQL queries/mutations, WebSocket, gRPC, Firebase, Ktor

Targeted searches (flag → scope):
```bash
--retrofit     # Retrofit annotations only
--okhttp       # OkHttp / HttpUrl builders
--volley       # Volley requests
--urls         # Hardcoded URLs across code AND resources AND Hermes JS AND smali
--auth         # api_key / bearer / token / Authorization patterns
--hermes       # Hermes pseudocode patterns only
--modern       # GraphQL / WebSocket / gRPC / Firebase / Ktor
--buildconfig  # Dump BuildConfig.java constants
--resources    # strings.xml / values / assets only
--smali        # Smali const-string + invoke-* patterns
```

On Windows (PowerShell): same flags as PascalCase switches (`-Retrofit`, `-Hermes`, `-Modern`, `-BuildConfig`, `-Resources`, `-Smali`).

Then, for each discovered endpoint, read the surrounding source code to extract:
- HTTP method and path
- Base URL
- Path parameters, query parameters, request body
- Headers (especially authentication)
- Response type
- Where it's called from (the call chain from Phase 4)

**Document each endpoint** using this format:

```markdown
### `METHOD /path`

- **Source**: `com.example.api.ApiService` (ApiService.java:42)
- **Base URL**: `https://api.example.com/v1`
- **Path params**: `id` (String)
- **Query params**: `page` (int), `limit` (int)
- **Headers**: `Authorization: Bearer <token>`
- **Request body**: `{ "email": "string", "password": "string" }`
- **Response**: `ApiResponse<User>`
- **Called from**: `LoginActivity → LoginViewModel → UserRepository → ApiService`
```

See `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/api-extraction-patterns.md` for library-specific search patterns and the full documentation template.

### Phase 6: Security Analysis (Final)

After decompilation, structure analysis, call-flow tracing, and API extraction are complete, perform a deep, research-level **mobile security assessment** on the **decompiled output directory only**. Do NOT re-open or re-process the original APK in this phase — all scans, greps, and helper scripts operate on the already-extracted `<output>/` tree (`sources/`, `resources/`, `*.decompiled.js`, etc.). The APK file is finished with after Phase 2.

> 🔒 **BINDING DIRECTIVE — NON-NEGOTIABLE**
>
> The operating prompt for this phase lives at
> `${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/security-analysis-prompt.md`.
>
> This is a **STATIC-ONLY** assessment. No device, Frida, Burp, or live traffic.
>
> You MUST:
> 1. **Read that file in full** before producing any output for Phase 6.
> 2. **Follow it verbatim** — execute every section in order, do not skip, do not summarize, do not shortcut.
> 3. **Execute all phases** — Phase 0 (Target Intel) → Phase 1 (Static, MASVS-mapped, all 11 categories with **Pass A helper scripts + Pass B manual end-to-end review**) → Phase 2 (Chaining).
> 4. **Exhaustiveness mandate** — helper scripts are Pass A only. Pass B is mandatory manual review of the **full decompiled tree** using AI reading intelligence. Every file, every class, every method. List **every single occurrence** of every issue class — no sampling, no truncation.
> 5. **Verification Proof Mandate (P1–P5) — every confirmed finding requires:**
>    - **P1** — verbatim decompiled snippet with `file:line`, ≥3 lines context.
>    - **P2** — copy-paste-runnable extraction command (`grep`/`Read`/`jadx` cmd that re-derives P1).
>    - **P3** — decode proof for every encoded value: before → method → command → after, with byte length.
>    - **P4** — Secret-to-Endpoint Trace box (for every hardcoded secret/key/token): literal site → import hops → consumer call site → concrete HTTP METHOD + URL + header/body parameter name. One box per consumer site, do not collapse.
>    - **P5** — weaponized PoC (`curl`/`python`/`adb`/`Frida`) where every APK-provided literal appears verbatim (no `<placeholder>` for values the decompiled tree gives). Placeholders only for victim/target environment values.
>    - **If any of P1–P5 is missing → finding is marked DRAFT**, goes into the "Unverified Findings — Pass C required" appendix, NOT the Confirmed tracker. Never say "likely/possibly/could be" without backing.
> 6. **Use the exact output format** defined in the prompt — one strict block per finding with all required fields (TITLE, SEVERITY, CVSS 3.1, CATEGORY, MASVS, MASTG TEST ID, CWE, **PROOF STATUS**, DESCRIPTION, **AFFECTED CODE [P1]**, **REPRODUCIBLE EXTRACTION COMMAND [P2]**, **DECODE PROOF [P3]**, **SECRET-TO-ENDPOINT TRACE [P4]**, ROOT CAUSE, EXPLOITATION STEPS, **PoC [P5]**, EVIDENCE SUMMARY, IMPACT, **CHAINING [≥2 entries]**, REMEDIATION, VERIFICATION).
> 7. **Exhaustive Chaining Mandate:**
>    - **Minimum 2 chain entries per finding** (upstream enabler + downstream amplifier minimum).
>    - **Bidirectional consistency** — if F-1 chains with F-3, F-3 must also list F-1.
>    - **Concrete chain prose, not labels** — describe *how* they combine.
>    - **Mandatory Chain Cross-Reference Matrix** (square symmetric matrix, finding × finding, with tally row) at the end of detailed findings. Any finding with <2 chains is flagged "Under-Chained — re-review required" before publication.
>    - **At least 5 named kill-chain diagrams** (e.g., "Chain A — APK → backend takeover (no MITM)") referencing specific finding IDs at each node, in the Attack Chain Diagrams section.
> 8. **Persist the final report** to disk as instructed at the end of the prompt:
>    - `SECURITY-REPORT.md` — Executive Summary, Methodology, Finding Tracker (with PROOF STATUS column), Detailed Findings, Attack Chain Diagrams (≥5 named chains), **Chain Cross-Reference Matrix**, MASVS Compliance Matrix, Risk Heatmap, P0/P1/P2 Remediation Roadmap, Appendices including the **DRAFT — Unverified Findings (Pass C required)** appendix.
>    - `findings.json` — machine-readable, including `proof_status`, `proofs{p1..p5}` booleans, `secret_traces[]`, `decode_proofs[]`, `chains_with[]` with `{id, direction, prose}`.
>
> The bullet list below this directive is **only an orientation aid** — it is NOT a substitute for executing the full prompt. If the helper-script output is empty for a category, you still write up the category with reasoning (e.g., "No exported components without permission — verified by `analyze-manifest`").

**Confirm authorization first.** If the target is not the user's own app, a CTF, a lab, or an authorized engagement, present PoCs as theoretical commands only — do not validate secrets against the live backend. The prompt's "AUTHORIZATION & SCOPE" section is mandatory reading.

**This is STATIC-ONLY.** No device, Frida, Burp, mitmproxy, drozer, or live traffic. All evidence comes from reading the decompiled tree.

**Step 6a — Target Intelligence (Phase 0 in the prompt).** Before chasing vulns, build the attack-surface map: app fingerprint (package, version, minSdk/targetSdk/compileSdk, signing scheme v1/v2/v3/v4, build flavors), obfuscation quality, native `.so` inventory (architectures + RELRO/PIE/NX/canary via `checksec`), third-party SDK inventory, backend topology (REST/GraphQL/WebSocket/gRPC/Firebase/MQTT), exported component enumeration, and data classification (PII/financial/health/biometric/credentials). This fingerprint goes at the top of the final report.

**Step 6b — Pass A: Run automated helper scripts** to bootstrap Layer-1 evidence. These reduce false negatives but WILL miss obfuscated, reconstructed, encoded, split, and context-dependent vulnerabilities. **Do not stop here — Step 6c is mandatory.**

```powershell
# Hardcoded secrets (AWS/Google/JWT/Stripe/GitHub + generic + entropy + Base64)
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/find-secrets.ps1" <output>

# AndroidManifest + network_security_config (exported components, flags, deep links, pinning)
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/analyze-manifest.ps1" <output>

# Native .so strings (URLs, key prefixes, entropy report)
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/find-native-strings.ps1" <output> -EntropyReport

# Re-run API surface sweep with auth + BuildConfig focus for Phase 6
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/find-api-calls.ps1" <output> -Auth -BuildConfig
```

Bash equivalents are co-located: `find-secrets.sh`, `analyze-manifest.sh`, `find-native-strings.sh`, `find-api-calls.sh`.

For obfuscated string constants encountered during review:
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/decode-strings.ps1" "<value>" -Mode auto
```

**Step 6c — Pass B: End-to-End Manual Code Review (AI intelligence — MANDATORY).**

This is where missed vulnerabilities are caught. Helper-script blind spots include obfuscated identifiers (R8/DexGuard renames), strings built at runtime via `StringBuilder` chains, custom string-decryption routines, reflection-invoked methods, native-resolved JNI bindings, context-dependent vulns, multi-file chains, and logic flaws needing cross-class reasoning.

**Read every file. Miss nothing.** Manual review protocol:

1. Read the Application class first (DI, HTTP client, base URL, crypto provider, RASP init)
2. Read every exported component end-to-end (`onCreate`/`onReceive`/`query`/`openFile` + every method called)
3. Read every WebView setup site (flags + `loadUrl` callers + `addJavascriptInterface` exposed methods)
4. Read every network call site (Retrofit interface, OkHttp builder, custom `Interceptor`, `TrustManager`/`HostnameVerifier`)
5. Read every crypto call site (`Cipher.getInstance` args, key/IV sources, MAC vs hash)
6. Read every storage call site (SharedPrefs, SQLite open, File ops, `EncryptedSharedPreferences`)
7. Read every `Log.*` call (even in release — ProGuard often misses)
8. Read every `assets/`, `res/raw/`, native `.so` strings dump — line by line
9. Read smali wherever Java decompilation has warnings/gaps/obfuscation (smali is ground truth)
10. Read every `.decompiled.js` (Hermes RN) for `fetch()`/`axios`/`LoadConstString` URLs

If a file is unread, the assessment is incomplete. When a category has no findings, state which files were read to confirm.

Re-read the binding spec every time before starting:
```
${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/references/security-analysis-prompt.md
```

The static MASVS categories that MUST be covered (each gets its own subsection in the final report; absence-of-finding still gets written up with the list of files read to confirm):

1. **Hardcoded secrets & sensitive data** *(MASVS-STORAGE-1 / MASTG-TEST-0003)* — Java/Kotlin, smali, native `.so`, `strings.xml`, `res/raw/`, `assets/`, `AndroidManifest.xml`, `BuildConfig`, gradle files. Scan ALL keyword categories (USER/AUTH, KEYS/CREDENTIALS, OAUTH/SSO, CLOUD/INFRA including Stripe/Slack/Discord/Telegram/Pusher/Mapbox/Algolia, ENCODING/OBFUSCATION). Decode Base64/hex/XOR/reversed/split strings.
2. **MASVS-STORAGE** *(MASTG-TEST-0001…0012)* — SharedPreferences, SQLite/Realm/Room encryption, external storage, log leakage (every `Log.*`), clipboard, keyboard cache, `FLAG_SECURE`, `allowBackup`, `fullBackupContent`, WebView cache/cookies.
3. **MASVS-CRYPTO** *(MASTG-TEST-0013…0020)* — full crypto inventory (every `Cipher.getInstance`/`MessageDigest`/`Mac`/`KeyGenerator`), deprecated algos (MD5/SHA1/DES/3DES/RC4/ECB/PKCS#1v1.5), hardcoded keys/IVs/salts, weak RNG (`java.util.Random` — every occurrence), IV reuse, KeyStore config (`setUserAuthenticationRequired`, `setInvalidatedByBiometricEnrollment`), PBKDF2/bcrypt/scrypt/Argon2 iterations, HMAC vs raw hash, roll-your-own crypto.
4. **MASVS-AUTH** *(MASTG-TEST-0021…0027)* — token storage (every occurrence), JWT (alg confusion, HS↔RS, weak secret, `kid` injection, `jku`/`x5u` SSRF), OAuth (PKCE, state, redirect_uri, code reuse, implicit flow), session fixation, biometric `CryptoObject` binding, step-up auth, client-side auth bypass, account enumeration (msg + timing), rate-limiting client-side counters.
5. **MASVS-NETWORK** *(MASTG-TEST-0028…0036)* — every HTTP URL, pinning (OkHttp/TrustManager/NSC) with coverage gaps, cleartext, custom `TrustManager`/`HostnameVerifier` (every class), WebView `onReceivedSslError` (every WebView), TLS 1.0/1.1/weak ciphers, gRPC/WebSocket/MQTT TLS posture, MITM feasibility analysis.
6. **MASVS-PLATFORM** *(MASTG-TEST-0037…0045)* — every exported component, every ContentProvider (`grantUriPermissions`, `openFile` path traversal, `query` SQLi), every deep link, App Links (`autoVerify` + `assetlinks.json`), every WebView (`addJavascriptInterface` + each exposed method, `setAllowFileAccess*`), implicit Intent extras leakage, every `PendingIntent` `FLAG_MUTABLE`, sticky/unprotected broadcasts, intent redirection.
7. **MASVS-CODE** *(MASTG-TEST-0046…0050)* — min/target SDK risks, third-party dependency CVEs (every gradle dep + `.so` + version), every SQLi sink, every path traversal sink, every command injection sink, every WebView JS injection, every unsafe deserialization sink (`ObjectInputStream`, Gson/Jackson polymorphic), XML/XXE, verbose error/stacktrace exposure.
8. **MASVS-RESILIENCE** *(MASTG-TEST-0051…0058)* — obfuscation quality, anti-debug (`Debug.isDebuggerConnected`, ptrace, TracerPid), root detection (RootBeer/custom + Magisk Hide / Zygisk Denylist coverage), emulator (Build.FINGERPRINT, sensors, QEMU), Frida/Xposed (port 27042, library names, mem maps), APK signature runtime check, native string encryption/packing, SafetyNet/Play Integrity + server-side validation evidence, RASP fingerprint (Promon/Guardsquare/Verimatrix).
9. **MASVS-PRIVACY** *(MASTG-TEST-0059…0063)* — permission necessity audit (each requested permission + usage evidence), device identifiers (every IMEI/ANDROID_ID/AdId/MAC/IMSI/serial collection site), analytics SDK collection, consent (GDPR/CCPA/DPDP), PII in network/logs/crash reports, third-party data sharing.
10. **Advanced code execution surfaces** — every dynamic code loading site (`DexClassLoader`/`PathClassLoader`/`InMemoryDexClassLoader`), reflection abuse, JS bridge method exposure, native injection (`LD_PRELOAD`/`dlopen`), StrandHogg / StrandHogg 2.0, tapjacking (`filterTouchesWhenObscured`), accessibility service abuse.
11. **Advanced research findings** — business logic (price/quantity client-side calc, workflow bypass via direct activity launch, race conditions inferable from code), hidden/debug endpoints (`debug`/`test`/`staging`/`internal`/`dev`/`admin` URL substrings), vulnerable SDK CVEs, deep link hijacking, side-channel leakage.

**Mandatory output requirements (per the prompt)**:
- Maintain a **Finding Tracker table** updated after every section, with columns: #, Title, Severity, **CVSS 3.1**, MASVS, **MASTG**, **CWE**, **Proof Status** (✅ Confirmed / 🟡 DRAFT), Exploitability, **Chained With (≥2)**, Status
- One **strict-format block per finding** with all required fields: TITLE, SEVERITY, CVSS 3.1 (score + vector), CATEGORY, MASVS, MASTG TEST ID, CWE, **PROOF STATUS**, DESCRIPTION, **AFFECTED CODE [P1] (every occurrence — no truncation, no sampling, ≥3 lines context each)**, **REPRODUCIBLE EXTRACTION COMMAND [P2]**, **DECODE PROOF [P3] (for every encoded value, before→after with command)**, **SECRET-TO-ENDPOINT TRACE [P4] (for every hardcoded secret — one box per consumer site ending at concrete METHOD + URL + header/body param)**, ROOT CAUSE, EXPLOITATION STEPS, **PROOF OF CONCEPT [P5] (weaponized; every APK-extracted literal appears verbatim, placeholders only for victim/target env)**, EVIDENCE SUMMARY (one-line P1–P5 attestation), IMPACT, **CHAINING (≥2 entries — Upstream / Downstream / Lateral, bidirectional consistent)**, REMEDIATION (with secure code example), VERIFICATION (re-run of P2 expected empty/refused after fix)
- **Verification Proof Mandate**: if any of P1–P5 is missing → mark finding 🟡 DRAFT, move to "Unverified Findings — Pass C required" appendix; do NOT include in Confirmed tracker. Never write "likely / possibly / could be" without P1–P5 backing.
- If the same vulnerability class manifests at multiple sites with identical root cause and impact → ONE finding block listing all sites. If blast radius or fix differs → split into separate findings.
- **Chain every finding with ≥2 others** (Upstream enabler + Downstream amplifier minimum). Bidirectional consistency required (if F-1 chains F-3, F-3 must list F-1).
- **Chain Cross-Reference Matrix** — mandatory square symmetric finding × finding table with tally row at end of detailed findings. Any finding with <2 chains is flagged "Under-Chained" and re-reviewed before publication.
- **≥5 named kill-chain diagrams** in Attack Chain Diagrams section, each referencing specific finding IDs at each node.
- Final report structure: Executive Summary (with top 5 attack paths from named chains) → Methodology (state explicitly **static-only**, list files-read count) → Finding Tracker → Detailed Findings → Attack Chain Diagrams (≥5 named chains) → **Chain Cross-Reference Matrix** → **MASVS Compliance Matrix (L1/L2/R)** → **Risk Heatmap** → **Remediation Roadmap (P0/P1/P2 + CI/CD recs)** → **Appendices (blue-team IOCs, references, DRAFT — Unverified Findings (Pass C required))**
- Never skip a low-confidence finding — but mark it DRAFT until P1–P5 are met.
- **Persist the report to disk** (mandatory):
  - `<output>/SECURITY-REPORT.md` (full markdown report in the structure above, including the DRAFT appendix)
  - `<output>/findings.json` (machine-readable: id, title, severity, cvss, cvss_vector, category, masvs, mastg, cwe, **proof_status** ("confirmed"|"draft"), **proofs**{p1_raw_evidence, p2_extraction_cmd, p3_decode, p4_endpoint_trace, p5_weaponized_poc}, occurrences[] {file, line, class, method, snippet}, **secret_traces[]** {literal_site, import_hops[], consumer_site, http_method, url, header_or_body_param}, **decode_proofs[]** {encoded, method, command, decoded, byte_length}, description, exploitation_steps, poc, evidence_summary, impact, **chains_with[]** (≥2, each {id, direction:"upstream"|"downstream"|"lateral", prose}), remediation, verification, status)

The prompt at `references/security-analysis-prompt.md` is the binding spec — when in doubt, defer to it over this summary.

## Output

At the end of the workflow, deliver:

1. **Decompiled source** in the output directory
2. **Architecture summary** — app structure, main packages, pattern used
3. **API documentation** — all discovered endpoints in the format above
4. **Call flow map** — key paths from UI to network (especially authentication and main features)
5. **Security assessment report** — Executive Summary, Finding Tracker, detailed findings (strict format), attack chain diagrams, and prioritized remediation roadmap (from Phase 6)

## References

- `references/setup-guide.md` — Installing Java, jadx, Fernflower/Vineflower, dex2jar, and optional tools
- `references/jadx-usage.md` — jadx CLI options and workflows
- `references/fernflower-usage.md` — Fernflower/Vineflower CLI options, when to use, APK workflow
- `references/api-extraction-patterns.md` — Library-specific search patterns and documentation template
- `references/call-flow-analysis.md` — Techniques for tracing call flows in decompiled code
- `references/hermes-decompile.md` — Detecting and decompiling React Native Hermes `.bundle`/`.hbc` files with hermes-dec
- `references/security-analysis-prompt.md` — Phase 6 operating prompt: OWASP MASVS-aligned security assessment with chaining, strict finding format, and full report structure

## Helper scripts (all under `scripts/`)

| Script | Purpose |
|--------|---------|
| `check-deps.{ps1,sh}`        | Verify Java 17+, jadx, Fernflower/Vineflower, dex2jar, apktool, adb, Python, hermes-dec, strings |
| `install-dep.{ps1,sh}`       | Install missing tools (winget/scoop/choco on Windows; apt/dnf/pacman on Linux) |
| `decompile.{ps1,sh}`         | Decompile APK/XAPK/JAR/AAR — jadx / fernflower / both; auto-handles XAPK + split APK + OBB extraction + Hermes |
| `hermes-decompile.{ps1,sh}`  | Standalone Hermes `.bundle`/`.hbc` decompiler pass |
| `find-api-calls.{ps1,sh}`    | API endpoint sweep — Retrofit / OkHttp / Volley / GraphQL / WebSocket / gRPC / Firebase / Ktor; scans code + resources + Hermes JS + smali |
| `find-secrets.{ps1,sh}`      | Hardcoded secret sweep — known prefixes (AWS/Google/JWT/Stripe/GitHub/Slack/…), generic keyword patterns, Base64 decode, entropy heuristic |
| `analyze-manifest.{ps1,sh}`  | AndroidManifest + network_security_config parser: exported components, deep links, dangerous flags, pinning |
| `find-native-strings.{ps1,sh}` | Extract printable strings from `.so` libs and run URL/secret regex; optional byte-entropy report for packer detection |
| `decode-strings.{ps1,sh}`    | Base64 / hex / single-byte XOR / ROT13 / reverse decoder |
| `_resolve-root.{ps1,sh}`     | Shared helper: resolves `CLAUDE_PLUGIN_ROOT` with fallback to `$PSScriptRoot/..` |
