# _resolve-root.sh — Source this in other scripts to set SKILL_ROOT / SCRIPTS_DIR.
# Usage:  . "$(dirname "$0")/_resolve-root.sh"
if [[ -n "${CLAUDE_PLUGIN_ROOT:-}" && -d "$CLAUDE_PLUGIN_ROOT/skills/android-reverse-engineering" ]]; then
  SKILL_ROOT="$CLAUDE_PLUGIN_ROOT/skills/android-reverse-engineering"
else
  _self="${BASH_SOURCE[0]:-$0}"
  _dir="$(cd "$(dirname "$_self")" && pwd)"
  SKILL_ROOT="$(cd "$_dir/.." && pwd)"
fi
SCRIPTS_DIR="$SKILL_ROOT/scripts"
REFERENCES_DIR="$SKILL_ROOT/references"
export SKILL_ROOT SCRIPTS_DIR REFERENCES_DIR
