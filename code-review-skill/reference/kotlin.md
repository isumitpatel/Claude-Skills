# Kotlin / Android Code Review Guide

> Kotlin/Android code review guide covering core topics: coroutine scope and cancellation, Flow pitfalls, Compose recomposition, null safety, memory leaks, architectural layering, and modeling state with sealed classes.

## Table of Contents

- [Coroutines: Scope & Cancellation](#coroutines-scope--cancellation)
- [Flow Pitfalls](#flow-pitfalls)
- [Jetpack Compose Recomposition](#jetpack-compose-recomposition)
- [Null Safety Patterns](#null-safety-patterns)
- [Memory Leaks](#memory-leaks)
- [Architecture: ViewModel & Repository](#architecture-viewmodel--repository)
- [Sealed Classes & State Management](#sealed-classes--state-management)
- [Review Checklist](#review-checklist)

---

## Coroutines: Scope & Cancellation

### Avoid GlobalScope

```kotlin
// ❌ GlobalScope's lifetime is uncontrolled; the coroutine keeps running after the Activity/Fragment is destroyed
GlobalScope.launch {
    val data = api.fetchData()
    binding.textView.text = data.title // Crash: view destroyed
}

// ✅ Use viewModelScope; auto-cancelled when the ViewModel is cleared
class MyViewModel(private val repo: Repository) : ViewModel() {
    fun loadData() {
        viewModelScope.launch {
            val data = repo.fetchData()
            _uiState.value = UiState.Success(data)
        }
    }
}

// ✅ Use lifecycleScope in an Activity/Fragment
class MyActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        lifecycleScope.launch {
            val data = repo.fetchData()
            binding.textView.text = data.title
        }
    }
}
```

### Don't swallow CancellationException

```kotlin
// ❌ Catching all exceptions loses the cancellation signal
viewModelScope.launch {
    try {
        repo.fetchData()
    } catch (e: Exception) {
        // CancellationException is swallowed, the coroutine can't be cancelled
        showError(e)
    }
}

// ✅ Rethrow CancellationException
viewModelScope.launch {
    try {
        repo.fetchData()
    } catch (e: CancellationException) {
        throw e // Must rethrow
    } catch (e: Exception) {
        showError(e)
    }
}

// ✅ Or use catch together with ensureActive
viewModelScope.launch {
    try {
        repo.fetchData()
    } catch (e: Exception) {
        ensureActive() // Rethrows if cancelled
        showError(e)
    }
}
```

### CPU-bound tasks must check for cancellation

```kotlin
// ❌ A CPU-intensive computation doesn't respond to cancellation; it runs to completion even after the coroutine is cancelled
viewModelScope.launch(Dispatchers.Default) {
    for (item in largeList) {
        heavyComputation(item)
    }
}

// ✅ Periodically check isActive or call ensureActive
viewModelScope.launch(Dispatchers.Default) {
    for (item in largeList) {
        ensureActive() // Throws CancellationException if cancelled
        heavyComputation(item)
    }
}

// ✅ Or use yield to yield execution
viewModelScope.launch(Dispatchers.Default) {
    for (item in largeList) {
        yield() // Checks cancellation + yields to other coroutines
        heavyComputation(item)
    }
}
```

### Use runInterruptible for blocking operations

```kotlin
// ❌ Calling blocking I/O directly in a coroutine blocks a thread-pool thread
viewModelScope.launch(Dispatchers.IO) {
    val result = blockingLibraryCall() // Blocks IO thread
}

// ✅ Wrap blocking calls with runInterruptible to support interruption on cancellation
viewModelScope.launch(Dispatchers.IO) {
    val result = runInterruptible {
        blockingLibraryCall() // Interrupted on cancellation
    }
}
```

### Choose the right dispatcher

```kotlin
// ❌ A CPU-intensive task on the IO dispatcher (the thread pool is too large, wasting resources)
viewModelScope.launch(Dispatchers.IO) {
    val bitmap = decodeImage(byteArray) // CPU-bound on IO pool
}

// ✅ CPU-intensive on Default, I/O operations on IO
viewModelScope.launch(Dispatchers.Default) {
    val bitmap = decodeImage(byteArray) // CPU-bound on Default pool
}

// ❌ An I/O operation on the Default dispatcher (the thread pool is too small, prone to starvation)
viewModelScope.launch(Dispatchers.Default) {
    val response = okHttpClient.newCall(request).execute() // I/O on Default pool
}

// ✅ I/O operations on the IO dispatcher
viewModelScope.launch(Dispatchers.IO) {
    val response = okHttpClient.newCall(request).execute()
}
```

### launch vs async

```kotlin
// ❌ async for a "fire and forget" with no return value
viewModelScope.launch {
    async { analytics.trackEvent("click") } // Overkill
}

// ✅ Use launch when no return value is needed
viewModelScope.launch {
    launch { analytics.trackEvent("click") }
}

// ✅ Use async when you need a return value and possible parallelism
viewModelScope.launch {
    val deferredA = async { api.fetchA() }
    val deferredB = async { api.fetchB() }
    val result = combine(deferredA.await(), deferredB.await())
}
```

### Don't break the parent-child relationship with Job()

```kotlin
// ❌ Job() cuts off cancellation propagation from the parent coroutine
viewModelScope.launch {
    launch(Job()) { // Detached from parent scope!
        importantWork() // Will NOT be cancelled when viewModelScope cancels
    }
}

// ✅ Keep the default parent-child relationship
viewModelScope.launch {
    launch { // Child of viewModelScope
        importantWork() // Cancelled when viewModelScope cancels
    }
}

// ✅ If you genuinely need an independent lifecycle, manage it explicitly and explain why
class MyManager(private val scope: CoroutineScope) {
    // Independent lifecycle managed by MyManager.shutdown()
    private val managerJob = Job(scope.coroutineContext[Job])
    private val managerScope = scope + managerJob + Dispatchers.IO

    fun shutdown() {
        managerJob.cancel()
    }
}
```

### Correct use of NonCancellable

```kotlin
// ❌ Wrapping the entire coroutine in withContext(NonCancellable) makes it uncancellable
viewModelScope.launch {
    withContext(NonCancellable) { // Entire block is uncancellable!
        val data = repo.fetchData() // Cannot be cancelled
        db.saveData(data) // Cannot be cancelled
        analytics.track("saved")
    }
}

// ✅ NonCancellable only for cleanup operations
viewModelScope.launch {
    try {
        val data = repo.fetchData()
        db.saveData(data)
    } catch (e: CancellationException) {
        throw e
    } finally {
        withContext(NonCancellable) {
            db.cleanup() // Only cleanup is uncancellable
        }
    }
}
```

---

## Flow Pitfalls

### Confusing cold and hot flows

```kotlin
// ❌ Each collect re-runs the flow {} block (the cold-flow nature is misunderstood)
val userFlow = flow {
    emit(api.fetchUser()) // Called once per collector!
}

// Two collectors = two network requests
lifecycleScope.launch { userFlow.collect { } }
lifecycleScope.launch { userFlow.collect { } }

// ✅ Use StateFlow/SharedFlow (hot flow) for shared data
class MyViewModel(private val repo: Repository) : ViewModel() {
    private val _uiState = MutableStateFlow<UiState>(UiState.Loading)
    val uiState: StateFlow<UiState> = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            _uiState.value = UiState.Success(repo.fetchUser())
        }
    }
}
// Multiple collectors share the same StateFlow
```

### Don't switch context inside flow {}

```kotlin
// ❌ Using withContext in the flow builder violates the constraint
val dataFlow = flow {
    withContext(Dispatchers.IO) { // IllegalStateException!
        emit(api.fetchData())
    }
}

// ✅ Use the flowOn operator to switch the upstream context
val dataFlow = flow {
    emit(api.fetchData()) // Runs on IO via flowOn
}.flowOn(Dispatchers.IO)

// ✅ Or use channelFlow / callbackFlow when you need to switch
val dataFlow = channelFlow {
    withContext(Dispatchers.IO) {
        send(api.fetchData()) // send() is safe in channelFlow
    }
}
```

### collect needs to be lifecycle-aware

```kotlin
// ❌ Collecting in an Activity/Fragment without lifecycle awareness
lifecycleScope.launch {
    viewModel.uiState.collect { state ->
        binding.textView.text = state.title // Crash if view destroyed
    }
}

// ✅ In a Fragment, use viewLifecycleOwner.lifecycleScope + repeatOnLifecycle
viewLifecycleOwner.lifecycleScope.launch {
    viewLifecycleOwner.repeatOnLifecycle(Lifecycle.State.STARTED) {
        viewModel.uiState.collect { state ->
            binding.textView.text = state.title
        }
    }
}

// ✅ In Compose, use collectAsStateWithLifecycle
@Composable
fun MyScreen(viewModel: MyViewModel) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    // ...
}
```

### Exception transparency: use the catch operator

```kotlin
// ❌ try-catch in collect to handle upstream exceptions
viewModelScope.launch {
    try {
        dataFlow.collect { data ->
            processData(data)
        }
    } catch (e: Exception) {
        // This also catches exceptions from processData, not just upstream
        showError(e)
    }
}

// ✅ Use the catch operator to maintain exception transparency
viewModelScope.launch {
    dataFlow
        .catch { e -> showError(e) } // Only catches upstream exceptions
        .collect { data ->
            processData(data) // Exceptions here propagate normally
        }
}
```

### Choosing StateFlow vs SharedFlow

```kotlin
// ❌ Simulating StateFlow with SharedFlow loses the latest-value semantics
private val _state = MutableSharedFlow<UiState>()
val state: SharedFlow<UiState> = _state

// ✅ Use StateFlow for UI state: always has a value, new subscribers immediately get the latest
class MyViewModel : ViewModel() {
    private val _uiState = MutableStateFlow(UiState.Loading)
    val uiState: StateFlow<UiState> = _uiState.asStateFlow()
}

// ✅ Use SharedFlow + replay(0) for events (one-time notifications)
class MyViewModel : ViewModel() {
    private val _navigationEvent = MutableSharedFlow<NavTarget>(extraBufferCapacity = 1)
    val navigationEvent: SharedFlow<NavTarget> = _navigationEvent.asSharedFlow()

    fun navigate(target: NavTarget) {
        _navigationEvent.tryEmit(target)
    }
}

// ✅ Channel for one-time events (alternative)
private val _navigationEvent = Channel<NavTarget>(Channel.BUFFERED)
val navigationEvent = _navigationEvent.receiveAsFlow()
```

---

## Jetpack Compose Recomposition

### Unstable parameters cause excess recomposition

```kotlin
// ❌ Using an unstable class as a parameter; Compose can't tell whether it changed
data class UserProfile(
    val name: String,
    val friends: List<String>, // Unstable! List is not @Stable
)

@Composable
fun ProfileCard(profile: UserProfile) { // Recomposes even if profile didn't change
    Text(profile.name)
}

// ✅ Annotate with @Immutable or use a stable collection type
@Immutable
data class UserProfile(
    val name: String,
    val friends: ImmutableList<String>, // kotlinx.collections.immutable
)

// ✅ Or extract the unstable property into a separate parameter
@Composable
fun ProfileCard(
    name: String, // Stable: String is primitive
    friendCount: Int, // Stable: Int is primitive
) {
    Text(name)
    Text("$friendCount friends")
}
```

### Lambda instability and memoization

```kotlin
// ❌ Creating a new lambda on every recomposition causes unnecessary child recomposition
@Composable
fun MyScreen(viewModel: MyViewModel) {
    LazyColumn {
        items(items, key = { it.id }) { item ->
            ItemRow(
                item = item,
                onClick = { viewModel.handleClick(item.id) } // New lambda each recomposition!
            )
        }
    }
}

// ✅ Wrap the lambda with remember, or have the ViewModel expose a stable callback
@Composable
fun MyScreen(viewModel: MyViewModel) {
    LazyColumn {
        items(items, key = { it.id }) { item ->
            ItemRow(
                item = item,
                onClick = remember(item.id) { { viewModel.handleClick(item.id) } }
            )
        }
    }
}
```

### Use derivedStateOf to avoid frequent recomposition

```kotlin
// ❌ Recomposes the whole component on every scroll
@Composable
fun ScrollToTopButton(lazyListState: LazyListState) {
    val showButton = lazyListState.firstVisibleItemIndex > 0 // Recomposes on every scroll
    if (showButton) {
        Button(onClick = { /* scroll to top */ }) {
            Text("Top")
        }
    }
}

// ✅ Use derivedStateOf to recompose only when the result changes
@Composable
fun ScrollToTopButton(lazyListState: LazyListState) {
    val showButton by remember {
        derivedStateOf { lazyListState.firstVisibleItemIndex > 0 }
    }
    if (showButton) {
        Button(onClick = { /* scroll to top */ }) {
            Text("Top")
        }
    }
}
```

### Don't perform side effects in the Composable function body

```kotlin
// ❌ Triggering a side effect directly in the Composable body; runs on every recomposition
@Composable
fun MyScreen(userId: String, viewModel: MyViewModel) {
    viewModel.loadUser(userId) // Called on every recomposition!
    val user by viewModel.user.collectAsStateWithLifecycle()
    Text(user?.name ?: "Loading...")
}

// ✅ Use LaunchedEffect to run the side effect when the key changes
@Composable
fun MyScreen(userId: String, viewModel: MyViewModel) {
    LaunchedEffect(userId) {
        viewModel.loadUser(userId) // Only when userId changes
    }
    val user by viewModel.user.collectAsStateWithLifecycle()
    Text(user?.name ?: "Loading...")
}

// ✅ One-time initialization with remember { ... }
@Composable
fun MyScreen(viewModel: MyViewModel) {
    val initialData = remember { viewModel.getInitialData() }
}
```

### State hoisting

```kotlin
// ❌ State and logic coupled inside the Composable; can't be reused or tested
@Composable
fun ToggleButton() {
    var isChecked by remember { mutableStateOf(false) }
    Switch(
        checked = isChecked,
        onCheckedChange = { isChecked = it }
    )
}

// ✅ State hoisting: the caller controls the state
@Composable
fun ToggleButton(
    isChecked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    Switch(
        checked = isChecked,
        onCheckedChange = onCheckedChange,
        modifier = modifier,
    )
}

// ✅ The caller holds the state
@Composable
fun ParentScreen() {
    var enabled by rememberSaveable { mutableStateOf(false) }
    ToggleButton(
        isChecked = enabled,
        onCheckedChange = { enabled = it },
    )
}
```

---

## Null Safety Patterns

### Avoid the non-null assertion !!

```kotlin
// ❌ Non-null assertion: NPE straight away if it's null
val user = getUser()!!
val name = user.name!!

// ✅ Safe call + null coalescing
val name = getUser()?.name ?: "Unknown"

// ✅ requireNotNull provides a meaningful error message
val user = requireNotNull(getUser()) { "User must not be null at this point" }

// ✅ Early return
fun process(user: User?) {
    val nonNullUser = user ?: return
    nonNullUser.doSomething()
}
```

### lateinit vs nullable vs lazy

```kotlin
// ❌ lateinit for a value that may be null (wrong semantics)
lateinit var optionalConfig: Config // Might never be set

// ✅ lateinit for a value guaranteed to be initialized before use
class MyActivity : AppCompatActivity() {
    lateinit var binding: ActivityMainBinding // Set in onCreate

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        binding = ActivityMainBinding.inflate(layoutInflater)
        setContentView(binding.root)
    }
}

// ✅ nullable vs lateinit depends on initialization timing
// lateinit: lifecycle guarantees initialization before use
// nullable: unsure whether it's initialized, needs a null check
// lazy: definitely initialized on first access

class MyViewModel(private val repo: Repository) : ViewModel() {
    // lazy: initialized on first access, thread-safe
    val expensiveObject by lazy { ExpensiveObject(repo) }

    // nullable: may never be initialized
    var cachedData: Data? = null
        private set
}
```

### Java interop: platform-type leakage

```kotlin
// ❌ Java returns a platform type (possibly null), Kotlin treats it as non-null
// Java:
// public User getUser() { return null; }
val name: String = javaService.getUser().name // NPE!

// ✅ Receive the Java return value with a nullable type
val user: User? = javaService.getUser()
val name = user?.name ?: "Unknown"

// ✅ Wrap the Java API on the Kotlin side to provide safe types
class SafeUserService(private val delegate: JavaUserService) {
    fun getUser(): User? = delegate.getUser() // Explicitly nullable
}
```

---

## Memory Leaks

### Avoid capturing Context/View in a long-lived coroutine

```kotlin
// ❌ The coroutine captures the Activity Context; the Activity can't be reclaimed after destruction
class MyActivity : AppCompatActivity() {
    fun loadData() {
        // Leaking Activity via coroutine
        GlobalScope.launch {
            val data = repo.fetchData()
            // 'this' (Activity) is captured
            binding.textView.text = data // Activity leaked!
        }
    }
}

// ✅ Use viewModelScope + lifecycle awareness
class MyViewModel(private val repo: Repository) : ViewModel() {
    private val _uiState = MutableStateFlow<UiState>(UiState.Loading)
    val uiState: StateFlow<UiState> = _uiState.asStateFlow()

    fun loadData() {
        viewModelScope.launch {
            val data = repo.fetchData()
            _uiState.value = UiState.Success(data) // No Activity reference
        }
    }
}
```

### Unregister listeners

```kotlin
// ❌ Registering a listener but never unregistering it
class MyFragment : Fragment() {
    private val sensorListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) { }
        override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) { }
    }

    override fun onResume() {
        super.onResume()
        sensorManager.registerListener(sensorListener, sensor, SensorManager.SENSOR_DELAY_UI)
        // Never unregistered!
    }
}

// ✅ Unregister in onPause/onDestroyView
override fun onResume() {
    super.onResume()
    sensorManager.registerListener(sensorListener, sensor, SensorManager.SENSOR_DELAY_UI)
}

override fun onPause() {
    super.onPause()
    sensorManager.unregisterListener(sensorListener)
}
```

### Cancel a custom CoroutineScope

```kotlin
// ❌ Creating a CoroutineScope but never cancelling it
class MyManager(private val scope: CoroutineScope) {
    private val job = SupervisorJob()
    private val managerScope = scope + job + Dispatchers.IO

    fun start() {
        managerScope.launch {
            while (isActive) {
                pollServer()
                delay(5000)
            }
        }
    }
    // Never cancelled! job lives forever.
}

// ✅ Provide a shutdown method and cancel the Job
class MyManager(private val scope: CoroutineScope) {
    private val job = SupervisorJob()
    private val managerScope = scope + job + Dispatchers.IO

    fun start() {
        managerScope.launch {
            while (isActive) {
                pollServer()
                delay(5000)
            }
        }
    }

    fun shutdown() {
        job.cancel()
    }
}

// ✅ In a ViewModel, just use the built-in viewModelScope; no manual lifecycle management
class MyViewModel : ViewModel() {
    private val scope = viewModelScope + Dispatchers.IO
    // Automatically cancelled when ViewModel is cleared
}
```

---

## Architecture: ViewModel & Repository

### ViewModel doesn't expose mutable state

```kotlin
// ❌ Exposing MutableStateFlow directly; anyone outside can mutate it
class MyViewModel : ViewModel() {
    val uiState = MutableStateFlow<UiState>(UiState.Loading) // Mutable!

    fun load() {
        viewModelScope.launch {
            uiState.value = UiState.Success(repo.fetchData())
        }
    }
}

// ✅ Expose an immutable interface, hold the mutable version internally
class MyViewModel(private val repo: Repository) : ViewModel() {
    private val _uiState = MutableStateFlow<UiState>(UiState.Loading)
    val uiState: StateFlow<UiState> = _uiState.asStateFlow()

    fun load() {
        viewModelScope.launch {
            _uiState.value = UiState.Success(repo.fetchData())
        }
    }
}
```

### Push business logic down into the Repository

```kotlin
// ❌ The ViewModel contains data processing and business-rule logic
class UserViewModel(private val api: Api) : ViewModel() {
    private val _users = MutableStateFlow<List<User>>(emptyList())
    val users: StateFlow<List<User>> = _users.asStateFlow()

    fun loadUsers() {
        viewModelScope.launch {
            val raw = api.getUsers()
            val filtered = raw.filter { it.isActive }
            val sorted = filtered.sortedBy { it.name.lowercase() }
            val enriched = sorted.map { user ->
                user.copy(displayName = "${user.firstName} ${user.lastName}")
            }
            _users.value = enriched
        }
    }
}

// ✅ The ViewModel only does state management; logic pushed down into the Repository
class UserRepository(private val api: Api) {
    suspend fun getActiveUsersSorted(): List<User> {
        return api.getUsers()
            .filter { it.isActive }
            .sortedBy { it.name.lowercase() }
            .map { it.copy(displayName = "${it.firstName} ${it.lastName}") }
    }
}

class UserViewModel(private val repo: UserRepository) : ViewModel() {
    private val _users = MutableStateFlow<List<User>>(emptyList())
    val users: StateFlow<List<User>> = _users.asStateFlow()

    fun loadUsers() {
        viewModelScope.launch {
            _users.value = repo.getActiveUsersSorted()
        }
    }
}
```

### Single source of truth (offline-first)

```kotlin
// ❌ The ViewModel fetches from the network directly; no cache, unusable offline
class MyViewModel(private val api: Api) : ViewModel() {
    fun load() {
        viewModelScope.launch {
            _uiState.value = UiState.Success(api.fetchData())
        }
    }
}

// ✅ The Repository is the single source of truth; show the local cache first, then refresh from the network
class MyRepository(
    private val api: Api,
    private val dao: DataDao,
) {
    val data: Flow<List<Data>> = dao.getAll()
        .map { entities -> entities.map { it.toDomain() } }

    suspend fun refresh() {
        val remote = api.fetchData()
        dao.replaceAll(remote.map { it.toEntity() })
    }
}

class MyViewModel(private val repo: MyRepository) : ViewModel() {
    val uiState = repo.data.map { UiState.Success(it) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), UiState.Loading)

    fun refresh() {
        viewModelScope.launch { repo.refresh() }
    }
}
```

### Use Cases for complex business logic

```kotlin
// ❌ Repository method names turn into verb phrases, responsibilities balloon
class OrderRepository {
    suspend fun validateAndSubmitOrder(order: Order) { }
    suspend fun calculateOrderTotalWithDiscounts(order: Order): Money { }
    suspend fun checkInventoryAndReserve(items: List<Item>) { }
}

// ✅ Use a Use Case to encapsulate complex business logic; the Repository only does data access
class SubmitOrderUseCase(
    private val orderRepo: OrderRepository,
    private val inventoryRepo: InventoryRepository,
    private val paymentRepo: PaymentRepository,
) {
    suspend operator fun invoke(order: Order): Result<OrderConfirmation> {
        val validated = order.validate()
        inventoryRepo.reserve(validated.items)
        val total = CalculateOrderTotalUseCase().invoke(validated)
        return paymentRepo.charge(total).map { confirmation ->
            orderRepo.save(validated.copy(status = OrderStatus.CONFIRMED))
            confirmation
        }
    }
}

class OrderRepository {
    suspend fun save(order: Order) { }
    suspend fun getById(id: String): Order? { }
    fun observeOrders(): Flow<List<Order>> { }
}
```

---

## Sealed Classes & State Management

### Modeling UI state: make impossible states unrepresentable

```kotlin
// ❌ Representing state with a combination of nullables, which can produce invalid combinations
data class UiState(
    val isLoading: Boolean = false,
    val data: List<Item>? = null,
    val error: String? = null,
)
// Invalid: isLoading=true AND error != null
// Invalid: data != null AND error != null

// ✅ Model with a sealed class so each state is mutually exclusive
sealed interface UiState {
    data object Loading : UiState
    data class Success(val data: List<Item>) : UiState
    data class Error(val message: String, val cause: Throwable? = null) : UiState
}

class MyViewModel(private val repo: Repository) : ViewModel() {
    private val _uiState = MutableStateFlow<UiState>(UiState.Loading)
    val uiState: StateFlow<UiState> = _uiState.asStateFlow()
}

// ✅ Exhaustive when in Compose
@Composable
fun MyScreen(viewModel: MyViewModel) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    when (state) {
        is UiState.Loading -> CircularProgressIndicator()
        is UiState.Success -> DataList((state as UiState.Success).data)
        is UiState.Error -> ErrorMessage((state as UiState.Error).message)
    }
}
```

### Modeling navigation events

```kotlin
// ❌ Representing navigation events with an enum or string, can't carry parameters
sealed class NavEvent {
    object ToDetail : NavEvent()
    object ToSettings : NavEvent()
}
// How to pass orderId to ToDetail?

// ✅ A sealed class carries type-safe parameters
sealed interface NavEvent {
    data class ToDetail(val orderId: String) : NavEvent
    data class ToSettings(val tab: SettingsTab) : NavEvent
    data class ToProfile(val userId: String, val mode: ProfileMode) : NavEvent
}

// ✅ Handle the navigation events
navController.handleNavEvent { event ->
    when (event) {
        is NavEvent.ToDetail -> navController.navigate(DetailRoute(event.orderId))
        is NavEvent.ToSettings -> navController.navigate(SettingsRoute(event.tab))
        is NavEvent.ToProfile -> navController.navigate(ProfileRoute(event.userId, event.mode))
    }
}
```

### Wrapping network results

```kotlin
// ❌ Representing a network result with Result? or nullable loses the error info
suspend fun fetchUser(id: String): User? {
    return try {
        api.getUser(id)
    } catch (e: Exception) {
        null // What went wrong?
    }
}

// ✅ Use a sealed class to wrap the network result
sealed interface NetworkResult<out T> {
    data class Success<T>(val data: T) : NetworkResult<T>
    data class Error(val code: Int, val message: String) : NetworkResult<Nothing>
    data class Exception(val cause: Throwable) : NetworkResult<Nothing>
}

suspend fun fetchUser(id: String): NetworkResult<User> {
    return try {
        val response = api.getUser(id)
        if (response.isSuccessful) {
            NetworkResult.Success(response.body()!!)
        } else {
            NetworkResult.Error(response.code(), response.message())
        }
    } catch (e: Exception) {
        NetworkResult.Exception(e)
    }
}

// ✅ Map to UI state in the ViewModel
fun loadUser(id: String) {
    viewModelScope.launch {
        when (val result = repo.fetchUser(id)) {
            is NetworkResult.Success -> _uiState.value = UiState.Success(result.data)
            is NetworkResult.Error -> _uiState.value = UiState.Error("Server error: ${result.code}")
            is NetworkResult.Exception -> _uiState.value = UiState.Error(result.cause.message ?: "Unknown")
        }
    }
}
```

---

## Review Checklist

### Coroutines

- [ ] No `GlobalScope`; use `viewModelScope` / `lifecycleScope`
- [ ] `CancellationException` correctly rethrown, not swallowed
- [ ] CPU-intensive tasks use `Dispatchers.Default`, I/O operations use `Dispatchers.IO`
- [ ] Long-running CPU tasks periodically call `ensureActive()` or `yield()`
- [ ] Blocking calls wrapped with `runInterruptible`
- [ ] No `Job()` that breaks the parent-child coroutine relationship
- [ ] `NonCancellable` only for cleanup in a `finally` block
- [ ] `launch` when no return value is needed, `async` for parallel results

### Flow

- [ ] Understand the difference between cold flows (`flow {}`) and hot flows (`StateFlow`/`SharedFlow`)
- [ ] No `withContext` inside a `flow {}` builder; use the `flowOn` operator
- [ ] `collect` used with `repeatOnLifecycle` or `collectAsStateWithLifecycle`
- [ ] Exception handling uses the `.catch` operator rather than try-catch around `collect`
- [ ] UI state uses `StateFlow`, one-time events use `SharedFlow` or `Channel`

### Compose

- [ ] Composable parameters use stable types to avoid unnecessary recomposition
- [ ] Lambda parameters wrapped with `remember` to avoid creating a new instance each recomposition
- [ ] Derived state uses `derivedStateOf` to avoid frequent recomposition
- [ ] Side effects use `LaunchedEffect` / `SideEffect`, not called directly in the function body
- [ ] State properly hoisted (state hoisting), Composables are stateless and reusable

### Null safety

- [ ] Don't overuse the non-null assertion `!!`; use safe calls `?.` or null coalescing `?:`
- [ ] `lateinit` only for properties whose lifecycle guarantees initialization
- [ ] Java interop return values received with a nullable type
- [ ] `lazy` for expensive objects initialized on first access

### Memory leaks

- [ ] Coroutines don't capture short-lived objects like `Context` / `View`
- [ ] Listeners correctly unregistered in `onPause` / `onDestroyView`
- [ ] Custom `CoroutineScope` provides a cancellation mechanism
- [ ] Singletons don't hold references to an `Activity` / `Fragment`

### Architecture

- [ ] ViewModel doesn't expose `MutableStateFlow` / `MutableLiveData`; uses an immutable interface
- [ ] Business logic pushed down into the Repository / Use Case; ViewModel only does state management
- [ ] Offline-first implemented: the Repository is the single source of truth
- [ ] Complex business logic encapsulated in dedicated Use Case classes

### Sealed classes & state

- [ ] UI state modeled with sealed classes, making impossible states unrepresentable
- [ ] Navigation events use sealed classes carrying type-safe parameters
- [ ] Network results wrapped with sealed classes, not losing error info
- [ ] `when` expressions cover all branches (exhaustive check)
```
