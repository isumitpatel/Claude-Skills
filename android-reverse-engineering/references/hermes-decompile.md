# Hermes Bundle Decompilation

React Native apps using the **Hermes** JavaScript engine ship their JS bundle as compiled bytecode rather than plain text. After APK decompilation, the bytecode bundle sits in `resources/assets/index.android.bundle` (filename may vary, common alternates: `app.bundle`, `*.hbc`) as an unreadable binary. This reference covers detection and decompilation back to JavaScript.

## Identifying Hermes Bytecode

Hermes bytecode files start with a fixed 8-byte magic header:

```
c6 1f bc 03 c1 03 00 00
```

The first 4 bytes (`c6 1f bc 03`) are enough to identify the format. Plain Metro/JSC bundles start with text (ASCII characters like `var __BUNDLE_START_TIME__` or `(function(global)`) and should be left alone.

Quick check from the shell:
```bash
head -c 4 index.android.bundle | xxd
# Hermes:    00000000: c61f bc03
# Plain JS:  starts with ASCII characters
```

PowerShell:
```powershell
$bytes = [IO.File]::ReadAllBytes('index.android.bundle')[0..3]
$bytes | ForEach-Object { '{0:x2}' -f $_ }
```

## Tool: hermes-dec

Decompilation is provided by [hermes-dec](https://github.com/P1sec/hermes-dec) (P1sec). It's a Python tool that turns Hermes bytecode back into reconstructable JavaScript pseudocode.

### Installation

```bash
git clone https://github.com/P1sec/hermes-dec.git ~/hermes-dec
# No installation required - the decompiler is a standalone script.
```

The entry point is:
```
<repo>/src/hermes_dec/decompilation/hbc_decompiler.py
```

### Discovery order

The skill's helper scripts (`hermes-decompile.ps1` / `.sh`) locate the decompiler in this order:

1. `$HERMES_DEC_PATH` environment variable
2. `~/.local/share/hermes-dec/src/hermes_dec/decompilation/hbc_decompiler.py`
3. `~/hermes-dec/src/hermes_dec/decompilation/hbc_decompiler.py`
4. Common Windows install paths (e.g., `C:\Tools\hermes-dec\...`)
5. `hbc-decompiler` CLI on PATH

Set `HERMES_DEC_PATH` if installed elsewhere.

### CLI usage

```bash
python <path>/hbc_decompiler.py <input.bundle> <output.js>
```

That's the full API surface — input file and output file.

## Usage via the Skill

After running `decompile.sh` / `decompile.ps1` on a React Native APK, the Hermes pass runs automatically and emits one of these per detected file:

- `<name>.decompiled.js` — readable pseudocode (~7x the size of the bytecode)
- `<name>.<ext>.orig` — original binary, preserved as backup

Re-run manually on an existing decompiled tree:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/hermes-decompile.sh myapp-decompiled
```

PowerShell:
```powershell
& "${CLAUDE_PLUGIN_ROOT}/skills/android-reverse-engineering/scripts/hermes-decompile.ps1" myapp-decompiled
```

### Options

| Flag (sh) | Flag (PS) | Effect |
|---|---|---|
| `--force` | `-Force` | Overwrite existing `.decompiled.js` files |
| `--no-backup` | `-NoBackup` | Don't keep the original — replace it outright |
| `--help` | `-Help` | Show usage |

## Reading the Output

hermes-dec produces register-based pseudocode resembling SSA bytecode rather than idiomatic JavaScript. Expect:

- **Register names** — `r0`, `r1`, `r2`, etc. Instead of named locals.
- **Computed-goto state machines** — Nested `switch` statements driven by an instruction-pointer variable (`_fun0_ip`) modeling the original control flow.
- **Numeric labels** — `case 0:`, `case 35:`, etc., correspond to bytecode offsets.
- **Original string literals preserved** — These are the best anchors for grep-based analysis.

Example fragment:
```javascript
_fun0: for(var _fun0_ip = 0; ; ) switch(_fun0_ip) {
case 0:
    __BUNDLE_START_TIME__ = undefined;
    r4 = this;
    r1 = r4.nativePerformanceNow;
    if(r1) { _fun0_ip = 53; continue _fun0 }
```

### What's still grep-able

Despite the register naming, plenty of identifiers survive:
- URL strings (often in plaintext) — `grep -oE 'https?://[^"]+'`
- API path strings — `/api/v1/...`, `/login`, `/users/`
- Header names — `'Authorization'`, `'X-API-Key'`
- Function/method names in `MemberExpression` lookups — `r0.fetchUser`, `r0['setToken']`
- Error messages and log strings
- `require()` arguments (module IDs)
- Native module names (`NativeModules.ReactNativeXxx`)

For API discovery on a Hermes-decompiled bundle, the standard `find-api-calls.sh --urls --auth` pass works well.

## Common gotchas

- **App.bundle is renamed/obfuscated.** Some apps rename the bundle. Magic-byte detection (not filename) is how the skill finds it.
- **Split assets/RAM bundles.** RAM/inline bundles produce multiple `.hbc` segments — the script handles each independently.
- **Hermes bytecode version mismatch.** hermes-dec supports up to a specific bytecode version; very new RN releases may need an updated fork. Check the project README if decompilation fails with a magic/version error.
- **Encrypted bundles.** Some apps add a wrapping layer (XOR, AES) on top of the Hermes binary. Those won't pass the magic-byte check — you'll need to find and reverse the decryption code in the Java sources first (look for `AssetManager.open("index.android.bundle")` and a `CipherInputStream` nearby).
- **JSC fallback bundle.** If the bundle passes the Hermes magic check, it's bytecode. If not, it's already plain JavaScript — open it directly.
