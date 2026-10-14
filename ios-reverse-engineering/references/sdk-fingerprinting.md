# iOS SDK Fingerprinting Database

## Detection Methods
1. **Framework names** in `Frameworks/` directory
2. **Linked libraries** from `rabin2 -l` output
3. **Class prefixes** in class-dump headers (`@interface PREFIX*`)
4. **SDK-specific strings** in binary strings
5. **Symbols** in imports/exports

## SDK Database

### Networking
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| Alamofire | AF | Alamofire | Alamofire, AFError |
| AFNetworking | AF | AFNetworking | AFHTTPSessionManager |
| Moya | Moya | Moya | MoyaProvider, TargetType |

### Analytics
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| Firebase Analytics | FIR | FirebaseAnalytics | FIRApp, GoogleService-Info |
| Mixpanel | MP | Mixpanel | mixpanel.com |
| Amplitude | AMP | Amplitude | amplitude.com |
| Segment | SEG | Analytics/Segment | SEGAnalytics, segment.io |
| Datadog | DD | DatadogCore | datadoghq.com |

### Advertising
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| Google AdMob | GAD | GoogleMobileAds | GADRequest |
| Facebook Ads | FB | FBAudienceNetwork | FBAdView |
| AppLovin | AL | AppLovinSDK | applovin.com |

### Authentication
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| Auth0 | A0 | Auth0 | auth0.com |
| Firebase Auth | FIR | FirebaseAuth | FIRAuth, FIRUser |
| Google Sign-In | GID | GoogleSignIn | GIDSignIn |

### Payments
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| Stripe | STP | Stripe | stripe.com, pk_live |
| Braintree | BT | Braintree | braintreegateway.com |
| RevenueCat | RC | RevenueCat | revenuecat.com, appl_ |

### Push Notifications
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| OneSignal | OneSignal | OneSignal | onesignal.com |
| Firebase Messaging | FIR | FirebaseMessaging | GCM_SENDER_ID |

### Security
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| TrustKit | TSK | TrustKit | TSKPinningValidator |
| IOSSecuritySuite | IOSS | IOSSecuritySuite | amIJailbroken |

### Deep Linking
| SDK | Prefix | Framework | Strings |
|-----|--------|-----------|---------|
| Branch | BNC | Branch | branch.io |
| Adjust | ADJ | Adjust | adjust.com |
| AppsFlyer | AF | AppsFlyerLib | appsflyer.com |

## Categories
Networking, Analytics, Advertising, Authentication, Payments, Push, Maps, Social, Database, Cloud Storage, UI/UX, Security, Messaging, Crash Reporting, A/B Testing, Deep Linking, AR/ML
