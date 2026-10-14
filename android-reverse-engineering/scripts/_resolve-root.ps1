# _resolve-root.ps1 -- Shared helper. Dot-source this from other scripts.
# Resolves $SkillRoot: prefer CLAUDE_PLUGIN_ROOT-rooted layout, fall back to
# the parent of this script (works for raw ~/.claude/skills/<name>/scripts).
if ($env:CLAUDE_PLUGIN_ROOT) {
    $candidate = Join-Path $env:CLAUDE_PLUGIN_ROOT 'skills\android-reverse-engineering'
    if (Test-Path $candidate) { $SkillRoot = $candidate }
}
if (-not $SkillRoot) {
    # _resolve-root.ps1 lives in <skill>/scripts; parent is the skill folder
    $SkillRoot = Split-Path -Parent $PSScriptRoot
    if (-not $SkillRoot -or -not (Test-Path $SkillRoot)) {
        $SkillRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
        $SkillRoot = Split-Path -Parent $SkillRoot
    }
}
$ScriptsDir    = Join-Path $SkillRoot 'scripts'
$ReferencesDir = Join-Path $SkillRoot 'references'
