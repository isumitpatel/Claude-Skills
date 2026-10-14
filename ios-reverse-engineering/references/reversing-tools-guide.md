# Reversing Tools Guide — Windows

## radare2 (r2)

### Installation
```powershell
scoop install radare2
# or
choco install radare2
```

### rabin2 — Binary Info (replaces otool)
```powershell
rabin2 -I <binary>          # Binary info (arch, bits, endian, os)
rabin2 -i <binary>          # Imports
rabin2 -E <binary>          # Exports
rabin2 -s <binary>          # Symbols
rabin2 -S <binary>          # Sections
rabin2 -l <binary>          # Linked libraries
rabin2 -H <binary>          # Headers / load commands
rabin2 -z <binary>          # Strings (data section)
rabin2 -zz <binary>         # All strings
rabin2 -c <binary>          # Classes (ObjC)
```

### r2 — Analysis & Disassembly
```powershell
# Open binary
r2 <binary>

# Inside r2:
aaa                         # Full analysis
afl                         # List functions
afn                         # Function name
s <addr/func>               # Seek to address/function
pdf                         # Disassemble function
pdc                         # Decompile function (pseudo-C)
ii                          # Imports
iE                          # Exports
iz                          # Strings
ic                          # Classes (ObjC)
axt <addr>                  # Cross-references TO address
axf <addr>                  # Cross-references FROM address
agCd                        # Call graph (dot format)

# Batch mode
echo "aaa;afl" | r2 -q0 <binary>
```

### Targeted Analysis
```powershell
# Find crypto functions
echo "afl~crypt" | r2 -q0 <binary>

# Find auth functions
echo "afl~auth+login+token" | r2 -q0 <binary>

# Decompile specific function
echo "s sym.objc.AuthService.login;pdc" | r2 -q0 <binary>

# Cross-references to CCCrypt
echo "s sym.imp.CCCrypt;axt" | r2 -q0 <binary>

# Section entropy (packing detection)
echo "iS entropy" | r2 -q0 <binary>
```

## Ghidra Headless

### Installation
```powershell
scoop install ghidra
# Set GHIDRA_HOME to install dir
# Requires Java 17+
```

### Usage
```powershell
$ghidra = "$env:GHIDRA_HOME\support\analyzeHeadless.bat"
$scripts = "C:\Users\Admin\.gemini\antigravity\skills\ios-reverse-engineering\scripts\ghidra"

& $ghidra <project-dir> <project-name> `
    -import <binary> `
    -overwrite `
    -scriptPath $scripts `
    -postScript DecompileAllFunctions.java <output-dir> `
    -postScript FindSecrets.java <output-dir> `
    -postScript ExportAPICalls.java <output-dir> `
    -postScript ExportCryptoUsage.java <output-dir> `
    -postScript ExportStringXrefs.java <output-dir>
```

### Available Scripts
| Script | Output | Purpose |
|--------|--------|---------|
| DecompileAllFunctions.java | decompiled-all.c | Full pseudo-C decompilation |
| FindSecrets.java | secrets-found.txt | Credential/key detection |
| ExportAPICalls.java | api-calls.txt, urls-from-code.txt | Network function analysis |
| ExportCryptoUsage.java | crypto-usage.txt, crypto-weak.txt | Crypto analysis |
| ExportStringXrefs.java | xref-*.txt | Categorized string xrefs |

## ipsw — Mach-O Analysis

```powershell
ipsw macho info <binary>              # Full Mach-O info
ipsw macho info <binary> --ent        # Entitlements
ipsw macho info <binary> --strings    # Strings
ipsw class-dump <binary>              # ObjC class headers
ipsw swift-dump <binary>              # Swift class headers
ipsw macho info <binary> --json       # JSON output
```
