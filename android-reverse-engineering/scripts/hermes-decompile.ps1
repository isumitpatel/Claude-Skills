# hermes-decompile.ps1 - Detect Hermes bytecode bundles in a decompiled APK
# and decompile them back to JavaScript using hermes-dec.
#
# React Native apps that ship with Hermes engine compile the JS bundle to
# Hermes bytecode (.hbc / .bundle). After APK decompilation these files sit
# in resources/assets/ as unreadable binaries. This script finds them, runs
# hermes-dec, writes <name>.decompiled.js next to each bundle, and renames
# the original to <name>.<ext>.orig as a backup.
#
# hermes-dec source: https://github.com/P1sec/hermes-dec
# Locate via $env:HERMES_DEC_PATH or common install paths.

param(
    [Parameter(Position=0)]
    [string]$Path,
    [Alias('h')]
    [switch]$Help,
    [switch]$NoBackup,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage: hermes-decompile.ps1 [OPTIONS] <directory-or-file>

Scan a decompiled APK directory (or a single file) for Hermes bytecode
bundles and decompile them back to JavaScript with hermes-dec.

Arguments:
  <directory-or-file>   Path to a decompiled APK directory (or a .bundle/.hbc file)

Options:
  -NoBackup    Don't keep the original bundle as <name>.<ext>.orig
  -Force       Overwrite existing .decompiled.js output
  -Help        Show this help

Environment:
  HERMES_DEC_PATH   Path to hermes-dec's hbc_decompiler.py
                    (default: search common install paths)

Examples:
  .\hermes-decompile.ps1 myapp-decompiled
  .\hermes-decompile.ps1 myapp-decompiled\base
  .\hermes-decompile.ps1 index.android.bundle
"@
    exit 0
}

if ($Help) { Show-Usage }
if (-not $Path) {
    Write-Host "Error: No path specified." -ForegroundColor Red
    Show-Usage
}
if (-not (Test-Path $Path)) {
    Write-Host "Error: Path not found: $Path" -ForegroundColor Red
    exit 1
}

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
    # Last resort: installed as a console script
    $cmd = Get-Command hbc-decompiler -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

# --- Hermes magic detection ---
# Hermes bytecode files start with the 8-byte magic `c6 1f bc 03 c1 03 00 00`.
# Plain Metro/JSC bundles start with text (ASCII) - we skip those.
function Test-HermesBytecode {
    param([string]$File)
    try {
        $fs = [IO.File]::OpenRead($File)
        try {
            $buf = New-Object byte[] 8
            $read = $fs.Read($buf, 0, 8)
        } finally {
            $fs.Close()
        }
        if ($read -lt 8) { return $false }
        return ($buf[0] -eq 0xC6 -and $buf[1] -eq 0x1F -and $buf[2] -eq 0xBC -and $buf[3] -eq 0x03)
    } catch {
        return $false
    }
}

# --- Find candidate bundles ---
$candidates = @()
if (Test-Path $Path -PathType Container) {
    $candidates = Get-ChildItem -Path $Path -Recurse -File -Include '*.bundle', '*.hbc' -ErrorAction SilentlyContinue
} else {
    $candidates = @(Get-Item $Path)
}

if ($candidates.Count -eq 0) {
    Write-Host "No .bundle or .hbc files found under: $Path"
    exit 0
}

Write-Host "=== Hermes Bundle Decompile ==="
Write-Host "Found $($candidates.Count) candidate file(s)."

# Classify each file
$hermesFiles = @()
$plainFiles = @()
foreach ($f in $candidates) {
    if (Test-HermesBytecode -File $f.FullName) {
        $hermesFiles += $f
    } else {
        $plainFiles += $f
    }
}

foreach ($f in $plainFiles) {
    Write-Host "[SKIP] $($f.FullName) - not Hermes bytecode (plain JS / unknown format)"
}

if ($hermesFiles.Count -eq 0) {
    Write-Host ""
    Write-Host "No Hermes-encoded bundles to decompile."
    exit 0
}

Write-Host ""
Write-Host "Hermes bytecode bundles detected: $($hermesFiles.Count)"
foreach ($f in $hermesFiles) { Write-Host "  - $($f.FullName)" }
Write-Host ""

# --- Verify deps only if we have work to do ---
$python = Find-Python
if (-not $python) {
    Write-Host "Error: Python not found in PATH. Install Python 3.8+ to use hermes-dec." -ForegroundColor Red
    exit 1
}
$hermesDec = Find-HermesDec
if (-not $hermesDec) {
    Write-Host "Error: hermes-dec not found." -ForegroundColor Red
    Write-Host "Set HERMES_DEC_PATH to the absolute path of hbc_decompiler.py" -ForegroundColor Red
    Write-Host "or install hermes-dec from https://github.com/P1sec/hermes-dec" -ForegroundColor Red
    Write-Host "Common locations searched:" -ForegroundColor Red
    Write-Host "  `$env:USERPROFILE\.local\share\hermes-dec\..." -ForegroundColor Red
    Write-Host "  `$env:USERPROFILE\hermes-dec\..." -ForegroundColor Red
    exit 1
}

Write-Host "Python:     $python"
Write-Host "hermes-dec: $hermesDec"
Write-Host ""

# --- Decompile each bundle ---
$success = 0
$failed = 0
foreach ($f in $hermesFiles) {
    $src = $f.FullName
    $dir = $f.DirectoryName
    $stem = [IO.Path]::GetFileNameWithoutExtension($f.Name)
    $outJs = Join-Path $dir "$stem.decompiled.js"

    if ((Test-Path $outJs) -and -not $Force) {
        Write-Host "[SKIP] $outJs already exists (use -Force to overwrite)"
        continue
    }

    Write-Host "[RUN ] $($f.Name) -> ${stem}.decompiled.js"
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
        Write-Host "[OK  ] ${stem}.decompiled.js ($size)"
        if (-not $NoBackup) {
            $backup = "$src.orig"
            if (-not (Test-Path $backup)) {
                Move-Item -LiteralPath $src -Destination $backup
                Write-Host "       original moved to $([IO.Path]::GetFileName($backup))"
            }
        }
        $success++
    } else {
        Write-Host "[FAIL] $($f.Name) (exit $exitCode)" -ForegroundColor Red
        if (Test-Path $errFile) {
            $errText = Get-Content $errFile -Raw -ErrorAction SilentlyContinue
            if ($errText) { Write-Host $errText -ForegroundColor Red }
        }
        $failed++
    }
    Remove-Item $errFile -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "=== Hermes decompile summary ==="
Write-Host "Success: $success"
Write-Host "Failed:  $failed"
if ($failed -gt 0) { exit 1 }
exit 0
