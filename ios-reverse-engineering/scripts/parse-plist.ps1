<#
.SYNOPSIS
    Parse Apple plist files (binary or XML) to JSON on Windows using Python plistlib.
.DESCRIPTION
    Converts .plist files to human-readable JSON. Handles both binary and XML formats.
    Usage: & parse-plist.ps1 <plist-file> [-Output <json-file>]
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$PlistFile,

    [Parameter(Mandatory=$false)]
    [string]$Output = ''
)

. "$PSScriptRoot\_resolve-root.ps1"

if (-not (Test-Path $PlistFile)) {
    Write-Error "File not found: $PlistFile"
    exit 1
}

# Find Python
$pythonCmd = $null
foreach ($cmd in @('python3', 'python', 'py')) {
    if (Get-Command $cmd -ErrorAction SilentlyContinue) {
        $pythonCmd = $cmd
        break
    }
}
if (-not $pythonCmd) {
    Write-Error "Python 3 is required. Run: & `"$(Get-ScriptsDir)\install-dep.ps1`" python"
    exit 1
}

$pyScript = @"
import plistlib, json, sys, base64, datetime

def serialize(obj):
    if isinstance(obj, bytes):
        return base64.b64encode(obj).decode('ascii')
    if isinstance(obj, datetime.datetime):
        return obj.isoformat()
    if isinstance(obj, (list, tuple)):
        return [serialize(i) for i in obj]
    if isinstance(obj, dict):
        return {str(k): serialize(v) for k, v in obj.items()}
    return obj

try:
    with open(sys.argv[1], 'rb') as f:
        data = plistlib.load(f)
    print(json.dumps(serialize(data), indent=2, ensure_ascii=False))
except Exception as e:
    print(json.dumps({"error": str(e)}), file=sys.stderr)
    sys.exit(1)
"@

$tempPy = Join-Path $env:TEMP 'ios_re_parse_plist.py'
$pyScript | Out-File -FilePath $tempPy -Encoding utf8 -Force

$result = & $pythonCmd $tempPy $PlistFile 2>&1

if ($Output) {
    $result | Out-File -FilePath $Output -Encoding utf8 -Force
    Write-Host "  Plist parsed to: $Output" -ForegroundColor Green
} else {
    Write-Output $result
}

Remove-Item $tempPy -ErrorAction SilentlyContinue
