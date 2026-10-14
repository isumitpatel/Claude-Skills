<#
.SYNOPSIS
    Sweep extracted iOS app output for HTTP API endpoints and networking call sites.
.DESCRIPTION
    Scans class-dump headers, swift-dump output, string dumps, plists, and config
    files for networking patterns across 8 categories. Mirrors the API extraction
    phase of the iOS reverse engineering skill.

    Usage:
      & find-api-calls.ps1 <output-dir> [category switches] [-Context N] [-Report file] [-DeDup]

    Category switches (default: scan all):
      -URLSession         URLSession / NSURLSession / dataTask patterns
      -Alamofire          Alamofire / AFNetworking / Moya
      -GraphQL            GraphQL queries, mutations, Apollo
      -WebSocket          WebSocket / Starscream / socket.io
      -Auth               Authorization headers, Bearer/Basic, tokens
      -URLs               Hardcoded http(s):// URLs
      -SwiftConcurrency   Combine publishers, async/await networking
      -Security           ATS exceptions, cert pinning, jailbreak, weak crypto, keychain

    Other:
      -Context N          Lines of context around each match (default 0)
      -Report <file>      Write a markdown report
      -DeDup              Collapse identical match lines
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$TargetDir,
    [switch]$URLSession, [switch]$Alamofire, [switch]$GraphQL, [switch]$WebSocket,
    [switch]$Auth, [switch]$URLs, [switch]$SwiftConcurrency, [switch]$Security,
    [int]$Context = 0,
    [string]$Report = '',
    [switch]$DeDup
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "API Endpoint Sweep"

if (-not (Test-Path $TargetDir)) { Write-Error "Not found: $TargetDir"; exit 1 }

$searchAll = -not ($URLSession -or $Alamofire -or $GraphQL -or $WebSocket -or $Auth -or $URLs -or $SwiftConcurrency -or $Security)

# File set: class-dump headers, swift-dump, string dumps, configs, plists.
$includes = '*.h','*.swift','*.txt','*.json','*.xml','*.plist','*.strings','*.m','*.c'
$files = Get-ChildItem -Path $TargetDir -Recurse -File -Include $includes -ErrorAction SilentlyContinue

$results = @()

function Scan-Pattern {
    param([string]$Category, [string]$Pattern, [string]$Label)
    foreach ($f in $files) {
        $matches = Select-String -Path $f.FullName -Pattern $Pattern -Context $Context,$Context -ErrorAction SilentlyContinue
        foreach ($m in $matches) {
            $line = $m.Line.Trim()
            if ($line.Length -gt 200) { $line = $line.Substring(0,200) + '...' }
            $ctx = ''
            if ($Context -gt 0) {
                $pre  = ($m.Context.PreContext  | ForEach-Object { $_.Trim() }) -join " / "
                $post = ($m.Context.PostContext | ForEach-Object { $_.Trim() }) -join " / "
                $ctx = (@($pre,$post) | Where-Object { $_ }) -join "  ::  "
            }
            $script:results += [PSCustomObject]@{
                Category = $Category
                Label    = $Label
                File     = (Split-Path $f.FullName -Leaf)
                Path     = $f.FullName
                Line     = $m.LineNumber
                Match    = $line
                Context  = $ctx
            }
        }
    }
}

if ($searchAll -or $URLSession) {
    Write-Host "  🔍 URLSession..." -ForegroundColor Yellow
    Scan-Pattern 'URLSession' 'URLSession|NSURLSession|dataTask|downloadTask|uploadTask|URLRequest|NSURLRequest|URLSessionConfiguration' 'URLSession API'
    Scan-Pattern 'URLSession' 'HTTPMethod|httpBody|setValue:.*forHTTPHeaderField|allHTTPHeaderFields' 'Request building'
}

if ($searchAll -or $Alamofire) {
    Write-Host "  🔍 Alamofire / AFNetworking / Moya..." -ForegroundColor Yellow
    Scan-Pattern 'Alamofire' 'Alamofire|AF\.request|SessionManager|\.responseJSON|\.responseDecodable|RequestInterceptor' 'Alamofire'
    Scan-Pattern 'Alamofire' 'AFHTTPSessionManager|AFNetworking|AFURLSessionManager' 'AFNetworking'
    Scan-Pattern 'Alamofire' 'MoyaProvider|TargetType|\.request\(' 'Moya'
}

if ($searchAll -or $GraphQL) {
    Write-Host "  🔍 GraphQL..." -ForegroundColor Yellow
    Scan-Pattern 'GraphQL' 'ApolloClient|GraphQLQuery|GraphQLMutation|query\s*\{|mutation\s*\{|__typename|operationName' 'GraphQL / Apollo'
}

if ($searchAll -or $WebSocket) {
    Write-Host "  🔍 WebSocket..." -ForegroundColor Yellow
    Scan-Pattern 'WebSocket' 'WebSocket|URLSessionWebSocketTask|Starscream|socket\.io|SocketIO|ws://|wss://' 'WebSocket'
}

if ($searchAll -or $SwiftConcurrency) {
    Write-Host "  🔍 Combine / async-await..." -ForegroundColor Yellow
    Scan-Pattern 'SwiftConcurrency' 'dataTaskPublisher|\.sink\(|AnyPublisher|PassthroughSubject|await\s+URLSession|async\s+throws' 'Combine / async'
}

if ($searchAll -or $Auth) {
    Write-Host "  🔍 Auth headers / tokens..." -ForegroundColor Yellow
    Scan-Pattern 'Auth' 'Authorization|Bearer\s|Basic\s|x-api-key|apiKey|access[_-]?token|refresh[_-]?token|client[_-]?secret' 'Auth'
}

if ($searchAll -or $URLs) {
    Write-Host "  🔍 Hardcoded URLs..." -ForegroundColor Yellow
    Scan-Pattern 'URLs' 'https?://[A-Za-z0-9._~:/?#\[\]@!$&''()*+,;=%-]+' 'Hardcoded URL'
}

if ($searchAll -or $Security) {
    Write-Host "  🔍 Security patterns..." -ForegroundColor Yellow
    Scan-Pattern 'Security' 'NSAppTransportSecurity|NSAllowsArbitraryLoads|NSExceptionDomains|NSExceptionAllowsInsecureHTTPLoads' 'ATS'
    Scan-Pattern 'Security' 'SSLPinning|pinnedCertificates|serverTrust|SecTrustEvaluate|certificatePinning|publicKeyHash' 'Cert pinning'
    Scan-Pattern 'Security' 'kSecClass|SecItemAdd|SecItemCopyMatching|keychain|kSecAttrAccessible' 'Keychain'
    Scan-Pattern 'Security' '/Applications/Cydia|/bin/bash|/usr/sbin/sshd|jailbroken|jailbreak|canOpenURL.*cydia|/private/var/lib/apt' 'Jailbreak detection'
    Scan-Pattern 'Security' 'CCCrypt|kCCAlgorithmDES|kCCAlgorithm3DES|MD5|SHA1|ECB|arc4random|CC_MD5' 'Weak crypto'
    Scan-Pattern 'Security' 'UIPasteboard|generalPasteboard|pasteboard' 'Clipboard'
    Scan-Pattern 'Security' 'NSLog|os_log|print\(|debugPrint' 'Debug logging'
}

# ─── Optional dedup ──────────────────────────────────────────────────
if ($DeDup) {
    $results = $results | Sort-Object Category, Match -Unique
}

# ─── Output ──────────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

$grouped = $results | Group-Object -Property Category
foreach ($g in $grouped) {
    Write-Host ""
    Write-Host "  [$($g.Name)] — $($g.Count) matches" -ForegroundColor Yellow
    foreach ($item in ($g.Group | Select-Object -First 20)) {
        Write-Host "    $($item.File):$($item.Line)  $($item.Match)" -ForegroundColor Gray
    }
    if ($g.Count -gt 20) { Write-Host "    ... and $($g.Count - 20) more (see -Report)" -ForegroundColor DarkGray }
}

Write-Host ""
Write-Host "  Total: $($results.Count) matches across $($grouped.Count) categories" -ForegroundColor $(if ($results.Count -gt 0) { 'Green' } else { 'DarkGray' })
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

# ─── Report ──────────────────────────────────────────────────────────
if ($Report) {
    $rc = @("# iOS API Endpoint Sweep", "", "**Generated**: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')", "**Target**: $TargetDir", "**Total Matches**: $($results.Count)", "")
    foreach ($g in $grouped) {
        $rc += "## $($g.Name) ($($g.Count) matches)"
        $rc += ""
        $rc += "| File | Line | Match |"
        $rc += "|------|------|-------|"
        foreach ($item in $g.Group) {
            $safe = $item.Match -replace '\|', '\|'
            $rc += "| $($item.File) | $($item.Line) | ``$safe`` |"
        }
        $rc += ""
    }
    $rc | Out-File -FilePath $Report -Encoding utf8
    Write-Host "  Report saved: $Report" -ForegroundColor Green
}

exit 0
