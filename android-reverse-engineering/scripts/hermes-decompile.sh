#!/usr/bin/env bash
# hermes-decompile.sh — Detect Hermes bytecode bundles in a decompiled APK
# and decompile them back to JavaScript using hermes-dec.
#
# React Native apps that ship with Hermes engine compile the JS bundle to
# Hermes bytecode (.hbc / .bundle). After APK decompilation these files sit
# in resources/assets/ as unreadable binaries. This script finds them, runs
# hermes-dec, writes <name>.decompiled.js next to each bundle, and renames
# the original to <name>.<ext>.orig as a backup.
#
# hermes-dec source: https://github.com/P1sec/hermes-dec
# Locate via $HERMES_DEC_PATH or common install paths.

set -euo pipefail

usage() {
  cat <<EOF
Usage: hermes-decompile.sh [OPTIONS] <directory-or-file>

Scan a decompiled APK directory (or a single file) for Hermes bytecode
bundles and decompile them back to JavaScript with hermes-dec.

Arguments:
  <directory-or-file>   Path to a decompiled APK directory (or a .bundle/.hbc file)

Options:
  --no-backup    Don't keep the original bundle as <name>.<ext>.orig
  --force        Overwrite existing .decompiled.js output
  -h, --help     Show this help

Environment:
  HERMES_DEC_PATH   Path to hermes-dec's hbc_decompiler.py
                    (default: search common install paths)

Examples:
  hermes-decompile.sh myapp-decompiled
  hermes-decompile.sh myapp-decompiled/base
  hermes-decompile.sh index.android.bundle
EOF
  exit 0
}

NO_BACKUP=false
FORCE=false
TARGET=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-backup) NO_BACKUP=true; shift ;;
    --force)     FORCE=true; shift ;;
    -h|--help)   usage ;;
    -*)          echo "Error: Unknown option $1" >&2; usage ;;
    *)           TARGET="$1"; shift ;;
  esac
done

if [[ -z "$TARGET" ]]; then
  echo "Error: No path specified." >&2
  usage
fi

if [[ ! -e "$TARGET" ]]; then
  echo "Error: Path not found: $TARGET" >&2
  exit 1
fi

# --- Locate python ---
find_python() {
  for name in python3 python py; do
    if command -v "$name" &>/dev/null; then
      echo "$name"
      return 0
    fi
  done
  return 1
}

# --- Locate hermes-dec ---
find_hermes_dec() {
  if [[ -n "${HERMES_DEC_PATH:-}" ]] && [[ -f "$HERMES_DEC_PATH" ]]; then
    echo "$HERMES_DEC_PATH"
    return 0
  fi
  for candidate in \
    "$HOME/.local/share/hermes-dec/src/hermes_dec/decompilation/hbc_decompiler.py" \
    "$HOME/hermes-dec/src/hermes_dec/decompilation/hbc_decompiler.py" \
    "/d/Sumit Patel/Tools/tools/hermes-dec/src/hermes_dec/decompilation/hbc_decompiler.py" \
    "/c/Tools/hermes-dec/src/hermes_dec/decompilation/hbc_decompiler.py"; do
    if [[ -f "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  if command -v hbc-decompiler &>/dev/null; then
    echo "hbc-decompiler"
    return 0
  fi
  return 1
}

# --- Hermes magic detection ---
# Hermes bytecode files start with the 8-byte magic 'c6 1f bc 03 c1 03 00 00'.
is_hermes_bytecode() {
  local file="$1"
  local magic
  magic=$(head -c 4 "$file" 2>/dev/null | od -An -tx1 | tr -d ' \n')
  [[ "$magic" == "c61fbc03" ]]
}

# --- Find candidate bundles ---
candidates=()
if [[ -d "$TARGET" ]]; then
  while IFS= read -r -d '' f; do
    candidates+=("$f")
  done < <(find "$TARGET" -type f \( -name "*.bundle" -o -name "*.hbc" \) -print0)
else
  candidates+=("$TARGET")
fi

if [[ ${#candidates[@]} -eq 0 ]]; then
  echo "No .bundle or .hbc files found under: $TARGET"
  exit 0
fi

echo "=== Hermes Bundle Decompile ==="
echo "Found ${#candidates[@]} candidate file(s)."

hermes_files=()
for f in "${candidates[@]}"; do
  if is_hermes_bytecode "$f"; then
    hermes_files+=("$f")
  else
    echo "[SKIP] $f — not Hermes bytecode (plain JS / unknown format)"
  fi
done

if [[ ${#hermes_files[@]} -eq 0 ]]; then
  echo
  echo "No Hermes-encoded bundles to decompile."
  exit 0
fi

echo
echo "Hermes bytecode bundles detected: ${#hermes_files[@]}"
for f in "${hermes_files[@]}"; do echo "  - $f"; done
echo

# --- Verify deps only if we have work to do ---
if ! python_cmd=$(find_python); then
  echo "Error: Python not found in PATH. Install Python 3.8+ to use hermes-dec." >&2
  exit 1
fi

if ! hermes_dec=$(find_hermes_dec); then
  echo "Error: hermes-dec not found." >&2
  echo "Set HERMES_DEC_PATH to the absolute path of hbc_decompiler.py" >&2
  echo "or install hermes-dec from https://github.com/P1sec/hermes-dec" >&2
  exit 1
fi

echo "Python:     $python_cmd"
echo "hermes-dec: $hermes_dec"
echo

# --- Decompile each bundle ---
success=0
failed=0
for src in "${hermes_files[@]}"; do
  dir=$(dirname "$src")
  base=$(basename "$src")
  stem="${base%.*}"
  out_js="$dir/$stem.decompiled.js"

  if [[ -f "$out_js" ]] && [[ "$FORCE" != true ]]; then
    echo "[SKIP] $out_js already exists (use --force to overwrite)"
    continue
  fi

  echo "[RUN ] $base -> $stem.decompiled.js"
  err_log=$(mktemp)
  if "$python_cmd" "$hermes_dec" "$src" "$out_js" 2>"$err_log"; then
    if [[ -s "$out_js" ]]; then
      size=$(du -h "$out_js" | cut -f1)
      echo "[OK  ] $stem.decompiled.js ($size)"
      if [[ "$NO_BACKUP" != true ]] && [[ ! -e "$src.orig" ]]; then
        mv "$src" "$src.orig"
        echo "       original moved to $(basename "$src.orig")"
      fi
      success=$((success + 1))
    else
      echo "[FAIL] $base — empty output" >&2
      failed=$((failed + 1))
    fi
  else
    echo "[FAIL] $base" >&2
    [[ -s "$err_log" ]] && cat "$err_log" >&2
    failed=$((failed + 1))
  fi
  rm -f "$err_log"
done

echo
echo "=== Hermes decompile summary ==="
echo "Success: $success"
echo "Failed:  $failed"
[[ $failed -gt 0 ]] && exit 1
exit 0
