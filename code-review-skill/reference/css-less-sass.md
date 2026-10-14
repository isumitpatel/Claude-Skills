# CSS / Less / Sass Review Guide

A code review guide for CSS and preprocessors, covering performance, maintainability, responsive design, and browser compatibility.

## CSS Variables vs Hard-coding

### When to use variables

```css
/* ❌ Hard-coded - hard to maintain */
.button {
  background: #3b82f6;
  border-radius: 8px;
}
.card {
  border: 1px solid #3b82f6;
  border-radius: 8px;
}

/* ✅ Use CSS variables */
:root {
  --color-primary: #3b82f6;
  --radius-md: 8px;
}
.button {
  background: var(--color-primary);
  border-radius: var(--radius-md);
}
.card {
  border: 1px solid var(--color-primary);
  border-radius: var(--radius-md);
}
```

### Variable naming conventions

```css
/* Recommended variable categories */
:root {
  /* Colors */
  --color-primary: #3b82f6;
  --color-primary-hover: #2563eb;
  --color-text: #1f2937;
  --color-text-muted: #6b7280;
  --color-bg: #ffffff;
  --color-border: #e5e7eb;

  /* Spacing */
  --spacing-xs: 4px;
  --spacing-sm: 8px;
  --spacing-md: 16px;
  --spacing-lg: 24px;
  --spacing-xl: 32px;

  /* Typography */
  --font-size-sm: 14px;
  --font-size-base: 16px;
  --font-size-lg: 18px;
  --font-weight-normal: 400;
  --font-weight-bold: 700;

  /* Border radius */
  --radius-sm: 4px;
  --radius-md: 8px;
  --radius-lg: 12px;
  --radius-full: 9999px;

  /* Shadows */
  --shadow-sm: 0 1px 2px rgba(0, 0, 0, 0.05);
  --shadow-md: 0 4px 6px rgba(0, 0, 0, 0.1);

  /* Transitions */
  --transition-fast: 150ms ease;
  --transition-normal: 300ms ease;
}
```

### Variable-scope advice

```css
/* ✅ Component-level variables - reduce global pollution */
.card {
  --card-padding: var(--spacing-md);
  --card-radius: var(--radius-md);

  padding: var(--card-padding);
  border-radius: var(--card-radius);
}

/* ⚠️ Avoid frequently mutating variables via JS - hurts performance */
```

### Review checklist

- [ ] Are color values using variables?
- [ ] Does spacing come from the design system?
- [ ] Are repeated values extracted into variables?
- [ ] Are variable names semantic?

---

## !important Conventions

### When it's acceptable

```css
/* ✅ Utility classes - explicitly need to override */
.hidden { display: none !important; }
.sr-only { position: absolute !important; }

/* ✅ Overriding a third-party library's styles (when you can't modify the source) */
.third-party-modal {
  z-index: 9999 !important;
}

/* ✅ Print styles */
@media print {
  .no-print { display: none !important; }
}
```

### When it's forbidden

```css
/* ❌ Solving a specificity problem - refactor the selector instead */
.button {
  background: blue !important;  /* why is !important needed? */
}

/* ❌ Overriding your own styles */
.card { padding: 20px; }
.card { padding: 30px !important; }  /* just modify the original rule */

/* ❌ Inside component styles */
.my-component .title {
  font-size: 24px !important;  /* breaks component encapsulation */
}
```

### Alternatives

```css
/* Problem: need to override .btn's styles */

/* ❌ Using !important */
.my-btn {
  background: red !important;
}

/* ✅ Increase specificity */
button.my-btn {
  background: red;
}

/* ✅ Use a more specific selector */
.container .my-btn {
  background: red;
}

/* ✅ Use :where() to lower the specificity of the style being overridden */
:where(.btn) {
  background: blue;  /* specificity is 0 */
}
.my-btn {
  background: red;   /* can override normally */
}
```

### Review comments

```markdown
🔴 [blocking] "Found 15 uses of !important — please justify each one"
🟡 [important] "This !important can be solved by adjusting selector specificity"
💡 [suggestion] "Consider using CSS Layers (@layer) to manage style precedence"
```

---

## Performance Considerations

### 🔴 High-risk performance issues

#### 1. The `transition: all` problem

```css
/* ❌ A performance killer - the browser checks every animatable property */
.button {
  transition: all 0.3s ease;
}

/* ✅ Specify the properties explicitly */
.button {
  transition: background-color 0.3s ease, transform 0.3s ease;
}

/* ✅ Use a variable for multiple properties */
.button {
  --transition-duration: 0.3s;
  transition:
    background-color var(--transition-duration) ease,
    box-shadow var(--transition-duration) ease,
    transform var(--transition-duration) ease;
}
```

#### 2. Animating box-shadow

```css
/* ❌ Triggers a repaint every frame - severe performance impact */
.card {
  box-shadow: 0 2px 4px rgba(0,0,0,0.1);
  transition: box-shadow 0.3s ease;
}
.card:hover {
  box-shadow: 0 8px 16px rgba(0,0,0,0.2);
}

/* ✅ Use a pseudo-element + opacity */
.card {
  position: relative;
}
.card::after {
  content: '';
  position: absolute;
  inset: 0;
  box-shadow: 0 8px 16px rgba(0,0,0,0.2);
  opacity: 0;
  transition: opacity 0.3s ease;
  pointer-events: none;
  border-radius: inherit;
}
.card:hover::after {
  opacity: 1;
}
```

#### 3. Properties that trigger layout (reflow)

```css
/* ❌ Animating these properties triggers a layout recalculation */
.bad-animation {
  transition: width 0.3s, height 0.3s, top 0.3s, left 0.3s, margin 0.3s;
}

/* ✅ Only animate transform and opacity (compositing only) */
.good-animation {
  transition: transform 0.3s, opacity 0.3s;
}

/* Use translate for movement instead of top/left */
.move {
  transform: translateX(100px);  /* ✅ */
  /* left: 100px; */             /* ❌ */
}

/* Use scale for sizing instead of width/height */
.grow {
  transform: scale(1.1);  /* ✅ */
  /* width: 110%; */      /* ❌ */
}
```

### 🟡 Medium performance issues

#### Complex selectors

```css
/* ❌ Excessive nesting - slow selector matching */
.page .container .content .article .section .paragraph span {
  color: red;
}

/* ✅ Flatten it */
.article-text {
  color: red;
}

/* ❌ Wildcard selectors */
* { box-sizing: border-box; }           /* affects all elements */
[class*="icon-"] { display: inline; }   /* attribute selectors are slower */

/* ✅ Limit the scope */
.icon-box * { box-sizing: border-box; }
```

#### Lots of shadows and filters

```css
/* ⚠️ Complex shadows hurt rendering performance */
.heavy-shadow {
  box-shadow:
    0 1px 2px rgba(0,0,0,0.1),
    0 2px 4px rgba(0,0,0,0.1),
    0 4px 8px rgba(0,0,0,0.1),
    0 8px 16px rgba(0,0,0,0.1),
    0 16px 32px rgba(0,0,0,0.1);  /* 5 shadow layers */
}

/* ⚠️ Filters consume GPU */
.blur-heavy {
  filter: blur(20px) brightness(1.2) contrast(1.1);
  backdrop-filter: blur(10px);  /* even more expensive */
}
```

### Performance optimization tips

```css
/* Use will-change to hint to the browser (use sparingly) */
.animated-element {
  will-change: transform, opacity;
}

/* Remove will-change once the animation is done */
.animated-element.idle {
  will-change: auto;
}

/* Use contain to limit the repaint scope */
.card {
  contain: layout paint;  /* tells the browser internal changes don't affect the outside */
}
```

### Review checklist

- [ ] Is `transition: all` used?
- [ ] Are width/height/top/left animated?
- [ ] Is box-shadow animated?
- [ ] Is selector nesting deeper than 3 levels?
- [ ] Is there unnecessary `will-change`?

---

## Responsive Design Checkpoints

### Mobile-first principle

```css
/* ✅ Mobile First - base styles target mobile */
.container {
  padding: 16px;
  display: flex;
  flex-direction: column;
}

/* Progressive enhancement */
@media (min-width: 768px) {
  .container {
    padding: 24px;
    flex-direction: row;
  }
}

@media (min-width: 1024px) {
  .container {
    padding: 32px;
    max-width: 1200px;
    margin: 0 auto;
  }
}

/* ❌ Desktop First - requires overriding more styles */
.container {
  max-width: 1200px;
  padding: 32px;
  flex-direction: row;
}

@media (max-width: 1023px) {
  .container {
    padding: 24px;
  }
}

@media (max-width: 767px) {
  .container {
    padding: 16px;
    flex-direction: column;
    max-width: none;
  }
}
```

### Breakpoint suggestions

```css
/* Recommended breakpoints (based on content, not devices) */
:root {
  --breakpoint-sm: 640px;   /* large phones */
  --breakpoint-md: 768px;   /* tablet portrait */
  --breakpoint-lg: 1024px;  /* tablet landscape / small laptop */
  --breakpoint-xl: 1280px;  /* desktop */
  --breakpoint-2xl: 1536px; /* large desktop */
}

/* Usage examples */
@media (min-width: 768px) { /* md */ }
@media (min-width: 1024px) { /* lg */ }
```

### Responsive review checklist

- [ ] Is Mobile First used?
- [ ] Are breakpoints based on content break points rather than devices?
- [ ] Are overlapping breakpoints avoided?
- [ ] Does text use relative units (rem/em)?
- [ ] Are touch targets large enough (≥44px)?
- [ ] Is orientation switching (portrait/landscape) tested?

### Common issues

```css
/* ❌ Fixed width */
.container {
  width: 1200px;
}

/* ✅ Max width + flexibility */
.container {
  width: 100%;
  max-width: 1200px;
  padding-inline: 16px;
}

/* ❌ A fixed-height text container */
.text-box {
  height: 100px;  /* text may overflow */
}

/* ✅ Minimum height */
.text-box {
  min-height: 100px;
}

/* ❌ Small touch target */
.small-button {
  padding: 4px 8px;  /* too small, hard to tap */
}

/* ✅ Sufficient touch area */
.touch-button {
  min-height: 44px;
  min-width: 44px;
  padding: 12px 16px;
}
```

---

## Browser Compatibility

### Features to check

| Feature | Compatibility | Recommendation |
|------|--------|------|
| CSS Grid | Modern browsers ✅ | IE needs Autoprefixer + testing |
| Flexbox | Widely supported ✅ | Older versions need prefixes |
| CSS Variables | Modern browsers ✅ | IE doesn't support; needs a fallback |
| `gap` (flexbox) | Newer ⚠️ | Safari 14.1+ |
| `:has()` | Newer ⚠️ | Firefox 121+ |
| `container queries` | Newer ⚠️ | Browsers after 2023 |
| `@layer` | Newer ⚠️ | Check your target browsers |

### Fallback strategies

```css
/* CSS variable fallback */
.button {
  background: #3b82f6;              /* fallback value */
  background: var(--color-primary); /* modern browsers */
}

/* Flexbox gap fallback */
.flex-container {
  display: flex;
  gap: 16px;
}
/* fallback for older browsers */
.flex-container > * + * {
  margin-left: 16px;
}

/* Grid fallback */
.grid {
  display: flex;
  flex-wrap: wrap;
}
@supports (display: grid) {
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
  }
}
```

### Autoprefixer configuration

```javascript
// postcss.config.js
module.exports = {
  plugins: [
    require('autoprefixer')({
      // based on the browserslist config
      grid: 'autoplace',  // enable Grid prefixes (IE support)
      flexbox: 'no-2009', // only modern flexbox syntax
    }),
  ],
};

// package.json
{
  "browserslist": [
    "> 1%",
    "last 2 versions",
    "not dead",
    "not ie 11"  // per project needs
  ]
}
```

### Review checklist

- [ ] Was [Can I Use](https://caniuse.com) checked?
- [ ] Do new features have a fallback plan?
- [ ] Is Autoprefixer configured?
- [ ] Does browserslist match project requirements?
- [ ] Is it tested in the target browsers?

---

## Less / Sass-specific Issues

### Nesting depth

```scss
/* ❌ Excessive nesting - the compiled selector is too long */
.page {
  .container {
    .content {
      .article {
        .title {
          color: red;  // compiles to .page .container .content .article .title
        }
      }
    }
  }
}

/* ✅ At most 3 levels */
.article {
  &__title {
    color: red;
  }

  &__content {
    p { margin-bottom: 1em; }
  }
}
```

### Mixin vs Extend vs variable

```scss
@use 'sass:color';

/* Variable - for a single value */
$primary-color: #3b82f6;

/* Mixin - for a configurable block of code */
@mixin button-variant($bg, $text) {
  background: $bg;
  color: $text;
  &:hover {
    // Dart Sass deprecated the global darken()/lighten(); use the color module
    background: color.adjust($bg, $lightness: -10%);
    // color.scale($bg, $lightness: -10%) adjusts proportionally for a more natural transition
  }
}

/* Extend - for sharing identical styles (use with care) */
%visually-hidden {
  position: absolute;
  width: 1px;
  height: 1px;
  overflow: hidden;
  clip-path: inset(50%);  /* clip: rect() is deprecated; use clip-path */
  white-space: nowrap;    /* avoid content collapsing into a column and stretching the layout */
}

.sr-only {
  @extend %visually-hidden;
}

/* ⚠️ Problems with @extend */
// can produce unexpected selector combinations
// cannot be used inside @media
// prefer mixin
```

### Review checklist

- [ ] Is nesting deeper than 3 levels?
- [ ] Is @extend overused?
- [ ] Are mixins overly complex?
- [ ] Is the compiled CSS size reasonable?

---

## Quick Review Checklist

### 🔴 Must fix

```markdown
□ transition: all
□ Animating width/height/top/left/margin
□ Lots of !important
□ Hard-coded color/spacing repeated >3 times
□ Selector nesting >4 levels
```

### 🟡 Should fix

```markdown
□ Missing responsive handling
□ Using Desktop First
□ Complex box-shadow being animated
□ Missing browser-compatibility fallbacks
□ CSS variable scope too broad
```

### 🟢 Optimization suggestions

```markdown
□ Could use CSS Grid to simplify the layout
□ Could use CSS variables to extract repeated values
□ Could use @layer to manage precedence
□ Could add contain to optimize performance
```

---

## Recommended Tools

| Tool | Purpose |
|------|------|
| [Stylelint](https://stylelint.io/) | CSS linting |
| [PurgeCSS](https://purgecss.com/) | Remove unused CSS |
| [Autoprefixer](https://autoprefixer.github.io/) | Add prefixes automatically |
| [CSS Stats](https://cssstats.com/) | Analyze CSS statistics |
| [Can I Use](https://caniuse.com/) | Browser-compatibility lookup |

---

## References

- [CSS Performance Optimization - MDN](https://developer.mozilla.org/en-US/docs/Learn_web_development/Extensions/Performance/CSS)
- [What a CSS Code Review Might Look Like - CSS-Tricks](https://css-tricks.com/what-a-css-code-review-might-look-like/)
- [How to Animate Box-Shadow - Tobias Ahlin](https://tobiasahlin.com/blog/how-to-animate-box-shadow/)
- [Media Query Fundamentals - MDN](https://developer.mozilla.org/en-US/docs/Learn_web_development/Core/CSS_layout/Media_queries)
- [Autoprefixer - GitHub](https://github.com/postcss/autoprefixer)
```
