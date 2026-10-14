<#
.SYNOPSIS
    Shared helper — resolves the iOS reverse engineering skill root path.
.DESCRIPTION
    Resolves the skill root directory. Checks CLAUDE_PLUGIN_ROOT and
    ANTIGRAVITY_SKILL_ROOT env vars first, then falls back to $PSScriptRoot\..
    (relative to the scripts/ directory), so it works regardless of install location.
    Also refreshes PATH from the user environment so newly installed tools are found
    without restarting the terminal.
#>

# Refresh PATH from user environment (picks up tools installed by install-dep.ps1)
$userPath = [System.Environment]::GetEnvironmentVariable('Path', 'User')
$machinePath = [System.Environment]::GetEnvironmentVariable('Path', 'Machine')
$env:Path = "$userPath;$machinePath"

# Also add common tool locations
$localBin = Join-Path $env:USERPROFILE '.local\bin'
$localShare = Join-Path $env:USERPROFILE '.local\share'
if (Test-Path $localBin) { $env:Path = "$localBin;$env:Path" }

# Resolve skill root
if ($env:CLAUDE_PLUGIN_ROOT -and (Test-Path (Join-Path $env:CLAUDE_PLUGIN_ROOT 'skills\ios-reverse-engineering'))) {
    $script:SkillRoot = (Join-Path $env:CLAUDE_PLUGIN_ROOT 'skills\ios-reverse-engineering')
} elseif ($env:ANTIGRAVITY_SKILL_ROOT) {
    $script:SkillRoot = $env:ANTIGRAVITY_SKILL_ROOT
} else {
    $script:SkillRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

# Export for use by callers
$Global:IOS_RE_ROOT = $script:SkillRoot

function Get-SkillRoot {
    return $script:SkillRoot
}

function Get-ScriptsDir {
    return (Join-Path $script:SkillRoot 'scripts')
}

function Get-ReferencesDir {
    return (Join-Path $script:SkillRoot 'references')
}

function Get-GhidraScriptsDir {
    return (Join-Path $script:SkillRoot 'scripts\ghidra')
}

function Write-SkillBanner {
    param([string]$Phase)
    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  iOS Reverse Engineering Skill — $Phase" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""
}
