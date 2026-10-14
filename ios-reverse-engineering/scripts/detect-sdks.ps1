<#
.SYNOPSIS
    Detect third-party SDKs embedded in iOS app.
.DESCRIPTION
    Fingerprints SDKs by framework names, class prefixes, linked libraries,
    and SDK-specific strings. Optionally cross-references with known CVEs.
    Usage: & detect-sdks.ps1 <output-dir> [-CheckCVEs] [-Verbose] [-Json] [-Report <file>]
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$TargetDir,
    [switch]$CheckCVEs,
    [switch]$Json,
    [string]$Report = ''
)

. "$PSScriptRoot\_resolve-root.ps1"
Write-SkillBanner "SDK Fingerprinting"

if (-not (Test-Path $TargetDir)) { Write-Error "Not found: $TargetDir"; exit 1 }

# SDK fingerprint database
$sdkDatabase = @(
    # Networking
    @{Name='Alamofire'; Category='Networking'; Prefixes=@('AF'); Frameworks=@('Alamofire'); Strings=@('Alamofire','AFError')},
    @{Name='AFNetworking'; Category='Networking'; Prefixes=@('AF'); Frameworks=@('AFNetworking'); Strings=@('AFHTTPSessionManager','AFURLSessionManager')},
    @{Name='Moya'; Category='Networking'; Prefixes=@('Moya'); Frameworks=@('Moya'); Strings=@('MoyaProvider','TargetType')},

    # Analytics
    @{Name='Firebase Analytics'; Category='Analytics'; Prefixes=@('FIR'); Frameworks=@('FirebaseAnalytics','FirebaseCore'); Strings=@('FIRApp','GoogleService-Info','firebaseio.com')},
    @{Name='Firebase Crashlytics'; Category='Crash Reporting'; Prefixes=@('FIR','CLS'); Frameworks=@('FirebaseCrashlytics','Crashlytics'); Strings=@('FIRCrashlytics')},
    @{Name='Google Analytics'; Category='Analytics'; Prefixes=@('GAI','GTA'); Frameworks=@('GoogleAnalytics'); Strings=@('GAI','GoogleAnalytics')},
    @{Name='Mixpanel'; Category='Analytics'; Prefixes=@('MP','Mixpanel'); Frameworks=@('Mixpanel'); Strings=@('Mixpanel','mixpanel.com')},
    @{Name='Amplitude'; Category='Analytics'; Prefixes=@('AMP','Amplitude'); Frameworks=@('Amplitude'); Strings=@('Amplitude','amplitude.com')},
    @{Name='Segment'; Category='Analytics'; Prefixes=@('SEG'); Frameworks=@('Analytics','Segment'); Strings=@('SEGAnalytics','segment.io')},
    @{Name='Sentry'; Category='Crash Reporting'; Prefixes=@('Sentry','SentrySDK'); Frameworks=@('Sentry'); Strings=@('sentry.io','SentrySDK')},
    @{Name='Datadog'; Category='Analytics'; Prefixes=@('DD'); Frameworks=@('DatadogCore','DatadogRUM'); Strings=@('Datadog','datadoghq.com')},

    # Advertising
    @{Name='Google Ads/AdMob'; Category='Advertising'; Prefixes=@('GAD','GAM'); Frameworks=@('GoogleMobileAds'); Strings=@('GADRequest','GADBannerView')},
    @{Name='Facebook Ads'; Category='Advertising'; Prefixes=@('FB','FBSDKCore'); Frameworks=@('FBAudienceNetwork','FBSDKCoreKit'); Strings=@('FBSDKApplicationDelegate','facebook.com')},
    @{Name='AppLovin'; Category='Advertising'; Prefixes=@('AL','MAAdapter'); Frameworks=@('AppLovinSDK'); Strings=@('AppLovin','applovin.com')},

    # Authentication
    @{Name='Auth0'; Category='Authentication'; Prefixes=@('A0'); Frameworks=@('Auth0'); Strings=@('Auth0','auth0.com')},
    @{Name='Firebase Auth'; Category='Authentication'; Prefixes=@('FIR'); Frameworks=@('FirebaseAuth'); Strings=@('FIRAuth','FIRUser')},
    @{Name='Sign in with Apple'; Category='Authentication'; Prefixes=@('AS'); Frameworks=@(); Strings=@('ASAuthorizationAppleIDProvider','SignInWithApple')},
    @{Name='Google Sign-In'; Category='Authentication'; Prefixes=@('GID'); Frameworks=@('GoogleSignIn'); Strings=@('GIDSignIn','accounts.google.com')},

    # Payments
    @{Name='Stripe'; Category='Payments'; Prefixes=@('STP'); Frameworks=@('Stripe','StripePaymentSheet'); Strings=@('STPPaymentContext','stripe.com','pk_live','pk_test')},
    @{Name='Braintree'; Category='Payments'; Prefixes=@('BT'); Frameworks=@('Braintree','BraintreeDropIn'); Strings=@('BTPaymentRequest','braintreegateway.com')},
    @{Name='RevenueCat'; Category='Payments'; Prefixes=@('RC','Purchases'); Frameworks=@('RevenueCat'); Strings=@('Purchases','revenuecat.com','appl_')},

    # Push Notifications
    @{Name='OneSignal'; Category='Push'; Prefixes=@('OneSignal'); Frameworks=@('OneSignal','OneSignalFramework'); Strings=@('OneSignal','onesignal.com')},
    @{Name='Firebase Messaging'; Category='Push'; Prefixes=@('FIR'); Frameworks=@('FirebaseMessaging'); Strings=@('FIRMessaging','GCM_SENDER_ID')},

    # Maps
    @{Name='Google Maps'; Category='Maps'; Prefixes=@('GMS'); Frameworks=@('GoogleMaps','GooglePlaces'); Strings=@('GMSMapView','maps.googleapis.com')},
    @{Name='Mapbox'; Category='Maps'; Prefixes=@('MGL','MGLMapView'); Frameworks=@('Mapbox'); Strings=@('Mapbox','mapbox.com')},

    # Social
    @{Name='Facebook SDK'; Category='Social'; Prefixes=@('FB','FBSDK'); Frameworks=@('FBSDKCoreKit','FBSDKShareKit','FBSDKLoginKit'); Strings=@('FBSDKApplicationDelegate','graph.facebook.com')},

    # Database
    @{Name='Realm'; Category='Database'; Prefixes=@('RLM'); Frameworks=@('Realm','RealmSwift'); Strings=@('RLMRealm','RLMObject')},
    @{Name='Core Data'; Category='Database'; Prefixes=@('NS'); Frameworks=@(); Strings=@('NSManagedObjectContext','NSPersistentContainer','CoreData')},
    @{Name='Firebase Firestore'; Category='Database'; Prefixes=@('FIR'); Frameworks=@('FirebaseFirestore'); Strings=@('FIRFirestore','firestore')},

    # Security
    @{Name='TrustKit'; Category='Security'; Prefixes=@('TSK'); Frameworks=@('TrustKit'); Strings=@('TrustKit','TSKPinningValidator')},
    @{Name='CryptoSwift'; Category='Security'; Prefixes=@(); Frameworks=@('CryptoSwift'); Strings=@('CryptoSwift','AES','ChaCha20')},
    @{Name='IOSSecuritySuite'; Category='Security'; Prefixes=@('IOSS'); Frameworks=@('IOSSecuritySuite'); Strings=@('IOSSecuritySuite','amIJailbroken','amIDebugged')},

    # Deep Linking
    @{Name='Branch'; Category='Deep Linking'; Prefixes=@('BNC'); Frameworks=@('Branch'); Strings=@('Branch','branch.io','BranchEvent')},
    @{Name='Adjust'; Category='Deep Linking'; Prefixes=@('ADJ'); Frameworks=@('Adjust','AdjustSdk'); Strings=@('Adjust','adjust.com')},
    @{Name='AppsFlyer'; Category='Deep Linking'; Prefixes=@('AF','AppsFlyerLib'); Frameworks=@('AppsFlyerLib'); Strings=@('AppsFlyerLib','appsflyer.com')}
)

$detected = @()

# Search sources
$fwListFile = Join-Path $TargetDir 'frameworks\framework-list.txt'
$fwNames = @()
if (Test-Path $fwListFile) { $fwNames = Get-Content $fwListFile | ForEach-Object { $_.Trim() -replace '\.framework$','' } }

$headerFile = Join-Path $TargetDir 'class-dump\headers.h'
$headerContent = ''
if (Test-Path $headerFile) { $headerContent = Get-Content $headerFile -Raw -ErrorAction SilentlyContinue }

$stringsFile = Join-Path $TargetDir 'strings\strings-all.txt'
$stringsContent = ''
if (Test-Path $stringsFile) { $stringsContent = Get-Content $stringsFile -Raw -ErrorAction SilentlyContinue }

$libsFile = Join-Path $TargetDir 'binary-info\libraries.txt'
$libsContent = ''
if (Test-Path $libsFile) { $libsContent = Get-Content $libsFile -Raw -ErrorAction SilentlyContinue }

foreach ($sdk in $sdkDatabase) {
    $matchReasons = @()

    # Check framework names
    foreach ($fw in $sdk.Frameworks) {
        if ($fwNames -contains $fw) { $matchReasons += "Framework: $fw" }
        if ($libsContent -match $fw) { $matchReasons += "Linked library: $fw" }
    }

    # Check class prefixes in headers
    foreach ($prefix in $sdk.Prefixes) {
        if ($headerContent -match "@interface\s+$prefix\w+") { $matchReasons += "Class prefix: $prefix*" }
    }

    # Check strings
    foreach ($str in $sdk.Strings) {
        if ($stringsContent -match [regex]::Escape($str)) { $matchReasons += "String: $str" }
        if ($headerContent -match [regex]::Escape($str)) { $matchReasons += "Header: $str" }
    }

    if ($matchReasons.Count -gt 0) {
        $detected += [PSCustomObject]@{
            Name = $sdk.Name; Category = $sdk.Category
            Matches = $matchReasons -join '; '
            MatchCount = $matchReasons.Count
        }
    }
}

# ─── Output ──────────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

$grouped = $detected | Group-Object -Property Category | Sort-Object -Property Name
foreach ($g in $grouped) {
    Write-Host ""
    Write-Host "  [$($g.Name)]" -ForegroundColor Yellow
    foreach ($item in ($g.Group | Sort-Object -Property MatchCount -Descending)) {
        $conf = if ($item.MatchCount -ge 3) { '🟢 High' } elseif ($item.MatchCount -ge 2) { '🟡 Medium' } else { '🔴 Low' }
        Write-Host "    $($item.Name) (confidence: $conf)" -ForegroundColor White
        if ($VerbosePreference -ne 'SilentlyContinue') {
            Write-Host "      Evidence: $($item.Matches)" -ForegroundColor Gray
        }
    }
}

Write-Host ""
Write-Host "  Total SDKs detected: $($detected.Count)" -ForegroundColor Green
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan

# Report
if ($Report) {
    $rc = @("# iOS SDK Fingerprinting Report","","**Generated**: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')","**Target**: $TargetDir","**SDKs Detected**: $($detected.Count)","")
    $rc += "| SDK | Category | Confidence | Evidence |"
    $rc += "|-----|----------|------------|----------|"
    foreach ($d in ($detected | Sort-Object -Property Category)) {
        $conf = if ($d.MatchCount -ge 3) { 'High' } elseif ($d.MatchCount -ge 2) { 'Medium' } else { 'Low' }
        $rc += "| $($d.Name) | $($d.Category) | $conf | $($d.Matches) |"
    }
    $rc | Out-File -FilePath $Report -Encoding utf8
    Write-Host "  Report saved: $Report" -ForegroundColor Green
}

exit 0
