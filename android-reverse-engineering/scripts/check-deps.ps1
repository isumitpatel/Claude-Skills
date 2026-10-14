# check-deps.ps1 -- Verify dependencies and report what's missing
# Output includes machine-readable INSTALL_REQUIRED/INSTALL_OPTIONAL lines.
$ErrorActionPreference = 'Stop'

# Refresh PATH from user environment so we pick up tools installed in the same session
$userPath = [Environment]::GetEnvironmentVariable('PATH', 'User')
if ($userPath) {
    foreach ($dir in $userPath -split ';') {
        if ($dir -and $env:PATH -notlike "*$dir*") {
            $env:PATH = "$dir;$env:PATH"
        }
    }
}

# Fallback Java path -- used if Java 17+ is not found on PATH
$JAVA_FALLBACK_PATHS = @(
    'C:\Program Files\Java\jdk-17.0.10\bin',
    'C:\Program Files\Java\jdk-17\bin'
)

function Test-Java17Available {
    $jb = Get-Command java -ErrorAction SilentlyContinue
    if (-not $jb) { return $false }
    $vOut = & java -version 2>&1 | Select-Object -First 1
    $vStr = "$vOut"
    if ($vStr -match '"(\d+)') {
        $v = [int]$Matches[1]
        if ($v -eq 1 -and $vStr -match '"1\.(\d+)') { $v = [int]$Matches[1] }
        return ($v -ge 17)
    }
    return $false
}

if (-not (Test-Java17Available)) {
    foreach ($fb in $JAVA_FALLBACK_PATHS) {
        if (Test-Path (Join-Path $fb 'java.exe')) {
            Write-Host "[INFO] Java 17+ not on PATH -- using fallback: $fb"
            $env:PATH = "$fb;$env:PATH"
            $env:JAVA_HOME = Split-Path $fb -Parent
            break
        }
    }
}

$REQUIRED_JAVA_MAJOR = 17
$errors = 0
$missingRequired = @()
$missingOptional = @()

Write-Host "=== Android Reverse Engineering: Dependency Check ==="
Write-Host ""

# --- Java ---
$javaOk = $false
$javaBin = Get-Command java -ErrorAction SilentlyContinue
if ($javaBin) {
    $javaVersionOutput = & java -version 2>&1 | Select-Object -First 1
    $javaVersionStr = "$javaVersionOutput"
    if ($javaVersionStr -match '"(\d+)') {
        $javaVersion = [int]$Matches[1]
        if ($javaVersion -eq 1 -and $javaVersionStr -match '"1\.(\d+)') {
            $javaVersion = [int]$Matches[1]
        }
        if ($javaVersion -ge $REQUIRED_JAVA_MAJOR) {
            Write-Host "[OK] Java $javaVersion detected"
            $javaOk = $true
        } else {
            Write-Host "[WARN] Java detected but version $javaVersion is below $REQUIRED_JAVA_MAJOR"
            $errors++
            $missingRequired += "java"
        }
    } else {
        Write-Host "[WARN] Java detected but could not parse version from: $javaVersionStr"
        $errors++
        $missingRequired += "java"
    }
} else {
    Write-Host "[MISSING] Java is not installed or not in PATH"
    $errors++
    $missingRequired += "java"
}

# --- jadx ---
$jadxBin = Get-Command jadx -ErrorAction SilentlyContinue
if (-not $jadxBin) {
    # Check common Windows install locations
    $jadxCandidates = @(
        "$env:USERPROFILE\.local\share\jadx\bin\jadx.bat",
        "$env:USERPROFILE\jadx\bin\jadx.bat",
        "$env:LOCALAPPDATA\jadx\bin\jadx.bat"
    )
    foreach ($c in $jadxCandidates) {
        if (Test-Path $c) {
            $jadxBin = $c
            break
        }
    }
}
if ($jadxBin) {
    try {
        $jadxCmd = if ($jadxBin -is [string]) { $jadxBin } else { 'jadx' }
        $jadxVersion = & $jadxCmd --version 2>$null
        Write-Host "[OK] jadx $jadxVersion detected"
    } catch {
        Write-Host "[OK] jadx detected"
    }
} else {
    Write-Host "[MISSING] jadx is not installed or not in PATH"
    $errors++
    $missingRequired += "jadx"
}

# --- Fernflower / Vineflower ---
$ffFound = $false
$vineflowerBin = Get-Command vineflower -ErrorAction SilentlyContinue
$fernflowerBin = Get-Command fernflower -ErrorAction SilentlyContinue
if ($vineflowerBin) {
    Write-Host "[OK] vineflower CLI detected"
    $ffFound = $true
} elseif ($fernflowerBin) {
    Write-Host "[OK] fernflower CLI detected"
    $ffFound = $true
} else {
    $ffCandidates = @(
        $env:FERNFLOWER_JAR_PATH,
        "$env:USERPROFILE\.local\share\vineflower\vineflower.jar",
        "$env:USERPROFILE\fernflower\build\libs\fernflower.jar",
        "$env:USERPROFILE\vineflower\build\libs\vineflower.jar",
        "$env:USERPROFILE\fernflower\fernflower.jar",
        "$env:USERPROFILE\vineflower\vineflower.jar"
    )
    foreach ($candidate in $ffCandidates) {
        if ($candidate -and (Test-Path $candidate -ErrorAction SilentlyContinue)) {
            Write-Host "[OK] Fernflower/Vineflower JAR found: $candidate"
            $ffFound = $true
            break
        }
    }
}
if (-not $ffFound) {
    Write-Host "[MISSING] Fernflower/Vineflower not found (optional - better output on complex Java code)"
    $missingOptional += "vineflower"
}

# --- dex2jar ---
$d2jBin = Get-Command d2j-dex2jar -ErrorAction SilentlyContinue
if (-not $d2jBin) {
    $d2jBin = Get-Command d2j-dex2jar.bat -ErrorAction SilentlyContinue
}
if ($d2jBin) {
    Write-Host "[OK] dex2jar detected"
} else {
    Write-Host "[MISSING] dex2jar not found (optional - needed to use Fernflower on APK/DEX files)"
    $missingOptional += "dex2jar"
}

# --- Optional: apktool ---
if (Get-Command apktool -ErrorAction SilentlyContinue) {
    Write-Host "[OK] apktool detected (optional)"
} else {
    Write-Host "[MISSING] apktool not found (optional - useful for resource decoding)"
    $missingOptional += "apktool"
}

# --- Optional: adb ---
if (Get-Command adb -ErrorAction SilentlyContinue) {
    Write-Host "[OK] adb detected (optional)"
} else {
    Write-Host "[MISSING] adb not found (optional - useful for pulling APKs from devices)"
    $missingOptional += "adb"
}

# --- Optional: Python (for hermes-dec) ---
$pyBin = $null
foreach ($n in @('python', 'python3', 'py')) {
    $c = Get-Command $n -ErrorAction SilentlyContinue
    if ($c) { $pyBin = $c; break }
}
if ($pyBin) {
    Write-Host "[OK] Python detected (used by hermes-dec for React Native Hermes bundles)"
} else {
    Write-Host "[MISSING] Python not found (optional - needed for Hermes bundle decompile)"
    $missingOptional += "python"
}

# --- Optional: strings utility (for native .so analysis) ---
if (Get-Command strings -ErrorAction SilentlyContinue) {
    Write-Host "[OK] strings detected (used by find-native-strings)"
} else {
    Write-Host "[MISSING] strings not found (optional - faster native .so scan; Sysinternals strings.exe works too)"
    $missingOptional += "strings"
}

# --- Optional: hermes-dec ---
$hermesFound = $false
$hermesCandidates = @(
    $env:HERMES_DEC_PATH,
    "$env:USERPROFILE\.local\share\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
    "$env:USERPROFILE\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
    "D:\Sumit Patel\Tools\tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py",
    "C:\Tools\hermes-dec\src\hermes_dec\decompilation\hbc_decompiler.py"
)
foreach ($candidate in $hermesCandidates) {
    if ($candidate -and (Test-Path $candidate -ErrorAction SilentlyContinue)) {
        Write-Host "[OK] hermes-dec found: $candidate"
        $hermesFound = $true
        break
    }
}
if (-not $hermesFound -and (Get-Command hbc-decompiler -ErrorAction SilentlyContinue)) {
    Write-Host "[OK] hermes-dec CLI (hbc-decompiler) detected"
    $hermesFound = $true
}
if (-not $hermesFound) {
    Write-Host "[MISSING] hermes-dec not found (optional - decodes React Native Hermes .bundle/.hbc)"
    $missingOptional += "hermes-dec"
}

# --- Machine-readable summary ---
Write-Host ""
foreach ($dep in $missingRequired) {
    Write-Host "INSTALL_REQUIRED:$dep"
}
foreach ($dep in $missingOptional) {
    Write-Host "INSTALL_OPTIONAL:$dep"
}

Write-Host ""
if ($errors -gt 0) {
    Write-Host "*** $($missingRequired.Count) required dependency/ies missing. ***"
    Write-Host "Run install-dep.ps1 <name> to install, or see references/setup-guide.md."
    exit 1
} else {
    if ($missingOptional.Count -gt 0) {
        Write-Host "Required dependencies OK. $($missingOptional.Count) optional dependency/ies missing."
        Write-Host "Run install-dep.ps1 <name> to install optional tools."
    } else {
        Write-Host "All dependencies are installed. Ready to decompile."
    }
    exit 0
}
