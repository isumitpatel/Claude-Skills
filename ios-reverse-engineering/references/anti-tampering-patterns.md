# iOS Anti-Tampering Patterns

## Obfuscation Detection

### Known Tools
| Tool | Detection Strings | Score |
|------|------------------|-------|
| iXGuard | `iXGuard`, `ixguard` | +3 |
| SwiftShield | `SwiftShield`, `swift_shield` | +2 |
| OLLVM | `obfuscator-llvm`, `OLLVM` | +3 |
| Arxan/Digital.ai | `Arxan`, `ARXAN` | +4 |

### Class Name Obfuscation
- >50% single-letter/long-random names = heavily obfuscated
- >20% = partially obfuscated
- Check: `@interface` names in class-dump output

### String Encryption
- Look for: `decryptString`, `StringEncrypt`, runtime decryption routines
- XOR loops, base64 decode → AES decrypt patterns

## Anti-Debugging

| Technique | Detection | Score |
|-----------|-----------|-------|
| ptrace PT_DENY_ATTACH | `ptrace`, `PT_DENY_ATTACH` in strings/imports | +2 |
| sysctl P_TRACED | `sysctl`, `CTL_KERN`, `KERN_PROC`, `P_TRACED` | +2 |
| Signal handlers | `SIGTRAP`, signal handler setup | +1 |
| Debugger name check | `GDB`, `LLDB`, `debugserver` | +1 |
| TTY check | `isatty`, `getppid` | +1 |
| Timing-based | `mach_absolute_time` comparison loops | +1 |

## Dylib Injection Prevention

| Technique | Detection | Score |
|-----------|-----------|-------|
| __RESTRICT segment | `__RESTRICT` in sections | +3 |
| DYLD env check | `DYLD_INSERT_LIBRARIES` in strings | +2 |
| Library enumeration | `_dyld_image_count`, `_dyld_get_image_name` | +2 |
| Substrate detection | `CydiaSubstrate`, `substrate` | +2 |
| Frida detection | `frida`, `FridaGadget` | +2 |

## Integrity Checks

| Technique | Detection | Score |
|-----------|-----------|-------|
| Code signing | `SecCodeCheckValidity`, `SecStaticCodeCheckValidity` | +3 |
| App Attest | `DCAppAttestService`, `DCDevice` | +3 |
| Team ID | `kSecODOriginalTeamIdentifier`, `teamID` | +2 |
| Receipt validation | `appStoreReceiptURL`, `SKReceiptRefreshRequest` | +2 |
| Provisioning profile | `embedded.mobileprovision` runtime check | +1 |

## Jailbreak Detection

### File Path Checks
```
/Applications/Cydia.app
/Applications/Sileo.app
/Applications/Zebra.app
/usr/sbin/sshd
/bin/bash
/etc/apt
/usr/bin/ssh
/private/var/lib/apt
/private/var/stash
```

### URL Scheme Checks
```
cydia://
sileo://
zbra://
filza://
```

### Sandbox Escape
- `fork()` — should fail in sandbox
- Write to `/private/` — should fail

### Detection Libraries
- IOSSecuritySuite: `amIJailbroken`, `amIDebugged`, `amIReverseEngineered`

## Protection Score

| Score | Level |
|-------|-------|
| 15-20 | 🛡️ Heavily Protected |
| 10-14 | 🔒 Well Protected |
| 5-9 | 🔓 Moderately Protected |
| 1-4 | ⚠️ Lightly Protected |
| 0 | ❌ Unprotected |
