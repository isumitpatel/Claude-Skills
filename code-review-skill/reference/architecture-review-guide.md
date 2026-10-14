# Architecture Review Guide

An architecture-design review guide to help assess whether the code's architecture is sound and the design is appropriate.

## SOLID Principles Checklist

### S - Single Responsibility Principle (SRP)

**Review points:**
- Does this class/module have only one reason to change?
- Do all the methods in the class serve the same purpose?
- If you described this class to a non-technical person, could you do it in one sentence?

**Signals to spot in review:**
```
⚠️ The class name contains generic words like "And", "Manager", "Handler", "Processor"
⚠️ A single class exceeds 200-300 lines of code
⚠️ A class has more than 5-7 public methods
⚠️ Different methods operate on completely different data
```

**Review questions:**
- "What is this class responsible for? Can it be split?"
- "If requirement X changes, which methods change? What about requirement Y?"

### O - Open/Closed Principle (OCP)

**Review points:**
- When adding a feature, do you need to modify existing code?
- Can new behavior be added through extension (inheritance, composition)?
- Are there lots of if/else or switch statements handling different types?

**Signals to spot in review:**
```
⚠️ A switch/if-else chain handling different types
⚠️ Adding a feature requires modifying a core class
⚠️ Type checks (instanceof, typeof) scattered through the code
```

**Review questions:**
- "If a new X type is added, which files need to change?"
- "Will this switch statement grow as new types are added?"

### L - Liskov Substitution Principle (LSP)

**Review points:**
- Can a subclass fully replace its parent class?
- Does the subclass change the expected behavior of the parent's methods?
- Does a subclass throw exceptions the parent didn't declare?

**Signals to spot in review:**
```
⚠️ Explicit type casting
⚠️ A subclass method throws NotImplementedException
⚠️ A subclass method is empty or only returns
⚠️ Code that uses the base class needs to check the concrete type
```

**Review questions:**
- "If a subclass replaces the parent, does the caller's code need to change?"
- "Does this method's behavior in the subclass honor the parent's contract?"

### I - Interface Segregation Principle (ISP)

**Review points:**
- Is the interface small and focused enough?
- Is an implementing class forced to implement methods it doesn't need?
- Does a client depend on methods it doesn't use?

**Signals to spot in review:**
```
⚠️ The interface has more than 5-7 methods
⚠️ Implementing classes have empty methods or throw NotImplementedException
⚠️ The interface name is too broad (IManager, IService)
⚠️ Different clients use only part of the interface's methods
```

**Review questions:**
- "Are all of this interface's methods used by every implementing class?"
- "Can this large interface be split into smaller, dedicated interfaces?"

### D - Dependency Inversion Principle (DIP)

**Review points:**
- Do high-level modules depend on abstractions rather than concrete implementations?
- Is dependency injection used rather than directly newing objects?
- Are abstractions defined by the high-level module rather than the low-level module?

**Signals to spot in review:**
```
⚠️ A high-level module directly news a low-level module's concrete class
⚠️ Importing concrete implementation classes rather than interfaces/abstract classes
⚠️ Config and connection strings hard-coded in business logic
⚠️ Hard to write a unit test for a class
```

**Review questions:**
- "Can this class's dependencies be replaced with a mock in tests?"
- "If the database/API implementation needs to change, how many places must be modified?"

---

## Recognizing Architectural Anti-Patterns

### Fatal anti-patterns

| Anti-pattern | Signal | Impact |
|--------|----------|------|
| **Big Ball of Mud** | No clear module boundaries; any code may call any other code | Hard to understand, modify, and test |
| **God Object** | A single class takes on too many responsibilities, knows and does too much | High coupling, hard to reuse and test |
| **Spaghetti Code** | Chaotic control flow, goto or deep nesting, hard to trace the execution path | Hard to understand and maintain |
| **Lava Flow** | Ancient code nobody dares touch, lacking docs and tests | Accumulating technical debt |

### Design anti-patterns

| Anti-pattern | Signal | Recommendation |
|--------|----------|------|
| **Golden Hammer** | Using the same technology/pattern for all problems | Choose the right solution per problem |
| **Gas Factory (over-engineering)** | Solving a simple problem with a complex solution, abusing design patterns | YAGNI principle, simple before complex |
| **Boat Anchor** | Unused code written for "might need it later" | Delete unused code, write it when needed |
| **Copy-paste programming** | The same logic appears in multiple places | Extract a shared method or module |

### Review comments

```markdown
🔴 [blocking] "This class is 2000 lines — suggest splitting it into multiple focused classes"
🟡 [important] "This logic is duplicated in 3 places — consider extracting a shared method?"
💡 [suggestion] "This switch statement could be replaced with the strategy pattern for easier extension"
```

---

## Coupling and Cohesion Assessment

### Types of coupling (best to worst)

| Type | Description | Example |
|------|------|------|
| **Message coupling** ✅ | Data passed via parameters | `calculate(price, quantity)` |
| **Data coupling** ✅ | Sharing a simple data structure | `processOrder(orderDTO)` |
| **Stamp coupling** ⚠️ | Sharing a complex structure but using only part | Passing a whole User object but using only name |
| **Control coupling** ⚠️ | Passing a control flag that affects behavior | `process(data, isAdmin=true)` |
| **Common coupling** ❌ | Sharing global variables | Multiple modules read/write the same global state |
| **Content coupling** ❌ | Directly accessing another module's internals | Directly manipulating another class's private attributes |

### Types of cohesion (best to worst)

| Type | Description | Quality |
|------|------|------|
| **Functional cohesion** | All elements accomplish a single task | ✅ Best |
| **Sequential cohesion** | Output is the input to the next step | ✅ Good |
| **Communicational cohesion** | Operating on the same data | ⚠️ Acceptable |
| **Temporal cohesion** | Tasks executed at the same time | ⚠️ Poorer |
| **Logical cohesion** | Logically related but functionally different | ❌ Poor |
| **Coincidental cohesion** | No obvious relationship | ❌ Worst |

### Metric reference

```yaml
Coupling metrics:
  CBO (coupling between objects):
    good: < 5
    warning: 5-10
    danger: > 10

  Ce (efferent coupling):
    description: how many external classes you depend on
    good: < 7

  Ca (afferent coupling):
    description: how many classes depend on you
    a high value means: changes have wide impact, must be stable

Cohesion metrics:
  LCOM4 (lack of cohesion of methods):
    1: single responsibility ✅
    2-3: may need splitting ⚠️
    >3: should be split ❌
```

### Review questions

- "How many other modules does this module depend on? Can it be reduced?"
- "How many other places does modifying this class affect?"
- "Do all of this class's methods operate on the same data?"

---

## Layered Architecture Review

### Clean Architecture layer check

```
┌─────────────────────────────────────┐
│         Frameworks & Drivers        │ ← outermost: Web, DB, UI
├─────────────────────────────────────┤
│         Interface Adapters          │ ← Controllers, Gateways, Presenters
├─────────────────────────────────────┤
│          Application Layer          │ ← Use Cases, Application Services
├─────────────────────────────────────┤
│            Domain Layer             │ ← Entities, Domain Services
└─────────────────────────────────────┘
          ↑ dependencies point inward only ↑
```

### Dependency rule check

**Core rule: source-code dependencies may only point inward**

```typescript
// ❌ Violates the dependency rule: the Domain layer depends on Infrastructure
// domain/User.ts
import { MySQLConnection } from '../infrastructure/database';

// ✅ Correct: the Domain layer defines the interface, Infrastructure implements it
// domain/UserRepository.ts (interface)
interface UserRepository {
  findById(id: string): Promise<User>;
}

// infrastructure/MySQLUserRepository.ts (implementation)
class MySQLUserRepository implements UserRepository {
  findById(id: string): Promise<User> { /* ... */ }
}
```

### Review checklist

**Layer-boundary checks:**
- [ ] Does the Domain layer have external dependencies (database, HTTP, file system)?
- [ ] Does the Application layer directly access the database or call external APIs?
- [ ] Does the Controller contain business logic?
- [ ] Are there cross-layer calls (UI directly calling a Repository)?

**Separation-of-concerns checks:**
- [ ] Is business logic separated from presentation logic?
- [ ] Is data access encapsulated in a dedicated layer?
- [ ] Is configuration and environment-related code centrally managed?

### Review comments

```markdown
🔴 [blocking] "The domain entity directly imports the database connection, violating the dependency rule"
🟡 [important] "The Controller contains business calculation logic — suggest moving it to the Service layer"
💡 [suggestion] "Consider using dependency injection to decouple these components"
```

---

## Design Pattern Usage Assessment

### When to use a design pattern

| Pattern | When to use | When not to use |
|------|----------|------------|
| **Factory** | Need to create different object types determined at runtime | Only one type, or the type is fixed |
| **Strategy** | The algorithm needs to switch at runtime, multiple interchangeable behaviors | Only one algorithm, or it never changes |
| **Observer** | One-to-many dependency, a state change needs to notify multiple objects | A simple direct call would suffice |
| **Singleton** | A genuinely global single instance is needed, e.g. config management | An object that could be passed via dependency injection |
| **Decorator** | Need to add responsibilities dynamically, avoiding an inheritance explosion | Responsibilities are fixed, no dynamic composition needed |

### Over-design warning signs

```
⚠️ Patternitis warning signs:

1. A simple if/else replaced with strategy pattern + factory + registry
2. An interface with only one implementation
3. An abstraction layer added for "might need it later"
4. The line count grows substantially because of the pattern
5. Newcomers take a long time to understand the code structure
```

### Review principles

```markdown
✅ Correct use of a pattern:
- Solves a real extensibility problem
- Makes the code easier to understand and test
- Makes adding new features simpler

❌ Overuse of a pattern:
- Using a pattern for the sake of using it
- Adding unnecessary complexity
- Violating the YAGNI principle
```

### Review questions

- "What specific problem does using this pattern solve?"
- "What problem would the code have without this pattern?"
- "Is the value this abstraction layer brings greater than its complexity?"

---

## Extensibility Assessment

### Extensibility checklist

**Feature extensibility:**
- [ ] Does adding a feature require modifying core code?
- [ ] Are extension points provided (hooks, plugins, events)?
- [ ] Is configuration externalized (config files, environment variables)?

**Data extensibility:**
- [ ] Does the data model support adding new fields?
- [ ] Have data-growth scenarios been considered?
- [ ] Do queries have appropriate indexes?

**Load extensibility:**
- [ ] Can it scale horizontally (add more instances)?
- [ ] Is there state dependency (session, local cache)?
- [ ] Do database connections use a connection pool?

### Extension-point design check

```typescript
// ✅ Good extension design: use events/hooks
class OrderService {
  private hooks: OrderHooks;

  async createOrder(order: Order) {
    await this.hooks.beforeCreate?.(order);
    const result = await this.save(order);
    await this.hooks.afterCreate?.(result);
    return result;
  }
}

// ❌ Poor extension design: hard-code all behavior
class OrderService {
  async createOrder(order: Order) {
    await this.sendEmail(order);        // hard-coded
    await this.updateInventory(order);  // hard-coded
    await this.notifyWarehouse(order);  // hard-coded
    return await this.save(order);
  }
}
```

### Review comments

```markdown
💡 [suggestion] "If new payment methods need to be supported in the future, is this design easy to extend?"
🟡 [important] "This logic is hard-coded — consider using configuration or the strategy pattern?"
📚 [learning] "An event-driven architecture would make this feature easier to extend"
```

---

## Code Structure Best Practices

### Directory organization

**Organize by feature/domain (recommended):**
```
src/
├── user/
│   ├── User.ts           (entity)
│   ├── UserService.ts    (service)
│   ├── UserRepository.ts (data access)
│   └── UserController.ts (API)
├── order/
│   ├── Order.ts
│   ├── OrderService.ts
│   └── ...
└── shared/
    ├── utils/
    └── types/
```

**Organize by technical layer (not recommended):**
```
src/
├── controllers/     ← different domains mixed together
│   ├── UserController.ts
│   └── OrderController.ts
├── services/
├── repositories/
└── models/
```

### Naming-convention checks

| Type | Convention | Example |
|------|------|------|
| Class name | PascalCase, noun | `UserService`, `OrderRepository` |
| Method name | camelCase, verb | `createUser`, `findOrderById` |
| Interface name | I prefix or no prefix | `IUserService` or `UserService` |
| Constant | UPPER_SNAKE_CASE | `MAX_RETRY_COUNT` |
| Private attribute | underscore prefix or none | `_cache` or `#cache` |

### File-size guidance

```yaml
Suggested limits:
  single file: < 300 lines
  single function: < 50 lines
  single class: < 200 lines
  function parameters: < 4
  nesting depth: < 4 levels

When exceeded:
  - consider splitting into smaller units
  - use composition over inheritance
  - extract helper functions or classes
```

### Review comments

```markdown
🟢 [nit] "This 500-line file could be split by responsibility"
🟡 [important] "Suggest organizing the directory structure by feature domain rather than technical layer"
💡 [suggestion] "The function name `process` isn't specific enough — consider `calculateOrderTotal`?"
```

---

## Quick Reference Checklist

### 5-minute architecture review

```markdown
□ Are dependency directions correct? (outer depends on inner)
□ Are there circular dependencies?
□ Is core business logic decoupled from framework/UI/database?
□ Does it follow the SOLID principles?
□ Are there obvious anti-patterns?
```

### Red flags (must address)

```markdown
🔴 God Object - a single class over 1000 lines
🔴 Circular dependency - A → B → C → A
🔴 Domain layer contains framework dependencies
🔴 Hard-coded config and secrets
🔴 External service calls without an interface
```

### Yellow flags (should address)

```markdown
🟡 Coupling between objects (CBO) > 10
🟡 More than 5 method parameters
🟡 Nesting depth over 4 levels
🟡 Duplicated code blocks > 10 lines
🟡 An interface with only one implementation
```

---

## Recommended Tools

| Tool | Purpose | Language support |
|------|------|----------|
| **SonarQube** | Code quality, coupling analysis | Multi-language |
| **NDepend** | Dependency analysis, architecture rules | .NET |
| **JDepend** | Package dependency analysis | Java |
| **Madge** | Module dependency graph | JavaScript/TypeScript |
| **ESLint** | Code conventions, complexity checks | JavaScript/TypeScript |
| **CodeScene** | Technical debt, hotspot analysis | Multi-language |

---

## References

- [Clean Architecture - Uncle Bob](https://blog.cleancoder.com/uncle-bob/2012/08/13/the-clean-architecture.html)
- [SOLID Principles in Code Review - JetBrains](https://blog.jetbrains.com/upsource/2015/08/31/what-to-look-for-in-a-code-review-solid-principles-2/)
- [Software Architecture Anti-Patterns](https://medium.com/@christophnissle/anti-patterns-in-software-architecture-3c8970c9c4f5)
- [Coupling and Cohesion in System Design](https://www.geeksforgeeks.org/system-design/coupling-and-cohesion-in-system-design/)
- [Design Patterns - Refactoring Guru](https://refactoring.guru/design-patterns)
```
