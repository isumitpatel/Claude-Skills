# iOS Reverse Engineering — Windows Setup Guide

## Required Tools

### 1. Python 3.8+
Used for plist parsing (`plistlib` stdlib).

```powershell
# Via winget (recommended)
winget install Python.Python.3.12

# Via scoop
scoop install python

# Verify
python --version
```

### 2. ipsw (blacktop)
Swiss army knife for iOS research. Provides `class-dump`, `swift-dump`, `macho info`, entitlements extraction.

```powershell
# Install scoop first if needed: https://scoop.sh
scoop bucket add blacktop https://github.com/blacktop/scoop-bucket.git
scoop install blacktop/ipsw

# Verify
ipsw version
```

## Recommended Tools

### 3. radare2
Cross-platform binary analysis. Provides `rabin2` for metadata extraction (replaces `otool`), `r2` for disassembly/decompilation.

```powershell
# Via scoop
scoop install radare2

# Via choco
choco install radare2

# Verify
r2 -v
rabin2 -v
```

### 4. Ghidra
Headless decompilation with Java analysis scripts.

```powershell
# Via scoop
scoop install ghidra

# Or download from https://ghidra-sre.org/
# Set GHIDRA_HOME environment variable to install directory

# Requires Java 17+
java -version
```

## Optional Tools

### 5. 7-Zip
Better ZIP handling for edge-case IPA files.

```powershell
scoop install 7zip
# or
winget install 7zip.7zip
```

### 6. Sysinternals Strings
Alternative string extraction (rabin2 -z is primary).

```powershell
scoop install sysinternals
```

## Windows Tool Equivalents

| macOS Tool | Windows Equivalent | Command |
|---|---|---|
| `otool -h` (headers) | `rabin2 -I` | `rabin2 -I <binary>` |
| `otool -L` (libraries) | `rabin2 -l` | `rabin2 -l <binary>` |
| `otool -l` (load cmds) | `rabin2 -H` | `rabin2 -H <binary>` |
| `class-dump` | `ipsw class-dump` | `ipsw class-dump <binary>` |
| `strings` | `rabin2 -z / -zz` | `rabin2 -z <binary>` |
| `plutil` | Python `plistlib` | `& parse-plist.ps1 <file>` |
| `codesign -d --ent` | `ipsw macho info --ent` | `ipsw macho info <binary> --ent` |
| `nm` (symbols) | `rabin2 -s` | `rabin2 -s <binary>` |
| `lipo -info` (arch) | `rabin2 -I` | `rabin2 -I <binary>` |
