# find-secrets.ps1 -- Scan decompiled output for hardcoded secrets, API keys, tokens.
# Combines known-prefix regex, generic keyword patterns, Base64 decode, and entropy.
param(
    [Parameter(Position=0)]
    [string]$Root,
    [switch]$Json,
    [switch]$NoEntropy,
    [switch]$NoBase64,
    [int]$EntropyMin = 0,
    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage: find-secrets.ps1 <decompiled-dir> [OPTIONS]

Scan a decompiled APK output for hardcoded secrets, API keys, tokens, and
high-entropy strings. Three layers:
  (1) Known prefix regex (AWS, Google, JWT, Stripe, GitHub, Slack, ...)
  (2) Generic keyword regex (api_key = "...")
  (3) Base64 / entropy candidates (optional, noisy)

Options:
  -Json           Emit findings as JSON to stdout
  -NoEntropy      Skip entropy heuristic (faster, less noise)
  -NoBase64       Skip Base64 decode attempts
  -EntropyMin N   Only flag strings with entropy >= N bits/char (default 4.5)
  -Help           Show this help

Scans: *.java, *.kt, *.smali, *.xml, *.json, *.properties, *.yaml, *.yml,
       *.gradle, *.txt, *.env, *.js, *.html
"@
    exit 0
}

if ($Help) { Show-Usage }
if (-not $Root) { Write-Host "Error: directory required" -ForegroundColor Red; Show-Usage }
if (-not (Test-Path $Root)) { Write-Host "Error: not found: $Root" -ForegroundColor Red; exit 1 }
$Root = (Resolve-Path $Root).Path

if ($EntropyMin -eq 0) { $EntropyMin = 4.5 }

# --- Known high-confidence regex patterns ---
# name => [pattern, severity]
$KnownPatterns = @(
    @{ Name='AWS Access Key (AKIA)';   Pattern='\b(AKIA|ASIA)[0-9A-Z]{16}\b'; Severity='CRITICAL' }
    @{ Name='AWS Secret (heuristic)';  Pattern='(?i)aws[_\-]?(secret|sk)["'' :=]+([A-Za-z0-9/+=]{40})'; Severity='CRITICAL' }
    @{ Name='Google API Key';          Pattern='\bAIza[0-9A-Za-z\-_]{35}\b'; Severity='HIGH' }
    @{ Name='Google OAuth Token';      Pattern='\bya29\.[0-9A-Za-z\-_]{20,}\b'; Severity='CRITICAL' }
    @{ Name='Firebase Database URL';   Pattern='\b[a-z0-9-]+\.firebaseio\.com\b'; Severity='MEDIUM' }
    @{ Name='Firebase Cloud Messaging';Pattern='\bAAAA[A-Za-z0-9_\-]{7}:[A-Za-z0-9_\-]{140}\b'; Severity='HIGH' }
    @{ Name='JWT Token';               Pattern='\beyJ[A-Za-z0-9_\-]+\.eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\b'; Severity='HIGH' }
    @{ Name='Slack Token';             Pattern='\bxox[baprs]-[0-9A-Za-z]{10,}\b'; Severity='CRITICAL' }
    @{ Name='Stripe Live Secret';      Pattern='\bsk_live_[0-9a-zA-Z]{24,}\b'; Severity='CRITICAL' }
    @{ Name='Stripe Live Publishable'; Pattern='\bpk_live_[0-9a-zA-Z]{24,}\b'; Severity='MEDIUM' }
    @{ Name='GitHub Token';            Pattern='\bgh[pousr]_[0-9A-Za-z]{36,}\b'; Severity='CRITICAL' }
    @{ Name='Twilio Account SID';      Pattern='\bAC[0-9a-f]{32}\b'; Severity='HIGH' }
    @{ Name='Twilio API Key';          Pattern='\bSK[0-9a-f]{32}\b'; Severity='HIGH' }
    @{ Name='SendGrid Key';            Pattern='\bSG\.[A-Za-z0-9_\-]{22}\.[A-Za-z0-9_\-]{43}\b'; Severity='CRITICAL' }
    @{ Name='Mailgun Key';             Pattern='\bkey-[0-9a-f]{32}\b'; Severity='HIGH' }
    @{ Name='Mapbox Token';            Pattern='\bpk\.eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\b'; Severity='MEDIUM' }
    @{ Name='Square Access Token';     Pattern='\bsq0atp-[0-9A-Za-z_\-]{22}\b'; Severity='CRITICAL' }
    @{ Name='Square OAuth Secret';     Pattern='\bsq0csp-[0-9A-Za-z_\-]{43}\b'; Severity='CRITICAL' }
    @{ Name='Heroku API Key';          Pattern='\b[hH]eroku[a-zA-Z0-9_\-]*[''"]?\s*[:=]\s*[''"]?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'; Severity='HIGH' }
    @{ Name='Private Key (PEM)';       Pattern='-----BEGIN (RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----'; Severity='CRITICAL' }
    @{ Name='Generic Bearer Token';    Pattern='(?i)bearer\s+[A-Za-z0-9_\-\.=]{20,}'; Severity='MEDIUM' }
    @{ Name='Basic Auth Header';       Pattern='(?i)basic\s+[A-Za-z0-9+/=]{16,}'; Severity='MEDIUM' }
)

# Generic keyword regex (lower confidence, noisier)
$GenericPatterns = @(
    @{ Name='Generic api_key assignment';   Pattern='(?i)(api[_\-]?key|apikey)\s*[=:]\s*[''"]([A-Za-z0-9_\-\.]{16,})[''"]'; Severity='MEDIUM' }
    @{ Name='Generic secret assignment';    Pattern='(?i)(secret|client[_\-]?secret)\s*[=:]\s*[''"]([A-Za-z0-9_\-\.]{16,})[''"]'; Severity='MEDIUM' }
    @{ Name='Generic password assignment';  Pattern='(?i)(password|passwd|pwd)\s*[=:]\s*[''"]([^''"\s]{6,})[''"]'; Severity='MEDIUM' }
    @{ Name='Generic token assignment';     Pattern='(?i)(access[_\-]?token|auth[_\-]?token|session[_\-]?token|refresh[_\-]?token)\s*[=:]\s*[''"]([A-Za-z0-9_\-\.]{16,})[''"]'; Severity='MEDIUM' }
    @{ Name='Encryption / signing key';     Pattern='(?i)(encryption[_\-]?key|signing[_\-]?key|master[_\-]?key|hmac[_\-]?key)\s*[=:]\s*[''"]([A-Za-z0-9_\-\.+/=]{16,})[''"]'; Severity='HIGH' }
    @{ Name='DB connection / URI';          Pattern='(?i)(jdbc:[a-z]+://|mongodb(\+srv)?://|redis://|postgres(ql)?://)[^\s"'']+'; Severity='HIGH' }
)

$Extensions = @('*.java','*.kt','*.smali','*.xml','*.json','*.properties','*.yaml','*.yml','*.gradle','*.txt','*.env','*.js','*.html','*.cfg','*.conf','*.ini')

function Get-Entropy {
    param([string]$s)
    if ([string]::IsNullOrEmpty($s) -or $s.Length -lt 16) { return 0 }
    $freq = @{}
    foreach ($c in $s.ToCharArray()) {
        if (-not $freq.ContainsKey($c)) { $freq[$c] = 0 }
        $freq[$c]++
    }
    $len = [double]$s.Length
    $e = 0.0
    foreach ($k in $freq.Keys) {
        $p = $freq[$k] / $len
        $e -= $p * [Math]::Log($p, 2)
    }
    return [Math]::Round($e, 2)
}

function ConvertFrom-Base64Safe {
    param([string]$s)
    try {
        $bytes = [Convert]::FromBase64String($s)
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
        # Reject if non-printable
        $printable = ($text -replace '[^\x20-\x7E]', '').Length / [double]$text.Length
        if ($printable -lt 0.85) { return $null }
        return $text
    } catch {
        return $null
    }
}

$Findings = New-Object System.Collections.ArrayList

function Add-Finding {
    param($Severity, $Category, $File, $Line, $Match, $Note = '')
    $truncated = $Match
    if ($Match.Length -gt 200) { $truncated = $Match.Substring(0, 200) + '...' }
    $null = $Findings.Add([PSCustomObject]@{
        severity = $Severity
        category = $Category
        file     = $File
        line     = $Line
        match    = $truncated
        note     = $Note
    })
}

Write-Host "=== Scanning $Root ==="
Write-Host "Layers: known-prefix + generic + $(if($NoBase64){'no '}else{''})Base64 + $(if($NoEntropy){'no '}else{''})entropy"
Write-Host ""

$files = Get-ChildItem -Path $Root -Recurse -Include $Extensions -File -ErrorAction SilentlyContinue
$total = $files.Count
Write-Host "Scanning $total file(s)..."
Write-Host ""

$i = 0
foreach ($f in $files) {
    $i++
    if ($i % 500 -eq 0) { Write-Host "  ...$i / $total" }

    $content = $null
    try { $content = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction Stop } catch { continue }
    if (-not $content) { continue }
    $lines = $content -split "`r?`n"
    for ($ln = 0; $ln -lt $lines.Length; $ln++) {
        $line = $lines[$ln]

        # Layer 1: known patterns
        foreach ($pat in $KnownPatterns) {
            $m = [regex]::Matches($line, $pat.Pattern)
            foreach ($mm in $m) {
                Add-Finding -Severity $pat.Severity -Category $pat.Name -File $f.FullName -Line ($ln + 1) -Match $mm.Value
            }
        }

        # Layer 2: generic
        foreach ($pat in $GenericPatterns) {
            $m = [regex]::Matches($line, $pat.Pattern)
            foreach ($mm in $m) {
                Add-Finding -Severity $pat.Severity -Category $pat.Name -File $f.FullName -Line ($ln + 1) -Match $mm.Value
            }
        }

        # Layer 3: Base64 candidates
        if (-not $NoBase64) {
            $b64 = [regex]::Matches($line, '\b[A-Za-z0-9+/]{24,}={0,2}\b')
            foreach ($bm in $b64) {
                $decoded = ConvertFrom-Base64Safe $bm.Value
                if ($decoded) {
                    if ($decoded -match '(?i)(http|api|key|token|secret|password|BEGIN |firebase|aws|user|email)') {
                        Add-Finding -Severity 'INFO' -Category 'Base64 (decoded)' -File $f.FullName -Line ($ln + 1) -Match $bm.Value -Note "decoded: $decoded"
                    }
                }
            }
        }

        # Layer 4: entropy on quoted strings
        if (-not $NoEntropy) {
            $quoted = [regex]::Matches($line, '"([A-Za-z0-9+/=_\-\.]{24,})"')
            foreach ($qm in $quoted) {
                $val = $qm.Groups[1].Value
                $ent = Get-Entropy $val
                if ($ent -ge $EntropyMin) {
                    # Suppress obvious noise: ProGuard mappings, pure hex of common lengths, package names
                    if ($val -match '^[a-zA-Z0-9]+\.[a-zA-Z0-9]+\.[a-zA-Z0-9]') { continue }
                    Add-Finding -Severity 'LOW' -Category 'High-entropy string' -File $f.FullName -Line ($ln + 1) -Match $val -Note "entropy=$ent"
                }
            }
        }
    }
}

# --- Output ---
if ($Json) {
    $Findings | ConvertTo-Json -Depth 4
    return
}

if ($Findings.Count -eq 0) {
    Write-Host ""
    Write-Host "No secrets detected."
    exit 0
}

# Group + render
$bySeverity = $Findings | Group-Object severity
$order = @('CRITICAL','HIGH','MEDIUM','LOW','INFO')
foreach ($sev in $order) {
    $grp = $bySeverity | Where-Object { $_.Name -eq $sev }
    if (-not $grp) { continue }
    Write-Host ""
    Write-Host "==== $sev ($($grp.Count)) ===="
    Write-Host ""
    foreach ($f in ($grp.Group | Sort-Object category, file, line)) {
        $rel = $f.file.Replace($Root, '').TrimStart('\','/')
        $note = if ($f.note) { "  [$($f.note)]" } else { '' }
        Write-Host ("[$($f.category)] " + $rel + ":" + $f.line + "  ->  " + $f.match + $note)
    }
}

Write-Host ""
Write-Host "=== Total findings: $($Findings.Count) ==="
