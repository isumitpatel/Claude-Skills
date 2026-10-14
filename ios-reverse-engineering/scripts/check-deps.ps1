<#
.SYNOPSIS
    Check dependencies for iOS reverse engineering on Windows.
.DESCRIPTION
    Verifies that required and optional tools are installed and accessible.
    Outputs machine-readable lines for automation:
      INSTALLED:<dep>
      INSTALL_REQUIRED:<dep>
      INSTALL_OPTIONAL:<dep>
    Exit code 0 = all required OK, 1 = missing required.
#>
[CmdletBinding()]
param()

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "Dependency Check"

$missing_required = @()
$missing_optional = @()

function Test-Command {
    param([string]$Name)
    $null -ne (Get-Command $Name -ErrorAction SilentlyContinue)
}

function Test-Dep {
    param(
        [string]$Name,
        [string]$Command,
        [string]$VersionArg = '--version',
        [bool]$Required = $true,
        [string]$Description = ''
    )
    Write-Host -NoNewline "  Checking $Name... " -ForegroundColor White
    if (Test-Command $Command) {
        try {
            $ver = & $Command $VersionArg 2>&1 | Select-Object -First 1
            Write-Host "OK ($ver)" -ForegroundColor Green
            Write-Output "INSTALLED:$Name"
        } catch {
            Write-Host "OK (version check failed but binary found)" -ForegroundColor Yellow
            Write-Output "INSTALLED:$Name"
        }
    } else {
        if ($Required) {
            Write-Host "MISSING (required)" -ForegroundColor Red
            Write-Output "INSTALL_REQUIRED:$Name"
            $script:missing_required += $Name
        } else {
            Write-Host "MISSING (optional - $Description)" -ForegroundColor Yellow
            Write-Output "INSTALL_OPTIONAL:$Name"
            $script:missing_optional += $Name
        }
    }
}

# ─── Required Dependencies ───────────────────────────────────────────
Write-Host "Required:" -ForegroundColor Cyan

# Python 3.8+ (for plist parsing, secret scanning helpers)
Write-Host -NoNewline "  Checking Python 3.8+... " -ForegroundColor White
$pythonCmd = $null
foreach ($cmd in @('python3', 'python', 'py')) {
    if (Test-Command $cmd) {
        try {
            $pyVer = & $cmd --version 2>&1
            if ($pyVer -match 'Python\s+3\.(\d+)') {
                $minor = [int]$Matches[1]
                if ($minor -ge 8) {
                    $pythonCmd = $cmd
                    Write-Host "OK ($pyVer)" -ForegroundColor Green
                    Write-Output "INSTALLED:python"
                    break
                }
            }
        } catch {}
    }
}
if (-not $pythonCmd) {
    Write-Host "MISSING (Python 3.8+ required)" -ForegroundColor Red
    Write-Output "INSTALL_REQUIRED:python"
    $missing_required += 'python'
}

# ipsw (class-dump, swift-dump, macho info, entitlements)
Test-Dep -Name 'ipsw' -Command 'ipsw' -VersionArg 'version' -Required $true

# ─── Recommended Dependencies ────────────────────────────────────────
Write-Host ""
Write-Host "Recommended:" -ForegroundColor Cyan

# radare2 (binary analysis, strings, imports, disassembly)
Test-Dep -Name 'radare2' -Command 'r2' -VersionArg '-v' -Required $false `
    -Description 'Deep binary analysis, strings extraction, disassembly'

# rizin (alternative to radare2)
Test-Dep -Name 'rizin' -Command 'rizin' -VersionArg '-v' -Required $false `
    -Description 'Alternative to radare2 for binary analysis'

# rabin2 (binary info extraction — comes with radare2)
Test-Dep -Name 'rabin2' -Command 'rabin2' -VersionArg '-v' -Required $false `
    -Description 'Binary info extraction (part of radare2)'

# ─── Optional Dependencies ───────────────────────────────────────────
Write-Host ""
Write-Host "Optional:" -ForegroundColor Cyan

# Ghidra (headless decompilation)
Write-Host -NoNewline "  Checking Ghidra... " -ForegroundColor White
$ghidraPath = $null
$ghidraSearchPaths = @(
    "$env:GHIDRA_HOME",
    "$env:USERPROFILE\ghidra",
    "$env:ProgramFiles\Ghidra",
    "$env:LOCALAPPDATA\Programs\Ghidra",
    "C:\ghidra"
)
foreach ($gp in $ghidraSearchPaths) {
    if ($gp -and (Test-Path (Join-Path $gp 'support\analyzeHeadless.bat'))) {
        $ghidraPath = $gp
        break
    }
}
# Also check scoop
if (-not $ghidraPath -and (Test-Command 'scoop')) {
    $scoopGhidra = & scoop prefix ghidra 2>$null
    if ($scoopGhidra -and (Test-Path (Join-Path $scoopGhidra 'support\analyzeHeadless.bat'))) {
        $ghidraPath = $scoopGhidra
    }
}
if ($ghidraPath) {
    Write-Host "OK ($ghidraPath)" -ForegroundColor Green
    Write-Output "INSTALLED:ghidra"
} else {
    Write-Host "MISSING (optional - advanced headless decompilation)" -ForegroundColor Yellow
    Write-Output "INSTALL_OPTIONAL:ghidra"
    $missing_optional += 'ghidra'
}

# 7-Zip (better ZIP handling for some IPA edge cases)
Test-Dep -Name '7zip' -Command '7z' -VersionArg '' -Required $false `
    -Description 'Better ZIP handling for edge cases'

# Sysinternals strings
Test-Dep -Name 'strings' -Command 'strings' -VersionArg '' -Required $false `
    -Description 'Sysinternals strings utility (rabin2 -z is used as fallback)'

# hermes-dec (React Native Hermes bundle decompiler — main.jsbundle)
Write-Host -NoNewline "  Checking hermes-dec... " -ForegroundColor White
$hermesDecPaths = @(
    $env:HERMES_DEC_PATH,
    "$env:USERPROFILE\.local\share\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
    "$env:USERPROFILE\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
    "D:\Sumit Patel\Tools\tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
    "C:\Tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py"
)
$hermesFound = $false
foreach ($hp in $hermesDecPaths) {
    if ($hp -and (Test-Path $hp -ErrorAction SilentlyContinue)) {
        Write-Host "OK ($hp)" -ForegroundColor Green
        Write-Output "INSTALLED:hermes-dec"
        $hermesFound = $true
        break
    }
}
if (-not $hermesFound -and (Get-Command hbc-decompiler -ErrorAction SilentlyContinue)) {
    Write-Host "OK (hbc-decompiler CLI)" -ForegroundColor Green
    Write-Output "INSTALLED:hermes-dec"
    $hermesFound = $true
}
if (-not $hermesFound) {
    Write-Host "MISSING (optional - decompiles React Native Hermes main.jsbundle to JS)" -ForegroundColor Yellow
    Write-Output "INSTALL_OPTIONAL:hermes-dec"
    $missing_optional += 'hermes-dec'
}

# ─── Summary ─────────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════" -ForegroundColor Cyan
if ($missing_required.Count -eq 0) {
    Write-Host "  ✅ All required dependencies are installed!" -ForegroundColor Green
    if ($missing_optional.Count -gt 0) {
        Write-Host "  ℹ️  Optional missing: $($missing_optional -join ', ')" -ForegroundColor Yellow
        Write-Host "  Run: & `"$(Get-ScriptsDir)\install-dep.ps1`" <dep>" -ForegroundColor Yellow
    }
    Write-Host "═══════════════════════════════════════════════════════" -ForegroundColor Cyan
    exit 0
} else {
    Write-Host "  ❌ Missing required: $($missing_required -join ', ')" -ForegroundColor Red
    Write-Host "  Run: & `"$(Get-ScriptsDir)\install-dep.ps1`" <dep>" -ForegroundColor Red
    Write-Host "═══════════════════════════════════════════════════════" -ForegroundColor Cyan
    exit 1
}
