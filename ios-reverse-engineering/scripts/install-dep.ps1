<#
.SYNOPSIS
    Install a missing dependency for iOS reverse engineering.
.DESCRIPTION
    Installs the specified tool using scoop, winget, choco, or direct download.
    Usage: & install-dep.ps1 <dependency-name>
    Supported: python, ipsw, radare2, rizin, ghidra, 7zip, strings
.PARAMETER Dep
    Name of the dependency to install.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [ValidateSet('python','ipsw','radare2','rizin','ghidra','7zip','strings','hermes-dec')]
    [string]$Dep
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "Install: $Dep"

function Test-Command { param([string]$n) $null -ne (Get-Command $n -ErrorAction SilentlyContinue) }

$hasScoop  = Test-Command 'scoop'
$hasWinget = Test-Command 'winget'
$hasChoco  = Test-Command 'choco'

function Install-WithScoop {
    param([string]$Pkg, [string]$Bucket = '', [string]$BucketUrl = '')
    if (-not $hasScoop) { return $false }
    try {
        if ($Bucket -and $BucketUrl) {
            Write-Host "  Adding scoop bucket: $Bucket..." -ForegroundColor Yellow
            & scoop bucket add $Bucket $BucketUrl 2>$null
        }
        Write-Host "  Installing via scoop: $Pkg..." -ForegroundColor Yellow
        & scoop install $Pkg
        return $LASTEXITCODE -eq 0
    } catch { return $false }
}

function Install-WithWinget {
    param([string]$Pkg)
    if (-not $hasWinget) { return $false }
    try {
        Write-Host "  Installing via winget: $Pkg..." -ForegroundColor Yellow
        & winget install --accept-package-agreements --accept-source-agreements $Pkg
        return $LASTEXITCODE -eq 0
    } catch { return $false }
}

function Install-WithChoco {
    param([string]$Pkg)
    if (-not $hasChoco) { return $false }
    try {
        Write-Host "  Installing via choco: $Pkg..." -ForegroundColor Yellow
        & choco install $Pkg -y
        return $LASTEXITCODE -eq 0
    } catch { return $false }
}

function Install-Direct {
    param([string]$Url, [string]$FileName, [string]$ExtractTo)
    $dlDir = Join-Path $env:USERPROFILE '.local\share'
    $binDir = Join-Path $env:USERPROFILE '.local\bin'
    New-Item -ItemType Directory -Path $dlDir -Force | Out-Null
    New-Item -ItemType Directory -Path $binDir -Force | Out-Null

    $dlPath = Join-Path $dlDir $FileName
    Write-Host "  Downloading $Url..." -ForegroundColor Yellow
    Invoke-WebRequest -Uri $Url -OutFile $dlPath -UseBasicParsing

    if ($FileName -match '\.(zip|tar\.gz|tgz)$') {
        $extractDir = Join-Path $dlDir $ExtractTo
        Write-Host "  Extracting to $extractDir..." -ForegroundColor Yellow
        Expand-Archive -Path $dlPath -DestinationPath $extractDir -Force
        # Add to PATH
        $currentPath = [System.Environment]::GetEnvironmentVariable('Path', 'User')
        if ($currentPath -notlike "*$extractDir*") {
            [System.Environment]::SetEnvironmentVariable('Path', "$extractDir;$currentPath", 'User')
            $env:Path = "$extractDir;$env:Path"
            Write-Host "  Added $extractDir to PATH" -ForegroundColor Green
        }
    }

    # Also ensure .local\bin is in PATH
    $currentPath = [System.Environment]::GetEnvironmentVariable('Path', 'User')
    if ($currentPath -notlike "*$binDir*") {
        [System.Environment]::SetEnvironmentVariable('Path', "$binDir;$currentPath", 'User')
        $env:Path = "$binDir;$env:Path"
    }

    return $true
}

switch ($Dep) {
    'python' {
        $ok = Install-WithWinget 'Python.Python.3.12'
        if (-not $ok) { $ok = Install-WithScoop 'python' }
        if (-not $ok) { $ok = Install-WithChoco 'python3' }
        if (-not $ok) {
            Write-Host "  ❌ Auto-install failed. Install manually from https://python.org/downloads/" -ForegroundColor Red
            exit 2
        }
    }
    'ipsw' {
        # ipsw requires the blacktop scoop bucket
        $ok = Install-WithScoop 'blacktop/ipsw' -Bucket 'blacktop' -BucketUrl 'https://github.com/blacktop/scoop-bucket.git'
        if (-not $ok) {
            Write-Host "  ℹ️  Scoop failed or not available. Trying direct download..." -ForegroundColor Yellow
            Write-Host "  ❌ Please install scoop first (https://scoop.sh) then run:" -ForegroundColor Red
            Write-Host "     scoop bucket add blacktop https://github.com/blacktop/scoop-bucket.git" -ForegroundColor White
            Write-Host "     scoop install blacktop/ipsw" -ForegroundColor White
            exit 2
        }
    }
    'radare2' {
        $ok = Install-WithScoop 'radare2'
        if (-not $ok) { $ok = Install-WithChoco 'radare2' }
        if (-not $ok) { $ok = Install-WithWinget 'radare2' }
        if (-not $ok) {
            Write-Host "  ❌ Auto-install failed. Install from https://github.com/radareorg/radare2/releases" -ForegroundColor Red
            exit 2
        }
    }
    'rizin' {
        $ok = Install-WithScoop 'rizin'
        if (-not $ok) { $ok = Install-WithChoco 'rizin' }
        if (-not $ok) { $ok = Install-WithWinget 'rizin' }
        if (-not $ok) {
            Write-Host "  ❌ Auto-install failed. Install from https://github.com/rizinorg/rizin/releases" -ForegroundColor Red
            exit 2
        }
    }
    'ghidra' {
        $ok = Install-WithScoop 'ghidra'
        if (-not $ok) { $ok = Install-WithChoco 'ghidra' }
        if (-not $ok) {
            Write-Host "  ❌ Auto-install failed. Install from https://ghidra-sre.org/" -ForegroundColor Red
            Write-Host "  Set GHIDRA_HOME env var to the install directory." -ForegroundColor Yellow
            exit 2
        }
    }
    '7zip' {
        $ok = Install-WithScoop '7zip'
        if (-not $ok) { $ok = Install-WithWinget '7zip.7zip' }
        if (-not $ok) { $ok = Install-WithChoco '7zip' }
        if (-not $ok) {
            Write-Host "  ❌ Auto-install failed. Install from https://7-zip.org/" -ForegroundColor Red
            exit 2
        }
    }
    'strings' {
        $ok = Install-WithScoop 'sysinternals'
        if (-not $ok) { $ok = Install-WithChoco 'sysinternals' }
        if (-not $ok) {
            Write-Host "  ❌ Download from https://learn.microsoft.com/en-us/sysinternals/downloads/strings" -ForegroundColor Red
            exit 2
        }
    }
    'hermes-dec' {
        # React Native Hermes bundle decompiler (P1sec/hermes-dec) — git clone, pure Python
        $existing = @(
            $env:HERMES_DEC_PATH,
            "$env:USERPROFILE\.local\share\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
            "D:\Sumit Patel\Tools\tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py"
        ) | Where-Object { $_ -and (Test-Path $_ -ErrorAction SilentlyContinue) }
        if ($existing) { Write-Host "  ✅ hermes-dec already present: $($existing[0])" -ForegroundColor Green; break }

        if (-not (Test-Command 'git')) {
            Write-Host "  ❌ git not found. Install git, or clone manually:" -ForegroundColor Red
            Write-Host "     git clone https://github.com/P1sec/hermes-dec" -ForegroundColor White
            exit 2
        }
        $dest = Join-Path $env:USERPROFILE '.local\share\hermes-dec'
        New-Item -ItemType Directory -Path (Split-Path $dest) -Force | Out-Null
        Write-Host "  Cloning P1sec/hermes-dec to $dest ..." -ForegroundColor Yellow
        & git clone --depth 1 https://github.com/P1sec/hermes-dec $dest
        $entry = Join-Path $dest 'src\hermes_dec\decompilation\hbc_decompiler.py'
        if (Test-Path $entry) {
            [Environment]::SetEnvironmentVariable('HERMES_DEC_PATH', $entry, 'User')
            $env:HERMES_DEC_PATH = $entry
            Write-Host "  ✅ hermes-dec installed; HERMES_DEC_PATH set to $entry" -ForegroundColor Green
        } else {
            Write-Host "  ❌ Clone finished but entry script not found at $entry" -ForegroundColor Red
            exit 1
        }
    }
}

Write-Host ""
Write-Host "  ✅ $Dep installation completed. Re-run check-deps.ps1 to verify." -ForegroundColor Green
exit 0
