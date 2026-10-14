# Angular Code Review Guide

> Angular 17+ code review guide covering core topics: Signals, standalone components, RxJS anti-patterns, zoneless change detection, template best practices, and performance optimization.

## Table of Contents

- [Signals & Change Detection](#signals--change-detection)
- [Standalone Component Migration](#standalone-component-migration)
- [RxJS Anti-patterns](#rxjs-anti-patterns)
- [Zoneless Change Detection](#zoneless-change-detection)
- [Template Best Practices](#template-best-practices)
- [Performance Optimization](#performance-optimization)
- [Review Checklist](#review-checklist)

---

## Signals & Change Detection

### Signal + OnPush triggers change detection automatically

```typescript
// ❌ Mutable state + OnPush = the UI doesn't update
@Component({
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `<p>{{ data.name }}</p>`,
})
export class UserProfile {
  data = { name: 'Alice' };
  changeName() { this.data.name = 'Bob'; } // UI won't update!
}

// ✅ Signal + OnPush = automatic change detection
@Component({
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `<p>{{ name() }}</p>`,
})
export class UserProfile {
  name = signal('Alice');
  changeName() { this.name.set('Bob'); } // triggers CD automatically
}
```

### Mutating an @Input() object isn't detected by OnPush

```typescript
// ❌ Mutating the input object — the reference doesn't change, OnPush doesn't detect it
@Input() config!: Config;
updateConfig() { this.config.theme = 'dark'; }

// ✅ Create a new reference
updateConfig() { this.config = { ...this.config, theme: 'dark' }; }
```

### computed() for derived state

```typescript
// ❌ effect for state synchronization — anti-pattern, may trigger an extra CD cycle
export class CartComponent {
  total = signal(0);
  discounted = signal(0);

  constructor() {
    effect(() => this.discounted.set(this.total() * 0.9));
  }
}

// ✅ computed for derived state — lazy, no side effects
export class CartComponent {
  total = signal(0);
  discounted = computed(() => this.total() * 0.9);
}
```

### Signal reads in effect() aren't tracked after await

```typescript
// ❌ Reading a Signal after await — the dependency isn't tracked
effect(async () => {
  const data = await fetchUserData();
  console.log(`Theme: ${theme()}`); // theme() isn't tracked!
});

// ✅ Read synchronously before await
effect(async () => {
  const currentTheme = theme(); // read synchronously, tracked
  const data = await fetchUserData();
  console.log(`Theme: ${currentTheme}`);
});
```

### effect is only for specific scenarios

```typescript
// ❌ Using effect to sync two Signals — always use computed
effect(() => { this.filtered.set(this.items().filter(i => i.active)); });

// ✅ Good uses of effect: DOM manipulation, analytics logging, subscribing to external sources
effect(() => {
  const canvas = this.canvasRef.nativeElement;
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = this.color();
  ctx.fillRect(0, 0, this.size(), this.size());
});

// 💡 "There are no situations where effect is good,
//    only situations where it is appropriate."
```

---

## Standalone Component Migration

### Standalone is the default in Angular 19+

```typescript
// ❌ Legacy NgModule component
@Component({
  selector: 'old-component',
  standalone: false,
})
export class OldComponent {}

// ✅ Modern standalone component (standalone is the default in Angular 19+)
@Component({
  selector: 'user-profile',
  imports: [ProfilePhoto, RouterLink],
  template: `<profile-photo /><a routerLink="/edit">Edit</a>`,
})
export class UserProfile {}
```

### Review signals

```typescript
// ⚠️ Signals that need migration:
// 1. standalone: false
// 2. @NgModule declarations
// 3. components imported through an NgModule rather than directly

// ✅ Migration path:
// 1. Remove standalone: false
// 2. Add the dependencies to the component's imports array
// 3. If there are no more declarations, remove the NgModule
```

---

## RxJS Anti-patterns

### subscribe() must be paired with takeUntilDestroyed

```typescript
// ❌ Bare subscribe — memory leak! Keeps receiving data after the component is destroyed
@Component({ /* ... */ })
export class UserProfile implements OnInit {
  ngOnInit() {
    this.data$.subscribe(data => this.processData(data));
  }
}

// ✅ takeUntilDestroyed — auto-unsubscribes when the component is destroyed (call in the constructor or an injection context)
@Component({ /* ... */ })
export class UserProfile {
  constructor() {
    this.data$.pipe(takeUntilDestroyed()).subscribe(data => {
      this.processData(data);
    });
  }
}

// ✅ Used outside the constructor — pass in a DestroyRef
@Component({ /* ... */ })
export class UserProfile {
  private destroyRef = inject(DestroyRef);

  startListening() {
    this.data$.pipe(takeUntilDestroyed(this.destroyRef)).subscribe(/* ... */);
  }
}
```

### toSignal is better than AsyncPipe

```typescript
// ❌ AsyncPipe — needs importing, and | async in the template
@Component({
  imports: [AsyncPipe],
  template: `{{ data$ | async }}`,
})

// ✅ toSignal — auto-unsubscribes, can be used anywhere
export class UserProfile {
  data = toSignal(this.data$, { initialValue: null });
  // use data() directly in the template
}
```

### Avoid repeated toSignal calls

```typescript
// ❌ toSignal creates a new subscription on every call
getData() {
  return toSignal(this.http.get('/api/data'));
}

// ✅ Store the result
data = toSignal(this.http.get('/api/data'), { initialValue: null });
```

---

## Zoneless Change Detection

### Plain property mutation isn't detected (Angular 21+)

```typescript
// ❌ Under zoneless, assigning a plain property doesn't trigger CD
export class UserService {
  user: User | null = null;
  loadUser() { this.user = fetchResult; } // doesn't trigger!
}

// ✅ A Signal triggers CD automatically
export class UserService {
  private _user = signal<User | null>(null);
  readonly user = this._user.asReadonly();
  loadUser() { this._user.set(fetchResult); }
}
```

### NgZone APIs don't work under zoneless

```typescript
// ❌ NgZone.onStable never fires under zoneless
ngZone.onStable.subscribe(() => { /* never fires */ });

// ✅ Use afterNextRender
afterNextRender({ write: () => { /* runs after CD */ } });
```

### Reactive Forms mutations need markForCheck

```typescript
// ❌ Reactive Forms setValue/patchValue don't schedule CD automatically under zoneless
this.form.patchValue({ name: 'Alice' }); // UI may not update

// ✅ Mark manually or reflect it through a Signal
this.form.patchValue({ name: 'Alice' });
this.cdr.markForCheck();
```

### Valid CD triggers under zoneless

| Trigger | Description |
|--------|------|
| `signal.set()` / `.update()` | Signal updates trigger automatically |
| `ChangeDetectorRef.markForCheck()` | Manual marking |
| `ComponentRef.setInput()` | Input binding |
| Template event listener callbacks | User interaction |

---

## Template Best Practices

### Extract complex logic into a computed Signal

```typescript
// ❌ Complex expression in the template
template: `<div *ngIf="items.filter(i => i.active).length > 0 && user.role === 'admin'">`

// ✅ Extract into a computed
filteredItems = computed(() => this.items().filter(i => i.active));
shouldShow = computed(() => this.filteredItems().length > 0 && this.user().role === 'admin');
template: `@if (shouldShow()) { <div>...</div> }`
```

### Native bindings are better than NgClass / NgStyle

```typescript
// ❌ NgClass/NgStyle — extra directive overhead
template: `<div [ngClass]="{active: isActive}" [ngStyle]="{'color': textColor}">`

// ✅ Native class/style bindings — better performance
template: `<div [class.active]="isActive" [style.color]="textColor">`
```

### Mark template-only members protected

```typescript
// ❌ A template-only method exposed as public
export class UserProfile {
  formatName(name: string) { return name.trim(); }
}

// ✅ Template-only members use protected
export class UserProfile {
  protected formatName(name: string) { return name.trim(); }
}
```

### Mark Angular-managed properties readonly

```typescript
// ❌ input/output/model can be overwritten accidentally
userId = input<string>();
userSaved = output<void>();

// ✅ readonly prevents accidental assignment
readonly userId = input<string>();
readonly userSaved = output<void>();
readonly userName = model<string>();
```

### Naming convention: name the action, not the event

```typescript
// ❌ Named after the event
template: `<button (click)="handleClick()">Save</button>`

// ✅ Named after the action
template: `<button (click)="saveUserData()">Save</button>`
```

---

## Performance Optimization

### effect is a last resort — prefer computed

```typescript
// ❌ effect for state sync — triggers extra CD and can loop infinitely
effect(() => {
  this.filteredItems.set(this.items().filter(i => i.active));
});

// ✅ computed — lazy, no side effects, no extra CD
filteredItems = computed(() => this.items().filter(i => i.active));
```

### afterRenderEffect separates read and write phases

```typescript
// ❌ No phase specified = mixedReadWrite = extra DOM reflow
afterRenderEffect(() => {
  const height = el.offsetHeight; // read
  el.style.height = height + 10 + 'px'; // write
});

// ✅ Separate phases to reduce reflow
afterRenderEffect({
  earlyRead: () => el.offsetHeight,
  write: (height) => { el.style.height = height() + 10 + 'px'; },
  read: () => verifyLayout(),
});
```

### inject() is better than constructor injection

```typescript
// ❌ Constructor injection — hard to read with many dependencies
export class UserService {
  constructor(
    private http: HttpClient,
    private router: Router,
    private auth: AuthService,
  ) {}
}

// ✅ inject() — better type inference and readability
export class UserService {
  private http = inject(HttpClient);
  private router = inject(Router);
  private auth = inject(AuthService);
}
```

---

## Review Checklist

### Signals & change detection

- [ ] Signal + OnPush for template state (not mutable objects)
- [ ] `@Input()` objects updated via a new reference (not mutated)
- [ ] Derived state uses `computed()`, not `effect()`
- [ ] Signal reads in `effect()` happen before `await`
- [ ] `effect()` only used for DOM manipulation, logging, external-source subscriptions

### Standalone components

- [ ] No `standalone: false` (Angular 19+)
- [ ] Components import dependencies via the `imports` array
- [ ] No unnecessary `@NgModule`

### RxJS

- [ ] `.subscribe()` paired with `takeUntilDestroyed` or the `async` pipe
- [ ] Prefer `toSignal` over `AsyncPipe`
- [ ] No repeated `toSignal` calls

### Zoneless

- [ ] Template state managed via Signals (not plain properties)
- [ ] No `NgZone.onStable` / `NgZone.onMicrotaskEmpty`
- [ ] `markForCheck()` after Reactive Forms mutations

### Templates

- [ ] Complex logic extracted into a `computed` Signal
- [ ] Use native `[class]`/`[style]` rather than `NgClass`/`NgStyle`
- [ ] Template-only members marked `protected`
- [ ] `input`/`output`/`model` properties marked `readonly`
- [ ] Event handlers named after the action (`saveData`, not `handleClick`)

### Performance

- [ ] `effect()` not used for state synchronization
- [ ] `afterRenderEffect` separates read and write phases
- [ ] `inject()` used for dependency injection
```
