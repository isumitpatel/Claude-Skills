#!/usr/bin/env bash
# find-native-strings.sh — Extract printable strings from .so libraries and
# pipe through URL/secret regex patterns.
set -euo pipefail

usage() {
  cat <<EOF
Usage: find-native-strings.sh <decompiled-dir> [--min-len N] [--all] [--entropy]

Scan all .so libraries under <decompiled-dir> (typically inside
resources/lib/<abi>/), extract printable ASCII strings, and flag
URLs, API-key prefixes, and high-entropy blobs.

Options:
  --min-len N    Minimum string length (default 6)
  --all          Print every extracted string (very verbose)
  --entropy      Add per-.so byte-entropy summary
  -h, --help     Show this help

Requires 'strings' (binutils). Falls back to grep -a on the raw file.
EOF
  exit 0
}

ROOT=""
MIN_LEN=6
PRINT_ALL=false
DO_ENTROPY=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --min-len) MIN_LEN="$2"; shift 2 ;;
    --all)     PRINT_ALL=true; shift ;;
    --entropy) DO_ENTROPY=true; shift ;;
    -h|--help) usage ;;
    -*)        echo "Unknown option $1" >&2; usage ;;
    *)         ROOT="$1"; shift ;;
  esac
done

[[ -z "$ROOT" ]] && { echo "Error: directory required" >&2; usage; }
[[ ! -d "$ROOT" ]] && { echo "Error: not found: $ROOT" >&2; exit 1; }
ROOT="$(cd "$ROOT" && pwd)"

mapfile -t SO_FILES < <(find "$ROOT" -type f -name '*.so' 2>/dev/null | sort)
if [[ ${#SO_FILES[@]} -eq 0 ]]; then
  echo "No .so files found under $ROOT"
  exit 0
fi

echo "Found ${#SO_FILES[@]} .so file(s)."
USE_STRINGS=false
command -v strings >/dev/null 2>&1 && USE_STRINGS=true
if $USE_STRINGS; then echo "Using 'strings'."; else echo "Using grep -a fallback."; fi
echo

PATTERNS=(
  "URL (http/https)|https?://[^[:space:]\"]+"
  "URL (ws/wss)|wss?://[^[:space:]\"]+"
  "Google API Key|\\bAIza[0-9A-Za-z\\-_]{35}\\b"
  "AWS Access Key|\\b(AKIA|ASIA)[0-9A-Z]{16}\\b"
  "Slack Token|\\bxox[baprs]-[0-9A-Za-z]{10,}\\b"
  "JWT|\\beyJ[A-Za-z0-9_\\-]+\\.eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\b"
  "Stripe Live|\\bsk_live_[0-9a-zA-Z]{24,}\\b"
  "GitHub Token|\\bgh[pousr]_[0-9A-Za-z]{36,}\\b"
  "Private Key (PEM)|-----BEGIN [A-Z ]*PRIVATE KEY-----"
  "Hostname-like|\\b[a-z0-9][a-z0-9\\-]{1,62}\\.[a-z]{2,}(\\.[a-z]{2,})?\\b"
  "IP address|\\b([0-9]{1,3}\\.){3}[0-9]{1,3}\\b"
  "Generic key=value|(?i)(api[_\\-]?key|token|secret|password)\\s*[=:]\\s*[A-Za-z0-9_\\-\\.]{8,}"
)

byte_entropy() {
  local f="$1"
  python3 - "$f" <<'PY' 2>/dev/null
import sys, math, collections
data = open(sys.argv[1], 'rb').read()
if not data:
    print("0"); sys.exit(0)
c = collections.Counter(data)
n = len(data)
e = -sum((v/n) * math.log2(v/n) for v in c.values())
print(f"{e:.2f}")
PY
}

for so in "${SO_FILES[@]}"; do
  rel="${so#$ROOT/}"
  size=$(stat -c%s "$so" 2>/dev/null || wc -c <"$so")
  size_kb=$((size / 1024))
  echo "==== $rel (${size_kb} KB) ===="

  if $DO_ENTROPY; then
    if command -v python3 >/dev/null 2>&1; then
      ent=$(byte_entropy "$so")
      note=""
      awk_val=$(awk "BEGIN{ print (${ent:-0} > 7.5) }")
      [[ "$awk_val" == "1" ]] && note="  ⚠ HIGH ENTROPY — possibly packed/encrypted"
      echo "  byte-entropy: $ent$note"
    fi
  fi

  if $USE_STRINGS; then
    STRDATA=$(strings -a -n "$MIN_LEN" "$so" 2>/dev/null)
  else
    STRDATA=$(grep -ao "[[:print:]]\{$MIN_LEN,\}" "$so" 2>/dev/null || true)
  fi

  if [[ -z "$STRDATA" ]]; then
    echo "  (no strings)"
    echo
    continue
  fi

  if $PRINT_ALL; then
    echo "$STRDATA" | sed 's/^/  /'
  fi

  found_any=false
  for entry in "${PATTERNS[@]}"; do
    name="${entry%%|*}"
    pat="${entry#*|}"
    # noise filter for hostname-like: skip lib*.so etc.
    matches=$(echo "$STRDATA" | grep -oP "$pat" 2>/dev/null | sort -u || true)
    if [[ -n "$matches" ]]; then
      if [[ "$name" == "Hostname-like" ]]; then
        matches=$(echo "$matches" | grep -vE '\.(so|dll|jar|dex|apk|md|txt|xml|json|kt|java)$' || true)
      fi
      [[ -z "$matches" ]] && continue
      while IFS= read -r m; do
        [[ -z "$m" ]] && continue
        echo "  [$name] $m"
        found_any=true
      done <<<"$matches"
    fi
  done
  $found_any || echo "  (no interesting strings detected)"
  echo
done

echo "=== Native strings scan complete ==="
