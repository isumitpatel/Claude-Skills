#!/usr/bin/env bash
# find-api-calls.sh — Search decompiled output for API calls and endpoints.
# Scans Java/Kotlin/smali code AND resources (XML, JSON, properties, JS).
set -euo pipefail

usage() {
  cat <<EOF
Usage: find-api-calls.sh <source-or-output-dir> [OPTIONS]

Search a decompiled APK output for HTTP API calls and endpoints.

Arguments:
  <dir>           Decompiled sources directory (e.g. <output>/sources/)
                  or the full <output>/ directory — script auto-detects.

Options:
  --retrofit      Retrofit annotations only
  --okhttp        OkHttp patterns only
  --volley        Volley patterns only
  --urls          Hardcoded URLs only (scans ALL file types)
  --auth          Auth/key-like patterns only
  --hermes        React Native Hermes-decompiled JS patterns only
  --modern        GraphQL / WebSocket / gRPC / Firebase / Ktor
  --buildconfig   Dump BuildConfig.java constants
  --resources     strings.xml / assets/* / *.properties / *.json scan
  --smali         Smali bytecode scan (invokes + const-strings)
  --all           Everything (default if no flag given)
  -h, --help      Show this help

Output:
  file:line:match — easy to navigate.
EOF
  exit 0
}

ROOT_DIR=""
RETROFIT=false; OKHTTP=false; VOLLEY=false; URLS=false; AUTH=false
HERMES=false; MODERN=false; BUILDCFG=false; RESOURCES=false; SMALI=false
ALL_FLAG=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --retrofit) RETROFIT=true; shift ;;
    --okhttp)   OKHTTP=true; shift ;;
    --volley)   VOLLEY=true; shift ;;
    --urls)     URLS=true; shift ;;
    --auth)     AUTH=true; shift ;;
    --hermes)   HERMES=true; shift ;;
    --modern)   MODERN=true; shift ;;
    --buildconfig) BUILDCFG=true; shift ;;
    --resources)   RESOURCES=true; shift ;;
    --smali)       SMALI=true; shift ;;
    --all)         ALL_FLAG=true; shift ;;
    -h|--help)     usage ;;
    -*)            echo "Error: Unknown option $1" >&2; usage ;;
    *)             ROOT_DIR="$1"; shift ;;
  esac
done

if [[ -z "$ROOT_DIR" ]]; then
  echo "Error: No directory specified." >&2
  usage
fi
if [[ ! -d "$ROOT_DIR" ]]; then
  echo "Error: Directory not found: $ROOT_DIR" >&2
  exit 1
fi

ROOT_DIR="$(cd "$ROOT_DIR" && pwd)"
CODE_DIR="$ROOT_DIR"
RES_DIR="$ROOT_DIR"
[[ -d "$ROOT_DIR/sources"   ]] && CODE_DIR="$ROOT_DIR/sources"
[[ -d "$ROOT_DIR/resources" ]] && RES_DIR="$ROOT_DIR/resources"

# default-all if no specific flag
SPECIFIC=false
for f in "$RETROFIT" "$OKHTTP" "$VOLLEY" "$URLS" "$AUTH" "$HERMES" "$MODERN" "$BUILDCFG" "$RESOURCES" "$SMALI"; do
  [[ "$f" == true ]] && SPECIFIC=true
done
SEARCH_ALL=false
if [[ "$SPECIFIC" == false || "$ALL_FLAG" == true ]]; then SEARCH_ALL=true; fi

# Extension groups
CODE_INCL=(--include='*.java' --include='*.kt')
SMALI_INCL=(--include='*.smali')
JS_INCL=(--include='*.js')
RES_INCL=(--include='*.xml' --include='*.json' --include='*.properties' --include='*.yaml' --include='*.yml' --include='*.txt' --include='*.env' --include='*.gradle')

section() { echo; echo "==== $1 ===="; echo; }

# search <flags> <pattern> <dir>
search() {
  local flags="$1"; local pattern="$2"; local dir="$3"
  [[ -d "$dir" ]] || return 0
  # shellcheck disable=SC2086
  grep -rn $flags -E "$pattern" "$dir" 2>/dev/null || true
}

# --- Retrofit ---
if [[ "$SEARCH_ALL" == true || "$RETROFIT" == true ]]; then
  section "Retrofit Annotations"
  search "${CODE_INCL[*]}" '@(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS|HTTP)\s*\(' "$CODE_DIR"
  section "Retrofit Headers & Parameters"
  search "${CODE_INCL[*]}" '@(Headers|Header|Query|QueryMap|Path|Body|Field|FieldMap|Part|PartMap|Url)\s*\(' "$CODE_DIR"
  section "Retrofit Base URL"
  search "${CODE_INCL[*]}" '(baseUrl|base_url)\s*\(' "$CODE_DIR"
fi

# --- OkHttp ---
if [[ "$SEARCH_ALL" == true || "$OKHTTP" == true ]]; then
  section "OkHttp Request Building"
  search "${CODE_INCL[*]}" '(Request\.Builder|HttpUrl|\.newCall|\.enqueue|addInterceptor|addNetworkInterceptor)' "$CODE_DIR"
  section "OkHttp URL Construction"
  search "${CODE_INCL[*]}" '(\.url\s*\(|\.addQueryParameter|\.addPathSegment|\.scheme\s*\(|\.host\s*\()' "$CODE_DIR"
fi

# --- Volley ---
if [[ "$SEARCH_ALL" == true || "$VOLLEY" == true ]]; then
  section "Volley Requests"
  search "${CODE_INCL[*]}" '(StringRequest|JsonObjectRequest|JsonArrayRequest|ImageRequest|RequestQueue|Volley\.newRequestQueue)' "$CODE_DIR"
fi

# --- Hardcoded URLs (broadest scan) ---
if [[ "$SEARCH_ALL" == true || "$URLS" == true ]]; then
  section "Hardcoded URLs (https?://) — code"
  search "${CODE_INCL[*]}" '"https?://[^"]+' "$CODE_DIR"
  section "Hardcoded URLs (https?://) — resources"
  search "${RES_INCL[*]}" 'https?://[^[:space:]"<>]+' "$RES_DIR"
  section "Hardcoded URLs — Hermes JS (.decompiled.js)"
  search "${JS_INCL[*]}" "https?://[^[:space:]\"']+" "$ROOT_DIR"
  section "Hardcoded URLs — Smali const-strings"
  search "${SMALI_INCL[*]}" 'const-string[^"]*"https?://[^"]+' "$CODE_DIR"
  section "HttpURLConnection"
  search "${CODE_INCL[*]}" '(openConnection|setRequestMethod|HttpURLConnection|HttpsURLConnection)' "$CODE_DIR"
  section "WebView URLs / JS bridge"
  search "${CODE_INCL[*]}" '(loadUrl|loadData|evaluateJavascript|addJavascriptInterface|WebViewClient|WebChromeClient)' "$CODE_DIR"
fi

# --- Auth ---
if [[ "$SEARCH_ALL" == true || "$AUTH" == true ]]; then
  section "Authentication & API Keys (code)"
  search "${CODE_INCL[*]} -i" '(api[_-]?key|auth[_-]?token|bearer|authorization|x-api-key|client[_-]?secret|access[_-]?token|refresh[_-]?token)' "$CODE_DIR"
  section "Authentication & API Keys (resources)"
  search "${RES_INCL[*]} -i" '(api[_-]?key|auth[_-]?token|bearer|x-api-key|client[_-]?secret|access[_-]?token)' "$RES_DIR"
  section "Base URLs and Constants"
  search "${CODE_INCL[*]} -i" '(BASE_URL|API_URL|SERVER_URL|ENDPOINT|API_BASE|HOST_NAME|BACKEND_URL)' "$CODE_DIR"
fi

# --- BuildConfig ---
if [[ "$SEARCH_ALL" == true || "$BUILDCFG" == true ]]; then
  section "BuildConfig Constants"
  while IFS= read -r bc; do
    echo "--- $bc ---"
    grep -E 'public static final' "$bc" 2>/dev/null || true
  done < <(find "$CODE_DIR" -type f -name 'BuildConfig.java' 2>/dev/null)
fi

# --- Modern patterns ---
if [[ "$SEARCH_ALL" == true || "$MODERN" == true ]]; then
  section "GraphQL"
  search "${CODE_INCL[*]}" '\b(query|mutation|subscription)\s+\w+\s*[\(\{]' "$CODE_DIR"
  search "${CODE_INCL[*]}" '(apolloClient|ApolloClient|graphql\(|GraphqlClient|com\.apollographql)' "$CODE_DIR"
  section "WebSocket"
  search "${CODE_INCL[*]}" '"wss?://[^"]+' "$CODE_DIR"
  search "${CODE_INCL[*]}" '(WebSocket|okhttp3\.WebSocket|newWebSocket|onOpen|onMessage)' "$CODE_DIR"
  section "gRPC"
  search "${CODE_INCL[*]}" '(io\.grpc\.|ManagedChannelBuilder|\.newBlockingStub|\.newStub|\.proto\b)' "$CODE_DIR"
  section "Firebase"
  search "${CODE_INCL[*]}" '"https?://[^"]*\.firebaseio\.com' "$CODE_DIR"
  search "${CODE_INCL[*]}" '(FirebaseDatabase\.getInstance|FirebaseFirestore\.getInstance|FirebaseStorage|FirebaseAuth\.getInstance|FirebaseFunctions)' "$CODE_DIR"
  section "Ktor (Kotlin)"
  search "${CODE_INCL[*]}" '(io\.ktor\.client|HttpClient\s*\(|\.get<|\.post<|\.put<|\.delete<)' "$CODE_DIR"
fi

# --- Hermes ---
if [[ "$SEARCH_ALL" == true || "$HERMES" == true ]]; then
  section "Hermes Bundle — URLs in pseudocode"
  search "${JS_INCL[*]}" "https?://[^[:space:]\"']+" "$ROOT_DIR"
  section "Hermes Bundle — fetch / XHR / axios"
  search "${JS_INCL[*]}" '(fetch\s*\(|XMLHttpRequest|axios\.|\$http\.|RNFetchBlob)' "$ROOT_DIR"
  section "Hermes Bundle — LoadConstString URLs"
  search "${JS_INCL[*]}" 'LoadConstString[^"]*"https?://' "$ROOT_DIR"
fi

# --- Resources-only sweep ---
if [[ "$RESOURCES" == true ]]; then
  section "strings.xml / values / assets — URL-like values"
  search "${RES_INCL[*]}" 'https?://[^[:space:]"<>]+' "$RES_DIR"
  section "strings.xml / values — key-like names"
  search "${RES_INCL[*]} -i" '(api[_-]?key|secret|token|password|client_id)' "$RES_DIR"
fi

# --- Smali-only sweep ---
if [[ "$SMALI" == true ]]; then
  section "Smali const-string URLs"
  search "${SMALI_INCL[*]}" 'const-string[^"]*"https?://[^"]+' "$CODE_DIR"
  section "Smali invoke patterns (HTTP/Retrofit)"
  search "${SMALI_INCL[*]}" 'invoke-(virtual|static|direct).*L(retrofit2|okhttp3|org/apache/http|java/net/HttpURLConnection)' "$CODE_DIR"
fi

echo
echo "=== Search complete ==="
