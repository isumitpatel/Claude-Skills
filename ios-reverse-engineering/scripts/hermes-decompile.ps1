<#
.SYNOPSIS
    Detect Hermes bytecode bundles in an extracted iOS app and decompile them
    back to JavaScript using hermes-dec.
.DESCRIPTION
    React Native apps built with the Hermes engine ship the JS bundle compiled to
    Hermes bytecode. On iOS this is usually `main.jsbundle` inside the .app (it may
    also appear as *.bundle / *.hbc). After IPA extraction these are unreadable
    binaries. This script finds them, runs hermes-dec, writes
    <name>.decompiled.js next to each bundle, and (by default) keeps the original
    as <name>.<ext>.orig.

    hermes-dec source: https://github.com/P1sec/hermes-dec
    Locate via $env:HERMES_DEC_PATH or common install paths.

    Usage:
      & hermes-decompile.ps1 <analysis-dir-or-bundle-file> [-Force] [-NoBackup]
#>
param(
    [Parameter(Position=0)]
    [string]$Path,
    [Alias('h')]
    [switch]$Help,
    [switch]$NoBackup,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_resolve-root.ps1"

function Show-Usage {
    Write-Host @"
Usage: hermes-decompile.ps1 [OPTIONS] <directory-or-file>

Scan an extracted iOS app directory (or a single file) for Hermes bytecode
bundles (main.jsbundle / *.bundle / *.hbc) and decompile them to JavaScript.

Arguments:
  <directory-or-file>   Path to the analysis output dir, the .app, or a bundle file

Options:
  -NoBackup    Don't keep the original bundle as <name>.<ext>.orig
  -Force       Overwrite existing .decompiled.js output
  -Help        Show this help

Environment:
  HERMES_DEC_PATH   Path to hermes-dec's hbc_decompiler.py (else common paths searched)

Examples:
  .\hermes-decompile.ps1 E:\IPA\reelcinemas-analysis
  .\hermes-decompile.ps1 ...\Payload\MyApp.app\main.jsbundle
"@
    exit 0
}

if ($Help) { Show-Usage }
if (-not $Path) { Write-Host "Error: No path specified." -ForegroundColor Red; Show-Usage }
if (-not (Test-Path $Path)) { Write-Host "Error: Path not found: $Path" -ForegroundColor Red; exit 1 }

Write-SkillBanner "Hermes Bundle Decompile"

# --- Locate python ---
function Find-Python {
    foreach ($name in @('python', 'python3', 'py')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }
    return $null
}

# --- Locate hermes-dec ---
function Find-HermesDec {
    if ($env:HERMES_DEC_PATH -and (Test-Path $env:HERMES_DEC_PATH -ErrorAction SilentlyContinue)) {
        return $env:HERMES_DEC_PATH
    }
    $candidates = @(
        "$env:USERPROFILE\.local\share\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
        "$env:USERPROFILE\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
        "D:\Sumit Patel\Tools\tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
        "C:\Tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py"
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c -ErrorAction SilentlyContinue)) { return $c }
    }
    $cmd = Get-Command hbc-decompiler -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

# --- Hermes magic detection (8-byte magic: c6 1f bc 03 c1 03 00 00) ---
function Test-HermesBytecode {
    param([string]$File)
    try {
        $fs = [IO.File]::OpenRead($File)
        try {
            $buf = New-Object byte[] 8
            $read = $fs.Read($buf, 0, 8)
        } finally { $fs.Close() }
        if ($read -lt 8) { return $false }
        return ($buf[0] -eq 0xC6 -and $buf[1] -eq 0x1F -and $buf[2] -eq 0xBC -and $buf[3] -eq 0x03)
    } catch { return $false }
}

# --- Find candidate bundles (iOS: main.jsbundle is the common name) ---
$candidates = @()
if (Test-Path $Path -PathType Container) {
    $candidates = Get-ChildItem -Path $Path -Recurse -File -Include '*.jsbundle', '*.bundle', '*.hbc' -ErrorAction SilentlyContinue
} else {
    $candidates = @(Get-Item $Path)
}

if ($candidates.Count -eq 0) {
    Write-Host "No .jsbundle / .bundle / .hbc files found under: $Path"
    exit 0
}

Write-Host "Found $($candidates.Count) candidate file(s)."

$hermesFiles = @()
$plainFiles = @()
foreach ($f in $candidates) {
    if (Test-HermesBytecode -File $f.FullName) { $hermesFiles += $f } else { $plainFiles += $f }
}
foreach ($f in $plainFiles) {
    Write-Host "[SKIP] $($f.Name) - not Hermes bytecode (plain JS / asset bundle / unknown)"
}
if ($hermesFiles.Count -eq 0) {
    Write-Host ""
    Write-Host "No Hermes-encoded bundles to decompile (this app may use JSC, or be native Swift/ObjC)."
    exit 0
}

Write-Host ""
Write-Host "Hermes bytecode bundles detected: $($hermesFiles.Count)"
foreach ($f in $hermesFiles) { Write-Host "  - $($f.FullName)" }
Write-Host ""

# --- Verify deps ---
$python = Find-Python
if (-not $python) {
    Write-Host "Error: Python not found in PATH. Install Python 3.8+ to use hermes-dec." -ForegroundColor Red
    exit 1
}
$hermesDec = Find-HermesDec
if (-not $hermesDec) {
    Write-Host "Error: hermes-dec not found." -ForegroundColor Red
    Write-Host "Set HERMES_DEC_PATH to the absolute path of hbc_decompiler.py," -ForegroundColor Red
    Write-Host "or install hermes-dec:  install-dep.ps1 hermes-dec" -ForegroundColor Red
    exit 1
}

Write-Host "Python:     $python"
Write-Host "hermes-dec: $hermesDec"
Write-Host ""

# --- Decompile each bundle ---
$success = 0; $failed = 0
foreach ($f in $hermesFiles) {
    $src  = $f.FullName
    $dir  = $f.DirectoryName
    $stem = [IO.Path]::GetFileNameWithoutExtension($f.Name)
    $outJs = Join-Path $dir "$stem.decompiled.js"

    if ((Test-Path $outJs) -and -not $Force) {
        Write-Host "[SKIP] $outJs already exists (use -Force to overwrite)"
        continue
    }

    Write-Host "[RUN ] $($f.Name) -> ${stem}.decompiled.js  (large bundles can take a few minutes)"
    $errFile = Join-Path ([IO.Path]::GetTempPath()) "hermes-dec-$([Guid]::NewGuid().ToString('N')).err"
    $exitCode = 1
    try {
        $stderr = & $python $hermesDec $src $outJs 2>&1
        $exitCode = $LASTEXITCODE
        if ($stderr) { $stderr | Out-File -FilePath $errFile -Encoding utf8 }
    } catch {
        Write-Host "[FAIL] $($f.Name): $($_.Exception.Message)" -ForegroundColor Red
        $failed++
        Remove-Item $errFile -ErrorAction SilentlyContinue
        continue
    }

    if ($exitCode -eq 0 -and (Test-Path $outJs) -and (Get-Item $outJs).Length -gt 0) {
        $size = '{0:N1} KB' -f ((Get-Item $outJs).Length / 1KB)
        Write-Host "[OK  ] ${stem}.decompiled.js ($size)" -ForegroundColor Green
        if (-not $NoBackup) {
            $backup = "$src.orig"
            if (-not (Test-Path $backup)) {
                Copy-Item -LiteralPath $src -Destination $backup
                Write-Host "       original backed up to $([IO.Path]::GetFileName($backup))"
            }
        }
        $success++
    } else {
        Write-Host "[FAIL] $($f.Name) (exit $exitCode)" -ForegroundColor Red
        if (Test-Path $errFile) {
            $errText = Get-Content $errFile -Raw -ErrorAction SilentlyContinue
            if ($errText) { Write-Host ($errText.Substring(0,[Math]::Min(2000,$errText.Length))) -ForegroundColor Red }
        }
        $failed++
    }
    Remove-Item $errFile -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "=== Hermes decompile summary ==="
Write-Host "Success: $success"
Write-Host "Failed:  $failed"
Write-Host ""
Write-Host "Decompiled JS is register-based pseudocode (Hermes is a register VM) but fully"
Write-Host "greppable — search it for fetch()/axios/URLs/secrets in the API + secret phases."
if ($failed -gt 0) { exit 1 }
exit 0
