<#
.SYNOPSIS
    Deep scan for cloud credentials, API keys, and secrets in iOS app output.
.DESCRIPTION
    Scans extracted iOS app files for leaked credentials from 20+ cloud providers.
    Usage: & deep-secret-scan.ps1 <output-dir> [-Firebase] [-AWS] [-Severity <level>] [-Report <file>]
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$TargetDir,
    [switch]$Firebase, [switch]$AWS, [switch]$GCP, [switch]$Azure,
    [switch]$Payments, [switch]$Messaging, [switch]$Analytics, [switch]$JWT,
    [string]$Severity = 'all',
    [string]$Report = ''
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "Deep Secret Scan"

if (-not (Test-Path $TargetDir)) { Write-Error "Not found: $TargetDir"; exit 1 }

$searchAll = -not ($Firebase -or $AWS -or $GCP -or $Azure -or $Payments -or $Messaging -or $Analytics -or $JWT)
$results = @()

function Scan-Pattern {
    param([string]$Service, [string]$Type, [string]$Pattern, [string]$SevLevel)
    if ($Severity -ne 'all' -and $Severity -ne $SevLevel -and $SevLevel -ne 'critical') { return }
    $files = Get-ChildItem -Path $TargetDir -Recurse -File -Include '*.h','*.txt','*.json','*.xml','*.plist','*.strings' -ErrorAction SilentlyContinue
    foreach ($f in $files) {
        $matches = Select-String -Path $f.FullName -Pattern $Pattern -ErrorAction SilentlyContinue
        foreach ($m in $matches) {
            $val = $m.Line.Trim()
            $script:results += [PSCustomObject]@{
                Service=$Service; Type=$Type; Severity=$SevLevel
                File=(Split-Path $f.FullName -Leaf); Line=$m.LineNumber; Value=$val.Substring(0,[Math]::Min(120,$val.Length))
            }
        }
    }
}

# Firebase/Google
if ($searchAll -or $Firebase) {
    Write-Host "  🔍 Firebase / Google..." -ForegroundColor Yellow
    Scan-Pattern 'Firebase' 'API Key' 'AIza[0-9A-Za-z\-_]{35}' 'medium'
    Scan-Pattern 'Firebase' 'Project ID' 'firebase.*project.*id|FIREBASE_PROJECT' 'low'
    Scan-Pattern 'Firebase' 'Database URL' 'https://[a-z0-9-]+\.firebaseio\.com' 'medium'
    Scan-Pattern 'Firebase' 'Storage Bucket' '[a-z0-9-]+\.appspot\.com' 'low'
    Scan-Pattern 'Firebase' 'Messaging Sender' 'GCM_SENDER_ID|messagingSenderId' 'low'
    Scan-Pattern 'Google' 'OAuth Client' '\d+-[a-z0-9]+\.apps\.googleusercontent\.com' 'medium'
    Scan-Pattern 'Google' 'Maps API Key' 'maps\.googleapis\.com.*key=' 'medium'
}

# AWS
if ($searchAll -or $AWS) {
    Write-Host "  🔍 AWS..." -ForegroundColor Yellow
    Scan-Pattern 'AWS' 'Access Key' 'AKIA[0-9A-Z]{16}' 'critical'
    Scan-Pattern 'AWS' 'Secret Key' 'aws.{0,20}[''"][0-9a-zA-Z/+]{40}[''"]' 'critical'
    Scan-Pattern 'AWS' 'Cognito Pool' '(us|eu|ap|sa|ca|me|af)-\w+-\d+_[A-Za-z0-9]+' 'medium'
    Scan-Pattern 'AWS' 'S3 Bucket' '[a-z0-9.-]+\.s3\.amazonaws\.com|s3://[a-z0-9.-]+' 'medium'
    Scan-Pattern 'AWS' 'Region' 'AWS_REGION|aws_region|AWSRegionType' 'low'
}

# GCP
if ($searchAll -or $GCP) {
    Write-Host "  🔍 GCP..." -ForegroundColor Yellow
    Scan-Pattern 'GCP' 'Service Account' '"type"\s*:\s*"service_account"' 'critical'
    Scan-Pattern 'GCP' 'Private Key' 'BEGIN (RSA )?PRIVATE KEY' 'critical'
    Scan-Pattern 'GCP' 'API Key' 'AIza[0-9A-Za-z\-_]{35}' 'medium'
}

# Azure
if ($searchAll -or $Azure) {
    Write-Host "  🔍 Azure..." -ForegroundColor Yellow
    Scan-Pattern 'Azure' 'Connection String' 'DefaultEndpointsProtocol=https;AccountName=' 'critical'
    Scan-Pattern 'Azure' 'App Insight' 'InstrumentationKey=[0-9a-f-]{36}' 'medium'
    Scan-Pattern 'Azure' 'AD Tenant' '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' 'low'
}

# Payments
if ($searchAll -or $Payments) {
    Write-Host "  🔍 Payment providers..." -ForegroundColor Yellow
    Scan-Pattern 'Stripe' 'Secret Key' 'sk_(live|test)_[0-9a-zA-Z]{24,}' 'critical'
    Scan-Pattern 'Stripe' 'Publishable Key' 'pk_(live|test)_[0-9a-zA-Z]{24,}' 'low'
    Scan-Pattern 'PayPal' 'Client ID' 'paypal.*client.*(id|secret)|PAYPAL' 'medium'
    Scan-Pattern 'RevenueCat' 'API Key' 'appl_[A-Za-z0-9]+' 'medium'
}

# Messaging
if ($searchAll -or $Messaging) {
    Write-Host "  🔍 Messaging services..." -ForegroundColor Yellow
    Scan-Pattern 'Twilio' 'Account SID' 'AC[0-9a-f]{32}' 'high'
    Scan-Pattern 'Twilio' 'Auth Token' 'twilio.*(token|auth|secret)' 'critical'
    Scan-Pattern 'SendGrid' 'API Key' 'SG\.[A-Za-z0-9\-_]{22}\.[A-Za-z0-9\-_]{43}' 'critical'
    Scan-Pattern 'Slack' 'Token' 'xox[bpors]-[0-9]{10,}-[0-9a-zA-Z]{10,}' 'critical'
    Scan-Pattern 'OneSignal' 'App ID' 'onesignal|ONE_SIGNAL|oneSignalAppId' 'low'
}

# Analytics
if ($searchAll -or $Analytics) {
    Write-Host "  🔍 Analytics..." -ForegroundColor Yellow
    Scan-Pattern 'Sentry' 'DSN' 'https://[0-9a-f]+@[a-z0-9.]+\.ingest\.sentry\.io/\d+' 'medium'
    Scan-Pattern 'Mixpanel' 'Token' 'mixpanel.*(token|key)|MIXPANEL' 'medium'
    Scan-Pattern 'Amplitude' 'API Key' 'amplitude.*(key|api)|AMPLITUDE' 'medium'
    Scan-Pattern 'Segment' 'Write Key' 'segment.*(key|write)|SEGMENT' 'medium'
}

# JWT
if ($searchAll -or $JWT) {
    Write-Host "  🔍 JWT tokens..." -ForegroundColor Yellow
    Scan-Pattern 'JWT' 'Token' 'eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.' 'high'
    Scan-Pattern 'JWT' 'Secret' 'jwt.*(secret|key)|JWT_SECRET' 'critical'
}

# Generic patterns (always scan)
Write-Host "  🔍 Generic secrets..." -ForegroundColor Yellow
Scan-Pattern 'Generic' 'Password' 'password\s*[=:]\s*[''"][^''"]{4,}[''"]' 'high'
Scan-Pattern 'Generic' 'Secret' 'secret\s*[=:]\s*[''"][^''"]{4,}[''"]' 'high'
Scan-Pattern 'Generic' 'Private Key' 'BEGIN (RSA |EC |DSA )?PRIVATE KEY' 'critical'
Scan-Pattern 'Generic' 'API Key' 'api[_-]?key\s*[=:]\s*[''"][^''"]{8,}[''"]' 'high'
Scan-Pattern 'Generic' 'Token' 'token\s*[=:]\s*[''"][A-Za-z0-9\-_.]{20,}[''"]' 'medium'

# ─── Output ──────────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

$grouped = $results | Group-Object -Property Service
foreach ($g in $grouped) {
    Write-Host ""
    Write-Host "  [$($g.Name)] — $($g.Count) findings" -ForegroundColor Yellow
    foreach ($item in ($g.Group | Select-Object -First 10)) {
        $sevColor = switch ($item.Severity) { 'critical' { 'Red' } 'high' { 'Magenta' } 'medium' { 'Yellow' } default { 'White' } }
        Write-Host "    [$($item.Severity.ToUpper())] $($item.Type) | $($item.File):$($item.Line)" -ForegroundColor $sevColor
    }
}

Write-Host ""
Write-Host "  Total: $($results.Count) findings" -ForegroundColor $(if ($results.Count -gt 0) { 'Red' } else { 'Green' })
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

# Report
if ($Report) {
    $rc = @("# iOS Secret Scan Report", "", "**Generated**: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')", "**Target**: $TargetDir", "**Total Findings**: $($results.Count)", "")
    foreach ($g in $grouped) {
        $rc += "## $($g.Name) ($($g.Count) findings)"
        $rc += ""
        $rc += "| Severity | Type | File | Line | Value (truncated) |"
        $rc += "|----------|------|------|------|-------------------|"
        foreach ($item in $g.Group) {
            $rc += "| $($item.Severity) | $($item.Type) | $($item.File) | $($item.Line) | ``$($item.Value.Substring(0,[Math]::Min(60,$item.Value.Length)))`` |"
        }
        $rc += ""
    }
    $rc | Out-File -FilePath $Report -Encoding utf8
    Write-Host "  Report saved: $Report" -ForegroundColor Green
}

exit 0
