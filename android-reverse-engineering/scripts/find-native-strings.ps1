# find-native-strings.ps1 -- Extract printable strings from .so libraries and
# pipe through the same secret/URL regex set used by find-secrets/find-api-calls.
param(
    [Parameter(Position=0)]
    [string]$Root,
    [int]$MinLen = 6,
    [switch]$All,
    [switch]$EntropyReport,
    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage: find-native-strings.ps1 <decompiled-dir> [OPTIONS]

Scan all .so libraries under <decompiled-dir> (typically inside
resources/lib/<abi>/), extract printable ASCII strings, and flag
URLs, API-key prefixes, and high-entropy blobs.

Options:
  -MinLen N         Minimum string length (default 6)
  -All              Print every extracted string (very verbose)
  -EntropyReport    Add per-.so entropy summary (detect packing/encryption)
  -Help             Show this help

Uses 'strings' if available (faster). Falls back to a PowerShell scanner.
"@
    exit 0
}

if ($Help) { Show-Usage }
if (-not $Root) { Write-Host "Error: directory required" -ForegroundColor Red; Show-Usage }
if (-not (Test-Path $Root)) { Write-Host "Error: not found: $Root" -ForegroundColor Red; exit 1 }
$Root = (Resolve-Path $Root).Path

$soFiles = Get-ChildItem -Path $Root -Recurse -Filter '*.so' -File -ErrorAction SilentlyContinue
if (-not $soFiles -or $soFiles.Count -eq 0) {
    Write-Host "No .so files found under $Root"
    exit 0
}

Write-Host "Found $($soFiles.Count) .so file(s)."
$useStrings = $null -ne (Get-Command strings -ErrorAction SilentlyContinue)
if ($useStrings) { Write-Host "Using 'strings' utility." } else { Write-Host "Using PowerShell scanner (slower)." }
Write-Host ""

# Patterns of interest
$Patterns = @(
    @{ Name='URL (http/https)';    Pattern='https?://[^\s"]+' }
    @{ Name='URL (ws/wss)';        Pattern='wss?://[^\s"]+' }
    @{ Name='Google API Key';      Pattern='\bAIza[0-9A-Za-z\-_]{35}\b' }
    @{ Name='AWS Access Key';      Pattern='\b(AKIA|ASIA)[0-9A-Z]{16}\b' }
    @{ Name='Slack Token';         Pattern='\bxox[baprs]-[0-9A-Za-z]{10,}\b' }
    @{ Name='JWT';                 Pattern='\beyJ[A-Za-z0-9_\-]+\.eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\b' }
    @{ Name='Stripe Live';         Pattern='\bsk_live_[0-9a-zA-Z]{24,}\b' }
    @{ Name='GitHub Token';        Pattern='\bgh[pousr]_[0-9A-Za-z]{36,}\b' }
    @{ Name='Private Key (PEM)';   Pattern='-----BEGIN [A-Z ]*PRIVATE KEY-----' }
    @{ Name='Hostname-like';       Pattern='\b[a-z0-9][a-z0-9\-]{1,62}\.[a-z]{2,}(\.[a-z]{2,})?\b' }
    @{ Name='IP address';          Pattern='\b(?:[0-9]{1,3}\.){3}[0-9]{1,3}\b' }
    @{ Name='Generic key=value';   Pattern='(?i)(api[_\-]?key|token|secret|password)\s*[=:]\s*[A-Za-z0-9_\-\.]{8,}' }
)

function Get-Strings-PS {
    param([string]$Path, [int]$MinL)
    $bytes = [IO.File]::ReadAllBytes($Path)
    $sb = New-Object System.Text.StringBuilder
    $results = New-Object System.Collections.ArrayList
    foreach ($b in $bytes) {
        if ($b -ge 0x20 -and $b -le 0x7E) {
            [void]$sb.Append([char]$b)
        } else {
            if ($sb.Length -ge $MinL) {
                [void]$results.Add($sb.ToString())
            }
            $sb.Length = 0
        }
    }
    if ($sb.Length -ge $MinL) { [void]$results.Add($sb.ToString()) }
    return $results
}

function Get-FileEntropy {
    param([string]$Path)
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -eq 0) { return 0 }
    $freq = New-Object 'int[]' 256
    foreach ($b in $bytes) { $freq[$b]++ }
    $len = [double]$bytes.Length
    $e = 0.0
    for ($i = 0; $i -lt 256; $i++) {
        if ($freq[$i] -gt 0) {
            $p = $freq[$i] / $len
            $e -= $p * [Math]::Log($p, 2)
        }
    }
    return [Math]::Round($e, 2)
}

foreach ($so in $soFiles) {
    $rel = $so.FullName.Replace($Root, '').TrimStart('\','/')
    Write-Host "==== $rel ($([Math]::Round($so.Length/1KB)) KB) ===="

    if ($EntropyReport) {
        $ent = Get-FileEntropy $so.FullName
        $note = if ($ent -gt 7.5) { '  !! HIGH ENTROPY -- possibly packed/encrypted' } else { '' }
        Write-Host "  byte-entropy: $ent$note"
    }

    if ($useStrings) {
        $strs = & strings -a -n $MinLen $so.FullName 2>$null
    } else {
        $strs = Get-Strings-PS -Path $so.FullName -MinL $MinLen
    }

    if (-not $strs) { Write-Host "  (no strings)"; Write-Host ""; continue }

    if ($All) {
        $strs | ForEach-Object { Write-Host "  $_" }
    }

    $hits = New-Object System.Collections.ArrayList
    foreach ($s in $strs) {
        foreach ($p in $Patterns) {
            $matches = [regex]::Matches($s, $p.Pattern)
            foreach ($m in $matches) {
                # noise filter for hostname-like (filter out things like libcrypto.so, version strings)
                if ($p.Name -eq 'Hostname-like' -and $m.Value -match '\.(so|dll|jar|dex|apk|md|txt|xml|json|kt|java)$') { continue }
                $null = $hits.Add([PSCustomObject]@{ category = $p.Name; match = $m.Value; line = $s })
            }
        }
    }

    if ($hits.Count -eq 0) {
        Write-Host "  (no interesting strings detected)"
    } else {
        foreach ($h in ($hits | Sort-Object category, match -Unique)) {
            Write-Host ("  [{0}] {1}" -f $h.category, $h.match)
        }
    }
    Write-Host ""
}

Write-Host "=== Native strings scan complete ==="
