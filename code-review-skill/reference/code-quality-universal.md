# Universal Code Quality Anti-Patterns

> A language-agnostic guide to code-quality anti-patterns, covering code reuse, leaky abstractions, parameter sprawl, nested conditionals, stringly-typed code, TOCTOU, no-op updates, and more. Applicable to PR reviews in any language.

## Table of Contents

- [Code Reuse Review](#code-reuse-review)
- [Parameter Sprawl](#parameter-sprawl)
- [Leaky Abstractions](#leaky-abstractions)
- [Stringly-typed Code](#stringly-typed-code)
- [Nested Conditionals](#nested-conditionals)
- [Copy-paste Variants](#copy-paste-variants)
- [No-op Updates](#no-op-updates)
- [TOCTOU Race Conditions](#toctou-race-conditions)
- [Overly Broad Operations](#overly-broad-operations)
- [Redundant State](#redundant-state)
- [Universal Quality Review Checklist](#universal-quality-review-checklist)

---

## Code Reuse Review

Before accepting new code, search the existing codebase for reusable utilities.

### Search for existing utility functions

```python
# ❌ Newly written path-joining logic — the project already has PathBuilder
def get_config_path(name):
    base = os.environ.get("APP_ROOT", ".")
    return os.path.join(base, "config", name + ".json")

# ✅ Use the existing PathBuilder
def get_config_path(name):
    return PathBuilder.config(f"{name}.json")
```

```javascript
// ❌ Hand-written debounce — the project already has lodash or utils/debounce.ts
function debounce(fn, ms) {
  let timer;
  return (...args) => {
    clearTimeout(timer);
    timer = setTimeout(() => fn(...args), ms);
  };
}

// ✅ Use the existing utility function
import { debounce } from "@/utils/debounce";
```

**Review points:**
- Does the new function duplicate or overlap with an existing utility?
- Can inline logic be extracted into a call to an existing module?
- Check adjacent files and the shared/utils directory

---

## Parameter Sprawl

### A function's parameter list keeps growing

```python
# ❌ Adding a parameter for every new requirement
def create_user(name, email, role, team, active, avatar_url, timezone):
    ...

# ✅ Use a config object / dataclass
@dataclass
class CreateUserParams:
    name: str
    email: str
    role: Role = Role.MEMBER
    team: str | None = None
    active: bool = True
    avatar_url: str | None = None
    timezone: str = "UTC"

def create_user(params: CreateUserParams) -> User:
    ...
```

```typescript
// ❌ 6+ positional parameters
function renderWidget(
  title: string, width: number, height: number,
  theme: string, collapsible: boolean, icon: string
) { ... }

// ✅ Options object pattern
interface WidgetOptions {
  title: string;
  width?: number;
  height?: number;
  theme?: "light" | "dark";
  collapsible?: boolean;
  icon?: string;
}
function renderWidget(options: WidgetOptions) { ... }
```

**Review points:**
- Does the function have ≥ 4 parameters? Consider an options object / dataclass
- Is the new parameter just a boolean flag? Consider an enum or strategy pattern
- Are there mutually exclusive parameters like `enable_x`, `disable_y`?

---

## Leaky Abstractions

### Exposing internal implementation details

```python
# ❌ Returning an internal ORM object — callers are forced to know SQLAlchemy
def get_users():
    return session.query(User).filter(User.active == True).all()

# ✅ Return a domain object, hide the persistence layer
def get_active_users() -> list[UserDTO]:
    rows = user_repo.find_active()
    return [UserDTO.from_row(r) for r in rows]
```

```typescript
// ❌ The component receives the raw API-response structure
<UserCard user={apiResponse.data.results[0]} />

// ✅ The component receives a domain type, an adapter handles the mapping
interface UserSummary {
  displayName: string;
  avatarUrl: string;
}
<UserCard user={adaptUser(apiResponse)} />
```

**Review points:**
- Does the function's return type leak the underlying implementation (ORM, HTTP client, file format)?
- Does the component/function depend on an external system's data structure?
- Does it break an existing abstraction boundary?

---

## Stringly-typed Code

### Using raw strings instead of constants/enums

```python
# ❌ Magic strings scattered everywhere
if status == "active":
    ...
if role == "admin":
    ...

# ✅ Use an enum
class Status(StrEnum):
    ACTIVE = "active"
    SUSPENDED = "suspended"
    ARCHIVED = "archived"

if user.status == Status.ACTIVE:
    ...
```

```typescript
// ❌ Raw string event names — typos don't error
emitter.emit("userCreated", data);
emitter.on("usercreated", handler); // bug: typo

// ✅ Constant or branded type
const Events = {
  USER_CREATED: "userCreated",
  USER_SUSPENDED: "userSuspended",
} as const;
emitter.emit(Events.USER_CREATED, data);
```

**Review points:**
- Are strings used instead of an existing enum/union type?
- Are event names, action types, and status values scattered across multiple files?
- Is the string comparison case-sensitive but not validated?

---

## Nested Conditionals

### Ternary chains and nested if/else

```python
# ❌ A ternary chain is hard to read
label = (
    "Admin" if role == "admin" else
    "Manager" if role == "manager" else
    "Viewer" if role == "viewer" else
    "Unknown"
)

# ✅ Lookup table or match
ROLE_LABELS = {
    "admin": "Admin",
    "manager": "Manager",
    "viewer": "Viewer",
}
label = ROLE_LABELS.get(role, "Unknown")
```

```typescript
// ❌ Nested ternary
const bg = isHovered
  ? isSelected ? "blue" : "gray"
  : isSelected ? "navy" : "white";

// ✅ Lookup map
const bgMap: Record<string, string> = {
  "true-true": "blue",
  "true-false": "gray",
  "false-true": "navy",
  "false-false": "white",
};
const bg = bgMap[`${isHovered}-${isSelected}`];
```

```python
# ❌ Nested if 3+ levels deep
def process(order):
    if order is not None:
        if order.items:
            for item in order.items:
                if item.price > 0:
                    ...

# ✅ Early return + guard clauses
def process(order):
    if not order or not order.items:
        return
    for item in order.items:
        if item.price <= 0:
            continue
        ...
```

**Review points:**
- Are ternary expressions nested ≥ 2 levels deep?
- Is if/else nesting ≥ 3 levels deep?
- Can it be replaced with a lookup table, early return, or match?

---

## Copy-paste Variants

### Near-duplicate code blocks

```python
# ❌ Two functions are almost identical, only the field names differ
def format_user(user):
    return f"{user.first_name} {user.last_name} ({user.email})"

def format_employee(emp):
    return f"{emp.first_name} {emp.last_name} ({emp.work_email})"

# ✅ A unified abstraction
def format_person(first: str, last: str, email: str) -> str:
    return f"{first} {last} ({email})"
```

```typescript
// ❌ Copy-paste handler with only the URL changed
async function deletePost(id: string) {
  await fetch(`/api/posts/${id}`, { method: "DELETE" });
  router.push("/posts");
}
async function deleteComment(id: string) {
  await fetch(`/api/comments/${id}`, { method: "DELETE" });
  router.push("/comments");
}

// ✅ Parameterize it
async function deleteResource(resource: string, id: string) {
  await fetch(`/api/${resource}/${id}`, { method: "DELETE" });
  router.push(`/${resource}`);
}
```

**Review points:**
- Are there ≥ 2 code blocks differing only by variable name/URL/string?
- Can a parameterized shared function be extracted?
- Could a template method or strategy eliminate the variants?

---

## No-op Updates

### Triggering a state update unconditionally

```typescript
// ❌ Every poll triggers an update — even if the data didn't change
useEffect(() => {
  const interval = setInterval(() => {
    fetch("/api/status").then(r => r.json()).then(setStatus);
  }, 5000);
  return () => clearInterval(interval);
}, []);

// ✅ Only update when the value changes
useEffect(() => {
  const interval = setInterval(() => {
    fetch("/api/status")
      .then(r => r.json())
      .then(data => {
        setStatus(prev => isEqual(prev, data) ? prev : data);
      });
  }, 5000);
  return () => clearInterval(interval);
}, []);
```

```python
# ❌ Writes the DB on every loop — even if the value didn't change
for item in items:
    item.status = compute_status(item)
    session.commit()

# ✅ Only write when it changes
for item in items:
    new_status = compute_status(item)
    if item.status != new_status:
        item.status = new_status
        session.commit()
```

**Review points:**
- Does polling / an interval / an event handler update unconditionally?
- Does a wrapper function respect same-reference return?
- Do DB writes check for an actual change?

---

## TOCTOU Race Conditions

### Time-of-Check-to-Time-of-Use

```python
# ❌ Check then act — the file may be deleted/created in between
if os.path.exists(path):
    with open(path) as f:
        data = f.read()

# ✅ Act directly + handle the exception
try:
    with open(path) as f:
        data = f.read()
except FileNotFoundError:
    data = None
```

```python
# ❌ Check balance → deduct: the two steps aren't atomic
if account.balance >= amount:
    account.balance -= amount

# ✅ Atomic operation or lock
with account.lock:
    if account.balance < amount:
        raise InsufficientFundsError()
    account.balance -= amount
```

```typescript
// ❌ Check-then-act is unsafe in an async environment
if (!fileExists(path)) {
  await writeFile(path, content);
}

// ✅ Act directly + catch
try {
  await writeFile(path, content, { flag: "wx" });
} catch (e) {
  if (e.code === "EEXIST") { /* handle */ }
  else throw e;
}
```

**Review points:**
- Can the `if exists → operate` pattern be replaced with `try operate → catch`?
- Are multi-step state changes inside a transaction/lock?
- Is there an await between check and act in an async operation?

---

## Overly Broad Operations

### Reading too much data

```python
# ❌ Read the whole file then take the first line
content = Path("log.txt").read_text()
first_line = content.split("\n")[0]

# ✅ Read only the first line, don't load the whole file
with open("log.txt") as f:
    first_line = f.readline()
```

```typescript
// ❌ Load all items then filter
const allItems = await db.query("SELECT * FROM orders");
const pending = allItems.filter(o => o.status === "pending");

// ✅ Filter at the database layer
const pending = await db.query(
  "SELECT * FROM orders WHERE status = ?", ["pending"]
);
```

```python
# ❌ Read the entire list to find one record
users = list(User.objects.all())
user = next(u for u in users if u.id == user_id)

# ✅ Precise query
user = User.objects.get(id=user_id)
```

**Review points:**
- Is an entire collection/file read just to use a small part?
- Can the filter be pushed down to the database/storage layer?
- Does the API call support pagination/limit parameters?

---

## Redundant State

### State that can be derived

```typescript
// ❌ Storing fullName as well as firstName + lastName
interface User {
  firstName: string;
  lastName: string;
  fullName: string;  // redundant
}

// ✅ fullName is a derived value
interface User {
  firstName: string;
  lastName: string;
}
const fullName = `${user.firstName} ${user.lastName}`;
```

```python
# ❌ A cached value may go stale when the source data changes
class Order:
    total: float
    item_count: int       # redundant if len(items) gives the same
    items: list[Item]

# ✅ Derive it or use a property
class Order:
    items: list[Item]

    @property
    def total(self) -> float:
        return sum(item.price for item in self.items)

    @property
    def item_count(self) -> int:
        return len(self.items)
```

**Review points:**
- Is there a field that can be derived from other fields?
- Does the cached value have an invalidation mechanism?
- Can an observer/effect be replaced with a direct call?

---

## Universal Quality Review Checklist

- [ ] **Reuse review**: searched existing utilities/helpers, not reinventing the wheel?
- [ ] **Parameter count**: function parameters ≤ 3? Beyond that, use an options object / dataclass?
- [ ] **Abstraction boundary**: return types don't expose internal implementation details (ORM, HTTP client, file format)?
- [ ] **Type safety**: no magic strings instead of an existing enum/constant/union type?
- [ ] **Conditional depth**: ternary nesting ≤ 1 level? if/else nesting ≤ 2 levels?
- [ ] **DRY**: no copy-paste-with-variation (≥ 2 near-identical blocks)?
- [ ] **No-op guard**: polling / interval / event handler has change-detection guards?
- [ ] **TOCTOU**: `if exists → operate` replaced with `try operate → catch`?
- [ ] **Data precision**: not reading an entire collection/file just to take a subset?
- [ ] **Redundant state**: no stored field that can be derived from other fields?
```
