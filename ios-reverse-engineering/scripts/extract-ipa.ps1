<#
.SYNOPSIS
    Extract and analyze iOS IPA, .app, Mach-O, .dylib, and .framework files.
.DESCRIPTION
    Core extraction script for iOS reverse engineering on Windows.
    Extracts IPA archives, runs ipsw class-dump for ObjC/Swift headers,
    extracts Info.plist, entitlements, frameworks, and string constants.

    Usage: & extract-ipa.ps1 [OPTIONS] <file>
.PARAMETER Target
    Path to the IPA, .app, Mach-O, .dylib, or .framework file.
.PARAMETER Output
    Custom output directory (default: <filename>-analysis).
.PARAMETER NoClassDump
    Skip class-dump (faster, metadata-only analysis).
.PARAMETER Thin
    Extract specific architecture from fat binaries (e.g., arm64).
.PARAMETER SwiftDemangle
    Demangle Swift symbols in output.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$Target,

    [Parameter(Mandatory=$false)]
    [Alias('o')]
    [string]$Output = '',

    [switch]$NoClassDump,
    [string]$Thin = '',
    [switch]$SwiftDemangle
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "Extract & Analyze"

# ─── Validate input ──────────────────────────────────────────────────
if (-not (Test-Path $Target)) {
    Write-Error "Target not found: $Target"
    exit 1
}

$targetItem = Get-Item $Target
$targetName = $targetItem.BaseName
$targetExt  = $targetItem.Extension.ToLower()

# ─── Determine output directory ──────────────────────────────────────
if (-not $Output) {
    $Output = Join-Path (Split-Path $Target -Parent) "$targetName-analysis"
}
New-Item -ItemType Directory -Path $Output -Force | Out-Null
Write-Host "  Output directory: $Output" -ForegroundColor Cyan

# ─── Determine input type ────────────────────────────────────────────
$inputType = 'unknown'
$appBundle = $null
$mainBinary = $null

switch ($targetExt) {
    '.ipa' { $inputType = 'ipa' }
    '.app' { $inputType = 'app'; $appBundle = $Target }
    '.dylib' { $inputType = 'dylib'; $mainBinary = $Target }
    '.framework' { $inputType = 'framework' }
    default {
        # Check if it's a Mach-O binary (no extension or unknown)
        if (-not $targetItem.PSIsContainer) {
            $inputType = 'macho'
            $mainBinary = $Target
        } elseif ($targetExt -eq '.app') {
            $inputType = 'app'
            $appBundle = $Target
        }
    }
}

Write-Host "  Input type: $inputType" -ForegroundColor White
Write-Host "  Target: $Target" -ForegroundColor White

# ═══ PHASE: Extract IPA ══════════════════════════════════════════════
if ($inputType -eq 'ipa') {
    Write-Host ""
    Write-Host "  [1/6] Extracting IPA archive..." -ForegroundColor Yellow

    $extractDir = Join-Path $Output '_extracted'
    New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

    # Try Expand-Archive first, fall back to 7z
    try {
        # Rename to .zip temporarily if needed
        $zipCopy = Join-Path $env:TEMP "$targetName.zip"
        Copy-Item $Target $zipCopy -Force
        Expand-Archive -Path $zipCopy -DestinationPath $extractDir -Force
        Remove-Item $zipCopy -ErrorAction SilentlyContinue
    } catch {
        if (Get-Command '7z' -ErrorAction SilentlyContinue) {
            & 7z x $Target -o"$extractDir" -y | Out-Null
        } else {
            Write-Error "Failed to extract IPA. Install 7-Zip: & install-dep.ps1 7zip"
            exit 1
        }
    }

    # Find .app bundle inside Payload/
    $appBundle = Get-ChildItem -Path $extractDir -Recurse -Directory -Filter '*.app' | Select-Object -First 1
    if (-not $appBundle) {
        Write-Error "No .app bundle found inside IPA"
        exit 1
    }
    $appBundle = $appBundle.FullName
    Write-Host "  Found app bundle: $(Split-Path $appBundle -Leaf)" -ForegroundColor Green
}

# ═══ PHASE: Handle .framework ════════════════════════════════════════
if ($inputType -eq 'framework') {
    $fwName = $targetItem.BaseName
    $mainBinary = Join-Path $Target $fwName
    if (-not (Test-Path $mainBinary)) {
        # Try to find any binary inside
        $mainBinary = Get-ChildItem -Path $Target -File | Where-Object {
            $_.Extension -eq '' -or $_.Extension -eq $null
        } | Select-Object -First 1
        if ($mainBinary) { $mainBinary = $mainBinary.FullName }
    }
}

# ═══ PHASE: Locate main binary from .app ═════════════════════════════
if ($appBundle) {
    Write-Host ""
    Write-Host "  [2/6] Locating main binary..." -ForegroundColor Yellow

    # Read Info.plist to find CFBundleExecutable
    $infoPlist = Join-Path $appBundle 'Info.plist'
    if (Test-Path $infoPlist) {
        $plistJson = & "$PSScriptRoot\parse-plist.ps1" $infoPlist 2>$null
        if ($plistJson) {
            try {
                $plistData = $plistJson | ConvertFrom-Json
                $execName = $plistData.CFBundleExecutable
                if ($execName) {
                    $mainBinary = Join-Path $appBundle $execName
                    Write-Host "  Main binary: $execName" -ForegroundColor Green
                }
            } catch {}
        }
    }

    # Fallback: find by name matching .app name
    if (-not $mainBinary -or -not (Test-Path $mainBinary)) {
        $appName = (Split-Path $appBundle -Leaf) -replace '\.app$', ''
        $mainBinary = Join-Path $appBundle $appName
    }

    if (-not (Test-Path $mainBinary)) {
        Write-Warning "Could not locate main binary. Will proceed with limited analysis."
    } else {
        Write-Host "  Binary path: $mainBinary" -ForegroundColor Cyan
    }
}

# ═══ PHASE: Extract Info.plist ═══════════════════════════════════════
if ($appBundle) {
    Write-Host ""
    Write-Host "  [3/6] Extracting Info.plist..." -ForegroundColor Yellow

    $infoPlist = Join-Path $appBundle 'Info.plist'
    if (Test-Path $infoPlist) {
        $plistOut = Join-Path $Output 'Info.plist.json'
        & "$PSScriptRoot\parse-plist.ps1" $infoPlist -Output $plistOut

        # Also copy the raw plist
        Copy-Item $infoPlist (Join-Path $Output 'Info.plist') -Force
        Write-Host "  Info.plist → $plistOut" -ForegroundColor Green

        # Parse key fields
        try {
            $info = Get-Content $plistOut -Raw | ConvertFrom-Json
            Write-Host "    Bundle ID:       $($info.CFBundleIdentifier)" -ForegroundColor White
            Write-Host "    Display Name:    $($info.CFBundleDisplayName)" -ForegroundColor White
            Write-Host "    Version:         $($info.CFBundleShortVersionString) ($($info.CFBundleVersion))" -ForegroundColor White
            Write-Host "    Min iOS:         $($info.MinimumOSVersion)" -ForegroundColor White
            Write-Host "    Executable:      $($info.CFBundleExecutable)" -ForegroundColor White

            # ATS check
            if ($info.NSAppTransportSecurity) {
                $ats = $info.NSAppTransportSecurity
                if ($ats.NSAllowsArbitraryLoads -eq $true) {
                    Write-Host "    ⚠️  ATS: AllowsArbitraryLoads = YES" -ForegroundColor Red
                } else {
                    Write-Host "    ATS: Restricted" -ForegroundColor Green
                }
            }

            # URL Schemes
            if ($info.CFBundleURLTypes) {
                Write-Host "    URL Schemes:" -ForegroundColor White
                foreach ($urlType in $info.CFBundleURLTypes) {
                    if ($urlType.CFBundleURLSchemes) {
                        foreach ($scheme in $urlType.CFBundleURLSchemes) {
                            Write-Host "      - ${scheme}://" -ForegroundColor Yellow
                        }
                    }
                }
            }
        } catch {}
    } else {
        Write-Warning "No Info.plist found in app bundle"
    }

    # ═══ PHASE: Extract entitlements ═════════════════════════════════
    Write-Host ""
    Write-Host "  [3b/6] Extracting entitlements..." -ForegroundColor Yellow

    $entDir = Join-Path $Output 'entitlements'
    New-Item -ItemType Directory -Path $entDir -Force | Out-Null

    # Try embedded.mobileprovision
    $mobileProvision = Join-Path $appBundle 'embedded.mobileprovision'
    if (Test-Path $mobileProvision) {
        Copy-Item $mobileProvision (Join-Path $entDir 'embedded.mobileprovision') -Force
        Write-Host "  embedded.mobileprovision extracted" -ForegroundColor Green
    }

    # Try ipsw macho info for entitlements
    if ($mainBinary -and (Test-Path $mainBinary) -and (Get-Command 'ipsw' -ErrorAction SilentlyContinue)) {
        try {
            $entOutput = & ipsw macho info $mainBinary --ent 2>&1
            if ($entOutput) {
                $entOutput | Out-File (Join-Path $entDir 'entitlements.xml') -Encoding utf8
                Write-Host "  Entitlements extracted via ipsw" -ForegroundColor Green
            }
        } catch {
            Write-Host "  Could not extract entitlements via ipsw" -ForegroundColor Yellow
        }
    }

    # ═══ PHASE: List embedded frameworks ═════════════════════════════
    Write-Host ""
    Write-Host "  [3c/6] Listing embedded frameworks..." -ForegroundColor Yellow

    $fwDir = Join-Path $appBundle 'Frameworks'
    $fwOutDir = Join-Path $Output 'frameworks'
    New-Item -ItemType Directory -Path $fwOutDir -Force | Out-Null

    if (Test-Path $fwDir) {
        $frameworks = Get-ChildItem -Path $fwDir -Directory -Filter '*.framework'
        $fwList = @()
        foreach ($fw in $frameworks) {
            $fwList += $fw.Name
            Write-Host "    📦 $($fw.Name)" -ForegroundColor White
        }
        $fwList | Out-File (Join-Path $fwOutDir 'framework-list.txt') -Encoding utf8
        Write-Host "  Found $($frameworks.Count) embedded frameworks" -ForegroundColor Green

        # Also list dylibs
        $dylibs = Get-ChildItem -Path $fwDir -File -Filter '*.dylib' -ErrorAction SilentlyContinue
        if ($dylibs) {
            foreach ($d in $dylibs) {
                Write-Host "    📦 $($d.Name) (dylib)" -ForegroundColor White
            }
        }
    } else {
        Write-Host "  No Frameworks/ directory found" -ForegroundColor Yellow
    }
}

# ═══ PHASE: Run class-dump ═══════════════════════════════════════════
if (-not $NoClassDump -and $mainBinary -and (Test-Path $mainBinary)) {
    Write-Host ""
    Write-Host "  [4/6] Running ipsw class-dump..." -ForegroundColor Yellow

    $classDumpDir = Join-Path $Output 'class-dump'
    New-Item -ItemType Directory -Path $classDumpDir -Force | Out-Null

    if (Get-Command 'ipsw' -ErrorAction SilentlyContinue) {
        try {
            $cdArgs = @('class-dump', $mainBinary)
            if ($Thin) { $cdArgs += @('--arch', $Thin) }

            $cdOutput = & ipsw @cdArgs 2>&1
            $cdOutput | Out-File (Join-Path $classDumpDir 'headers.h') -Encoding utf8
            Write-Host "  Class-dump output saved to headers.h" -ForegroundColor Green

            # Count classes
            $classCount = ($cdOutput | Select-String '@interface' | Measure-Object).Count
            $protoCount = ($cdOutput | Select-String '@protocol' | Measure-Object).Count
            Write-Host "    Classes: $classCount | Protocols: $protoCount" -ForegroundColor White
        } catch {
            Write-Warning "ipsw class-dump failed: $_"
        }

        # Also run swift-dump if available
        Write-Host ""
        Write-Host "  [4b/6] Running ipsw swift-dump..." -ForegroundColor Yellow
        try {
            $swiftOutput = & ipsw swift-dump $mainBinary 2>&1
            if ($swiftOutput -and $swiftOutput.Length -gt 10) {
                $swiftOutput | Out-File (Join-Path $classDumpDir 'swift-headers.txt') -Encoding utf8
                Write-Host "  Swift-dump output saved to swift-headers.txt" -ForegroundColor Green
            } else {
                Write-Host "  No Swift symbols found (pure ObjC app or stripped)" -ForegroundColor Yellow
            }
        } catch {
            Write-Host "  Swift-dump not available or binary has no Swift" -ForegroundColor Yellow
        }
    } else {
        Write-Warning "ipsw not installed. Skipping class-dump. Run: & install-dep.ps1 ipsw"
    }
}

# ═══ PHASE: Extract strings ══════════════════════════════════════════
if ($mainBinary -and (Test-Path $mainBinary)) {
    Write-Host ""
    Write-Host "  [5/6] Extracting string constants..." -ForegroundColor Yellow

    $stringsDir = Join-Path $Output 'strings'
    New-Item -ItemType Directory -Path $stringsDir -Force | Out-Null

    if (Get-Command 'rabin2' -ErrorAction SilentlyContinue) {
        # rabin2 -z = strings from data sections, -zz = all strings
        $strOutput = & rabin2 -z $mainBinary 2>&1
        $strOutput | Out-File (Join-Path $stringsDir 'strings-data.txt') -Encoding utf8

        $allStr = & rabin2 -zz $mainBinary 2>&1
        $allStr | Out-File (Join-Path $stringsDir 'strings-all.txt') -Encoding utf8

        $strCount = ($strOutput | Measure-Object -Line).Lines
        Write-Host "  Extracted $strCount data-section strings" -ForegroundColor Green

        # Extract URLs
        $urls = $strOutput | Select-String -Pattern 'https?://[^\s"''<>]+' -AllMatches |
            ForEach-Object { $_.Matches.Value } | Sort-Object -Unique
        if ($urls.Count -gt 0) {
            $urls | Out-File (Join-Path $stringsDir 'urls.txt') -Encoding utf8
            Write-Host "  Found $($urls.Count) unique URLs" -ForegroundColor Green
        }
    } elseif (Get-Command 'strings' -ErrorAction SilentlyContinue) {
        & strings -n 8 $mainBinary | Out-File (Join-Path $stringsDir 'strings-all.txt') -Encoding utf8
        Write-Host "  Strings extracted via Sysinternals strings" -ForegroundColor Green
    } elseif (Get-Command 'ipsw' -ErrorAction SilentlyContinue) {
        & ipsw macho info $mainBinary --strings 2>&1 |
            Out-File (Join-Path $stringsDir 'strings-all.txt') -Encoding utf8
        Write-Host "  Strings extracted via ipsw" -ForegroundColor Green
    } else {
        Write-Warning "No strings tool available (install radare2 or sysinternals strings)"
    }
}

# ═══ PHASE: Binary metadata ══════════════════════════════════════════
if ($mainBinary -and (Test-Path $mainBinary)) {
    Write-Host ""
    Write-Host "  [6/6] Extracting binary metadata..." -ForegroundColor Yellow

    $metaDir = Join-Path $Output 'binary-info'
    New-Item -ItemType Directory -Path $metaDir -Force | Out-Null

    if (Get-Command 'rabin2' -ErrorAction SilentlyContinue) {
        # Binary info (replaces otool -h)
        & rabin2 -I $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'info.txt') -Encoding utf8

        # Imports (replaces otool -L for libraries)
        & rabin2 -i $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'imports.txt') -Encoding utf8

        # Libraries
        & rabin2 -l $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'libraries.txt') -Encoding utf8

        # Sections (replaces otool -l for segments)
        & rabin2 -S $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'sections.txt') -Encoding utf8

        # Symbols
        & rabin2 -s $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'symbols.txt') -Encoding utf8

        # Exports
        & rabin2 -E $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'exports.txt') -Encoding utf8

        Write-Host "  Binary metadata extracted via rabin2" -ForegroundColor Green
    } elseif (Get-Command 'ipsw' -ErrorAction SilentlyContinue) {
        & ipsw macho info $mainBinary 2>&1 | Out-File (Join-Path $metaDir 'info.txt') -Encoding utf8
        Write-Host "  Binary metadata extracted via ipsw" -ForegroundColor Green
    }
}

# ═══ PHASE 2.5: Hermes bundle decompile (React Native) ═══════════════
# If this is a React Native + Hermes app, the JS logic ships as Hermes
# bytecode (main.jsbundle). Auto-detect and decompile it to JavaScript so
# the API/secret phases can read the real app logic — same as the Android skill.
if (-not $NoClassDump) {
    Write-Host ""
    Write-Host "  [2.5] Detecting React Native Hermes bundle..." -ForegroundColor Yellow
    $hermesScript = Join-Path $PSScriptRoot 'hermes-decompile.ps1'
    $scanDir = Join-Path $Output '_extracted'
    if ((Test-Path $hermesScript) -and (Test-Path $scanDir)) {
        try {
            & $hermesScript $scanDir 2>&1 | ForEach-Object { Write-Host "    $_" }
        } catch {
            Write-Host "    Hermes decompile skipped: $($_.Exception.Message)" -ForegroundColor DarkYellow
        }
    }
}

# ═══ Summary ═════════════════════════════════════════════════════════
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  ✅ Extraction complete!" -ForegroundColor Green
Write-Host "  Output: $Output" -ForegroundColor White
Write-Host ""
Write-Host "  Contents:" -ForegroundColor Cyan
Get-ChildItem -Path $Output -Recurse -Directory | ForEach-Object {
    $childCount = (Get-ChildItem $_.FullName -File | Measure-Object).Count
    $relPath = $_.FullName.Replace($Output, '').TrimStart('\')
    Write-Host "    📁 $relPath/ ($childCount files)" -ForegroundColor White
}
Write-Host ""
Write-Host "  Next steps:" -ForegroundColor Yellow
Write-Host "    1. Analyze structure:  Read Info.plist.json and class-dump/headers.h" -ForegroundColor White
Write-Host "    2. Find APIs:         & find-api-calls.ps1 `"$Output`"" -ForegroundColor White
Write-Host "    3. Scan secrets:      & deep-secret-scan.ps1 `"$Output`"" -ForegroundColor White
Write-Host "    4. Detect SDKs:       & detect-sdks.ps1 `"$Output`"" -ForegroundColor White
Write-Host "    5. Check protections: & detect-protections.ps1 `"$Output`"" -ForegroundColor White
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
exit 0
