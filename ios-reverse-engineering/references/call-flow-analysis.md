# iOS Call Flow Analysis

## Architecture Patterns

### MVC (Model-View-Controller)
```
ViewController.viewDidLoad()
  → ViewController.buttonTapped()
    → ViewController.fetchData()
      → URLSession.shared.dataTask()
```
Network calls are directly in ViewControllers.

### MVVM (Model-View-ViewModel)
```
ViewController.viewDidLoad()
  → ViewModel.bind()
  → ViewController.buttonTapped()
    → ViewModel.login()
      → Service.authenticate()
        → APIClient.request()
          → URLSession/Alamofire
```
Look for: `ViewModel`, `Observable`, `Binding`, `@Published`, `Combine`.

### VIPER
```
ViewController.viewDidLoad()
  → Presenter.viewDidLoad()
    → Interactor.fetchData()
      → DataManager/Repository.getData()
        → APIClient.request()
```
Look for: `Interactor`, `Presenter`, `Router`, `Entity`, `Wireframe`.

### Coordinator
```
AppCoordinator.start()
  → LoginCoordinator.start()
    → LoginViewController
      → LoginViewModel.login()
        → AuthService.authenticate()
```
Look for: `Coordinator`, `Flow`, `Navigator`.

## Tracing Techniques (Windows / PowerShell)

### Find entry points
```powershell
# Find AppDelegate
Select-String -Path "$output\class-dump\headers.h" -Pattern 'AppDelegate|@UIApplicationMain|@main'

# Find ViewControllers
Select-String -Path "$output\class-dump\headers.h" -Pattern '@interface\s+\w+ViewController'

# Find main storyboard
Select-String -Path "$output\Info.plist.json" -Pattern 'UIMainStoryboard'
```

### Follow initialization chain
```powershell
# Find app setup
Select-String -Path "$output\class-dump\headers.h" -Pattern 'didFinishLaunching|applicationDidFinishLaunching'

# Find DI containers
Select-String -Path "$output\class-dump\headers.h" -Pattern 'Container|Resolver|Swinject|@Module|@Component'

# Find singleton services
Select-String -Path "$output\class-dump\headers.h" -Pattern 'shared|default|instance|sharedInstance'
```

### Trace network layer
```powershell
# Find API service interfaces
Select-String -Path "$output\class-dump\headers.h" -Pattern 'APIService|NetworkService|APIClient|HTTPClient|NetworkManager'

# Find base URL
Select-String -Path "$output\strings\strings-data.txt" -Pattern 'baseURL|BASE_URL|api\.'

# Find Retrofit-style route definitions (Moya TargetType)
Select-String -Path "$output\class-dump\headers.h" -Pattern 'baseURL|MoyaProvider|TargetType'
```

### Handle Swift name mangling
```powershell
# Swift demangled names are in swift-dump output
Select-String -Path "$output\class-dump\swift-headers.txt" -Pattern 'func\s+\w+|class\s+\w+|struct\s+\w+'

# Protocol conformances
Select-String -Path "$output\class-dump\swift-headers.txt" -Pattern 'conforms to|extension'
```
