# find-api-calls.ps1 -- Search decompiled output for API calls and HTTP endpoints
# Scans Java/Kotlin/smali code AND resources (XML, JSON, properties, JS).
param(
    [Parameter(Position=0)]
    [string]$SourceDir,
    [switch]$Retrofit,
    [switch]$OkHttp,
    [switch]$Volley,
    [switch]$Urls,
    [switch]$Auth,
    [switch]$Hermes,
    [switch]$Modern,
    [switch]$BuildConfig,
    [switch]$Resources,
    [switch]$Smali,
    [switch]$All,
    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage: find-api-calls.ps1 <source-or-output-dir> [OPTIONS]

Search a decompiled APK output for HTTP API calls and endpoints.

Arguments:
  <dir>           Decompiled sources directory (e.g. <output>/sources/)
                  or the full <output>/ directory -- script auto-detects.

Options:
  -Retrofit       Retrofit annotations only
  -OkHttp         OkHttp patterns only
  -Volley         Volley patterns only
  -Urls           Hardcoded URLs only (scans ALL file types)
  -Auth           Auth/key-like patterns only
  -Hermes         React Native Hermes-decompiled JS patterns only
  -Modern         GraphQL / WebSocket / gRPC / Firebase / Ktor / Apollo
  -BuildConfig    Dump BuildConfig.java constants
  -Resources      strings.xml / assets/* / *.properties / *.json scan
  -Smali          Smali bytecode scan (invokes + const-strings)
  -All            Everything (default if no flag given)
  -Help           Show this help

Output:
  file:line:match -- easy to navigate.
"@
    exit 0
}

if ($Help) { Show-Usage }

if (-not $SourceDir) {
    Write-Host "Error: No directory specified." -ForegroundColor Red
    Show-Usage
}

if (-not (Test-Path $SourceDir)) {
    Write-Host "Error: Directory not found: $SourceDir" -ForegroundColor Red
    exit 1
}

# Auto-detect: if given <output>/ instead of <output>/sources/, prefer sources subdir for code scans
$RootDir = (Resolve-Path $SourceDir).Path
$CodeDir = $RootDir
$ResDir  = $RootDir
$candidateSources = Join-Path $RootDir 'sources'
$candidateRes     = Join-Path $RootDir 'resources'
if (Test-Path $candidateSources) { $CodeDir = $candidateSources }
if (Test-Path $candidateRes)     { $ResDir  = $candidateRes }

# Default to all if no specific flag set
$specificFlag = $Retrofit -or $OkHttp -or $Volley -or $Urls -or $Auth -or $Hermes -or $Modern -or $BuildConfig -or $Resources -or $Smali
$searchAll = (-not $specificFlag) -or $All

# --- Extension sets ---
$CodeExts     = @('*.java', '*.kt')
$SmaliExts    = @('*.smali')
$JsExts       = @('*.js')
$ResExts      = @('*.xml', '*.json', '*.properties', '*.yaml', '*.yml', '*.txt', '*.env', '*.gradle')
$AllTextExts  = $CodeExts + $SmaliExts + $JsExts + $ResExts

function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host "==== $Title ===="
    Write-Host ""
}

function Search-Files {
    param(
        [string]$Pattern,
        [string[]]$Include = $CodeExts,
        [string]$Root = $CodeDir,
        [switch]$CaseInsensitive
    )
    if (-not (Test-Path $Root)) { return }
    $files = Get-ChildItem -Path $Root -Recurse -Include $Include -File -ErrorAction SilentlyContinue
    if (-not $files) { return }
    $ssParams = @{ Pattern = $Pattern; ErrorAction = 'SilentlyContinue' }
    if ($CaseInsensitive) { $ssParams.CaseSensitive = $false }
    $files | Select-String @ssParams | ForEach-Object {
        "$($_.Path):$($_.LineNumber):$($_.Line.Trim())"
    }
}

# --- Retrofit ---
if ($searchAll -or $Retrofit) {
    Write-Section "Retrofit Annotations"
    Search-Files '@(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS|HTTP)\s*\('

    Write-Section "Retrofit Headers & Parameters"
    Search-Files '@(Headers|Header|Query|QueryMap|Path|Body|Field|FieldMap|Part|PartMap|Url)\s*\('

    Write-Section "Retrofit Base URL"
    Search-Files '(baseUrl|base_url)\s*\('
}

# --- OkHttp ---
if ($searchAll -or $OkHttp) {
    Write-Section "OkHttp Request Building"
    Search-Files '(Request\.Builder|HttpUrl|\.newCall|\.enqueue|addInterceptor|addNetworkInterceptor)'

    Write-Section "OkHttp URL Construction"
    Search-Files '(\.url\s*\(|\.addQueryParameter|\.addPathSegment|\.scheme\s*\(|\.host\s*\()'
}

# --- Volley ---
if ($searchAll -or $Volley) {
    Write-Section "Volley Requests"
    Search-Files '(StringRequest|JsonObjectRequest|JsonArrayRequest|ImageRequest|RequestQueue|Volley\.newRequestQueue)'
}

# --- Hardcoded URLs (broadest scan -- ALL text files) ---
if ($searchAll -or $Urls) {
    Write-Section "Hardcoded URLs (https?://) -- code"
    Search-Files '"https?://[^"]+' -Include $CodeExts -Root $CodeDir

    Write-Section "Hardcoded URLs (https?://) -- resources (XML/JSON/props/assets)"
    Search-Files 'https?://[^\s"<>]+' -Include $ResExts -Root $ResDir

    Write-Section "Hardcoded URLs -- Hermes JS (.decompiled.js)"
    Search-Files 'https?://[^\s"'']+' -Include $JsExts -Root $RootDir

    Write-Section "Hardcoded URLs -- Smali const-strings"
    Search-Files 'const-string[^"]*"https?://[^"]+' -Include $SmaliExts -Root $CodeDir

    Write-Section "HttpURLConnection"
    Search-Files '(openConnection|setRequestMethod|HttpURLConnection|HttpsURLConnection)'

    Write-Section "WebView URLs / JS bridge"
    Search-Files '(loadUrl|loadData|evaluateJavascript|addJavascriptInterface|WebViewClient|WebChromeClient)'
}

# --- Auth patterns ---
if ($searchAll -or $Auth) {
    Write-Section "Authentication & API Keys (code)"
    Search-Files '(?i)(api[_\-]?key|auth[_\-]?token|bearer|authorization|x-api-key|client[_\-]?secret|access[_\-]?token|refresh[_\-]?token)'

    Write-Section "Authentication & API Keys (resources)"
    Search-Files '(?i)(api[_\-]?key|auth[_\-]?token|bearer|x-api-key|client[_\-]?secret|access[_\-]?token)' -Include $ResExts -Root $ResDir

    Write-Section "Base URLs and Constants"
    Search-Files '(?i)(BASE_URL|API_URL|SERVER_URL|ENDPOINT|API_BASE|HOST_NAME|BACKEND_URL)'
}

# --- BuildConfig dump ---
if ($searchAll -or $BuildConfig) {
    Write-Section "BuildConfig Constants"
    $bcFiles = Get-ChildItem -Path $CodeDir -Recurse -Filter 'BuildConfig.java' -File -ErrorAction SilentlyContinue
    if ($bcFiles) {
        foreach ($bc in $bcFiles) {
            Write-Host "--- $($bc.FullName) ---"
            Get-Content $bc.FullName -ErrorAction SilentlyContinue |
                Select-String -Pattern 'public static final' -ErrorAction SilentlyContinue |
                ForEach-Object { "  $($_.Line.Trim())" }
        }
    } else {
        Write-Host "  (no BuildConfig.java found)"
    }
}

# --- Modern patterns ---
if ($searchAll -or $Modern) {
    Write-Section "GraphQL"
    Search-Files '(?im)\b(query|mutation|subscription)\s+\w+\s*[\(\{]'
    Search-Files '(apolloClient|ApolloClient|graphql\(|GraphqlClient|com\.apollographql)'

    Write-Section "WebSocket"
    Search-Files '"wss?://[^"]+'
    Search-Files '(WebSocket|okhttp3\.WebSocket|newWebSocket|onOpen|onMessage)'

    Write-Section "gRPC"
    Search-Files '(io\.grpc\.|ManagedChannelBuilder|\.newBlockingStub|\.newStub|\.proto\b)'

    Write-Section "Firebase"
    Search-Files '"https?://[^"]*\.firebaseio\.com'
    Search-Files '(FirebaseDatabase\.getInstance|FirebaseFirestore\.getInstance|FirebaseStorage|FirebaseAuth\.getInstance|FirebaseFunctions)'

    Write-Section "Ktor (Kotlin)"
    Search-Files '(io\.ktor\.client|HttpClient\s*\(|\.get<|\.post<|\.put<|\.delete<)'
}

# --- Hermes (React Native) ---
if ($searchAll -or $Hermes) {
    Write-Section "Hermes Bundle -- URLs in pseudocode"
    Search-Files 'https?://[^\s"'']+' -Include $JsExts -Root $RootDir

    Write-Section "Hermes Bundle -- fetch / XHR / axios"
    Search-Files '(fetch\s*\(|XMLHttpRequest|axios\.|\$http\.|RNFetchBlob)' -Include $JsExts -Root $RootDir

    Write-Section "Hermes Bundle -- LoadConstString URLs"
    Search-Files 'LoadConstString[^"]*"https?://' -Include $JsExts -Root $RootDir
}

# --- Resources-only sweep ---
if ($Resources) {
    Write-Section "strings.xml / values / assets -- URL-like values"
    Search-Files 'https?://[^\s"<>]+' -Include $ResExts -Root $ResDir

    Write-Section "strings.xml / values -- key-like names"
    Search-Files '(?i)(api[_\-]?key|secret|token|password|client_id)' -Include $ResExts -Root $ResDir
}

# --- Smali-only sweep ---
if ($Smali) {
    Write-Section "Smali const-string URLs"
    Search-Files 'const-string[^"]*"https?://[^"]+' -Include $SmaliExts -Root $CodeDir

    Write-Section "Smali invoke patterns (HTTP/Retrofit)"
    Search-Files 'invoke-(virtual|static|direct).*L(retrofit2|okhttp3|org/apache/http|java/net/HttpURLConnection)' -Include $SmaliExts -Root $CodeDir
}

Write-Host ""
Write-Host "=== Search complete ==="
