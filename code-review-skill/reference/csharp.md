# C# / .NET Code Review Guide

> C# / .NET 8 code review guide covering core topics: C# 12 features, async programming, EF Core performance, ASP.NET Core best practices, dependency injection, LINQ, and more.
>
> **Security:** when reviewing .NET code for security issues, pair this with the [Security Taint Rules](security-taint-rules.md) for taint tracking (Source→Sink→Sanitizer) covering SQL injection (SqlCommand/SqlHelper/Dapper), XXE/XPath, insecure deserialization (BinaryFormatter, Json.NET TypeNameHandling, JavaScriptSerializer), SSRF/open redirect, path traversal, weak crypto (DES/RC2/3DES), weak hashing (MD5/SHA1), weak randomness (System.Random), CORS, ReDoS, and XSS (MvcHtmlString.Create).

## Table of Contents

- [C# 12 Features](#c-12-features)
- [Async Programming](#async-programming)
- [EF Core Performance](#ef-core-performance)
- [ASP.NET Core Best Practices](#aspnet-core-best-practices)
- [Dependency Injection](#dependency-injection)
- [LINQ Best Practices](#linq-best-practices)
- [Review Checklist](#review-checklist)

---

## C# 12 Features

### Primary Constructors (non-record types)

```csharp
// ❌ Traditional constructor with excessive boilerplate
public class ProductService
{
    private readonly ProductDbContext _db;
    private readonly ILogger<ProductService> _logger;

    public ProductService(ProductDbContext db, ILogger<ProductService> logger)
    {
        _db = db;
        _logger = logger;
    }
}

// ✅ Primary constructor — concise dependency injection
public class ProductService(ProductDbContext db, ILogger<ProductService> logger)
{
    public async Task<Product?> GetAsync(int id)
        => await db.Products.FindAsync(id);
}

// ⚠️ Note: primary constructor parameters are not properties and cannot be reassigned
// ⚠️ If you need to store them long-term, declare an explicit field
public class OrderService(OrderDbContext db)
{
    private readonly OrderDbContext _db = db; // explicit capture
}
```

### Collection Expressions

```csharp
// ❌ Traditional collection initialization
int[] nums = new int[] { 1, 2, 3 };
List<string> names = new List<string> { "alice", "bob" };

// ✅ Collection expressions
int[] nums = [1, 2, 3];
List<string> names = ["alice", "bob"];
Span<char> span = ['a', 'b'];

// ✅ Spread operator
int[] merged = [..nums, 4, 5];
```

### Default Lambda Parameters

```csharp
// ❌ Overloaded lambdas
var add = (int a, int b) => a + b;
var addDefault = (int a) => a + 1;

// ✅ Default parameters
var add = (int a, int b = 1) => a + b;
```

---

## Async Programming

### Task.Wait() / .Result / async void are serious anti-patterns

```csharp
// ❌ Task.Wait() — deadlock risk (synchronously blocking an async operation)
public ActionResult<Data> Get(int id)
{
    var data = _service.GetDataAsync(id).Result; // deadlock!
    return Ok(data);
}

// ❌ async void — exceptions can't be caught and will crash the process
public async void HandleEvent()
{
    await _service.ProcessAsync(); // an exception crashes the process
}

// ✅ async Task — async all the way through
public async Task<ActionResult<Data>> Get(int id)
{
    var data = await _service.GetDataAsync(id);
    return Ok(data);
}
```

### ConfigureAwait(false) for library code

```csharp
// ❌ Library code needlessly capturing the SynchronizationContext
public class LibraryService
{
    public async Task<string> GetDataAsync()
    {
        var response = await _httpClient.GetAsync("/api/data");
        return await response.Content.ReadAsStringAsync();
    }
}

// ✅ Library code uses ConfigureAwait(false) to avoid deadlocks
public class LibraryService
{
    public async Task<string> GetDataAsync()
    {
        var response = await _httpClient.GetAsync("/api/data").ConfigureAwait(false);
        return await response.Content.ReadAsStringAsync().ConfigureAwait(false);
    }
}
```

### CancellationToken propagation

```csharp
// ❌ Dropping the CancellationToken
public async Task<List<User>> SearchAsync(string query)
{
    return await _db.Users.Where(u => u.Name.Contains(query)).ToListAsync();
}

// ✅ Pass the CancellationToken all the way through
public async Task<List<User>> SearchAsync(string query, CancellationToken ct = default)
{
    return await _db.Users
        .Where(u => u.Name.Contains(query))
        .ToListAsync(ct);
}
```

### Async Disposal

```csharp
// ❌ Synchronously disposing async resources
public class DataClient : IDisposable
{
    public void Dispose()
    {
        _httpClient.Dispose(); // may discard in-flight requests
    }
}

// ✅ IAsyncDisposable
public class DataClient : IAsyncDisposable
{
    public async ValueTask DisposeAsync()
    {
        await _stream.DisposeAsync();
    }
}

// ✅ Callers use await using
await using var client = new DataClient();
```

---

## EF Core Performance

### N+1 query problem

```csharp
// ❌ Classic N+1 — each Blog triggers a query to fetch Posts
foreach (var blog in await context.Blogs.ToListAsync())
{
    foreach (var post in blog.Posts) // queries the database on every iteration!
    {
        Console.WriteLine(post.Title);
    }
}

// ✅ Eager loading + projection
await foreach (var blog in context.Blogs
    .Select(b => new { b.Url, b.Posts })
    .AsAsyncEnumerable())
{
    foreach (var post in blog.Posts)
        Console.WriteLine(post.Title);
}
```

### Over-fetching (no projection)

```csharp
// ❌ Loading all columns — fetches every field when only Url is needed
var urls = await context.Blogs.ToListAsync();

// ✅ Project only the fields you need
var urls = await context.Blogs
    .Select(b => b.Url)
    .ToListAsync();
```

### Missing pagination

```csharp
// ❌ Unbounded result set
var posts = await context.Posts
    .Where(p => p.Title.StartsWith("A"))
    .ToListAsync(); // could be millions of records!

// ✅ Limit the number of results
var posts = await context.Posts
    .Where(p => p.Title.StartsWith("A"))
    .OrderBy(p => p.Id)
    .Skip((page - 1) * pageSize)
    .Take(pageSize)
    .ToListAsync();
```

### Cartesian explosion (JOIN cartesian blow-up)

```csharp
// ❌ Multiple Includes create a lot of duplicated data
var blogs = await context.Blogs
    .Include(b => b.Posts)
    .Include(b => b.Tags)
    .ToListAsync(); // Blog data duplicated on every row

// ✅ Use AsSplitQuery to split the query
var blogs = await context.Blogs
    .Include(b => b.Posts)
    .Include(b => b.Tags)
    .AsSplitQuery()
    .ToListAsync();
```

### Missing AsNoTracking for read-only scenarios

```csharp
// ❌ Tracking by default — read-only queries pay the tracking cost too
var products = await context.Products.ToListAsync();

// ✅ AsNoTracking — skips change tracking, faster and uses less memory
var products = await context.Products
    .AsNoTracking()
    .ToListAsync();
```

### Functions on columns prevent index use

```csharp
// ✅ Can use an index — sargable
var posts1 = await context.Posts
    .Where(p => p.Title.StartsWith("A"))
    .ToListAsync();

// ❌ Can't use an index — full table scan
var posts2 = await context.Posts
    .Where(p => p.Title.EndsWith("A"))
    .ToListAsync();

// ❌ Function applied to a column — full table scan
var posts3 = await context.Posts
    .Where(p => p.Title.ToLower() == "foo")
    .ToListAsync();
```

### Synchronous vs asynchronous database access

```csharp
// ❌ Synchronous database calls — block the thread
var products = context.Products.ToList();
context.SaveChanges();

// ✅ Asynchronous database calls
var products = await context.Products.ToListAsync();
await context.SaveChangesAsync();
```

---

## ASP.NET Core Best Practices

### HttpClient misuse

```csharp
// ❌ Creating a new HttpClient per request — socket exhaustion
using var client = new HttpClient();
var response = await client.GetAsync("https://api.example.com/data");

// ✅ Inject via IHttpClientFactory
public class MyService
{
    private readonly HttpClient _client;
    public MyService(HttpClient client) => _client = client; // injected from the factory
}
```

### Using HttpContext on a background thread

```csharp
// ❌ Capturing a scoped service in a background task — disposed after the request ends
_ = Task.Run(async () =>
{
    await context.SaveChangesAsync(); // ObjectDisposedException!
});

// ✅ Create a new scope
_ = Task.Run(async () =>
{
    await using var scope = serviceScopeFactory.CreateAsyncScope();
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    await db.SaveChangesAsync();
});
```

### Synchronous access to Request.Form

```csharp
// ❌ Reading Form synchronously — sync over async
var form = HttpContext.Request.Form;

// ✅ Read asynchronously
var form = await HttpContext.Request.ReadFormAsync();
```

### Exceptions used for control flow

```csharp
// ❌ Using exceptions to test existence — exceptions are expensive, far slower than a direct check
try
{
    var user = await _db.Users.FirstAsync(u => u.Id == id);
}
catch (InvalidOperationException)
{
    return NotFound();
}

// ✅ Use a check instead of an exception
var user = await _db.Users.FirstOrDefaultAsync(u => u.Id == id);
if (user is null) return NotFound();
```

### Setting response headers after the body

```csharp
// ❌ Setting a header after the body is sent — throws
await next(context);
context.Response.Headers["X-Custom"] = "value"; // may throw!

// ✅ Use the OnStarting callback
context.Response.OnStarting(() =>
{
    context.Response.Headers["X-Custom"] = "value";
    return Task.CompletedTask;
});
await next(context);
```

---

## Dependency Injection

### Injecting a Scoped service into a Singleton

```csharp
// ❌ Injecting a scoped service into a singleton — lifetime mismatch
services.AddSingleton<BackgroundWorker>();
services.AddScoped<IUserRepository, UserRepository>();

// BackgroundWorker is a singleton, UserRepository is scoped
// → UserRepository is shared across requests or already disposed

// ✅ Create a scope via IServiceProvider inside the singleton
public class BackgroundWorker : BackgroundService
{
    private readonly IServiceScopeFactory _scopeFactory;

    public BackgroundWorker(IServiceScopeFactory scopeFactory)
        => _scopeFactory = scopeFactory;

    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        await using var scope = _scopeFactory.CreateAsyncScope();
        var repo = scope.ServiceProvider.GetRequiredService<IUserRepository>();
    }
}
```

---

## LINQ Best Practices

### LINQ after ToList

```csharp
// ❌ ToList first, then filter — loads the whole table into memory
var results = context.Posts
    .Where(p => p.Title.StartsWith("A"))
    .ToList()
    .Where(p => SomeClientFilter(p)); // client-side filter, all rows already loaded

// ✅ Let the database do as much filtering as possible
var results = await context.Posts
    .Where(p => p.Title.StartsWith("A") && SomeDbFilter(p))
    .AsAsyncEnumerable()
    .Where(p => SomeClientFilter(p)) // only filters the rows the database returned
    .ToListAsync();
```

### Count() vs Any()

```csharp
// ❌ Count() runs a full query
if (context.Users.Count() > 0) { /* ... */ }

// ✅ Any() is more efficient — returns on the first record
if (await context.Users.AnyAsync()) { /* ... */ }
```

### Enumerating an IEnumerable multiple times

```csharp
// ❌ IEnumerable enumerated twice
public void Process(IEnumerable<int> numbers)
{
    if (numbers.Any()) // first enumeration
    {
        foreach (var n in numbers) // second enumeration (possibly a re-query)
        {
            Console.WriteLine(n);
        }
    }
}

// ✅ If you need it multiple times, materialize first
public void Process(IEnumerable<int> numbers)
{
    var list = numbers.ToList(); // enumerated only once
    if (list.Any())
    {
        foreach (var n in list)
        {
            Console.WriteLine(n);
        }
    }
}
```

### Side effects inside Select

```csharp
// ❌ Performing side effects inside Select — unpredictable execution timing
var results = users.Select(u =>
{
    _logger.LogInformation($"Processing {u.Name}"); // side effect!
    return u.Email;
}).ToList();

// ✅ Put side effects in a foreach
foreach (var user in users)
{
    _logger.LogInformation("Processing {Name}", user.Name);
}
var results = users.Select(u => u.Email).ToList();
```

---

## Review Checklist

### C# 12 Features

- [ ] Primary constructor parameters are not reassigned
- [ ] Collection expression syntax is consistent (don't mix old and new styles)

### Async Programming

- [ ] No `Task.Wait()`, `.Result`, or `async void`
- [ ] Library code uses `ConfigureAwait(false)`
- [ ] `CancellationToken` propagated all the way through
- [ ] Async resources use `IAsyncDisposable` / `await using`
- [ ] No mixing of synchronous and asynchronous data access

### EF Core

- [ ] No N+1 queries (navigation properties accessed inside a loop)
- [ ] Projection with `Select()` to avoid over-fetching
- [ ] Pagination: `Take()`/`Skip()` before `ToListAsync()`
- [ ] Multiple `Include()` use `AsSplitQuery()`
- [ ] Read-only queries use `AsNoTracking()`
- [ ] No function calls on columns that prevent index use
- [ ] All database calls are async

### ASP.NET Core

- [ ] HttpClient obtained via `IHttpClientFactory`
- [ ] Scoped services not used directly in background tasks
- [ ] Use `ReadFormAsync` instead of `Request.Form`
- [ ] Exceptions not used for control flow
- [ ] Response headers set via `OnStarting`

### Dependency Injection

- [ ] Scoped services not injected into singletons
- [ ] Background tasks create a new scope

### LINQ

- [ ] No unnecessary LINQ after `ToList()`
- [ ] `Any()` instead of `Count() > 0`
- [ ] IEnumerable not enumerated multiple times (or materialized first)
- [ ] No side effects inside Select
```
