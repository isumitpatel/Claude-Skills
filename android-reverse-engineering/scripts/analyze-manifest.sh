#!/usr/bin/env bash
# analyze-manifest.sh — Parse AndroidManifest.xml + network_security_config.xml
# Reports exported components, dangerous flags, deep links, permissions, NSC.
set -euo pipefail

usage() {
  cat <<EOF
Usage: analyze-manifest.sh <decompiled-dir> [--manifest PATH]

Parse AndroidManifest.xml and (if referenced) network_security_config.xml.

Options:
  --manifest PATH    Explicit manifest path (overrides auto-detect)
  -h, --help         Show this help

Requires:  xmllint (libxml2-utils)  — optional but recommended.
Falls back to grep-based parsing if xmllint is not available.
EOF
  exit 0
}

ROOT=""
MANIFEST=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --manifest) MANIFEST="$2"; shift 2 ;;
    -h|--help)  usage ;;
    -*)         echo "Unknown option $1" >&2; usage ;;
    *)          ROOT="$1"; shift ;;
  esac
done

if [[ -z "$MANIFEST" ]]; then
  [[ -z "$ROOT" ]] && { echo "Error: directory required" >&2; usage; }
  [[ ! -d "$ROOT" ]] && { echo "Error: not found: $ROOT" >&2; exit 1; }
  ROOT="$(cd "$ROOT" && pwd)"
  for c in "$ROOT/resources/AndroidManifest.xml" "$ROOT/AndroidManifest.xml" "$ROOT/base/resources/AndroidManifest.xml"; do
    [[ -f "$c" ]] && MANIFEST="$c" && break
  done
  [[ -z "$MANIFEST" ]] && { echo "Error: AndroidManifest.xml not found under $ROOT" >&2; exit 1; }
fi
[[ ! -f "$MANIFEST" ]] && { echo "Error: manifest not found: $MANIFEST" >&2; exit 1; }
[[ -z "$ROOT" ]] && ROOT="$(cd "$(dirname "$(dirname "$MANIFEST")")" && pwd)"

HAVE_XMLLINT=false
command -v xmllint >/dev/null 2>&1 && HAVE_XMLLINT=true

NS='xmlns:android="http://schemas.android.com/apk/res/android"'

DANGEROUS_PERMS=(
  READ_SMS SEND_SMS RECEIVE_SMS READ_MMS WRITE_SMS
  READ_CONTACTS WRITE_CONTACTS GET_ACCOUNTS
  READ_CALL_LOG WRITE_CALL_LOG PROCESS_OUTGOING_CALLS
  READ_PHONE_STATE READ_PHONE_NUMBERS CALL_PHONE ANSWER_PHONE_CALLS
  ADD_VOICEMAIL USE_SIP
  ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION
  RECORD_AUDIO CAMERA BODY_SENSORS ACTIVITY_RECOGNITION
  READ_CALENDAR WRITE_CALENDAR
  READ_EXTERNAL_STORAGE WRITE_EXTERNAL_STORAGE MANAGE_EXTERNAL_STORAGE
  BIND_DEVICE_ADMIN BIND_ACCESSIBILITY_SERVICE REQUEST_INSTALL_PACKAGES
  SYSTEM_ALERT_WINDOW WRITE_SETTINGS PACKAGE_USAGE_STATS QUERY_ALL_PACKAGES
)

is_dangerous() {
  local short="${1##*.}"
  for d in "${DANGEROUS_PERMS[@]}"; do
    [[ "$d" == "$short" ]] && return 0
  done
  return 1
}

echo "=== AndroidManifest Analysis ==="
echo "Manifest: $MANIFEST"
echo

if [[ "$HAVE_XMLLINT" == true ]]; then
  PKG=$(xmllint --xpath 'string(/manifest/@package)' "$MANIFEST" 2>/dev/null || echo '')
  echo "Package : $PKG"
  echo

  echo "--- Application flags ---"
  for attr in name allowBackup debuggable usesCleartextTraffic networkSecurityConfig extractNativeLibs requestLegacyExternalStorage; do
    val=$(xmllint --xpath "string(/manifest/application/@*[local-name()='$attr'])" "$MANIFEST" 2>/dev/null || true)
    [[ -n "$val" ]] && printf "  %-30s = %s\n" "$attr" "$val"
  done
  echo

  echo "--- Permissions ---"
  while IFS= read -r p; do
    [[ -z "$p" ]] && continue
    marker=""
    is_dangerous "$p" && marker=" [DANGEROUS]"
    echo "  $p$marker"
  done < <(xmllint --xpath '//uses-permission/@*[local-name()="name"]' "$MANIFEST" 2>/dev/null | grep -oE 'name="[^"]+"' | sed 's/name="//;s/"//' || true)
  echo

  echo "--- Custom permissions ---"
  xmllint --xpath '//manifest/permission' "$MANIFEST" 2>/dev/null | grep -oE 'name="[^"]+"|protectionLevel="[^"]+"' || echo "  (none)"
  echo

  echo "--- Exported components ---"
  for kind in activity activity-alias service receiver provider; do
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      # crude: capture name and exported/permission attrs
      name=$(echo "$line"   | grep -oE 'android:name="[^"]+"'       | head -1 | sed 's/.*"\([^"]*\)"/\1/')
      exported=$(echo "$line" | grep -oE 'android:exported="[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"/\1/')
      perm=$(echo "$line"   | grep -oE 'android:permission="[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"/\1/')
      [[ -z "$name" ]] && continue
      if [[ "$exported" == "true" ]]; then
        risk=""
        [[ -z "$perm" ]] && risk=" ⚠ NO PERMISSION"
        echo "  [$kind] $name$risk  (perm=${perm:-none})"
      fi
    done < <(grep -oE "<${kind}[^>]+>" "$MANIFEST")
  done
  echo

  echo "--- Deep links / intent-filter <data> ---"
  # grep-based: list scheme/host/path triples
  grep -oE '<data[^/]+/>' "$MANIFEST" 2>/dev/null | while read -r line; do
    scheme=$(echo "$line" | grep -oE 'android:scheme="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/')
    host=$(echo "$line"   | grep -oE 'android:host="[^"]+"'   | sed 's/.*"\([^"]*\)"/\1/')
    path=$(echo "$line"   | grep -oE 'android:(path|pathPrefix|pathPattern)="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/')
    [[ -n "$scheme" || -n "$host" ]] && echo "  $scheme://$host$path"
  done
  echo

  echo "--- meta-data ---"
  grep -oE '<meta-data[^/]+/>' "$MANIFEST" 2>/dev/null | while read -r line; do
    name=$(echo "$line"  | grep -oE 'android:name="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/')
    value=$(echo "$line" | grep -oE 'android:value="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/')
    res=$(echo "$line"   | grep -oE 'android:resource="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/')
    [[ -n "$name" ]] && echo "  $name = ${value:-@$res}"
  done
  echo
else
  echo "(xmllint not available — using grep-only fallback)"
  echo
  echo "--- Package ---"
  grep -oE 'package="[^"]+"' "$MANIFEST" | head -1
  echo
  echo "--- Permissions ---"
  grep -oE '<uses-permission[^/]+/>' "$MANIFEST" | grep -oE 'android:name="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/' | while read -r p; do
    marker=""; is_dangerous "$p" && marker=" [DANGEROUS]"
    echo "  $p$marker"
  done
  echo
  echo "--- Exported = true ---"
  grep -oE '<(activity|activity-alias|service|receiver|provider)[^>]*android:exported="true"[^>]*>' "$MANIFEST" | while read -r l; do
    name=$(echo "$l" | grep -oE 'android:name="[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"/\1/')
    perm=$(echo "$l" | grep -oE 'android:permission="[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"/\1/')
    tag=$(echo "$l" | grep -oE '<[a-z\-]+' | sed 's/<//')
    risk=""; [[ -z "$perm" ]] && risk=" ⚠ NO PERMISSION"
    echo "  [$tag] $name$risk  (perm=${perm:-none})"
  done
  echo
  echo "--- Deep links ---"
  grep -oE '<data[^/]+/>' "$MANIFEST" | while read -r l; do
    scheme=$(echo "$l" | grep -oE 'android:scheme="[^"]+"' | sed 's/.*"\([^"]*\)"/\1/')
    host=$(echo "$l"   | grep -oE 'android:host="[^"]+"'   | sed 's/.*"\([^"]*\)"/\1/')
    [[ -n "$scheme" || -n "$host" ]] && echo "  $scheme://$host"
  done
  echo
fi

# --- Warnings ---
echo "--- Warnings ---"
WARN_COUNT=0
for flag in allowBackup debuggable usesCleartextTraffic; do
  if grep -qE "android:$flag=\"true\"" "$MANIFEST"; then
    case "$flag" in
      allowBackup)          echo "  [HIGH] allowBackup=true — data extractable via 'adb backup'"; ((WARN_COUNT++)) ;;
      debuggable)           echo "  [CRITICAL] debuggable=true — attacker can attach debugger"; ((WARN_COUNT++)) ;;
      usesCleartextTraffic) echo "  [HIGH] usesCleartextTraffic=true — HTTP traffic permitted"; ((WARN_COUNT++)) ;;
    esac
  fi
done

# Exported without permission
while IFS= read -r l; do
  name=$(echo "$l" | grep -oE 'android:name="[^"]+"' | head -1 | sed 's/.*"\([^"]*\)"/\1/')
  tag=$(echo "$l" | grep -oE '<[a-z\-]+' | sed 's/<//')
  echo "  [HIGH] Exported $tag '$name' has no permission requirement"
  ((WARN_COUNT++))
done < <(grep -oE '<(activity|activity-alias|service|receiver|provider)[^>]*android:exported="true"[^>]*>' "$MANIFEST" | grep -v 'android:permission=')

[[ $WARN_COUNT -eq 0 ]] && echo "  (none)"
echo

# --- Network Security Config ---
NSC_REF=$(grep -oE 'android:networkSecurityConfig="[^"]+"' "$MANIFEST" | head -1 | sed 's/.*"\([^"]*\)"/\1/')
if [[ -n "$NSC_REF" ]]; then
  NSC_NAME="${NSC_REF#@xml/}"
  for c in "$ROOT/resources/res/xml/$NSC_NAME.xml" "$ROOT/resources/res/xml-v24/$NSC_NAME.xml" "$ROOT/res/xml/$NSC_NAME.xml"; do
    if [[ -f "$c" ]]; then
      echo "--- Network Security Config ---"
      echo "  Path: $c"
      cleartext=$(grep -oE 'cleartextTrafficPermitted="[^"]+"' "$c" | head -1 | sed 's/.*"\([^"]*\)"/\1/')
      [[ -n "$cleartext" ]] && echo "  cleartextTrafficPermitted = $cleartext"
      if grep -q '<pin-set' "$c"; then
        echo "  pin-set: PRESENT (certificate pinning enabled)"
        grep -oE '<pin[^>]+>[^<]+</pin>' "$c" | sed 's/^/    /'
      else
        echo "  pin-set: not present"
      fi
      if grep -q 'debug-overrides' "$c"; then
        echo "  [INFO] debug-overrides present — verify not active in release"
      fi
      domains=$(grep -oE '<domain[^>]*>[^<]+</domain>' "$c" | sed 's/<[^>]*>//g')
      [[ -n "$domains" ]] && echo "  Configured domains:" && echo "$domains" | sed 's/^/    /'
      echo
      break
    fi
  done
fi

echo "=== Done ==="
