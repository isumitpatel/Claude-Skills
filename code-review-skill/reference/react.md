# React Code Review Guide

React review focus: Hooks rules, the right amount of performance optimization, component design, and modern React 19/RSC patterns.

## Table of Contents

- [Basic Hooks Rules](#basic-hooks-rules)
- [useEffect Patterns](#useeffect-patterns)
- [useMemo / useCallback](#usememo--usecallback)
- [Component Design](#component-design)
- [Error Boundaries & Suspense](#error-boundaries--suspense)
- [Server Components (RSC)](#server-components-rsc)
- [React 19 Actions & Forms](#react-19-actions--forms)
- [Suspense & Streaming SSR](#suspense--streaming-ssr)
- [TanStack Query v5](#tanstack-query-v5)
- [Review Checklists](#review-checklists)

---

## Basic Hooks Rules

```tsx
// ❌ Calling Hooks conditionally — violates the Rules of Hooks
function BadComponent({ isLoggedIn }) {
  if (isLoggedIn) {
    const [user, setUser] = useState(null);  // Error!
  }
  return <div>...</div>;
}

// ✅ Hooks must be called at the top level of the component
function GoodComponent({ isLoggedIn }) {
  const [user, setUser] = useState(null);
  if (!isLoggedIn) return <LoginPrompt />;
  return <div>{user?.name}</div>;
}
```

---

## useEffect Patterns

```tsx
// ❌ Missing or incomplete dependency array
function BadEffect({ userId }) {
  const [user, setUser] = useState(null);
  useEffect(() => {
    fetchUser(userId).then(setUser);
  }, []);  // missing the userId dependency!
}

// ✅ Complete dependency array
function GoodEffect({ userId }) {
  const [user, setUser] = useState(null);
  useEffect(() => {
    let cancelled = false;
    fetchUser(userId).then(data => {
      if (!cancelled) setUser(data);
    });
    return () => { cancelled = true; };  // cleanup function
  }, [userId]);
}

// ❌ useEffect for derived state (anti-pattern)
function BadDerived({ items }) {
  const [filteredItems, setFilteredItems] = useState([]);
  useEffect(() => {
    setFilteredItems(items.filter(i => i.active));
  }, [items]);  // unnecessary effect + an extra render
  return <List items={filteredItems} />;
}

// ✅ Compute directly during render, or use useMemo
function GoodDerived({ items }) {
  const filteredItems = useMemo(
    () => items.filter(i => i.active),
    [items]
  );
  return <List items={filteredItems} />;
}

// ❌ useEffect for responding to an event
function BadEventEffect() {
  const [query, setQuery] = useState('');
  useEffect(() => {
    if (query) {
      analytics.track('search', { query });  // should be in the event handler
    }
  }, [query]);
}

// ✅ Perform side effects in the event handler
function GoodEvent() {
  const [query, setQuery] = useState('');
  const handleSearch = (q: string) => {
    setQuery(q);
    analytics.track('search', { query: q });
  };
}
```

---

## useMemo / useCallback

```tsx
// ❌ Over-optimizing — constants don't need useMemo
function OverOptimized() {
  const config = useMemo(() => ({ timeout: 5000 }), []);  // pointless
  const handleClick = useCallback(() => {
    console.log('clicked');
  }, []);  // pointless if not passed to a memoized component
}

// ✅ Only optimize when needed
function ProperlyOptimized() {
  const config = { timeout: 5000 };  // a simple object, just define it
  const handleClick = () => console.log('clicked');
}

// ❌ useCallback dependency always changes
function BadCallback({ data }) {
  // data is a new object on every render, so useCallback is ineffective
  const process = useCallback(() => {
    return data.map(transform);
  }, [data]);
}

// ✅ useMemo + useCallback used together with React.memo
const MemoizedChild = React.memo(function Child({ onClick, items }) {
  return <div onClick={onClick}>{items.length}</div>;
});

function Parent({ rawItems }) {
  const items = useMemo(() => processItems(rawItems), [rawItems]);
  const handleClick = useCallback(() => {
    console.log(items.length);
  }, [items]);
  return <MemoizedChild onClick={handleClick} items={items} />;
}
```

---

## Component Design

```tsx
// ❌ Defining a component inside a component — creates a new component every render
function BadParent() {
  function ChildComponent() {  // a new function on every render!
    return <div>child</div>;
  }
  return <ChildComponent />;
}

// ✅ Define the component outside
function ChildComponent() {
  return <div>child</div>;
}
function GoodParent() {
  return <ChildComponent />;
}

// ❌ Props are always new object references
function BadProps() {
  return (
    <MemoizedComponent
      style={{ color: 'red' }}  // a new object every render
      onClick={() => {}}         // a new function every render
    />
  );
}

// ✅ Stable references
const style = { color: 'red' };
function GoodProps() {
  const handleClick = useCallback(() => {}, []);
  return <MemoizedComponent style={style} onClick={handleClick} />;
}
```

---

## Error Boundaries & Suspense

```tsx
// ❌ No error boundary
function BadApp() {
  return (
    <Suspense fallback={<Loading />}>
      <DataComponent />  {/* an error crashes the whole app */}
    </Suspense>
  );
}

// ✅ An Error Boundary wrapping Suspense
function GoodApp() {
  return (
    <ErrorBoundary fallback={<ErrorUI />}>
      <Suspense fallback={<Loading />}>
        <DataComponent />
      </Suspense>
    </ErrorBoundary>
  );
}
```

---

## Server Components (RSC)

```tsx
// ❌ Using client features in a Server Component
// app/page.tsx (Server Component by default)
function BadServerComponent() {
  const [count, setCount] = useState(0);  // Error! No hooks in RSC
  return <button onClick={() => setCount(c => c + 1)}>{count}</button>;
}

// ✅ Extract interactive logic into a Client Component
// app/counter.tsx
'use client';
function Counter() {
  const [count, setCount] = useState(0);
  return <button onClick={() => setCount(c => c + 1)}>{count}</button>;
}

// app/page.tsx (Server Component)
async function GoodServerComponent() {
  const data = await fetchData();  // can await directly
  return (
    <div>
      <h1>{data.title}</h1>
      <Counter />  {/* client component */}
    </div>
  );
}

// ❌ Misplaced 'use client' — the whole tree becomes client-side
// layout.tsx
'use client';  // this makes all child components client components
export default function Layout({ children }) { ... }

// ✅ Only use 'use client' on components that need interactivity
// Isolate client logic into leaf components
```

---

## React 19 Actions & Forms

React 19 introduces the Actions system and new form-handling Hooks that simplify async operations and optimistic updates.

### useActionState

```tsx
// ❌ The traditional way: multiple state variables
function OldForm() {
  const [isPending, setIsPending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [data, setData] = useState(null);

  const handleSubmit = async (formData: FormData) => {
    setIsPending(true);
    setError(null);
    try {
      const result = await submitForm(formData);
      setData(result);
    } catch (e) {
      setError(e.message);
    } finally {
      setIsPending(false);
    }
  };
}

// ✅ React 19: useActionState manages it all
import { useActionState } from 'react';

function NewForm() {
  const [state, formAction, isPending] = useActionState(
    async (prevState, formData: FormData) => {
      try {
        const result = await submitForm(formData);
        return { success: true, data: result };
      } catch (e) {
        return { success: false, error: e.message };
      }
    },
    { success: false, data: null, error: null }
  );

  return (
    <form action={formAction}>
      <input name="email" />
      <button disabled={isPending}>
        {isPending ? 'Submitting...' : 'Submit'}
      </button>
      {state.error && <p className="error">{state.error}</p>}
    </form>
  );
}
```

### useFormStatus

```tsx
// ❌ Passing form status through props
function BadSubmitButton({ isSubmitting }) {
  return <button disabled={isSubmitting}>Submit</button>;
}

// ✅ useFormStatus accesses the parent <form> status (no props needed)
import { useFormStatus } from 'react-dom';

function SubmitButton() {
  const { pending, data, method, action } = useFormStatus();
  // Note: must be used in a child component inside the <form>
  return (
    <button disabled={pending}>
      {pending ? 'Submitting...' : 'Submit'}
    </button>
  );
}

// ❌ Calling useFormStatus in a component at the same level as the form — doesn't work
function BadForm() {
  const { pending } = useFormStatus();  // can't get the status here!
  return (
    <form action={action}>
      <button disabled={pending}>Submit</button>
    </form>
  );
}

// ✅ useFormStatus must be in a child of the form
function GoodForm() {
  return (
    <form action={action}>
      <SubmitButton />  {/* useFormStatus is called in here */}
    </form>
  );
}
```

### useOptimistic

```tsx
// ❌ Waiting for the server response before updating the UI
function SlowLike({ postId, likes }) {
  const [likeCount, setLikeCount] = useState(likes);
  const [isPending, setIsPending] = useState(false);

  const handleLike = async () => {
    setIsPending(true);
    const newCount = await likePost(postId);  // wait...
    setLikeCount(newCount);
    setIsPending(false);
  };
}

// ✅ useOptimistic gives instant feedback and rolls back automatically on failure
import { useOptimistic } from 'react';

function FastLike({ postId, likes }) {
  const [optimisticLikes, addOptimisticLike] = useOptimistic(
    likes,
    (currentLikes, increment: number) => currentLikes + increment
  );

  const handleLike = async () => {
    addOptimisticLike(1);  // update the UI immediately
    try {
      await likePost(postId);  // sync in the background
    } catch {
      // React automatically rolls back to the original likes value
    }
  };

  return <button onClick={handleLike}>{optimisticLikes} likes</button>;
}
```

### Server Actions (Next.js 15+)

```tsx
// ❌ Calling the API from the client
'use client';
function ClientForm() {
  const handleSubmit = async (formData: FormData) => {
    const res = await fetch('/api/submit', {
      method: 'POST',
      body: formData,
    });
    // ...
  };
}

// ✅ Server Action + useActionState
// actions.ts
'use server';
export async function createPost(prevState: any, formData: FormData) {
  const title = formData.get('title');
  await db.posts.create({ title });
  revalidatePath('/posts');
  return { success: true };
}

// form.tsx
'use client';
import { createPost } from './actions';

function PostForm() {
  const [state, formAction, isPending] = useActionState(createPost, null);
  return (
    <form action={formAction}>
      <input name="title" />
      <SubmitButton />
    </form>
  );
}
```

---

## Suspense & Streaming SSR

Suspense and streaming are core React 18+ features, widely used in 2025-era frameworks like Next.js 15.

### Basic Suspense

```tsx
// ❌ Traditional loading-state management
function OldComponent() {
  const [data, setData] = useState(null);
  const [isLoading, setIsLoading] = useState(true);

  useEffect(() => {
    fetchData().then(setData).finally(() => setIsLoading(false));
  }, []);

  if (isLoading) return <Spinner />;
  return <DataView data={data} />;
}

// ✅ Suspense declarative loading state
function NewComponent() {
  return (
    <Suspense fallback={<Spinner />}>
      <DataView />  {/* internally uses use() or a Suspense-enabled data fetch */}
    </Suspense>
  );
}
```

### Multiple independent Suspense boundaries

```tsx
// ❌ A single boundary — everything loads together
function BadLayout() {
  return (
    <Suspense fallback={<FullPageSpinner />}>
      <Header />
      <MainContent />  {/* slow */}
      <Sidebar />      {/* fast */}
    </Suspense>
  );
}

// ✅ Independent boundaries — each part streams independently
function GoodLayout() {
  return (
    <>
      <Header />  {/* shows immediately */}
      <div className="flex">
        <Suspense fallback={<ContentSkeleton />}>
          <MainContent />  {/* loads independently */}
        </Suspense>
        <Suspense fallback={<SidebarSkeleton />}>
          <Sidebar />      {/* loads independently */}
        </Suspense>
      </div>
    </>
  );
}
```

### Next.js 15 streaming

```tsx
// app/page.tsx - automatic streaming
export default async function Page() {
  // this await doesn't block the whole page
  const data = await fetchSlowData();
  return <div>{data}</div>;
}

// app/loading.tsx - automatic Suspense boundary
export default function Loading() {
  return <Skeleton />;
}
```

### The use() Hook (React 19)

```tsx
// ✅ Read a Promise inside a component
import { use } from 'react';

function Comments({ commentsPromise }) {
  const comments = use(commentsPromise);  // triggers Suspense automatically
  return (
    <ul>
      {comments.map(c => <li key={c.id}>{c.text}</li>)}
    </ul>
  );
}

// The parent creates the Promise, the child consumes it
function Post({ postId }) {
  const commentsPromise = fetchComments(postId);  // not awaited
  return (
    <article>
      <PostContent id={postId} />
      <Suspense fallback={<CommentsSkeleton />}>
        <Comments commentsPromise={commentsPromise} />
      </Suspense>
    </article>
  );
}
```

---

## TanStack Query v5

TanStack Query is the most popular data-fetching library in the React ecosystem; v5 is the current stable version.

### Basic configuration

```tsx
// ❌ Incorrect default configuration
const queryClient = new QueryClient();  // the defaults may not suit you

// ✅ Recommended production configuration
const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 1000 * 60 * 5,  // data is fresh for 5 minutes
      gcTime: 1000 * 60 * 30,    // garbage-collected after 30 minutes (renamed in v5)
      retry: 3,
      refetchOnWindowFocus: false,  // decide based on your needs
    },
  },
});
```

### queryOptions (new in v5)

```tsx
// ❌ Duplicated queryKey and queryFn definitions
function Component1() {
  const { data } = useQuery({
    queryKey: ['users', userId],
    queryFn: () => fetchUser(userId),
  });
}

function prefetchUser(queryClient, userId) {
  queryClient.prefetchQuery({
    queryKey: ['users', userId],  // duplicated!
    queryFn: () => fetchUser(userId),  // duplicated!
  });
}

// ✅ queryOptions: a single, type-safe definition
import { queryOptions } from '@tanstack/react-query';

const userQueryOptions = (userId: string) =>
  queryOptions({
    queryKey: ['users', userId],
    queryFn: () => fetchUser(userId),
  });

function Component1({ userId }) {
  const { data } = useQuery(userQueryOptions(userId));
}

function prefetchUser(queryClient, userId) {
  queryClient.prefetchQuery(userQueryOptions(userId));
}

// getQueryData is also type-safe
const user = queryClient.getQueryData(userQueryOptions(userId).queryKey);
```

### Common pitfalls

```tsx
// ❌ staleTime of 0 causes excessive requests
useQuery({
  queryKey: ['data'],
  queryFn: fetchData,
  // staleTime defaults to 0, so it refetches on every mount
});

// ✅ Set a sensible staleTime
useQuery({
  queryKey: ['data'],
  queryFn: fetchData,
  staleTime: 1000 * 60,  // won't refetch within 1 minute
});

// ❌ Using an unstable reference in queryFn
function BadQuery({ filters }) {
  useQuery({
    queryKey: ['items'],  // queryKey doesn't include filters!
    queryFn: () => fetchItems(filters),  // changing filters won't trigger a refetch
  });
}

// ✅ The queryKey includes every parameter that affects the data
function GoodQuery({ filters }) {
  useQuery({
    queryKey: ['items', filters],  // filters is part of the queryKey
    queryFn: () => fetchItems(filters),
  });
}
```

### useSuspenseQuery

> **Important limitation**: useSuspenseQuery differs significantly from useQuery; understand its limitations before choosing it.

#### Limitations of useSuspenseQuery

| Feature | useQuery | useSuspenseQuery |
|------|----------|------------------|
| `enabled` option | ✅ supported | ❌ not supported |
| `placeholderData` | ✅ supported | ❌ not supported |
| `data` type | `T \| undefined` | `T` (guaranteed to have a value) |
| Error handling | `error` property | thrown to the Error Boundary |
| Loading state | `isLoading` property | suspends to Suspense |

#### Alternative when enabled is not supported

```tsx
// ❌ Using useQuery + enabled for a conditional query
function BadSuspenseQuery({ userId }) {
  const { data } = useSuspenseQuery({
    queryKey: ['user', userId],
    queryFn: () => fetchUser(userId),
    enabled: !!userId,  // useSuspenseQuery doesn't support enabled!
  });
}

// ✅ Use component composition for conditional rendering
function GoodSuspenseQuery({ userId }) {
  // useSuspenseQuery guarantees data is T, not T | undefined
  const { data } = useSuspenseQuery({
    queryKey: ['user', userId],
    queryFn: () => fetchUser(userId),
  });
  return <UserProfile user={data} />;
}

function Parent({ userId }) {
  if (!userId) return <NoUserSelected />;
  return (
    <Suspense fallback={<UserSkeleton />}>
      <GoodSuspenseQuery userId={userId} />
    </Suspense>
  );
}
```

#### Error-handling difference

```tsx
// ❌ useSuspenseQuery has no error property
function BadErrorHandling() {
  const { data, error } = useSuspenseQuery({...});
  if (error) return <Error />;  // error is always null!
}

// ✅ Use an Error Boundary to handle errors
function GoodErrorHandling() {
  return (
    <ErrorBoundary fallback={<ErrorMessage />}>
      <Suspense fallback={<Loading />}>
        <DataComponent />
      </Suspense>
    </ErrorBoundary>
  );
}

function DataComponent() {
  // errors are thrown to the Error Boundary
  const { data } = useSuspenseQuery({
    queryKey: ['data'],
    queryFn: fetchData,
  });
  return <Display data={data} />;
}
```

#### When to choose useSuspenseQuery

```tsx
// ✅ Good fit:
// 1. The data is always needed (unconditional query)
// 2. The component must have data to render
// 3. Using React 19's Suspense patterns
// 4. Server components + client hydration

// ❌ Poor fit:
// 1. Conditional queries (triggered by user action)
// 2. You need placeholderData or initial data
// 3. You need to handle loading/error state inside the component
// 4. Multiple queries have dependencies between them

// ✅ Use useSuspenseQueries for multiple independent queries
function MultipleQueries({ userId }) {
  const [userQuery, postsQuery] = useSuspenseQueries({
    queries: [
      { queryKey: ['user', userId], queryFn: () => fetchUser(userId) },
      { queryKey: ['posts', userId], queryFn: () => fetchPosts(userId) },
    ],
  });
  // both queries run in parallel; the component renders once both complete
  return <Profile user={userQuery.data} posts={postsQuery.data} />;
}
```

### Optimistic updates (simplified in v5)

```tsx
// ❌ Manually managing the cache for optimistic updates (complex)
const mutation = useMutation({
  mutationFn: updateTodo,
  onMutate: async (newTodo) => {
    await queryClient.cancelQueries({ queryKey: ['todos'] });
    const previousTodos = queryClient.getQueryData(['todos']);
    queryClient.setQueryData(['todos'], (old) => [...old, newTodo]);
    return { previousTodos };
  },
  onError: (err, newTodo, context) => {
    queryClient.setQueryData(['todos'], context.previousTodos);
  },
  onSettled: () => {
    queryClient.invalidateQueries({ queryKey: ['todos'] });
  },
});

// ✅ v5 simplified: use variables for the optimistic UI
function TodoList() {
  const { data: todos } = useQuery(todosQueryOptions);
  const { mutate, variables, isPending } = useMutation({
    mutationFn: addTodo,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['todos'] });
    },
  });

  return (
    <ul>
      {todos?.map(todo => <TodoItem key={todo.id} todo={todo} />)}
      {/* optimistically show the todo being added */}
      {isPending && <TodoItem todo={variables} isOptimistic />}
    </ul>
  );
}
```

### v5 status-field changes

```tsx
// v4: isLoading meant first load or a subsequent fetch
// v5: isPending means there's no data, isLoading = isPending && isFetching

const { data, isPending, isFetching, isLoading } = useQuery({...});

// isPending: no data in the cache (first load)
// isFetching: a request is in progress (including background refresh)
// isLoading: isPending && isFetching (first load in progress)

// ❌ Migrating v4 code directly
if (isLoading) return <Spinner />;  // behavior may differ in v5

// ✅ Be explicit about intent
if (isPending) return <Spinner />;  // show loading when there's no data
// or
if (isLoading) return <Spinner />;  // first load in progress
```

---

## Review Checklists

### Hooks rules

- [ ] Hooks are called at the top level of the component/custom Hook
- [ ] No Hooks called inside conditionals/loops
- [ ] useEffect dependency arrays are complete
- [ ] useEffect has a cleanup function (subscriptions/timers/requests)
- [ ] Not using useEffect to compute derived state

### Performance optimization (in moderation)

- [ ] useMemo/useCallback only used where genuinely needed
- [ ] React.memo paired with stable prop references
- [ ] No child components defined inside a component
- [ ] No new objects/functions created in JSX (unless passed to a non-memoized component)
- [ ] Long lists use virtualization (react-window/react-virtual)

### Component design

- [ ] Components have a single responsibility, no more than 200 lines
- [ ] Logic separated from presentation (custom Hooks)
- [ ] Clear props interface, using TypeScript
- [ ] Avoid props drilling (consider Context or composition)

### State management

- [ ] State kept close to where it's used (minimal necessary scope)
- [ ] useReducer for complex state
- [ ] Context or a state library for global state
- [ ] Avoid unnecessary state (derive > store)

### Error handling

- [ ] Critical areas have an Error Boundary
- [ ] Suspense used together with an Error Boundary
- [ ] Async operations have error handling

### Server Components (RSC)

- [ ] 'use client' only on components that need interactivity
- [ ] Server Components don't use Hooks/event handlers
- [ ] Client components kept at leaf nodes where possible
- [ ] Data fetching happens in Server Components

### React 19 Forms

- [ ] Use useActionState instead of multiple useState
- [ ] useFormStatus called in a child of the form
- [ ] useOptimistic not used for critical business logic (payments, etc.)
- [ ] Server Actions correctly marked 'use server'

### Suspense & Streaming

- [ ] Suspense boundaries divided by UX needs
- [ ] Each Suspense has a corresponding Error Boundary
- [ ] Provide a meaningful fallback (skeleton > spinner)
- [ ] Avoid awaiting slow data at the layout level

### TanStack Query

- [ ] queryKey includes every parameter that affects the data
- [ ] Set a sensible staleTime (not the default 0)
- [ ] useSuspenseQuery doesn't use enabled
- [ ] Invalidate related queries after a successful mutation
- [ ] Understand the difference between isPending and isLoading

### Testing

- [ ] Use @testing-library/react
- [ ] Query elements with screen
- [ ] Use userEvent instead of fireEvent
- [ ] Prefer *ByRole queries
- [ ] Test behavior, not implementation details
```
