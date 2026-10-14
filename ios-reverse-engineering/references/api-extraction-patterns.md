# iOS API Extraction Patterns

## URLSession Patterns
```
URLSession.shared
URLSession(configuration:)
dataTask(with: URL)
dataTask(with: URLRequest)
downloadTask(with:)
uploadTask(with:from:)
URLRequest(url:)
httpMethod = "POST"
setValue(_:forHTTPHeaderField:)
httpBody =
URLSessionConfiguration.default
URLSessionConfiguration.ephemeral
```

## Alamofire / AFNetworking
```
AF.request(_:method:parameters:encoding:headers:)
Session.default.request
AF.upload / AF.download
responseDecodable(of:)
responseJSON / responseData
AFHTTPSessionManager
AFURLSessionManager
ServerTrustManager
ServerTrustPolicy.disableEvaluation
```

## Moya
```
MoyaProvider<TargetType>
TargetType protocol:
  - baseURL: URL
  - path: String
  - method: Moya.Method
  - task: Task (.requestPlain, .requestParameters, .requestJSONEncodable)
  - headers: [String: String]?
```

## GraphQL (Apollo)
```
ApolloClient
GraphQLQuery / GraphQLMutation
query { ... }
mutation { ... }
/graphql endpoint
```

## WebSocket
```
URLSessionWebSocketTask
webSocketTask(with:)
wss:// URLs
Starscream.WebSocket
Socket.IO / SocketIOClient
SRWebSocket (SocketRocket)
```

## Authentication Patterns
```
Authorization: Bearer <token>
api_key / apikey / api-key
access_token / refresh_token / id_token
OAuth / oauth2 / openid
ASAuthorizationAppleIDProvider (Sign in with Apple)
GIDSignIn (Google Sign-In)
SecItemAdd / SecItemCopyMatching (Keychain)
LAContext (Biometric auth)
```

## Security Patterns
```
# ATS
NSAllowsArbitraryLoads
NSExceptionDomains
NSExceptionAllowsInsecureHTTPLoads

# Certificate Pinning
ServerTrustPolicy
URLAuthenticationChallenge
SecTrust
didReceive challenge completionHandler

# Weak Crypto
CC_MD5 / CC_SHA1
kCCAlgorithmDES
kCCOptionECBMode
Hardcoded IVs/keys

# Keychain
kSecAttrAccessibleAlways (insecure)
kSecAttrAccessibleWhenUnlocked (secure)
kSecAttrAccessControl

# Jailbreak
/Applications/Cydia.app
cydia://
/bin/bash
/usr/sbin/sshd
canOpenURL("cydia://")
```

## Endpoint Documentation Template

```markdown
### `METHOD /path`

- **Source**: `MyApp.APIService` (headers.h or strings reference)
- **Base URL**: `https://api.example.com/v1`
- **Path params**: `id` (String)
- **Query params**: `page` (Int), `limit` (Int)
- **Headers**: `Authorization: Bearer <token>`
- **Request body**: `{ "email": "string", "password": "string" }`
- **Response**: `Codable struct User`
- **Called from**: `LoginVC → LoginVM → AuthService → APIClient`
```
