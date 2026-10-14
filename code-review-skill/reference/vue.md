# Vue 3 Code Review Guide

> Vue 3 Composition API code review guide covering core topics: the reactivity system, Props/Emits, Watchers, Composables, and Vue 3.5 features.

## Table of Contents

- [Reactivity System](#reactivity-system)
- [Props & Emits](#props--emits)
- [Vue 3.5 Features](#vue-35-features)
- [Watchers](#watchers)
- [Template Best Practices](#template-best-practices)
- [Composables](#composables)
- [Performance Optimization](#performance-optimization)
- [Review Checklist](#review-checklist)

---

## Reactivity System

### Choosing ref vs reactive

```vue
<!-- ✅ Use ref for primitives -->
<script setup lang="ts">
const count = ref(0)
const name = ref('Vue')

// ref needs .value to access
count.value++
</script>

<!-- ✅ Use reactive for objects/arrays (optional) -->
<script setup lang="ts">
const state = reactive({
  user: null,
  loading: false,
  error: null
})

// reactive is accessed directly
state.loading = true
</script>

<!-- 💡 Modern best practice: use ref everywhere for consistency -->
<script setup lang="ts">
const user = ref<User | null>(null)
const loading = ref(false)
const error = ref<Error | null>(null)
</script>
```

### Destructuring a reactive object

```vue
<!-- ❌ Destructuring reactive loses reactivity -->
<script setup lang="ts">
const state = reactive({ count: 0, name: 'Vue' })
const { count, name } = state  // loses reactivity!
</script>

<!-- ✅ Use toRefs to keep reactivity -->
<script setup lang="ts">
const state = reactive({ count: 0, name: 'Vue' })
const { count, name } = toRefs(state)  // keeps reactivity
// or just use ref
const count = ref(0)
const name = ref('Vue')
</script>
```

### Side effects in computed

```vue
<!-- ❌ Side effects inside computed -->
<script setup lang="ts">
const fullName = computed(() => {
  console.log('Computing...')  // side effect!
  otherRef.value = 'changed'   // mutating other state!
  return `${firstName.value} ${lastName.value}`
})
</script>

<!-- ✅ computed is only for derived state -->
<script setup lang="ts">
const fullName = computed(() => {
  return `${firstName.value} ${lastName.value}`
})
// put side effects in a watch or event handler
watch(fullName, (name) => {
  console.log('Name changed:', name)
})
</script>
```

### shallowRef optimization

```vue
<!-- ❌ Using ref on a large object does a deep conversion -->
<script setup lang="ts">
const largeData = ref(hugeNestedObject)  // deeply reactive, expensive
</script>

<!-- ✅ Use shallowRef to avoid deep conversion -->
<script setup lang="ts">
const largeData = shallowRef(hugeNestedObject)

// only a wholesale replacement triggers an update
function updateData(newData) {
  largeData.value = newData  // ✅ triggers an update
}

// ❌ Mutating a nested property won't trigger an update
// largeData.value.nested.prop = 'new'

// Use triggerRef when you need to trigger manually
import { triggerRef } from 'vue'
largeData.value.nested.prop = 'new'
triggerRef(largeData)
</script>
```

---

## Props & Emits

### Mutating props directly

```vue
<!-- ❌ Mutating props directly -->
<script setup lang="ts">
const props = defineProps<{ user: User }>()
props.user.name = 'New Name'  // never mutate props directly!
</script>

<!-- ✅ Use emit to ask the parent to update -->
<script setup lang="ts">
const props = defineProps<{ user: User }>()
const emit = defineEmits<{
  update: [name: string]
}>()
const updateName = (name: string) => emit('update', name)
</script>
```

### defineProps type declarations

```vue
<!-- ❌ defineProps without type declarations -->
<script setup lang="ts">
const props = defineProps(['title', 'count'])  // no type checking
</script>

<!-- ✅ Use type declarations + withDefaults -->
<script setup lang="ts">
interface Props {
  title: string
  count?: number
  items?: string[]
}
const props = withDefaults(defineProps<Props>(), {
  count: 0,
  items: () => []  // object/array defaults need a factory function
})
</script>
```

### defineEmits type safety

```vue
<!-- ❌ defineEmits without types -->
<script setup lang="ts">
const emit = defineEmits(['update', 'delete'])  // no type checking
emit('update', someValue)  // argument types not safe
</script>

<!-- ✅ Full type definition -->
<script setup lang="ts">
const emit = defineEmits<{
  update: [id: number, value: string]
  delete: [id: number]
  'custom-event': [payload: CustomPayload]
}>()

// now there's full type checking
emit('update', 1, 'new value')  // ✅
emit('update', 'wrong')  // ❌ TypeScript error
</script>
```

---

## Vue 3.5 Features

### Reactive Props Destructure (3.5+)

```vue
<!-- Before Vue 3.5: destructuring loses reactivity -->
<script setup lang="ts">
const props = defineProps<{ count: number }>()
// you need to use props.count or toRefs
</script>

<!-- ✅ Vue 3.5+: destructuring keeps reactivity -->
<script setup lang="ts">
const { count, name = 'default' } = defineProps<{
  count: number
  name?: string
}>()

// count and name stay reactive automatically!
// can be used directly in the template and in watch
watch(() => count, (newCount) => {
  console.log('Count changed:', newCount)
})
</script>

<!-- ✅ Use with defaults -->
<script setup lang="ts">
const {
  title,
  count = 0,
  items = () => []  // a function as the default (object/array)
} = defineProps<{
  title: string
  count?: number
  items?: () => string[]
}>()
</script>
```

### defineModel (3.4+)

```vue
<!-- ❌ Traditional v-model implementation: verbose -->
<script setup lang="ts">
const props = defineProps<{ modelValue: string }>()
const emit = defineEmits<{ 'update:modelValue': [value: string] }>()

// you need a computed for two-way binding
const value = computed({
  get: () => props.modelValue,
  set: (val) => emit('update:modelValue', val)
})
</script>

<!-- ✅ defineModel: a concise v-model implementation -->
<script setup lang="ts">
// handles props and emit automatically
const model = defineModel<string>()

// use directly
model.value = 'new value'  // emits automatically
</script>
<template>
  <input v-model="model" />
</template>

<!-- ✅ Named v-model -->
<script setup lang="ts">
// implements v-model:title
const title = defineModel<string>('title')

// with a default and options
const count = defineModel<number>('count', {
  default: 0,
  required: false
})
</script>

<!-- ✅ Multiple v-models -->
<script setup lang="ts">
const firstName = defineModel<string>('firstName')
const lastName = defineModel<string>('lastName')
</script>
<template>
  <!-- Parent usage: <MyInput v-model:first-name="first" v-model:last-name="last" /> -->
</template>

<!-- ✅ v-model modifiers -->
<script setup lang="ts">
const [model, modifiers] = defineModel<string>()

// check the modifiers
if (modifiers.capitalize) {
  // handle the .capitalize modifier
}
</script>
```

### useTemplateRef (3.5+)

```vue
<!-- Traditional way: the ref attribute matches the variable name -->
<script setup lang="ts">
const inputRef = ref<HTMLInputElement | null>(null)
</script>
<template>
  <input ref="inputRef" />
</template>

<!-- ✅ useTemplateRef: clearer template refs -->
<script setup lang="ts">
import { useTemplateRef } from 'vue'

const input = useTemplateRef<HTMLInputElement>('my-input')

onMounted(() => {
  input.value?.focus()
})
</script>
<template>
  <input ref="my-input" />
</template>

<!-- ✅ Dynamic ref -->
<script setup lang="ts">
const refKey = ref('input-a')
const dynamicInput = useTemplateRef<HTMLInputElement>(refKey)
</script>
```

### useId (3.5+)

```vue
<!-- ❌ Manually generating an ID may collide -->
<script setup lang="ts">
const id = `input-${Math.random()}`  // inconsistent across SSR!
</script>

<!-- ✅ useId: an SSR-safe unique ID -->
<script setup lang="ts">
import { useId } from 'vue'

const id = useId()  // e.g. 'v-0'
</script>
<template>
  <label :for="id">Name</label>
  <input :id="id" />
</template>

<!-- ✅ Use it in a form component -->
<script setup lang="ts">
const inputId = useId()
const errorId = useId()
</script>
<template>
  <label :for="inputId">Email</label>
  <input
    :id="inputId"
    :aria-describedby="errorId"
  />
  <span :id="errorId" class="error">{{ error }}</span>
</template>
```

### onWatcherCleanup (3.5+)

```vue
<!-- Traditional way: the third argument of watch -->
<script setup lang="ts">
watch(source, async (value, oldValue, onCleanup) => {
  const controller = new AbortController()
  onCleanup(() => controller.abort())
  // ...
})
</script>

<!-- ✅ onWatcherCleanup: more flexible cleanup -->
<script setup lang="ts">
import { onWatcherCleanup } from 'vue'

watch(source, async (value) => {
  const controller = new AbortController()
  onWatcherCleanup(() => controller.abort())

  // can be called anywhere, not just at the start of the callback
  if (someCondition) {
    const anotherResource = createResource()
    onWatcherCleanup(() => anotherResource.dispose())
  }

  await fetchData(value, controller.signal)
})
</script>
```

### Deferred Teleport (3.5+)

```vue
<!-- ❌ The Teleport target must exist at mount time -->
<template>
  <Teleport to="#modal-container">
    <!-- errors if #modal-container doesn't exist -->
  </Teleport>
</template>

<!-- ✅ The defer attribute delays mounting -->
<template>
  <Teleport to="#modal-container" defer>
    <!-- waits for the target element to exist before mounting -->
    <Modal />
  </Teleport>
</template>
```

---

## Watchers

### watch vs watchEffect

```vue
<script setup lang="ts">
// ✅ watch: explicitly specify dependencies, runs lazily
watch(
  () => props.userId,
  async (userId) => {
    user.value = await fetchUser(userId)
  }
)

// ✅ watchEffect: collects dependencies automatically, runs immediately
watchEffect(async () => {
  // automatically tracks props.userId
  user.value = await fetchUser(props.userId)
})

// 💡 Choosing guide:
// - Need the old value? Use watch
// - Need lazy execution? Use watch
// - Complex dependencies? Use watchEffect
</script>
```

### watch cleanup function

```vue
<!-- ❌ watch missing a cleanup function, possible memory leak -->
<script setup lang="ts">
watch(searchQuery, async (query) => {
  const controller = new AbortController()
  const data = await fetch(`/api/search?q=${query}`, {
    signal: controller.signal
  })
  results.value = await data.json()
  // if query changes quickly, old requests aren't cancelled!
})
</script>

<!-- ✅ Use onCleanup to clean up side effects -->
<script setup lang="ts">
watch(searchQuery, async (query, _, onCleanup) => {
  const controller = new AbortController()
  onCleanup(() => controller.abort())  // cancel the old request

  try {
    const data = await fetch(`/api/search?q=${query}`, {
      signal: controller.signal
    })
    results.value = await data.json()
  } catch (e) {
    if (e.name !== 'AbortError') throw e
  }
})
</script>
```

### watch options

```vue
<script setup lang="ts">
// ✅ immediate: run once right away
watch(
  userId,
  async (id) => {
    user.value = await fetchUser(id)
  },
  { immediate: true }
)

// ✅ deep: deep watching (expensive, use with care)
watch(
  state,
  (newState) => {
    console.log('State changed deeply')
  },
  { deep: true }
)

// ✅ flush: 'post': run after the DOM updates
watch(
  source,
  () => {
    // can safely access the updated DOM
    // nextTick no longer needed
  },
  { flush: 'post' }
)

// ✅ once: true (Vue 3.4+): run only once
watch(
  source,
  (value) => {
    console.log('runs only once:', value)
  },
  { once: true }
)
</script>
```

### Watching multiple sources

```vue
<script setup lang="ts">
// ✅ Watch multiple refs
watch(
  [firstName, lastName],
  ([newFirst, newLast], [oldFirst, oldLast]) => {
    console.log(`Name changed from ${oldFirst} ${oldLast} to ${newFirst} ${newLast}`)
  }
)

// ✅ Watch specific properties of a reactive object
watch(
  () => [state.count, state.name],
  ([count, name]) => {
    console.log(`count: ${count}, name: ${name}`)
  }
)
</script>
```

---

## Template Best Practices

### The key in v-for

```vue
<!-- ❌ Using index as the key in v-for -->
<template>
  <li v-for="(item, index) in items" :key="index">
    {{ item.name }}
  </li>
</template>

<!-- ✅ Use a unique identifier as the key -->
<template>
  <li v-for="item in items" :key="item.id">
    {{ item.name }}
  </li>
</template>

<!-- ✅ Composite key (when there's no unique ID) -->
<template>
  <li v-for="(item, index) in items" :key="`${item.name}-${item.type}-${index}`">
    {{ item.name }}
  </li>
</template>
```

### v-if and v-for precedence

```vue
<!-- ❌ Using v-if and v-for together -->
<template>
  <li v-for="user in users" v-if="user.active" :key="user.id">
    {{ user.name }}
  </li>
</template>

<!-- ✅ Filter with a computed -->
<script setup lang="ts">
const activeUsers = computed(() =>
  users.value.filter(user => user.active)
)
</script>
<template>
  <li v-for="user in activeUsers" :key="user.id">
    {{ user.name }}
  </li>
</template>

<!-- ✅ Or wrap with a template -->
<template>
  <template v-for="user in users" :key="user.id">
    <li v-if="user.active">
      {{ user.name }}
    </li>
  </template>
</template>
```

### Event handling

```vue
<!-- ❌ Complex inline logic -->
<template>
  <button @click="items = items.filter(i => i.id !== item.id); count--">
    Delete
  </button>
</template>

<!-- ✅ Use a method -->
<script setup lang="ts">
const deleteItem = (id: number) => {
  items.value = items.value.filter(i => i.id !== id)
  count.value--
}
</script>
<template>
  <button @click="deleteItem(item.id)">Delete</button>
</template>

<!-- ✅ Event modifiers -->
<template>
  <!-- prevent default behavior -->
  <form @submit.prevent="handleSubmit">...</form>

  <!-- stop propagation -->
  <button @click.stop="handleClick">...</button>

  <!-- run only once -->
  <button @click.once="handleOnce">...</button>

  <!-- keyboard modifiers -->
  <input @keyup.enter="submit" @keyup.esc="cancel" />
</template>
```

---

## Composables

### Composable design principles

```typescript
// ✅ A good composable design
export function useCounter(initialValue = 0) {
  const count = ref(initialValue)

  const increment = () => count.value++
  const decrement = () => count.value--
  const reset = () => count.value = initialValue

  // return reactive references and methods
  return {
    count: readonly(count),  // read-only to prevent external mutation
    increment,
    decrement,
    reset
  }
}

// ❌ Don't return .value
export function useBadCounter() {
  const count = ref(0)
  return {
    count: count.value  // ❌ loses reactivity!
  }
}
```

### Passing props to a composable

```vue
<!-- ❌ Passing props to a composable loses reactivity -->
<script setup lang="ts">
const props = defineProps<{ userId: string }>()
const { user } = useUser(props.userId)  // loses reactivity!
</script>

<!-- ✅ Use toRef or computed to keep reactivity -->
<script setup lang="ts">
const props = defineProps<{ userId: string }>()
const userIdRef = toRef(props, 'userId')
const { user } = useUser(userIdRef)  // keeps reactivity
// or use computed
const { user } = useUser(computed(() => props.userId))

// ✅ Vue 3.5+: destructure and use directly
const { userId } = defineProps<{ userId: string }>()
const { user } = useUser(() => userId)  // getter function
</script>
```

### Async composable

```typescript
// ✅ Async composable pattern
export function useFetch<T>(url: MaybeRefOrGetter<string>) {
  const data = ref<T | null>(null)
  const error = ref<Error | null>(null)
  const loading = ref(false)

  const execute = async () => {
    loading.value = true
    error.value = null

    try {
      const response = await fetch(toValue(url))
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`)
      }
      data.value = await response.json()
    } catch (e) {
      error.value = e as Error
    } finally {
      loading.value = false
    }
  }

  // refetch automatically when the URL is reactive
  watchEffect(() => {
    toValue(url)  // track the dependency
    execute()
  })

  return {
    data: readonly(data),
    error: readonly(error),
    loading: readonly(loading),
    refetch: execute
  }
}

// Usage
const { data, loading, error, refetch } = useFetch<User[]>('/api/users')
```

### Lifecycle and cleanup

```typescript
// ✅ Handle lifecycle correctly in a composable
export function useEventListener(
  target: MaybeRefOrGetter<EventTarget>,
  event: string,
  handler: EventListener
) {
  // add after the component mounts
  onMounted(() => {
    toValue(target).addEventListener(event, handler)
  })

  // remove when the component unmounts
  onUnmounted(() => {
    toValue(target).removeEventListener(event, handler)
  })
}

// ✅ Use effectScope to manage side effects
export function useFeature() {
  const scope = effectScope()

  scope.run(() => {
    // all reactive effects live inside this scope
    const state = ref(0)
    watch(state, () => { /* ... */ })
    watchEffect(() => { /* ... */ })
  })

  // clean up all effects
  onUnmounted(() => scope.stop())

  return { /* ... */ }
}
```

---

## Performance Optimization

### v-memo

```vue
<!-- ✅ v-memo: cache a subtree to avoid re-rendering -->
<template>
  <div v-for="item in list" :key="item.id" v-memo="[item.id === selected]">
    <!-- only re-renders when item.id === selected changes -->
    <ExpensiveComponent :item="item" :selected="item.id === selected" />
  </div>
</template>

<!-- ✅ Use it with v-for -->
<template>
  <div
    v-for="item in list"
    :key="item.id"
    v-memo="[item.name, item.status]"
  >
    <!-- only re-renders when name or status changes -->
  </div>
</template>
```

### defineAsyncComponent

```vue
<script setup lang="ts">
import { defineAsyncComponent } from 'vue'

// ✅ Lazy-load a component
const HeavyChart = defineAsyncComponent(() =>
  import('./components/HeavyChart.vue')
)

// ✅ With loading and error states
const AsyncModal = defineAsyncComponent({
  loader: () => import('./components/Modal.vue'),
  loadingComponent: LoadingSpinner,
  errorComponent: ErrorDisplay,
  delay: 200,  // delay showing loading (avoid flicker)
  timeout: 3000  // timeout duration
})
</script>
```

### KeepAlive

```vue
<template>
  <!-- ✅ Cache a dynamic component -->
  <KeepAlive>
    <component :is="currentTab" />
  </KeepAlive>

  <!-- ✅ Specify which components to cache -->
  <KeepAlive include="TabA,TabB">
    <component :is="currentTab" />
  </KeepAlive>

  <!-- ✅ Limit the cache size -->
  <KeepAlive :max="10">
    <component :is="currentTab" />
  </KeepAlive>
</template>

<script setup lang="ts">
// KeepAlive component lifecycle hooks
onActivated(() => {
  // when the component is activated (restored from cache)
  refreshData()
})

onDeactivated(() => {
  // when the component is deactivated (entering the cache)
  pauseTimers()
})
</script>
```

### Virtual list

```vue
<!-- ✅ Use virtual scrolling for large lists -->
<script setup lang="ts">
import { useVirtualList } from '@vueuse/core'

const { list, containerProps, wrapperProps } = useVirtualList(
  items,
  { itemHeight: 50 }
)
</script>
<template>
  <div v-bind="containerProps" style="height: 400px; overflow: auto">
    <div v-bind="wrapperProps">
      <div v-for="item in list" :key="item.data.id" style="height: 50px">
        {{ item.data.name }}
      </div>
    </div>
  </div>
</template>
```

---

## Review Checklist

### Reactivity system
- [ ] ref for primitives, reactive for objects (or ref everywhere)
- [ ] No destructuring of reactive objects (or toRefs is used)
- [ ] Reactivity preserved when passing props to a composable
- [ ] shallowRef/shallowReactive used to optimize large objects
- [ ] No side effects inside computed

### Props & Emits
- [ ] defineProps uses TypeScript type declarations
- [ ] Complex defaults use withDefaults + a factory function
- [ ] defineEmits has complete type definitions
- [ ] No direct mutation of props
- [ ] Consider defineModel to simplify v-model (Vue 3.4+)

### Vue 3.5 features (where applicable)
- [ ] Use Reactive Props Destructure to simplify prop access
- [ ] Use useTemplateRef instead of the ref attribute
- [ ] Forms use useId to generate SSR-safe IDs
- [ ] Use onWatcherCleanup for complex cleanup logic

### Watchers
- [ ] watch/watchEffect have appropriate cleanup functions
- [ ] Async watches handle race conditions
- [ ] flush: 'post' for watchers that manipulate the DOM
- [ ] Avoid overusing watchers (prefer computed)
- [ ] Consider once: true for one-time watching

### Templates
- [ ] v-for uses a unique and stable key
- [ ] v-if and v-for are not on the same element
- [ ] Event handling uses methods rather than complex inline logic
- [ ] Large lists use virtual scrolling

### Composables
- [ ] Related logic extracted into composables
- [ ] Composables return reactive references (not .value)
- [ ] Pure functions aren't wrapped into a composable
- [ ] Side effects cleaned up when the component unmounts
- [ ] Use effectScope to manage complex side effects

### Performance
- [ ] Large components split into smaller ones
- [ ] Use defineAsyncComponent for lazy loading
- [ ] Avoid unnecessary reactive conversions
- [ ] v-memo for expensive list rendering
- [ ] KeepAlive to cache dynamic components
```
