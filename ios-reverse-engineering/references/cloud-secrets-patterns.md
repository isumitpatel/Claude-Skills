# Cloud Secrets Patterns — iOS

## Provider Patterns

| Provider | Pattern | Severity | Client-Safe? |
|----------|---------|----------|-------------|
| Firebase API Key | `AIza[0-9A-Za-z\-_]{35}` | Medium | Yes (restricted) |
| Firebase DB URL | `https://[a-z0-9-]+\.firebaseio\.com` | Medium | Yes |
| Firebase Storage | `[a-z0-9-]+\.appspot\.com` | Low | Yes |
| Google OAuth Client | `\d+-[a-z0-9]+\.apps\.googleusercontent\.com` | Medium | Yes |
| Google Maps Key | `maps\.googleapis\.com.*key=` | Medium | Yes (restrict by app) |
| AWS Access Key | `AKIA[0-9A-Z]{16}` | Critical | NO |
| AWS Secret Key | `aws.{0,20}['"][0-9a-zA-Z/+]{40}['"]` | Critical | NO |
| AWS Cognito Pool | `(us\|eu\|ap)-\w+-\d+_[A-Za-z0-9]+` | Medium | Yes |
| GCP Service Account | `"type"\s*:\s*"service_account"` | Critical | NO |
| GCP Private Key | `BEGIN (RSA )?PRIVATE KEY` | Critical | NO |
| Azure Conn String | `DefaultEndpointsProtocol=https;AccountName=` | Critical | NO |
| Azure App Insight | `InstrumentationKey=[0-9a-f-]{36}` | Medium | Yes |
| Stripe Secret Key | `sk_(live\|test)_[0-9a-zA-Z]{24,}` | Critical | NO |
| Stripe Pub Key | `pk_(live\|test)_[0-9a-zA-Z]{24,}` | Low | Yes |
| Twilio Account SID | `AC[0-9a-f]{32}` | High | NO |
| SendGrid API Key | `SG\.[A-Za-z0-9\-_]{22}\.[A-Za-z0-9\-_]{43}` | Critical | NO |
| Slack Token | `xox[bpors]-[0-9]{10,}` | Critical | NO |
| JWT Token | `eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.` | High | Depends |
| RevenueCat Key | `appl_[A-Za-z0-9]+` | Medium | Yes |
| Sentry DSN | `https://[0-9a-f]+@.*\.ingest\.sentry\.io/\d+` | Medium | Yes |

## Risk Assessment

### Critical (Immediate Action)
- AWS secret keys, GCP service account keys, Azure connection strings
- Stripe secret keys, Twilio auth tokens, SendGrid keys, Slack tokens
- Any private key (RSA, EC, DSA)

### High (Investigate)
- JWT tokens (may contain sensitive claims)
- Generic passwords/secrets in code
- Twilio Account SIDs (usable for enumeration)

### Medium (Monitor)
- Firebase API keys (client-safe but should be restricted)
- AWS Cognito pool IDs (client-safe by design)
- Sentry DSNs, analytics tokens

### Low (Acceptable)
- Stripe publishable keys (designed for client use)
- Firebase storage buckets, project IDs
- Analytics SDK identifiers
