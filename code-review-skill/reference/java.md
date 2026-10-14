# Java Code Review Guide

Java review focus: Java 17/21 features, Spring Boot 3 best practices, concurrency (virtual threads), JPA performance optimization, and code maintainability.

> **Security:** when reviewing Java code for security issues, pair this with the [Security Taint Rules](security-taint-rules.md) for taint tracking (Source→Sink→Sanitizer) covering injection/RCE (EL, SpEL, Groovy, ScriptEngine), SQL/HQL injection, XXE/XPath, JNDI/LDAP injection, insecure deserialization (SnakeYAML, Jackson), SSRF, path traversal, and weak crypto / weak randomness.

## Table of Contents

- [Modern Java Features (17/21+)](#modern-java-features-1721)
- [Stream API & Optional](#stream-api--optional)
- [Spring Boot Best Practices](#spring-boot-best-practices)
- [JPA & Database Performance](#jpa--database-performance)
- [Concurrency & Virtual Threads](#concurrency--virtual-threads)
- [Lombok Conventions](#lombok-conventions)
- [Exception Handling](#exception-handling)
- [Testing Conventions](#testing-conventions)
- [Review Checklist](#review-checklist)

---

## Modern Java Features (17/21+)

### Record (record classes)

```java
// ❌ Traditional POJO/DTO: lots of boilerplate
public class UserDto {
    private final String name;
    private final int age;

    public UserDto(String name, int age) {
        this.name = name;
        this.age = age;
    }
    // getters, equals, hashCode, toString...
}

// ✅ Use a Record: concise, immutable, semantically clear
public record UserDto(String name, int age) {
    // Compact constructor for validation
    public UserDto {
        if (age < 0) throw new IllegalArgumentException("Age cannot be negative");
    }
}
```

### Switch expressions and pattern matching

```java
// ❌ Traditional switch: easy to forget break; verbose and error-prone
String type = "";
switch (obj) {
    case Integer i: // Java 16+
        type = String.format("int %d", i);
        break;
    case String s:
        type = String.format("string %s", s);
        break;
    default:
        type = "unknown";
}

// ✅ Switch expression: no fall-through risk, forces a return value
String type = switch (obj) {
    case Integer i -> "int %d".formatted(i);
    case String s  -> "string %s".formatted(s);
    case null      -> "null value"; // Java 21 handles null
    default        -> "unknown";
};
```

### Text Blocks

```java
// ❌ Concatenating SQL/JSON strings
String json = "{\n" +
              "  \"name\": \"Alice\",\n" +
              "  \"age\": 20\n" +
              "}";

// ✅ Use a text block: what you see is what you get
String json = """
    {
      "name": "Alice",
      "age": 20
    }
    """;
```

---

## Stream API & Optional

### Avoid overusing Stream

```java
// ❌ Simple loops don't need Stream (overhead + worse readability)
items.stream().forEach(item -> {
    process(item);
});

// ✅ For simple cases just use for-each
for (var item : items) {
    process(item);
}

// ❌ An overly complex Stream chain
List<Dto> result = list.stream()
    .filter(...)
    .map(...)
    .peek(...)
    .sorted(...)
    .collect(...); // hard to debug

// ✅ Break it into meaningful steps
var filtered = list.stream().filter(...).toList();
// ...
```

### Correct use of Optional

```java
// ❌ Using Optional as a parameter or field (serialization issues, more call complexity)
public void process(Optional<String> name) { ... }
public class User {
    private Optional<String> email; // not recommended
}

// ✅ Optional is only for return values
public Optional<User> findUser(String id) { ... }

// ❌ Using Optional but still calling isPresent() + get()
Optional<User> userOpt = findUser(id);
if (userOpt.isPresent()) {
    return userOpt.get().getName();
} else {
    return "Unknown";
}

// ✅ Use the functional API
return findUser(id)
    .map(User::getName)
    .orElse("Unknown");
```

---

## Spring Boot Best Practices

### Dependency Injection (DI)

```java
// ❌ Field injection (@Autowired)
// Drawbacks: hard to test (needs reflection injection), hides too-many-dependencies, poor immutability
@Service
public class UserService {
    @Autowired
    private UserRepository userRepo;
}

// ✅ Constructor injection
// Benefits: explicit dependencies, easy to unit-test (mock), fields can be final
@Service
public class UserService {
    private final UserRepository userRepo;

    public UserService(UserRepository userRepo) {
        this.userRepo = userRepo;
    }
}
// 💡 Tip: Lombok @RequiredArgsConstructor can simplify this, but watch for circular dependencies
```

### Configuration management

```java
// ❌ Hard-coded config values
@Service
public class PaymentService {
    private String apiKey = "sk_live_12345";
}

// ❌ @Value scattered throughout the code
@Value("${app.payment.api-key}")
private String apiKey;

// ✅ Type-safe configuration with @ConfigurationProperties
@ConfigurationProperties(prefix = "app.payment")
public record PaymentProperties(String apiKey, int timeout, String url) {}
```

---

## JPA & Database Performance

### N+1 query problem

```java
// ❌ FetchType.EAGER or triggering lazy loading inside a loop
// Entity definition
@Entity
public class User {
    @OneToMany(fetch = FetchType.EAGER) // dangerous!
    private List<Order> orders;
}

// Business code
List<User> users = userRepo.findAll(); // 1 SQL statement
for (User user : users) {
    // If lazy, this triggers N SQL statements
    System.out.println(user.getOrders().size());
}

// ✅ Use @EntityGraph or JOIN FETCH
@Query("SELECT u FROM User u JOIN FETCH u.orders")
List<User> findAllWithOrders();
```

### Transaction management

```java
// ❌ Starting a transaction in the Controller layer (holds the DB connection too long)
// ❌ Putting @Transactional on a private method (AOP doesn't apply)
@Transactional
private void saveInternal() { ... }

// ✅ Put @Transactional on public methods in the Service layer
// ✅ Mark read operations with readOnly = true (performance optimization)
@Service
public class UserService {
    @Transactional(readOnly = true)
    public User getUser(Long id) { ... }

    @Transactional
    public void createUser(UserDto dto) { ... }
}
```

### Entity design

```java
// ❌ Using Lombok @Data on an Entity
// @Data's generated equals/hashCode include all fields, which can trigger lazy loading and cause performance issues or exceptions
@Entity
@Data
public class User { ... }

// ✅ Use only @Getter, @Setter
// ✅ Provide a custom equals/hashCode (usually based on ID)
@Entity
@Getter
@Setter
public class User {
    @Id
    private Long id;

    @Override
    public boolean equals(Object o) {
        if (this == o) return true;
        if (!(o instanceof User)) return false;
        return id != null && id.equals(((User) o).id);
    }

    @Override
    public int hashCode() {
        return getClass().hashCode();
    }
}
```

---

## Concurrency & Virtual Threads

### Virtual threads (Java 21+)

```java
// ❌ A traditional thread pool for many blocking I/O tasks (resource exhaustion)
ExecutorService executor = Executors.newFixedThreadPool(100);

// ✅ Use virtual threads for I/O-bound tasks (high throughput)
// Enable in Spring Boot 3.2+: spring.threads.virtual.enabled=true
ExecutorService executor = Executors.newVirtualThreadPerTaskExecutor();

// On a virtual thread, blocking operations (DB queries, HTTP requests) consume almost no OS thread resources
```

### Thread safety

```java
// ❌ SimpleDateFormat is not thread-safe
private static final SimpleDateFormat sdf = new SimpleDateFormat("yyyy-MM-dd");

// ✅ Use DateTimeFormatter (Java 8+)
private static final DateTimeFormatter dtf = DateTimeFormatter.ofPattern("yyyy-MM-dd");

// ❌ HashMap loses data under multithreading (Java 7 and earlier could even infinite-loop on resize; Java 8 fixed the loop but it's still not thread-safe)
// ✅ Use ConcurrentHashMap
Map<String, String> cache = new ConcurrentHashMap<>();
```

---

## Lombok Conventions

```java
// ❌ Abusing @Builder makes it impossible to enforce required fields
@Builder
public class Order {
    private String id; // required
    private String note; // optional
}
// Callers may omit id: Order.builder().note("hi").build();

// ✅ For key domain objects, write the Builder or constructor by hand to guarantee invariants
// Or add validation logic in the build() method (Lombok @Builder.Default, etc.)
```

---

## Exception Handling

### Global exception handling

```java
// ❌ try-catch everywhere that swallows exceptions or only logs them
try {
    userService.create(user);
} catch (Exception e) {
    e.printStackTrace(); // should not be used in production
    // return null; // swallows the exception; callers don't know what happened
}

// ✅ Custom exceptions + @ControllerAdvice (Spring Boot 3 ProblemDetail)
public class UserNotFoundException extends RuntimeException { ... }

@RestControllerAdvice
public class GlobalExceptionHandler {
    @ExceptionHandler(UserNotFoundException.class)
    public ProblemDetail handleNotFound(UserNotFoundException e) {
        return ProblemDetail.forStatusAndDetail(HttpStatus.NOT_FOUND, e.getMessage());
    }
}
```

---

## Testing Conventions

### Unit tests vs integration tests

```java
// ❌ Unit tests depending on a real database or external service
@SpringBootTest // boots the whole context, slow
public class UserServiceTest { ... }

// ✅ Unit tests use Mockito
@ExtendWith(MockitoExtension.class)
class UserServiceTest {
    @Mock UserRepository repo;
    @InjectMocks UserService service;

    @Test
    void shouldCreateUser() { ... }
}

// ✅ Integration tests use Testcontainers
@Testcontainers
@SpringBootTest
class UserRepositoryTest {
    @Container
    static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:15");
    // ...
}
```

---

## Review Checklist

### Fundamentals & conventions
- [ ] Follows Java 17/21 features (switch expressions, records, text blocks)
- [ ] Avoids deprecated classes (Date, Calendar, SimpleDateFormat)
- [ ] Do collection operations prefer the Stream API or Collections methods?
- [ ] Optional is only used for return values, not for fields or parameters

### Spring Boot
- [ ] Uses constructor injection rather than @Autowired field injection
- [ ] Configuration properties use @ConfigurationProperties
- [ ] Controllers have a single responsibility; business logic pushed down to the Service
- [ ] Global exception handling uses @ControllerAdvice / ProblemDetail

### Database & transactions
- [ ] Read operations marked with `@Transactional(readOnly = true)`
- [ ] Checked for N+1 queries (EAGER fetch or calls inside a loop)
- [ ] Entity classes don't use @Data and correctly implement equals/hashCode
- [ ] Database indexes cover the query conditions

### Concurrency & performance
- [ ] Are virtual threads considered for I/O-bound tasks?
- [ ] Are thread-safe classes used correctly (ConcurrentHashMap vs HashMap)?
- [ ] Is lock granularity reasonable? Avoid doing I/O while holding a lock

### Maintainability
- [ ] Key business logic has sufficient unit tests
- [ ] Logging is appropriate (use Slf4j, avoid System.out)
- [ ] Magic values extracted into constants or enums
```
