# analyze-manifest.ps1 -- Parse AndroidManifest.xml + network_security_config.xml
# Extract security-relevant data: exported components, dangerous flags, deep links,
# permissions, intent filters, meta-data tags, and NSC contents.
param(
    [Parameter(Position=0)]
    [string]$Root,
    [string]$ManifestPath,
    [switch]$Json,
    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage: analyze-manifest.ps1 <decompiled-dir> [-ManifestPath <path>] [-Json]

Parse AndroidManifest.xml and (if referenced) network_security_config.xml.

Arguments:
  <decompiled-dir>   The jadx output directory. Script auto-locates
                     <dir>/resources/AndroidManifest.xml.

Options:
  -ManifestPath PATH Explicit manifest path (overrides auto-detect)
  -Json              Emit results as JSON object
  -Help              Show this help

Reports:
  - allowBackup, debuggable, usesCleartextTraffic, networkSecurityConfig
  - All exported Activities / Services / Receivers / Providers (with permissions)
  - All <uses-permission> entries, flagging dangerous ones
  - All deep links / intent filters (scheme/host/path)
  - All <meta-data> values (often contain API keys)
  - Network Security Config: cleartext, pinning, trust anchors, debug-overrides
"@
    exit 0
}

if ($Help) { Show-Usage }

# Resolve manifest
if (-not $ManifestPath) {
    if (-not $Root) { Write-Host "Error: directory required" -ForegroundColor Red; Show-Usage }
    if (-not (Test-Path $Root)) { Write-Host "Error: not found: $Root" -ForegroundColor Red; exit 1 }
    $Root = (Resolve-Path $Root).Path
    $candidates = @(
        (Join-Path $Root 'resources\AndroidManifest.xml'),
        (Join-Path $Root 'AndroidManifest.xml'),
        (Join-Path $Root 'base\resources\AndroidManifest.xml')
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { $ManifestPath = $c; break }
    }
    if (-not $ManifestPath) {
        Write-Host "Error: AndroidManifest.xml not found under $Root" -ForegroundColor Red
        exit 1
    }
}

if (-not (Test-Path $ManifestPath)) {
    Write-Host "Error: manifest not found: $ManifestPath" -ForegroundColor Red
    exit 1
}

# Resolve root for NSC lookup
if (-not $Root) {
    $Root = Split-Path (Split-Path $ManifestPath -Parent) -Parent
}

[xml]$xml = Get-Content -LiteralPath $ManifestPath -Raw
$ns = New-Object System.Xml.XmlNamespaceManager $xml.NameTable
$ns.AddNamespace('a', 'http://schemas.android.com/apk/res/android')

# --- Dangerous permission list (Android-classified) ---
$DangerousPermissions = @(
    'READ_SMS','SEND_SMS','RECEIVE_SMS','READ_MMS','WRITE_SMS',
    'READ_CONTACTS','WRITE_CONTACTS','GET_ACCOUNTS',
    'READ_CALL_LOG','WRITE_CALL_LOG','PROCESS_OUTGOING_CALLS',
    'READ_PHONE_STATE','READ_PHONE_NUMBERS','CALL_PHONE','ANSWER_PHONE_CALLS',
    'ADD_VOICEMAIL','USE_SIP',
    'ACCESS_FINE_LOCATION','ACCESS_COARSE_LOCATION','ACCESS_BACKGROUND_LOCATION',
    'RECORD_AUDIO','CAMERA',
    'BODY_SENSORS','ACTIVITY_RECOGNITION',
    'READ_CALENDAR','WRITE_CALENDAR',
    'READ_EXTERNAL_STORAGE','WRITE_EXTERNAL_STORAGE','MANAGE_EXTERNAL_STORAGE',
    'BIND_DEVICE_ADMIN','BIND_ACCESSIBILITY_SERVICE','REQUEST_INSTALL_PACKAGES',
    'SYSTEM_ALERT_WINDOW','WRITE_SETTINGS','PACKAGE_USAGE_STATS','QUERY_ALL_PACKAGES'
)

$Result = [ordered]@{
    manifest = $ManifestPath
    package = $xml.manifest.package
    application = [ordered]@{}
    permissions = @()
    custom_permissions = @()
    exported_components = @()
    deep_links = @()
    meta_data = @()
    network_security_config = $null
    warnings = @()
}

# --- Application flags ---
$app = $xml.manifest.application
$appFlags = [ordered]@{
    name              = $app.GetAttribute('name', $ns.LookupNamespace('a'))
    allowBackup       = $app.GetAttribute('allowBackup', $ns.LookupNamespace('a'))
    debuggable        = $app.GetAttribute('debuggable', $ns.LookupNamespace('a'))
    usesCleartextTraffic = $app.GetAttribute('usesCleartextTraffic', $ns.LookupNamespace('a'))
    networkSecurityConfig = $app.GetAttribute('networkSecurityConfig', $ns.LookupNamespace('a'))
    extractNativeLibs = $app.GetAttribute('extractNativeLibs', $ns.LookupNamespace('a'))
    requestLegacyExternalStorage = $app.GetAttribute('requestLegacyExternalStorage', $ns.LookupNamespace('a'))
}
$Result.application = $appFlags

if ($appFlags.allowBackup -eq 'true') {
    $Result.warnings += '[HIGH] allowBackup=true -- data extractable via "adb backup"'
}
if ($appFlags.debuggable -eq 'true') {
    $Result.warnings += '[CRITICAL] debuggable=true in this build -- attacker can attach debugger'
}
if ($appFlags.usesCleartextTraffic -eq 'true') {
    $Result.warnings += '[HIGH] usesCleartextTraffic=true -- HTTP traffic permitted'
}

# --- Permissions ---
foreach ($p in $xml.manifest.SelectNodes('uses-permission', $ns)) {
    $name = $p.GetAttribute('name', $ns.LookupNamespace('a'))
    $short = ($name -split '\.')[-1]
    $isDangerous = $DangerousPermissions -contains $short
    $Result.permissions += [ordered]@{
        name = $name
        dangerous = $isDangerous
    }
}
foreach ($p in $xml.manifest.SelectNodes('permission', $ns)) {
    $Result.custom_permissions += [ordered]@{
        name = $p.GetAttribute('name', $ns.LookupNamespace('a'))
        protectionLevel = $p.GetAttribute('protectionLevel', $ns.LookupNamespace('a'))
    }
}

# --- Exported components ---
foreach ($kind in @('activity','activity-alias','service','receiver','provider')) {
    $nodes = $app.SelectNodes($kind, $ns)
    foreach ($node in $nodes) {
        $name        = $node.GetAttribute('name', $ns.LookupNamespace('a'))
        $exportedAttr= $node.GetAttribute('exported', $ns.LookupNamespace('a'))
        $permission  = $node.GetAttribute('permission', $ns.LookupNamespace('a'))
        $authority   = if ($kind -eq 'provider') { $node.GetAttribute('authorities', $ns.LookupNamespace('a')) } else { '' }
        $hasFilter   = $node.SelectNodes('intent-filter', $ns).Count -gt 0

        # exported is implicit-true on Android < 12 if intent-filter present; explicit on >= 12
        $isExported = $false
        if ($exportedAttr -eq 'true') { $isExported = $true }
        elseif (-not $exportedAttr -and $hasFilter) { $isExported = $true }

        if ($isExported) {
            $entry = [ordered]@{
                type = $kind
                name = $name
                exported = $exportedAttr
                permission = $permission
                authority = $authority
                hasIntentFilter = $hasFilter
                risky = (-not $permission)
            }
            $Result.exported_components += $entry
            if (-not $permission) {
                $Result.warnings += "[HIGH] Exported $kind '$name' has no permission requirement"
            }

            # Deep links
            foreach ($f in $node.SelectNodes('intent-filter', $ns)) {
                foreach ($d in $f.SelectNodes('data', $ns)) {
                    $scheme   = $d.GetAttribute('scheme', $ns.LookupNamespace('a'))
                    $host     = $d.GetAttribute('host', $ns.LookupNamespace('a'))
                    $pathP    = $d.GetAttribute('pathPrefix', $ns.LookupNamespace('a'))
                    $pathPat  = $d.GetAttribute('pathPattern', $ns.LookupNamespace('a'))
                    $path     = $d.GetAttribute('path', $ns.LookupNamespace('a'))
                    if ($scheme -or $host) {
                        $Result.deep_links += [ordered]@{
                            component = $name
                            scheme = $scheme
                            host = $host
                            path = $path
                            pathPrefix = $pathP
                            pathPattern = $pathPat
                        }
                    }
                }
            }
        }
    }
}

# --- meta-data ---
foreach ($m in $app.SelectNodes('meta-data', $ns)) {
    $Result.meta_data += [ordered]@{
        name = $m.GetAttribute('name', $ns.LookupNamespace('a'))
        value = $m.GetAttribute('value', $ns.LookupNamespace('a'))
        resource = $m.GetAttribute('resource', $ns.LookupNamespace('a'))
    }
}

# --- Network Security Config ---
$nscRef = $appFlags.networkSecurityConfig
if ($nscRef) {
    # @xml/network_security_config -> resources/res/xml/network_security_config.xml
    $nscName = $nscRef -replace '^@xml/', ''
    $nscCandidates = @(
        (Join-Path $Root "resources\res\xml\$nscName.xml"),
        (Join-Path $Root "resources\res\xml-v24\$nscName.xml"),
        (Join-Path $Root "res\xml\$nscName.xml")
    )
    $nscPath = $null
    foreach ($c in $nscCandidates) { if (Test-Path $c) { $nscPath = $c; break } }
    if ($nscPath) {
        [xml]$nsc = Get-Content -LiteralPath $nscPath -Raw
        $nscInfo = [ordered]@{
            path = $nscPath
            base_config = $null
            domain_configs = @()
            debug_overrides = $null
        }
        $base = $nsc.'network-security-config'.'base-config'
        if ($base) {
            $nscInfo.base_config = [ordered]@{
                cleartextTrafficPermitted = $base.cleartextTrafficPermitted
                pin_set_present = ($base.SelectSingleNode('pin-set') -ne $null)
                trust_anchors = @()
            }
            foreach ($ta in $base.SelectNodes('trust-anchors/certificates')) {
                $nscInfo.base_config.trust_anchors += [ordered]@{
                    src = $ta.src
                    overridePins = $ta.overridePins
                }
            }
            if ($base.cleartextTrafficPermitted -eq 'true') {
                $Result.warnings += '[HIGH] NSC base-config cleartextTrafficPermitted=true'
            }
        }
        foreach ($dc in $nsc.'network-security-config'.'domain-config') {
            $domains = @()
            foreach ($d in $dc.SelectNodes('domain')) { $domains += $d.InnerText }
            $pins = @()
            foreach ($p in $dc.SelectNodes('pin-set/pin')) {
                $pins += [ordered]@{ digest = $p.digest; value = $p.InnerText }
            }
            $nscInfo.domain_configs += [ordered]@{
                domains = $domains
                cleartextTrafficPermitted = $dc.cleartextTrafficPermitted
                pins = $pins
            }
            if ($dc.cleartextTrafficPermitted -eq 'true') {
                $Result.warnings += "[MEDIUM] NSC domain-config (domains: $($domains -join ', ')) allows cleartext"
            }
        }
        $dbg = $nsc.'network-security-config'.'debug-overrides'
        if ($dbg) {
            $nscInfo.debug_overrides = 'present'
            $Result.warnings += '[INFO] NSC debug-overrides present -- verify they are not active in release'
        }
        $Result.network_security_config = $nscInfo
    } else {
        $Result.warnings += "[INFO] networkSecurityConfig referenced ($nscRef) but file not located"
    }
}

# --- Output ---
if ($Json) {
    $Result | ConvertTo-Json -Depth 10
    return
}

Write-Host "=== AndroidManifest Analysis ==="
Write-Host "Manifest: $($Result.manifest)"
Write-Host "Package : $($Result.package)"
Write-Host ""

Write-Host "--- Application flags ---"
foreach ($k in $appFlags.Keys) {
    $v = $appFlags[$k]
    if ($v) { Write-Host ("  {0,-30} = {1}" -f $k, $v) }
}
Write-Host ""

Write-Host "--- Permissions ($($Result.permissions.Count)) ---"
foreach ($p in $Result.permissions) {
    $marker = if ($p.dangerous) { ' [DANGEROUS]' } else { '' }
    Write-Host "  $($p.name)$marker"
}
Write-Host ""

if ($Result.custom_permissions.Count -gt 0) {
    Write-Host "--- Custom permissions ($($Result.custom_permissions.Count)) ---"
    foreach ($p in $Result.custom_permissions) {
        Write-Host "  $($p.name)  [protectionLevel=$($p.protectionLevel)]"
    }
    Write-Host ""
}

Write-Host "--- Exported components ($($Result.exported_components.Count)) ---"
foreach ($c in $Result.exported_components) {
    $risk = if ($c.risky) { ' !! NO PERMISSION' } else { "  [perm=$($c.permission)]" }
    $auth = if ($c.authority) { " authorities=$($c.authority)" } else { '' }
    Write-Host "  [$($c.type)] $($c.name)$risk$auth"
}
Write-Host ""

if ($Result.deep_links.Count -gt 0) {
    Write-Host "--- Deep links ($($Result.deep_links.Count)) ---"
    foreach ($d in $Result.deep_links) {
        $path = $d.path; if (-not $path) { $path = $d.pathPrefix }; if (-not $path) { $path = $d.pathPattern }
        Write-Host "  $($d.scheme)://$($d.host)$path   -> $($d.component)"
    }
    Write-Host ""
}

if ($Result.meta_data.Count -gt 0) {
    Write-Host "--- meta-data ($($Result.meta_data.Count)) ---"
    foreach ($m in $Result.meta_data) {
        $val = $m.value; if (-not $val) { $val = "@$($m.resource)" }
        Write-Host "  $($m.name) = $val"
    }
    Write-Host ""
}

if ($Result.network_security_config) {
    Write-Host "--- Network Security Config ---"
    Write-Host "  Path: $($Result.network_security_config.path)"
    if ($Result.network_security_config.base_config) {
        $bc = $Result.network_security_config.base_config
        Write-Host "  base-config:"
        Write-Host "    cleartextTrafficPermitted = $($bc.cleartextTrafficPermitted)"
        Write-Host "    pin-set present           = $($bc.pin_set_present)"
        foreach ($ta in $bc.trust_anchors) {
            Write-Host "    trust-anchor: src=$($ta.src) overridePins=$($ta.overridePins)"
        }
    }
    foreach ($dc in $Result.network_security_config.domain_configs) {
        Write-Host "  domain-config:"
        Write-Host "    domains: $($dc.domains -join ', ')"
        Write-Host "    cleartextTrafficPermitted = $($dc.cleartextTrafficPermitted)"
        if ($dc.pins.Count -gt 0) {
            Write-Host "    PINS:"
            foreach ($p in $dc.pins) { Write-Host "      $($p.digest): $($p.value)" }
        }
    }
    if ($Result.network_security_config.debug_overrides) {
        Write-Host "  debug-overrides: present"
    }
    Write-Host ""
}

if ($Result.warnings.Count -gt 0) {
    Write-Host "--- Warnings ($($Result.warnings.Count)) ---"
    foreach ($w in $Result.warnings) { Write-Host "  $w" }
    Write-Host ""
}

Write-Host "=== Done ==="
