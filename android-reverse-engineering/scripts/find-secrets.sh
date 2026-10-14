#!/usr/bin/env bash
# find-secrets.sh — Scan decompiled output for hardcoded secrets, API keys, tokens.
# Layers: known-prefix regex + generic keyword regex + optional Base64 decode.
set -euo pipefail

usage() {
  cat <<EOF
Usage: find-secrets.sh <decompiled-dir> [OPTIONS]

Scan a decompiled APK output for hardcoded secrets, API keys, tokens, and
high-entropy strings.

Options:
  --json          Emit findings as NDJSON to stdout (one finding per line)
  --no-base64     Skip Base64 decode attempts
  -h, --help      Show this help

Scans: *.java *.kt *.smali *.xml *.json *.properties *.yaml *.yml
       *.gradle *.txt *.env *.js *.html *.cfg *.conf *.ini
EOF
  exit 0
}

ROOT=""
JSON_OUT=false
NO_B64=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --json)      JSON_OUT=true; shift ;;
    --no-base64) NO_B64=true; shift ;;
    -h|--help)   usage ;;
    -*)          echo "Unknown option $1" >&2; usage ;;
    *)           ROOT="$1"; shift ;;
  esac
done

[[ -z "$ROOT" ]] && { echo "Error: directory required" >&2; usage; }
[[ ! -d "$ROOT" ]] && { echo "Error: not found: $ROOT" >&2; exit 1; }
ROOT="$(cd "$ROOT" && pwd)"

INCL=(--include='*.java' --include='*.kt' --include='*.smali'
      --include='*.xml' --include='*.json' --include='*.properties'
      --include='*.yaml' --include='*.yml' --include='*.gradle'
      --include='*.txt' --include='*.env' --include='*.js' --include='*.html'
      --include='*.cfg' --include='*.conf' --include='*.ini')

# Known patterns:  name|severity|regex (PCRE)
KNOWN=(
  "AWS Access Key|CRITICAL|\\b(AKIA|ASIA)[0-9A-Z]{16}\\b"
  "AWS Secret heuristic|CRITICAL|(?i)aws[_\\-]?(secret|sk)[\"' :=]+([A-Za-z0-9/+=]{40})"
  "Google API Key|HIGH|\\bAIza[0-9A-Za-z\\-_]{35}\\b"
  "Google OAuth Token|CRITICAL|\\bya29\\.[0-9A-Za-z\\-_]{20,}\\b"
  "Firebase Database URL|MEDIUM|\\b[a-z0-9-]+\\.firebaseio\\.com\\b"
  "Firebase Cloud Messaging|HIGH|\\bAAAA[A-Za-z0-9_\\-]{7}:[A-Za-z0-9_\\-]{140}\\b"
  "JWT Token|HIGH|\\beyJ[A-Za-z0-9_\\-]+\\.eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\b"
  "Slack Token|CRITICAL|\\bxox[baprs]-[0-9A-Za-z]{10,}\\b"
  "Stripe Live Secret|CRITICAL|\\bsk_live_[0-9a-zA-Z]{24,}\\b"
  "Stripe Live Publishable|MEDIUM|\\bpk_live_[0-9a-zA-Z]{24,}\\b"
  "GitHub Token|CRITICAL|\\bgh[pousr]_[0-9A-Za-z]{36,}\\b"
  "Twilio Account SID|HIGH|\\bAC[0-9a-f]{32}\\b"
  "Twilio API Key|HIGH|\\bSK[0-9a-f]{32}\\b"
  "SendGrid Key|CRITICAL|\\bSG\\.[A-Za-z0-9_\\-]{22}\\.[A-Za-z0-9_\\-]{43}\\b"
  "Mailgun Key|HIGH|\\bkey-[0-9a-f]{32}\\b"
  "Mapbox Token|MEDIUM|\\bpk\\.eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\b"
  "Square Access Token|CRITICAL|\\bsq0atp-[0-9A-Za-z_\\-]{22}\\b"
  "Square OAuth Secret|CRITICAL|\\bsq0csp-[0-9A-Za-z_\\-]{43}\\b"
  "Private Key (PEM)|CRITICAL|-----BEGIN (RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY-----"
  "Generic Bearer Token|MEDIUM|(?i)bearer\\s+[A-Za-z0-9_\\-\\.=]{20,}"
  "Basic Auth Header|MEDIUM|(?i)basic\\s+[A-Za-z0-9+/=]{16,}"
)

GENERIC=(
  "Generic api_key assignment|MEDIUM|(?i)(api[_\\-]?key|apikey)\\s*[=:]\\s*[\"']([A-Za-z0-9_\\-\\.]{16,})[\"']"
  "Generic secret assignment|MEDIUM|(?i)(secret|client[_\\-]?secret)\\s*[=:]\\s*[\"']([A-Za-z0-9_\\-\\.]{16,})[\"']"
  "Generic password assignment|MEDIUM|(?i)(password|passwd|pwd)\\s*[=:]\\s*[\"']([^\"'[:space:]]{6,})[\"']"
  "Generic token assignment|MEDIUM|(?i)(access[_\\-]?token|auth[_\\-]?token|session[_\\-]?token|refresh[_\\-]?token)\\s*[=:]\\s*[\"']([A-Za-z0-9_\\-\\.]{16,})[\"']"
  "Encryption / signing key|HIGH|(?i)(encryption[_\\-]?key|signing[_\\-]?key|master[_\\-]?key|hmac[_\\-]?key)\\s*[=:]\\s*[\"']([A-Za-z0-9_\\-\\.+/=]{16,})[\"']"
  "DB connection / URI|HIGH|(?i)(jdbc:[a-z]+://|mongodb(\\+srv)?://|redis://|postgres(ql)?://)[^[:space:]\"']+"
)

declare -a FINDINGS_RAW

emit_finding() {
  local sev="$1"; local cat="$2"; local file="$3"; local line="$4"; local match="$5"; local note="${6:-}"
  if [[ "$JSON_OUT" == true ]]; then
    # Escape minimal for JSON
    local m="${match//\\/\\\\}"; m="${m//\"/\\\"}"
    local n="${note//\\/\\\\}"; n="${n//\"/\\\"}"
    printf '{"severity":"%s","category":"%s","file":"%s","line":%s,"match":"%s","note":"%s"}\n' \
      "$sev" "$cat" "$file" "$line" "$m" "$n"
  else
    FINDINGS_RAW+=("$sev|$cat|$file|$line|$match|$note")
  fi
}

scan_pattern() {
  local name="$1"; local sev="$2"; local pat="$3"
  # grep -P for PCRE; -o lists each match. Use -H always for filename.
  while IFS= read -r hit; do
    # hit format: file:line:matchtext
    local file line matchtext
    file="${hit%%:*}"
    local rest="${hit#*:}"
    line="${rest%%:*}"
    matchtext="${rest#*:}"
    emit_finding "$sev" "$name" "$file" "$line" "$matchtext"
  done < <(grep -rHnoP "${INCL[@]}" "$pat" "$ROOT" 2>/dev/null || true)
}

# --- Layer 1: known patterns ---
for entry in "${KNOWN[@]}"; do
  IFS='|' read -r name sev pat <<<"$entry"
  scan_pattern "$name" "$sev" "$pat"
done

# --- Layer 2: generic patterns ---
for entry in "${GENERIC[@]}"; do
  IFS='|' read -r name sev pat <<<"$entry"
  scan_pattern "$name" "$sev" "$pat"
done

# --- Layer 3: Base64 candidates with decode ---
if [[ "$NO_B64" != true ]]; then
  while IFS= read -r hit; do
    local_file="${hit%%:*}"
    local_rest="${hit#*:}"
    local_line="${local_rest%%:*}"
    local_match="${local_rest#*:}"
    # decode with base64; reject non-printable
    decoded=$(echo -n "$local_match" | base64 -d 2>/dev/null || true)
    if [[ -n "$decoded" ]]; then
      if echo -n "$decoded" | LC_ALL=C grep -aqE '(http|api|key|token|secret|password|BEGIN |firebase|aws|user|email)'; then
        emit_finding "INFO" "Base64 (decoded)" "$local_file" "$local_line" "$local_match" "decoded: $decoded"
      fi
    fi
  done < <(grep -rHnoP "${INCL[@]}" '\b[A-Za-z0-9+/]{24,}={0,2}\b' "$ROOT" 2>/dev/null || true)
fi

# --- Output (text mode) ---
if [[ "$JSON_OUT" == true ]]; then exit 0; fi

if [[ ${#FINDINGS_RAW[@]} -eq 0 ]]; then
  echo
  echo "No secrets detected."
  exit 0
fi

# Sort by severity ordering
order=("CRITICAL" "HIGH" "MEDIUM" "LOW" "INFO")
for sev in "${order[@]}"; do
  count=0
  for f in "${FINDINGS_RAW[@]}"; do
    IFS='|' read -r s _ _ _ _ _ <<<"$f"
    [[ "$s" == "$sev" ]] && ((count++)) || true
  done
  [[ $count -eq 0 ]] && continue
  echo
  echo "==== $sev ($count) ===="
  echo
  for f in "${FINDINGS_RAW[@]}"; do
    IFS='|' read -r s c file line m note <<<"$f"
    [[ "$s" != "$sev" ]] && continue
    rel="${file#$ROOT/}"
    if [[ -n "$note" ]]; then
      echo "[$c] $rel:$line  ->  $m  [$note]"
    else
      echo "[$c] $rel:$line  ->  $m"
    fi
  done
done

echo
echo "=== Total findings: ${#FINDINGS_RAW[@]} ==="
