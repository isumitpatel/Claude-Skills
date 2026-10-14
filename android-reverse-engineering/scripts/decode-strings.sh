#!/usr/bin/env bash
# decode-strings.sh — Quick decoder for Base64 / hex / single-byte XOR / ROT13 / reverse.
set -euo pipefail

usage() {
  cat <<EOF
Usage:
  decode-strings.sh <value> [--mode auto|b64|hex|xor|rot13|reverse] [--xor-key 0xNN]
  decode-strings.sh --file <path> [--mode ...]

Auto mode prints any layer that yields printable text.
EOF
  exit 0
}

MODE="auto"
XKEY=0
FILE=""
VAL=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)    MODE="$2"; shift 2 ;;
    --xor-key) XKEY="$2"; shift 2 ;;
    --file)    FILE="$2"; shift 2 ;;
    -h|--help) usage ;;
    -*)        echo "Unknown option $1" >&2; usage ;;
    *)         VAL="$1"; shift ;;
  esac
done

# helpers
is_printable() {
  local s="$1"
  local n=${#s}
  [[ $n -eq 0 ]] && return 1
  local clean
  clean=$(printf '%s' "$s" | tr -cd '\11\12\15\40-\176')
  local nc=${#clean}
  # require >= 80% printable
  awk -v a="$nc" -v b="$n" 'BEGIN{exit !(a/b >= 0.8)}'
}

decode_b64() {
  local s="$1"
  local out
  out=$(printf '%s' "$s" | base64 -d 2>/dev/null || true)
  [[ -z "$out" ]] && return 1
  is_printable "$out" && { printf '%s' "$out"; return 0; }
  return 1
}

decode_hex() {
  local s="$1"
  local clean="${s//[^0-9A-Fa-f]/}"
  local len=${#clean}
  [[ $len -lt 2 || $((len % 2)) -ne 0 ]] && return 1
  local out
  out=$(printf '%s' "$clean" | xxd -r -p 2>/dev/null || true)
  [[ -z "$out" ]] && return 1
  is_printable "$out" && { printf '%s' "$out"; return 0; }
  return 1
}

decode_rot13() {
  printf '%s' "$1" | tr 'A-Za-z' 'N-ZA-Mn-za-m'
}

decode_reverse() {
  printf '%s' "$1" | rev
}

decode_xor() {
  local s="$1"; local key="$2"
  local clean="${s//[^0-9A-Fa-f]/}"
  python3 - "$clean" "$key" <<'PY' 2>/dev/null || true
import sys, binascii
hexstr = sys.argv[1]
key = int(sys.argv[2], 0)
try:
    raw = binascii.unhexlify(hexstr)
    out = bytes(b ^ key for b in raw)
    txt = out.decode('utf-8', errors='replace')
    print(txt)
except Exception:
    pass
PY
}

decode_one() {
  local s="$1"
  [[ -z "$s" ]] && return
  echo "INPUT: $s"
  case "$MODE" in
    auto)
      r=$(decode_b64 "$s" 2>/dev/null) && [[ -n "$r" ]] && echo "  [base64] $r" || true
      r=$(decode_hex "$s" 2>/dev/null) && [[ -n "$r" ]] && echo "  [hex]    $r" || true
      r=$(decode_rot13 "$s")
      if [[ "$r" != "$s" && "$r" =~ ^[[:print:][:space:]]+$ ]]; then echo "  [rot13]  $r"; fi
      r=$(decode_reverse "$s")
      [[ "$r" != "$s" ]] && echo "  [rev]    $r"
      ;;
    b64)     r=$(decode_b64 "$s") || true; [[ -n "$r" ]] && echo "  [b64] $r" || echo "  (decode failed)" ;;
    hex)     r=$(decode_hex "$s") || true; [[ -n "$r" ]] && echo "  [hex] $r" || echo "  (decode failed)" ;;
    rot13)   echo "  [rot13] $(decode_rot13 "$s")" ;;
    reverse) echo "  [rev]   $(decode_reverse "$s")" ;;
    xor)
      if [[ "$XKEY" == "0" ]]; then
        best=""; bestp=0
        for k in $(seq 1 255); do
          d=$(decode_xor "$s" "$k") || true
          [[ -z "$d" ]] && continue
          p=$(printf '%s' "$d" | tr -cd '\11\12\15\40-\176' | wc -c)
          if (( p > bestp )); then bestp=$p; best="[xor key=$k] $d"; fi
        done
        [[ -n "$best" ]] && echo "  $best (best of 1-byte keyspace)"
      else
        d=$(decode_xor "$s" "$XKEY") || true
        [[ -n "$d" ]] && echo "  [xor key=$XKEY] $d" || echo "  (decode failed)"
      fi
      ;;
    *) echo "Unknown mode: $MODE" >&2; exit 1 ;;
  esac
  echo
}

if [[ -n "$FILE" ]]; then
  [[ ! -f "$FILE" ]] && { echo "Error: $FILE not found" >&2; exit 1; }
  while IFS= read -r line; do
    decode_one "$(echo "$line" | tr -d '[:space:]')"
  done <"$FILE"
  exit 0
fi

[[ -z "$VAL" ]] && usage
decode_one "$VAL"
