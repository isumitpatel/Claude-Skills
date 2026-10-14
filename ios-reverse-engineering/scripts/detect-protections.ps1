<#
.SYNOPSIS
    Detect security protections and anti-tampering mechanisms in iOS app.
.DESCRIPTION
    Scans for obfuscation, anti-debugging, dylib injection prevention,
    integrity checks, jailbreak detection, and FairPlay DRM.
    Outputs a protection score (0-20).
    Usage: & detect-protections.ps1 <output-dir> [-Binary <path>] [-Report <file>]
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$TargetDir,
    [string]$Binary = '',
    [switch]$Obfuscation, [switch]$Debugger, [switch]$Injection,
    [switch]$Integrity, [switch]$Jailbreak, [switch]$Encryption,
    [string]$Report = ''
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "Protection Detection"

if (-not (Test-Path $TargetDir)) { Write-Error "Not found: $TargetDir"; exit 1 }

$searchAll = -not ($Obfuscation -or $Debugger -or $Injection -or $Integrity -or $Jailbreak -or $Encryption)
$findings = @()
$score = 0

# Gather content
$headerFile = Join-Path $TargetDir 'class-dump\headers.h'
$strFile = Join-Path $TargetDir 'strings\strings-all.txt'
$infoFile = Join-Path $TargetDir 'binary-info\info.txt'
$symFile = Join-Path $TargetDir 'binary-info\symbols.txt'
$secFile = Join-Path $TargetDir 'binary-info\sections.txt'

$headers = if (Test-Path $headerFile) { Get-Content $headerFile -Raw -ErrorAction SilentlyContinue } else { '' }
$strings = if (Test-Path $strFile) { Get-Content $strFile -Raw -ErrorAction SilentlyContinue } else { '' }
$binInfo = if (Test-Path $infoFile) { Get-Content $infoFile -Raw -ErrorAction SilentlyContinue } else { '' }
$symbols = if (Test-Path $symFile) { Get-Content $symFile -Raw -ErrorAction SilentlyContinue } else { '' }
$sections = if (Test-Path $secFile) { Get-Content $secFile -Raw -ErrorAction SilentlyContinue } else { '' }

function Add-Finding {
    param([string]$Cat, [string]$Name, [string]$Detail, [int]$Points)
    $script:findings += [PSCustomObject]@{Category=$Cat; Name=$Name; Detail=$Detail; Points=$Points}
    $script:score += $Points
}

# ─── Obfuscation ─────────────────────────────────────────────────────
if ($searchAll -or $Obfuscation) {
    Write-Host "  🔍 Obfuscation..." -ForegroundColor Yellow

    # Known obfuscation tools
    if ($strings -match 'iXGuard|ixguard') { Add-Finding 'Obfuscation' 'iXGuard detected' 'Commercial obfuscation tool' 3 }
    if ($strings -match 'SwiftShield|swift_shield') { Add-Finding 'Obfuscation' 'SwiftShield detected' 'Open-source Swift obfuscator' 2 }
    if ($strings -match 'obfuscator-llvm|OLLVM|o-llvm') { Add-Finding 'Obfuscation' 'OLLVM detected' 'LLVM-based obfuscation' 3 }
    if ($strings -match 'Arxan|arxan|ARXAN') { Add-Finding 'Obfuscation' 'Arxan/Digital.ai detected' 'Enterprise protection suite' 4 }
    if ($strings -match 'DexGuard|dexguard') { Add-Finding 'Obfuscation' 'DexGuard detected' 'GuardSquare protection' 3 }

    # Check class name obfuscation ratio
    if ($headers) {
        $classes = [regex]::Matches($headers, '@interface\s+(\w+)')
        $obfuscated = ($classes | Where-Object { $_.Groups[1].Value -match '^[a-z]{1,3}$|^[A-Z]{20,}$|^_[a-z0-9]{8,}$' }).Count
        $total = $classes.Count
        if ($total -gt 0) {
            $ratio = [math]::Round($obfuscated / $total * 100, 1)
            if ($ratio -gt 50) { Add-Finding 'Obfuscation' 'Heavy class name obfuscation' "$ratio% of classes appear obfuscated ($obfuscated/$total)" 2 }
            elseif ($ratio -gt 20) { Add-Finding 'Obfuscation' 'Partial class name obfuscation' "$ratio% obfuscated" 1 }
        }
    }

    # String encryption indicators
    if ($strings -match 'StringEncrypt|string_encrypt|decryptString') { Add-Finding 'Obfuscation' 'String encryption' 'Runtime string decryption detected' 2 }
}

# ─── Anti-Debugging ──────────────────────────────────────────────────
if ($searchAll -or $Debugger) {
    Write-Host "  🔍 Anti-debugging..." -ForegroundColor Yellow

    if ($strings -match 'ptrace|PT_DENY_ATTACH') { Add-Finding 'Anti-Debug' 'ptrace PT_DENY_ATTACH' 'Prevents debugger attachment' 2 }
    if ($strings -match 'sysctl.*P_TRACED|CTL_KERN.*KERN_PROC') { Add-Finding 'Anti-Debug' 'sysctl P_TRACED check' 'Detects attached debugger via sysctl' 2 }
    if ($symbols -match 'ptrace|sysctl') { Add-Finding 'Anti-Debug' 'Debug symbols imported' 'ptrace/sysctl in imports' 1 }
    if ($strings -match 'GDB|LLDB|debugserver') { Add-Finding 'Anti-Debug' 'Debugger name detection' 'Checks for known debugger processes' 1 }
    if ($strings -match 'SIGTRAP|signal.*handler') { Add-Finding 'Anti-Debug' 'Signal handler anti-debug' 'SIGTRAP-based debug detection' 1 }
    if ($strings -match 'isatty|getppid') { Add-Finding 'Anti-Debug' 'TTY/parent process check' 'Environment-based debug detection' 1 }
}

# ─── Dylib Injection Prevention ──────────────────────────────────────
if ($searchAll -or $Injection) {
    Write-Host "  🔍 Dylib injection prevention..." -ForegroundColor Yellow

    if ($sections -match '__RESTRICT|__restrict') { Add-Finding 'Injection' '__RESTRICT segment' 'Prevents DYLD_INSERT_LIBRARIES injection' 3 }
    if ($strings -match 'DYLD_INSERT_LIBRARIES') { Add-Finding 'Injection' 'DYLD env var check' 'Checks for dylib injection env vars' 2 }
    if ($strings -match '_dyld_image_count|_dyld_get_image_name') { Add-Finding 'Injection' 'Loaded library enumeration' 'Validates loaded dylibs at runtime' 2 }
    if ($strings -match 'Substrate|substrate|CydiaSubstrate') { Add-Finding 'Injection' 'Substrate detection' 'Detects Cydia Substrate hooking' 2 }
    if ($strings -match 'frida|FRIDA|FridaGadget') { Add-Finding 'Injection' 'Frida detection' 'Detects Frida instrumentation' 2 }
    if ($strings -match 'Objection|objection') { Add-Finding 'Injection' 'Objection detection' 'Detects objection toolkit' 1 }
}

# ─── Integrity Checks ───────────────────────────────────────────────
if ($searchAll -or $Integrity) {
    Write-Host "  🔍 Integrity checks..." -ForegroundColor Yellow

    if ($strings -match 'SecCodeCheckValidity|SecStaticCodeCheckValidity') { Add-Finding 'Integrity' 'Code signing verification' 'Runtime codesign validation' 3 }
    if ($strings -match 'embedded\.mobileprovision') { Add-Finding 'Integrity' 'Provisioning profile check' 'Validates provisioning at runtime' 1 }
    if ($strings -match 'kSecODOriginalTeamIdentifier|teamID') { Add-Finding 'Integrity' 'Team ID verification' 'Checks signing team identity' 2 }
    if ($strings -match 'DCAppAttestService|DCDevice') { Add-Finding 'Integrity' 'App Attest / DeviceCheck' 'Apple server-side attestation' 3 }
    if ($strings -match 'receiptURL|appStoreReceiptURL|SKReceiptRefreshRequest') { Add-Finding 'Integrity' 'App Store receipt validation' 'Verifies purchase/install receipt' 2 }
}

# ─── Jailbreak Detection ────────────────────────────────────────────
if ($searchAll -or $Jailbreak) {
    Write-Host "  🔍 Jailbreak detection..." -ForegroundColor Yellow

    $jbPaths = @('Cydia.app','Sileo.app','checkra1n','unc0ver','Zebra.app','/bin/bash','/usr/sbin/sshd','/etc/apt','/usr/bin/ssh','cydia://','sileo://')
    $jbFound = 0
    foreach ($p in $jbPaths) {
        if ($strings -match [regex]::Escape($p)) { $jbFound++ }
    }
    if ($jbFound -ge 5) { Add-Finding 'Jailbreak' 'Comprehensive JB detection' "$jbFound jailbreak indicators found" 3 }
    elseif ($jbFound -ge 2) { Add-Finding 'Jailbreak' 'Basic JB detection' "$jbFound indicators found" 2 }
    elseif ($jbFound -ge 1) { Add-Finding 'Jailbreak' 'Minimal JB detection' "$jbFound indicator found" 1 }

    if ($strings -match 'IOSSecuritySuite|amIJailbroken') { Add-Finding 'Jailbreak' 'IOSSecuritySuite' 'Dedicated JB detection library' 2 }
    if ($strings -match 'fork\(\)|canFork') { Add-Finding 'Jailbreak' 'Sandbox escape test (fork)' 'Tests if sandbox is intact' 1 }
}

# ─── Binary Encryption ──────────────────────────────────────────────
if ($searchAll -or $Encryption) {
    Write-Host "  🔍 Binary encryption..." -ForegroundColor Yellow

    if ($binInfo -match 'crypto.*1|cryptid.*1|LC_ENCRYPTION_INFO') { Add-Finding 'Encryption' 'FairPlay DRM' 'Binary is encrypted (needs decryption for full analysis)' 1 }
    if ($strings -match 'LC_ENCRYPTION_INFO_64') { Add-Finding 'Encryption' '64-bit encryption header' 'Modern FairPlay encryption' 1 }
}

# ─── Output ──────────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

$grouped = $findings | Group-Object -Property Category
foreach ($g in $grouped) {
    Write-Host ""
    Write-Host "  [$($g.Name)]" -ForegroundColor Yellow
    foreach ($f in $g.Group) {
        Write-Host "    ✓ $($f.Name) (+$($f.Points))" -ForegroundColor Green
        Write-Host "      $($f.Detail)" -ForegroundColor Gray
    }
}

# Protection Score
Write-Host ""
$scoreLabel = switch ($true) {
    ($score -ge 15) { '🛡️  HEAVILY PROTECTED'; break }
    ($score -ge 10) { '🔒 Well protected'; break }
    ($score -ge 5)  { '🔓 Moderately protected'; break }
    ($score -ge 1)  { '⚠️  Lightly protected'; break }
    default         { '❌ UNPROTECTED' }
}
$scoreColor = switch ($true) {
    ($score -ge 15) { 'Green' } ($score -ge 10) { 'Cyan' } ($score -ge 5) { 'Yellow' } default { 'Red' }
}
Write-Host "  Protection Score: $score/20 — $scoreLabel" -ForegroundColor $scoreColor
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

# Report
if ($Report) {
    $rc = @("# iOS Protection Detection Report","","**Score**: $score/20 — $scoreLabel","**Generated**: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')","")
    $rc += "| Category | Protection | Points | Detail |"
    $rc += "|----------|-----------|--------|--------|"
    foreach ($f in $findings) { $rc += "| $($f.Category) | $($f.Name) | +$($f.Points) | $($f.Detail) |" }
    $rc | Out-File -FilePath $Report -Encoding utf8
    Write-Host "  Report saved: $Report" -ForegroundColor Green
}

exit 0
