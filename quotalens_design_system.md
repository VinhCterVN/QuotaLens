---
name: "QuotaLens"
description: "Anthropic Claude-inspired warm minimalist design system for unified AI subscription and agent quota monitoring."
---

# QuotaLens Design System

## Overview

QuotaLens is a precision AI resource and subscription quota monitoring platform built for developers, AI power users, and engineering teams. The visual language pairs **Modern Minimalism** with **Material Design 3 Expressive** tonal hierarchy and **Bento Grid** clarity.

Rather than cold neon-on-black dashboards or generic SaaS templates, QuotaLens uses warm archival paper surfaces (`#FAF9F5`) in Light Mode and deep charcoal-espresso surfaces (`#141413`) in Dark Mode, anchored by an Anthropic Claude-inspired terracotta orange (`#D97757`) and warm coral accent (`#E89578`). Information density is high yet calm: tabular monospace numerals, crisp hairline borders, thin segmented progress meters, and restrained semantic color signals keep critical quota alerts obvious without turning the entire interface into an alarm.

---

## Colors

The color system preserves exact brand and surface tokens while deriving WCAG AA-compliant interactive and semantic pairs from the terracotta seed (`#D97757`).

- **Brand & Accent:** `terracotta` (`#D97757`) and `warm-accent` (`#E89578`) anchor active states, primary indicators, and brand identity. For accessible text and filled buttons on Light surfaces, `primary` steps to `#99462A` with `#FFFFFF` text; on Dark surfaces, `primary` steps to `#FFB59E` with `#5C1902` text, while `primary-container` holds `#D97757` verbatim.
- **Surfaces & Depth:** Light Mode steps from `#FAF9F5` canvas background to `#FFFFFF` cards and `#F3F1EA` secondary containers. Dark Mode steps from `#141413` canvas background to `#1E1E1C` primary cards and `#262624` elevated surfaces—never pure `#000000`.
- **Semantic Status:** Status is always communicated through a combination of icon, text label, and color—never color alone.
  - **Healthy (`healthy`):** Muted forest green for ample remaining quota (>50%).
  - **Moderate (`moderate`):** Warm amber for approaching limits (20%–50%).
  - **Critical (`critical`):** Soft crimson red for exhausted or near-exhausted quotas (<20%).
  - **Reset (`reset`):** Calm slate blue for reset countdowns and schedule markers.
  - **Stale (`stale`):** Neutral warm gray for unavailable, cached, or disconnected provider data.

```yaml
colors:
  terracotta: "#D97757"
  warm-accent: "#E89578"
  light:
    primary: "#99462A"
    on-primary: "#FFFFFF"
    primary-container: "#D97757"
    on-primary-container: "#20201E"
    secondary: "#805345"
    on-secondary: "#FFFFFF"
    secondary-container: "#F6E7E1"
    on-secondary-container: "#5C362A"
    tertiary: "#006B5F"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#D3F0EC"
    on-tertiary-container: "#003731"
    background: "#FAF9F5"
    on-background: "#20201E"
    surface: "#FFFFFF"
    on-surface: "#20201E"
    surface-container-low: "#F6F4EE"
    surface-container: "#F1EFE8"
    surface-container-high: "#E9E6DD"
    surface-variant: "#EDEAE0"
    on-surface-variant: "#575651"
    outline: "#85837C"
    outline-variant: "#E2DFD5"
    healthy: "#1F6E4E"
    on-healthy: "#FFFFFF"
    healthy-container: "#E3F3EC"
    on-healthy-container: "#0F3D2A"
    moderate: "#8A5200"
    on-moderate: "#FFFFFF"
    moderate-container: "#FBF0DC"
    on-moderate-container: "#4A2B00"
    critical: "#AA3436"
    on-critical: "#FFFFFF"
    critical-container: "#FCE8E8"
    on-critical-container: "#5C1517"
    reset: "#1D619D"
    on-reset: "#FFFFFF"
    reset-container: "#E5EFF8"
    on-reset-container: "#0D3559"
    stale: "#5E5F5A"
    on-stale: "#FFFFFF"
    stale-container: "#ECECE8"
    on-stale-container: "#30312D"
  dark:
    primary: "#FFB59E"
    on-primary: "#5C1902"
    primary-container: "#D97757"
    on-primary-container: "#141413"
    secondary: "#E89578"
    on-secondary: "#4B271B"
    secondary-container: "#3A2822"
    on-secondary-container: "#F4B9A7"
    tertiary: "#5EDAC7"
    on-tertiary: "#003731"
    tertiary-container: "#183632"
    on-tertiary-container: "#A3EDE1"
    background: "#141413"
    on-background: "#F5F3EE"
    surface: "#1E1E1C"
    on-surface: "#F5F3EE"
    surface-container-low: "#1A1A18"
    surface-container: "#262624"
    surface-container-high: "#30302D"
    surface-variant: "#2E2E2B"
    on-surface-variant: "#B5B3AC"
    outline: "#7E7D77"
    outline-variant: "#32322F"
    healthy: "#6FDBA8"
    on-healthy: "#003824"
    healthy-container: "#163326"
    on-healthy-container: "#A4F3CA"
    moderate: "#FFB86B"
    on-moderate: "#492900"
    moderate-container: "#382714"
    on-moderate-container: "#FFDCBC"
    critical: "#FFB3AF"
    on-critical: "#68000E"
    critical-container: "#3B1C1D"
    on-critical-container: "#FFDAD7"
    reset: "#9ECAFF"
    on-reset: "#003258"
    reset-container: "#1A2E42"
    on-reset-container: "#D1E4FF"
    stale: "#ACABA6"
    on-stale: "#1B1C18"
    stale-container: "#2B2B28"
    on-stale-container: "#E4E2DC"
```

---

## Typography

QuotaLens pairs three specialized Google Fonts to separate editorial clarity, interface legibility, and technical precision:

- **Display & Headings (`Manrope`):** Clean geometric proportions with subtle warmth. Weights are restrained (500–600) to avoid heavy, oversized headings. Page titles are the exception: 800 by default, or 600–800 in Settings.
- **Body & Interface Labels (`Inter`):** High x-height and crisp legibility for dense provider cards, filter chips, and navigation labels.
- **Numerals & Technical Data (`JetBrains Mono`):** Used for all percentages, countdown timers, token counts, timestamps, and quota ratios, always paired with `tabular-nums` so live updates never jitter.

```yaml
typography:
  display-lg:
    fontFamily: "Manrope"
    fontSize: 36px
    fontWeight: 600
    lineHeight: 44px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Manrope"
    fontSize: 28px
    fontWeight: 600
    lineHeight: 34px
    letterSpacing: -0.4px
  headline-lg:
    fontFamily: "Manrope"
    fontSize: 24px
    fontWeight: 600
    lineHeight: 30px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Manrope"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.15px
  title-md:
    fontFamily: "Inter"
    fontSize: 15px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0px
  body-md:
    fontFamily: "Inter"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  body-sm:
    fontFamily: "Inter"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0.1px
  label-lg:
    fontFamily: "Inter"
    fontWeight: 500
    fontSize: 13px
    lineHeight: 18px
    letterSpacing: 0.1px
  label-sm:
    fontFamily: "Inter"
    fontWeight: 500
    fontSize: 12px
    lineHeight: 14px
    letterSpacing: 0.2px
  mono-lg:
    fontFamily: "JetBrains Mono"
    fontSize: 26px
    fontWeight: 600
    lineHeight: 32px
    letterSpacing: -0.5px
  mono-md:
    fontFamily: "JetBrains Mono"
    fontSize: 15px
    fontWeight: 500
    lineHeight: 20px
    letterSpacing: -0.2px
  mono-sm:
    fontFamily: "JetBrains Mono"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0px
```

---

## Layout & Spacing

QuotaLens uses a strict **8-point spacing system** (with a `4px` half-step for tight inline icon/label pairs) on a fluid mobile-first grid (`390px` reference width).

- **Page Margins & Safe Areas:** `16px` horizontal page padding with `env(safe-area-inset-top)` and `env(safe-area-inset-bottom)` clearance above the persistent 4-tab bottom navigation bar (`68px` height + safe area).
- **Bento Grid Rhythm:** Dashboard cards sit in a 2-column CSS Grid (`gap: 12px`) where primary hero summaries and critical provider cards span 2 columns (`col-span-2`), while compact status tiles and secondary providers span 1 column (`col-span-1`).
- **Touch Targets:** Every interactive control—filter chips, provider expanders, refresh buttons, and bottom nav items—maintains a minimum `48px` (`48dp`) interactive hit area.
- **Density Modes:** Supports **Comfortable** (`16px` card padding, `12px` grid gap) as the default and **Compact** (`12px` card padding, `8px` grid gap) for power users monitoring 6+ providers simultaneously.

```yaml
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  2xl: 32px
  section: 24px
  page-margin: 16px
```

---

## Elevation & Depth

Hierarchy is established through **tonal surface stepping** and **low-contrast hairline borders** (`1px solid outline-variant`) rather than heavy drop shadows or glassmorphism.

- **Light Mode:** Cards sit at `#FFFFFF` on the `#FAF9F5` canvas with a crisp `1px` `light-outline-variant` border and an ultra-subtle ambient shadow (`0 1px 2px rgba(32, 32, 30, 0.04)`).
- **Dark Mode:** Cards sit at `#1E1E1C` on `#141413` with `#262624` for elevated sheets, nested metric wells, and active navigation pills, bordered by `1px` `dark-outline-variant` (`#32322F`).
- **No Glassmorphism:** Avoid `backdrop-blur` on cards and sticky bars; use solid or 96% opaque surface tokens for crisp legibility over scrolling charts.

---

## Shapes

QuotaLens uses refined, tactile corner radii that balance Material 3 Expressive warmth with technical precision. Cards use `16px`–`24px` radii, nested wells step down to `12px` (`outer - padding`), and chips/progress tracks use `9999px` pill geometry.

```yaml
rounded:
  sm: 8px
  DEFAULT: 12px
  md: 16px
  lg: 20px
  xl: 24px
  full: 9999px
```

---

## Motion & Micro-interaction

Motion is crisp, purposeful, and honors `prefers-reduced-motion`. Interactive state changes complete in `120ms`, progress bar fills and accordion expansions decelerate smoothly over `240ms`, and bottom sheets enter over `280ms`. Pages slide a full screen width over `280ms`, pushing the previous page out; pages never fade. No decorative looping animations or pulsing status dots.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  progress-fill:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-enter:
    duration: 280ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
```

---

## Voice & Content Strategy

- **Tone:** Technical, direct, calm, and transparent. Never alarmist, never marketing-heavy.
- **Capitalization:** Sentence case for all headings, card titles, buttons, and navigation labels (`Remaining quota`, `Sync now`, `Reset in 3h 14m`).
- **Numbers & Units:** Always use `tabular-nums` in `JetBrains Mono`. Show explicit units (`%`, `reqs`, `tokens`, `h m`). Never aggregate incompatible provider quotas into a fake combined percentage; display per-provider or per-bucket metrics clearly.
- **Sample Data & Stale States:** Clearly label demonstration values as `Sample Data` in the header or footer subtitle, and represent missing or disconnected data with explicit `Stale` or `Unavailable` indicators rather than `0%`.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Chip** → `@components/chip.html` — `chip-action`, `chip-input`, `chip-with-icon`
- **Tabs** → `@components/tabs.html` — `tabs-horizontal`, `tabs-with-icon`
