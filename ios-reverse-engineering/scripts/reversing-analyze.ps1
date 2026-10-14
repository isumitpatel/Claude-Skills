<#
.SYNOPSIS
    Deep binary analysis using radare2/rizin or Ghidra headless.
.DESCRIPTION
    Performs binary-level analysis: function listing, disassembly, decompilation,
    cross-references, call graphs, crypto/auth/network code analysis.
    Usage: & reversing-analyze.ps1 <binary> [-Output <dir>] [-Quick] [-Secrets] [-Tool <r2|rizin|ghidra>]
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$Binary,
    [Alias('o')][string]$Output = '',
    [switch]$Quick, [switch]$Secrets, [switch]$Network,
    [switch]$Crypto, [switch]$Auth, [switch]$Entropy,
    [string]$Decompile = '', [string]$DecompilePattern = '',
    [string]$XRefs = '', [string]$CallGraph = '',
    [ValidateSet('r2','rizin','ghidra','auto')][string]$Tool = 'auto'
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "Binary Reversing"

if (-not (Test-Path $Binary)) { Write-Error "Binary not found: $Binary"; exit 1 }
if (-not $Output) { $Output = "$(Split-Path $Binary -Parent)\reversing" }
New-Item -ItemType Directory -Path $Output -Force | Out-Null

# ─── Detect tool ─────────────────────────────────────────────────────
$r2Cmd = $null
if ($Tool -eq 'auto' -or $Tool -eq 'r2') {
    if (Get-Command 'r2' -ErrorAction SilentlyContinue) { $r2Cmd = 'r2'; $Tool = 'r2' }
}
if (-not $r2Cmd -and ($Tool -eq 'auto' -or $Tool -eq 'rizin')) {
    if (Get-Command 'rizin' -ErrorAction SilentlyContinue) { $r2Cmd = 'rizin'; $Tool = 'rizin' }
}

$ghidraPath = $null
if ($Tool -eq 'auto' -or $Tool -eq 'ghidra') {
    $ghidraSearchPaths = @($env:GHIDRA_HOME, "$env:USERPROFILE\ghidra", "$env:ProgramFiles\Ghidra", "C:\ghidra")
    if (Get-Command 'scoop' -ErrorAction SilentlyContinue) {
        $sp = & scoop prefix ghidra 2>$null; if ($sp) { $ghidraSearchPaths += $sp }
    }
    foreach ($gp in $ghidraSearchPaths) {
        if ($gp -and (Test-Path (Join-Path $gp 'support\analyzeHeadless.bat'))) { $ghidraPath = $gp; break }
    }
    if ($ghidraPath -and $Tool -eq 'auto' -and -not $r2Cmd) { $Tool = 'ghidra' }
}

if (-not $r2Cmd -and -not $ghidraPath) {
    Write-Error "No reversing tool found. Install radare2: & install-dep.ps1 radare2"
    exit 1
}

Write-Host "  Tool: $Tool" -ForegroundColor Cyan
Write-Host "  Binary: $Binary" -ForegroundColor White
Write-Host "  Output: $Output" -ForegroundColor White

# ─── radare2/rizin Analysis ──────────────────────────────────────────
if ($Tool -eq 'r2' -or $Tool -eq 'rizin') {
    function Run-R2 {
        param([string]$Commands, [string]$OutFile)
        $result = echo $Commands | & $r2Cmd -q0 $Binary 2>&1
        if ($OutFile) { $result | Out-File (Join-Path $Output $OutFile) -Encoding utf8 }
        return $result
    }

    if ($Quick) {
        Write-Host "  [Quick] Functions + strings + imports..." -ForegroundColor Yellow
        Run-R2 'aa;afl' 'functions.txt'
        Run-R2 'iz' 'strings.txt'
        Run-R2 'ii' 'imports.txt'
        Write-Host "  ✅ Quick analysis done" -ForegroundColor Green
    } else {
        # Full analysis
        Write-Host "  [1/8] Analyzing binary (this may take a while)..." -ForegroundColor Yellow
        Run-R2 'aaa' $null  # Full analysis

        Write-Host "  [2/8] Functions..." -ForegroundColor Yellow
        Run-R2 'afl' 'functions-all.txt'

        Write-Host "  [3/8] Strings..." -ForegroundColor Yellow
        Run-R2 'izz' 'strings-all.txt'

        Write-Host "  [4/8] Imports..." -ForegroundColor Yellow
        Run-R2 'ii' 'imports.txt'

        Write-Host "  [5/8] Exports..." -ForegroundColor Yellow
        Run-R2 'iE' 'exports.txt'

        Write-Host "  [6/8] Sections..." -ForegroundColor Yellow
        Run-R2 'iS' 'sections.txt'

        Write-Host "  [7/8] Classes (ObjC)..." -ForegroundColor Yellow
        Run-R2 'icj' 'classes.json'

        Write-Host "  [8/8] Entry points..." -ForegroundColor Yellow
        Run-R2 'ie' 'entrypoints.txt'
    }

    # Targeted analysis
    if ($Secrets) {
        Write-Host "  [Secrets] Scanning for credential-handling functions..." -ForegroundColor Yellow
        Run-R2 'afl~+secret+key+password+token+credential+encrypt+decrypt+hash+sign' 'functions-secrets.txt'
        Run-R2 'izz~+password+secret+key+token+api_key+apikey+AWS+firebase+Bearer' 'strings-secrets.txt'
    }

    if ($Network) {
        Write-Host "  [Network] Scanning networking functions..." -ForegroundColor Yellow
        Run-R2 'afl~+URL+http+request+session+socket+connect+send+recv+fetch+download+upload' 'functions-network.txt'
        Run-R2 'izz~+http+https+api+endpoint+graphql+websocket+grpc' 'strings-network.txt'
    }

    if ($Crypto) {
        Write-Host "  [Crypto] Scanning crypto functions..." -ForegroundColor Yellow
        Run-R2 'afl~+crypt+cipher+aes+rsa+hmac+hash+digest+sign+verify+random+pbkdf' 'functions-crypto.txt'
        $cryptoImports = Run-R2 'ii~+CCCrypt+SecKey+kSecKey+CommonCrypto+Security' 'imports-crypto.txt'
    }

    if ($Auth) {
        Write-Host "  [Auth] Scanning authentication functions..." -ForegroundColor Yellow
        Run-R2 'afl~+auth+login+logout+signin+signup+register+verify+validate+biometric+keychain' 'functions-auth.txt'
    }

    if ($Entropy) {
        Write-Host "  [Entropy] Computing section entropy..." -ForegroundColor Yellow
        Run-R2 'iS entropy' 'entropy.txt'
    }

    if ($Decompile) {
        Write-Host "  [Decompile] Decompiling: $Decompile..." -ForegroundColor Yellow
        Run-R2 "s $Decompile;pdc" "decompile-$(($Decompile -replace '[^a-zA-Z0-9]','_')).txt"
    }

    if ($DecompilePattern) {
        Write-Host "  [Decompile] Pattern: $DecompilePattern..." -ForegroundColor Yellow
        $funcs = Run-R2 "afl~+$DecompilePattern" $null
        $funcNames = $funcs | ForEach-Object { ($_ -split '\s+' | Select-Object -Last 1).Trim() } | Where-Object { $_ }
        foreach ($fn in ($funcNames | Select-Object -First 20)) {
            Run-R2 "s $fn;pdc" "decompile-$(($fn -replace '[^a-zA-Z0-9]','_')).txt"
        }
    }

    if ($XRefs) {
        Write-Host "  [XRefs] Cross-references to: $XRefs..." -ForegroundColor Yellow
        Run-R2 "s $XRefs;axt" "xrefs-$(($XRefs -replace '[^a-zA-Z0-9]','_')).txt"
    }

    if ($CallGraph) {
        Write-Host "  [CallGraph] Call graph for: $CallGraph..." -ForegroundColor Yellow
        Run-R2 "s $CallGraph;agCd" "callgraph-$(($CallGraph -replace '[^a-zA-Z0-9]','_')).dot"
    }
}

# ─── Ghidra Headless Analysis ────────────────────────────────────────
if ($Tool -eq 'ghidra' -and $ghidraPath) {
    $analyzeHeadless = Join-Path $ghidraPath 'support\analyzeHeadless.bat'
    $ghidraProject = Join-Path $Output 'ghidra_project'
    $ghidraScripts = Get-GhidraScriptsDir

    Write-Host "  [Ghidra] Starting headless analysis..." -ForegroundColor Yellow

    # Create project and import binary
    $ghidraArgs = @(
        $ghidraProject, 'ios_analysis',
        '-import', $Binary,
        '-overwrite',
        '-scriptPath', $ghidraScripts
    )

    # Add analysis scripts
    $scripts = @('DecompileAllFunctions.java','FindSecrets.java','ExportAPICalls.java','ExportCryptoUsage.java','ExportStringXrefs.java')
    foreach ($s in $scripts) {
        $scriptPath = Join-Path $ghidraScripts $s
        if (Test-Path $scriptPath) {
            $ghidraArgs += @('-postScript', $s, $Output)
        }
    }

    & $analyzeHeadless @ghidraArgs 2>&1 | Tee-Object -FilePath (Join-Path $Output 'ghidra-log.txt')
    Write-Host "  ✅ Ghidra analysis complete" -ForegroundColor Green
}

# ─── Summary ─────────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  ✅ Reversing analysis complete!" -ForegroundColor Green
Write-Host "  Output: $Output" -ForegroundColor White
$outputFiles = Get-ChildItem -Path $Output -File -ErrorAction SilentlyContinue
foreach ($f in $outputFiles) {
    $size = if ($f.Length -gt 1024) { "$([math]::Round($f.Length/1024,1)) KB" } else { "$($f.Length) B" }
    Write-Host "    📄 $($f.Name) ($size)" -ForegroundColor Gray
}
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

exit 0
