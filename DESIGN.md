---
name: NotchPulse
description: Native macOS Dynamic Notch HUD design system for multi-agent AI companionship — engineered for physical MacBook Pro camera-bezel continuity, zero-duplication glanceability, calm resting states, and tactile 8-bit audiovisual feedback.
colors:
  bezel-black: "#000000"
  obsidian-canvas: "#0C0D10"
  surface-row: "#15171C"
  surface-row-hover: "#1C1F26"
  surface-inset: "#07080A"
  surface-amber-tint: "#2C220F"
  border-hairline: "#1B1E24"
  border-elevated: "#292D36"
  ink-primary: "#F5F7FA"
  ink-secondary: "#B8C0CC"
  ink-muted: "#727A88"
  state-running: "#5CA8FF"
  state-running-spark: "#9EE0FF"
  state-attention: "#FABD3D"
  state-attention-cta: "#F5C766"
  state-attention-ink: "#1F1705"
  state-completed: "#3DDB8F"
  state-completed-spark: "#B8FFD6"
  state-error: "#F56166"
  state-idle: "#94A3BD"
  brand-antigravity: "#4285F4"
  brand-claude: "#D97757"
  brand-codex: "#10B981"
  brand-deepseek: "#4D6BFE"
  brand-iterm: "#4B5563"
typography:
  sans: "SF Pro Text, PingFang SC, -apple-system, sans-serif"
  rounded: "SF Pro Rounded, PingFang SC, -apple-system, sans-serif"
  mono: "SF Mono, Menlo, monospace"
  base-size: "12px"
  scale:
    micro: "9.5px"
    caption: "10.5px"
    body: "11.5px"
    row-title: "12px"
    expanded-title: "12.5px"
    quota-readout: "11px"
rounded:
  badge: "4.5px"
  button: "7px"
  inset: "8px"
  alert: "9px"
  card: "10px"
  notch-collapsed: "12px"
  notch-expanded: "20px"
  app-icon: "22.37%"
spacing:
  base: "4px"
  gutter: "12px"
  row-gap: "5px"
  card-pad-x: "10px"
  card-pad-y: "6px"
  notch-deadzone-pad: "24px"
components:
  notch-shell:
    description: "Borderless non-activating hardware-anchored bezel container with concave top flare curves and dynamic intrinsic expanded height."
    variants: ["collapsed-ears", "expanded-drawer", "auto-peek-10s"]
  top-bar:
    description: "3-zone split header strictly flanking the physical MacBook Pro camera notch (185pt x 32pt) with clickable quota wing and 4 compact control icons."
    variants: ["hardware-notch", "external-display"]
  pixel-mascot:
    description: "11x9 rounded-pixel animated companion conveying live agent intent at a glance across 5 states plus a serene resting completed mode."
    variants: ["running", "waitingApproval", "completed-celebrating", "completed-calm", "error", "idle"]
  session-row:
    description: "Single-line compact accordion card pairing left pixel mascot with right native provider badge, recency timestamp, and zero-duplication expanded body."
    variants: ["collapsed", "expanded", "attention-amber"]
  action-card:
    description: "High-contrast amber intervention banner for genuine human-in-the-loop questions or blocking tool approvals with keyboard shortcuts."
    variants: ["waiting-human-question", "blocking-permission-approval"]
  task-checklist:
    description: "Conditional progress well shown strictly when unfinished steps exist, prioritizing active and pending items above completed ones."
    variants: ["in-progress-compact", "expanded-all"]
  usage-detail:
    description: "Inline provider switcher with labeled subscription limits, account balances, custom percentages and local token totals."
    variants: ["remaining-percent", "used-percent"]
---

# NotchPulse Design System (`DESIGN.md`)

> **Creative North Star — "The Living Bezel"**
> NotchPulse is not another floating desktop dashboard. It is a calm, hardware-native extension of the MacBook Pro camera bezel that stays silent while you focus, breathes softly when AI agents work in the background, and gently opens for ten seconds only when a real decision or completion deserves your eyes.

---

## Overview

### Product Purpose & Audience
NotchPulse serves engineers, designers, and power users running parallel AI agents across **Antigravity**, **Claude Code**, **Codex**, **DeepSeek Harness**, and **iTerm2** on macOS. Instead of alt-tabbing across five windows to check whether a model finished, stalled on a question, or burned through its 5-hour quota, NotchPulse condenses every active stream into the dead space around the physical MacBook notch.

### Core Experience Principles
1. **Bezel-First Quietness** — Default collapsed into the black camera housing. Expand smoothly on hover (`65ms` enter / `220ms` leave), via global shortcut (`⌥Space`), or automatically for `10s` on genuine human-input or turn-completion events before folding back unobtrusively.
2. **First-Person Signal Discipline** — Every pixel inside the expanded drawer earns its keep. If a task checklist is 100% done, hide it; if a question is already highlighted in the action card, never echo it above in gray text; if a session finished 12 hours ago, calm its animation and show truthful recency (`12h前`).
3. **Playful Precision** — Pair clinical Apple-native dark hardware chrome with a single warm, expressive soul: an 11×9 glowing pixel companion (`PixelMascotView`) backed by crisp, original NES 8-bit chiptune audio cues.
4. **Authentic Brand Identity** — Never invent fake generic icons for connected tools. Load genuine macOS `.app` bundle icons (`NSWorkspace.shared.icon(forFile:)`) for Antigravity, Claude Code, Codex/ChatGPT, DeepSeek Harness, and iTerm2, while reserving the left edge for the unified pixel companion.

### Brand Mark & App Icon System
All canonical brand assets live under [`brand/`](./brand/):
- **macOS App Icon (`brand/AppIcon.icns`, `brand/AppIcon_1024.png`)**: Follows the macOS Big Sur–Sequoia squircle grid (`824×824` artwork centered on a `1024×1024` canvas, `22.37%` continuous corner radius, crisp porcelain edge definition, and natural Dock drop shadow). Visual motif (**P1 · Apple Hardware Companion**): luminous Apple porcelain-silver squircle (`#F6F7F9` → `#E5E8EF`) with an unbroken silhouette (never notched or clipped at the top edge), housing an optically centered **~80% optical-fill** sculptural matte-obsidian rounded-block pixel companion (`#14161B`) with pure-white vertical pill eyes (`#FFFFFF`) and a single refined emerald live-status dot (`#10A37F`) at upper-right. Engineered for immediate optical parity alongside VS Code, Antigravity, and Claude in Launchpad and Dock — zero neon blur, zero text inside the icon.
- **Standalone Mark (`brand/notchpulse-mark.svg`)**: Pure vector rendition of the porcelain squircle + matte-obsidian pixel companion + emerald live dot for documentation, web badges, and README headers.
- **Horizontal Product Logo (`brand/notchpulse-logo.svg`, `brand/notchpulse-logo-dark.svg`)**: P1 app mark paired with **Notch** (`#14161B` light / `#F5F7FA` dark, Bold) + **Pulse** (`#10A37F` light / `#3DDB8F` dark, Bold) and uppercase micro-caption `MACBOOK NOTCH AI COMPANION` (letter-spacing `2.8px`).

---

## Colors

NotchPulse operates exclusively in an OLED-grade dark spectrum tuned to merge seamlessly into the physical black display bezel (`#000000`) while preserving effortless scannability over bright or dark desktop wallpapers.

### Surface & Ink Hierarchy

| Token | Hex | Role |
| :--- | :--- | :--- |
| `bezel-black` | `#000000` | Collapsed notch shell fill — visually seamless with physical MacBook camera housing |
| `obsidian-canvas` | `#0C0D10` | Expanded drawer fill (`rgba(11, 13, 16, 0.985)`) — lifted just enough off `#000000` for recessed inner depth |
| `surface-row` | `#15171C` | Default session card surface (`rgba(255, 255, 255, 0.026)` over obsidian) |
| `surface-row-hover` | `#1C1F26` | Hovered or expanded session card surface (`rgba(255, 255, 255, 0.055–0.068)`) |
| `surface-inset` | `#07080A` | Recessed wells inside expanded cards: task checklist, command preview pill, quota tile (`rgba(0, 0, 0, 0.28–0.42)`) |
| `surface-amber-tint` | `#2C220F` | Attention-state card & action banner background |
| `border-hairline` | `#1B1E24` | Quiet resting 0.75pt–0.85pt borders (`rgba(255, 255, 255, 0.055–0.08)`) |
| `border-elevated` | `#292D36` | Expanded card & outer expanded shell rim (`rgba(255, 255, 255, 0.11–0.13)`) |
| `ink-primary` | `#F5F7FA` | Primary titles, active task text, high-emphasis readouts (`rgba(255, 255, 255, 0.92–0.96)`) |
| `ink-secondary` | `#B8C0CC` | Collapsed titles, context prompts, labels (`rgba(255, 255, 255, 0.68–0.84)`) |
| `ink-muted` | `#727A88` | Recency timestamps, reset countdowns, chevrons, struck-through done items (`rgba(255, 255, 255, 0.35–0.45)`) |

### Semantic State Palette

| Token | Hex | State & Meaning |
| :--- | :--- | :--- |
| `state-running` | `#5CA8FF` | Active agent work (running mascot, live pulse waveform, in-progress dot) |
| `state-running-spark` | `#9EE0FF` | Secondary spark pixel highlight during active work |
| `state-attention` | `#FABD3D` | Genuine human-in-the-loop question or blocking approval (amber rim, waving mascot, `待处理` pill) |
| `state-attention-cta` | `#F5C766` | Primary solid CTA fill (`去处理 ↗`, `允许`) paired with `state-attention-ink` (`#1F1705`) for `>10:1` contrast |
| `state-completed` | `#3DDB8F` | Healthy quota (`>40%`), finished steps, celebratory completion sprite |
| `state-completed-spark` | `#B8FFD6` | Twinkling celebration stars during the brief post-completion window |
| `state-error` | `#F56166` | Failed step, critical quota (`≤15%`), error sprite, destructive quit action |
| `state-idle` | `#94A3BD` | Serene standby mascot when no agent is actively running |

### Provider Brand Accents
Each provider pill uses its brand color at `20%` background opacity and `96%` label opacity paired with the native app icon:
- **Antigravity**: `#4285F4` (Google Blue)
- **Claude Code**: `#D97757` (Anthropic Terracotta)
- **Codex**: `#10B981` (OpenAI Emerald)
- **DeepSeek Harness**: `#4D6BFE` (DeepSeek Royal Blue)
- **iTerm2**: `#4B5563` (Terminal Slate)

### Color Rules
- **The Single-Signal Rule.** Never mix two competing semantic accents inside one card. A waiting session owns the amber register (`#FABD3D` border, badge, mascot, CTA); a running session owns electric blue (`#5CA8FF`); resting completed rows revert to neutral hairline borders (`#1B1E24`) with only a calm emerald mascot.
- **The Bezel-Merge Rule.** The collapsed shell fill MUST remain pure `#000000` (never translucent blur or gray) so the software ears melt invisibly into the physical MacBook Pro camera notch.
- **The Quota Traffic-Light Rule.** Quota percentages and rings shift strictly by remaining headroom: `>40%` uses `state-completed` (`#3DDB8F`), `16%–40%` uses `state-attention` (`#FABD3D`), and `≤15%` uses `state-error` (`#F56166`).

---

## Typography

NotchPulse uses native Apple system fonts exclusively (zero bundled web fonts) to guarantee razor-sharp Retina hinting and effortless CJK/Latin harmony (`PingFang SC` paired with `SF Pro` and `SF Mono`).

### Font Families & Optical Roles
- **UI Prose (`sans`)**: `SF Pro Text` / `PingFang SC` — session titles, prompts, action copy, settings toggles.
- **Numeric Readouts (`rounded`)**: `SF Pro Rounded` — top-bar `5h / 7d` quota labels (`10.8pt` Semibold) and percentages (`11pt–12.5pt` Bold) for friendly glanceable warmth.
- **Technical Telemetry (`mono`)**: `SF Mono` — recency timestamps (`9.8pt`), incomplete task ratios (`9.5pt` Semibold), reset countdowns (`9.8pt`), keycaps (`↵`, `⎋`), and syntax-highlighted shell commands (`11.5pt`).

### Type Scale

| Role | Size | Weight | Font | Line Limit |
| :--- | :--- | :--- | :--- | :--- |
| Micro Badge / Ratio / Keycap | `9.5px` | Semibold / Bold | Sans / Mono | 1 |
| Timestamp / Metadata / Countdown | `9.8px–10.5px` | Regular / Medium | Mono / Sans | 1 |
| Quota Readout | `11px` | Bold | Rounded | 1 |
| Body / Task Item / Command | `11.2px–11.5px` | Regular / Medium | Sans / Mono | 1–2 |
| Collapsed Row Title | `11.8px` | Medium / Semibold | Sans | 1 |
| Expanded Row Title | `12.4px` | Semibold | Sans | 2 |

### Typography Rules
- **The Recency-Over-Birth Rule.** Every session row timestamp MUST display recency since `updatedAt` (`刚刚`, `3m前`, `2h前`, `1d前`) — or `"运行中"` when actively streaming — never elapsed time since thread creation (`startedAt`), which misleads users into thinking a fresh question is 13 hours old.
- **The Monospace Telemetry Rule.** All dynamic counters, task ratios, timestamps, and command strings MUST use `.monospaced` (`SF Mono`) so live updates never cause horizontal layout jitter.

---

## Layout

### Physical MacBook Pro Notch Geometry
NotchPulse queries `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea` / `auxiliaryTopRightArea` at launch and display changes. On a 14-inch MacBook Pro (`1512×982` logical points), the physical camera cutout measures **`185pt × 32pt`** (`left = 663pt`, `right = 664pt`).

### Spatial Architecture
- **Collapsed State**:
  - Total width: `hardwareNotchWidth + 118pt` (~`303pt` on 14" MBP; `272pt` on external displays)
  - Total height: `max(30pt, hardwareNotchHeight)` (`32pt` on 14" MBP)
  - Left Ear (`40pt` centered): `PixelMascotView` (`22pt`)
  - Center Hardware Gap: `hardwareNotchWidth + 8pt` clear spacer
  - Right Ear (`54pt` centered): State-specific micro-telemetry (amber dot + `"问询"` / `"待N"`, blue `MiniPulseWaveform` + ratio/`"运行"`, emerald check + `"完成"` during 25s celebration, or calm dot + session count / `"待命"`)
- **Expanded State**:
  - Total width: `max(560pt, hardwareNotchWidth + 368pt)` (`560pt` on 14" MBP; `520pt` on external displays)
  - Total height: **100% intrinsic SwiftUI layout** — never hardcoded or manually clipped. `GeometryReader` reports the rendered bounding box back to `NotchWindowController` only for hit-testing and panel bounds.
  - Horizontal outer inset: `14pt` top-flare padding + `12pt` card gutter (`26pt` visual margin from flare edge).
  - Session row stack spacing: `4.5pt–5pt`, up to `8` visible sessions. Keep the selected event in the slice. Scroll long content below the active approval banner.

### Layout Rules
- **The Physical Dead-Zone Rule.** The top bar inside the expanded drawer MUST split into `[Left Wing | Dead-Zone | Right Wing]` with `deadZoneWidth = hardwareNotchWidth + 24pt` (`209pt` on 14" MBP) and `barHeight = max(32pt, hardwareNotchHeight)`. Zero interactive buttons, icons, or text may ever cross the camera exclusion zone.
- **The Intrinsic-Fit Rule.** Never apply a fixed `.frame(height:)` to the expanded drawer. Let content height expand and contract smoothly via spring animation so long questions never clip and short lists never trail dead black space.
- **The Always-Present Ear Rule.** Keep the collapsed notch ears permanently mounted (`canHide = false`, visible across Spaces and wake events via `orderFrontRegardless()`). A companion that vanishes into an empty black bar breaks spatial trust.

---

## Elevation & Depth

Because NotchPulse floats above every macOS application window (`NSPanel.Level.statusBar` + non-activating), depth is communicated through **tonal stepping and crisp 1pt luminance rims** rather than heavy drop shadows inside the panel.

### Layer Stack (Bottom → Top)
1. **Desktop Backdrop**: Arbitrary user apps (dark IDE or bright browser).
2. **Outer Bezel Shadow**:
   - Collapsed ears: `0 2px 6px rgba(0, 0, 0, 0.30)` — tight anchor under the menu bar.
   - Expanded drawer: `0 10px 24px rgba(0, 0, 0, 0.60)` — deep floating separation over bright windows.
3. **Drawer Shell (`#0C0D10`, 98.5% opacity)** with `1.0pt` state-reactive rim stroke (`border-elevated` at rest; `state-attention` at `48%` when waiting).
4. **Session Accordion Card (`#15171C` / `#1C1F26`)** with `0.75pt–1.0pt` hairline stroke.
5. **Recessed Inner Wells (`#07080A`)** for active task checklists, command previews, and usage tiles — darker than the card to visually nest supporting detail without adding clutter.
6. **Elevated Attention Banner (`#2C220F` linear gradient + `#FABD3D` 45% stroke)** — highest visual priority inside an expanded card.

### Motion & Acoustic Choreography
- **Shell Expand / Collapse**: SwiftUI spring `(response: 0.30, dampingFraction: 0.84)` — snappy hardware feel without rubbery overshoot.
- **Accordion & Subview Switch**: SwiftUI spring `(response: 0.28, dampingFraction: 0.86)`.
- **Hover Hysteresis**: `65ms` expand delay (prevents accidental triggers when sweeping to the menu bar) and `220ms` collapse delay (forgiving diagonal cursor exits).
- **10-Second Auto-Expand Cycle**: Triggered solely by genuine waiting-for-human or turn-completion `eventToken` transitions. Renders a `2pt` bottom progress hairline (`#FABD3D → #5CA8FF` for attention; `#3DDB8F → #5CA8FF` for completion) that pauses immediately if the pointer enters the drawer and cleanly refolds once the countdown expires.
- **Audio Priority & Non-Overlap**: Default sound pack `"街机"` uses pre-rendered original NES 8-bit chiptune WAVs played via `/usr/bin/afplay` with macOS App Nap disabled. Hover-expand chimes never interrupt or overlap high-priority completion or attention jingles.

---

## Shapes

### Custom Concave Notch Geometry (`NotchShape`)
NotchPulse's signature silhouette attaches flush to the top screen edge (`y = 0`) using two concave quadratic Bézier flares (`topFlareRadius`) curving outward into the menu bar, paired with smooth convex bottom corners (`bottomCornerRadius`):
- **Collapsed**: `topFlareRadius = 8pt`, `bottomCornerRadius = 12pt`.
- **Expanded**: `topFlareRadius = 14pt`, `bottomCornerRadius = 20pt`.

### Concentric Corner Radius Ladder
Inner components step down concentrically to maintain consistent optical thickness:
- Expanded outer shell: `20pt`
- Session accordion card & usage panel: `10pt`
- Attention / approval banner: `9pt`
- Recessed task list & quota tile: `8pt`
- Primary action buttons & command pill: `7pt`
- Top-bar icon button active pill: `6pt`
- Source badges, status pills & task ratios: `4.5pt`
- Native provider app icons: `size × 0.22` continuous squircle

---

## Components

### 1. Split Top Bar (`TopBarView`)
- **Left Wing**: Clickable provider icon (`14pt`) + `5h XX% · 7d XX%` readout. Clicking opens `UsageDetailView` at the displayed provider. Cycle available account results every 3.5 seconds while expanded. Pause on hover, in settings and while viewing a provider. Use percentage rings only for known limits and show balances in their original currency. Missing percentages show `--`. Local counts and custom pushes retain their source labels.
- **Center Dead-Zone**: Blank `hardwareNotchWidth + 24pt` physical cutout guard.
- **Right Wing**: Four `24×22pt` icon buttons spaced at `4pt`: Sound (`speaker.wave.2.fill`), Pin (`pin`), Settings (`gearshape.fill`), and Collapse (`chevron.up`).

### 2. Pixel Companion (`PixelMascotView`)
An 11×9 rounded-pixel matrix rendered in SwiftUI `Canvas` with `0.24s` frame cadence:
- **Running** (`#5CA8FF`): 4-frame bounce, scanning eyes, alternating feet, floating cyan sparks.
- **Waiting / Asking** (`#FABD3D`): Raised waving arms + blinking pixel alert spark.
- **Freshly Completed** (`#3DDB8F`, `<5m` or `25s` ear celebration): Happy `^ ^` smiling eyes, raised victory arms, twinkling stars.
- **Calm Completed** (`#3DDB8F`, `calm: true` when `≥5m` old): Serene resting emerald sprite with gentle slow blink and no bouncing stars — preventing stale rows from stealing focus.
- **Idle** (`#94A3BD`): Calm breathing posture with an occasional 14-tick blink.

### 3. Session Accordion Row (`SessionAccordionRowView`)
- **Collapsed Row** (`padding: 10pt H / 6pt V`):
  `[PixelMascot 20pt] [Title (1 line)] [Spacer] [Optional 待处理] [Optional Incomplete Ratio (only if unfinishedCount > 0)] [Provider Badge (Native Icon + Name)] [Recency Timestamp] [Hover Jump ↗] [Chevron ›]`
- **Expanded Card**:
  - Header title expands gracefully to up to 2 lines (showing the untruncated prompt text if title was derived from the prompt).
  - **Zero-Duplication Body**:
    1. Context prompt (`你: ...`) renders **only** if semantically distinct from the header title.
    2. Status action line (`currentAction`) renders **only** when neither `ApprovalBannerView` nor `waitingHumanCard` is shown.
    3. Header `[↗]` jump button hides when `waitingHumanCard` or `ApprovalBannerView` already presents a prominent CTA.
    4. `TaskListView` renders **only** when `session.unfinishedCount > 0`.
    5. When a user manually expands a fully completed session with no pending tasks or approvals, a crisp 1-line completion summary + subtle `打开 [App] ↗` button keeps the drawer purposeful and compact.

### 4. Conditional Task Checklist (`TaskListView`)
- Shown **strictly** while `session.unfinishedCount > 0`.
- Orders steps by urgency (`inProgress` → `failed` → `pending` → `done` → `skipped`) before capping the default slice to `4` rows, ensuring active and remaining work is **never** hidden behind `... +N 更多任务`.
- Header formats only non-zero counters (e.g., `任务进度 3/5 · 1 进行中 · 1 待处理`), never `0 进行中, 0 待处理`.

### 5. Attention & Approval Cards (`waitingHumanCard` & `ApprovalBannerView`)
- Triggered strictly by authentic user-input signals (`ask_question`, `RequestFeedback: true`, `WAITING_FOR_USER`, trailing question mark, Claude `PermissionRequest` / `AskUserQuestion`, Codex input/approval). Never fires on auto-approved Turbo shell commands.
- Show one current approval above the scrolling list. Preserve the active request when others arrive. Show the session, tool and full operation, with a scroll affordance for long commands.
- Hover and automatic peeks preserve focus. Use ⌥Space to focus the panel. Only the visible current approval accepts unmodified, non-repeating `↵` (Allow), `⎋` (Deny) or `←/→` (paginate). Suspend these bindings in settings and quota details.
- The 10-second peek timer controls visibility. A synchronous request has a separate 120-second decision deadline.

---

## Do's and Don'ts

### Do
- **The Hide-Done-Tasks Rule.** Do hide both the expanded `TaskListView` and the collapsed `N/N` ratio pill as soon as `unfinishedCount == 0`.
- **The Zero-Duplication Rule.** Do suppress duplicate `promptPreview`, duplicate `currentAction`, duplicate header `[↗]` jump icons, and redundant top `activePeekEvent` banners whenever the exact same session card is already open below.
- **The Quiet-After-Celebration Rule.** Do transition completed sessions from lively emerald stars to a calm resting smile after 5 minutes (and return collapsed notch ears to serene `.idle` after 25 seconds), so motion always signifies live urgency.
- **Do** use native `NSWorkspace.shared.icon(forFile:)` app icons for Antigravity, Claude Code, Codex/ChatGPT, DeepSeek Harness, and iTerm2, with crisp vector fallbacks if uninstalled.
- **Do** validate real hardware notch dimensions dynamically via `NSScreen` and preserve `24pt` horizontal breathing room beyond the physical camera bezel.

### Don't
- **Don't** render `4 已完成, 0 进行中, 0 待处理` checklists on finished sessions or push active tasks off the bottom of a 4-item cap behind older completed steps.
- **Don't** display `startedAt` thread age (`13h12m`) where users expect last-activity recency (`刚刚` / `3m前`).
- **Don't** place controls, text, or badges in the central camera dead-zone (`185pt + 24pt` on 14" MacBook Pro).
- **Don't** trigger false `"待处理"` alerts on autonomous Turbo-mode tool calls or leave the collapsed ears permanently stuck on `"完成"` hours after a task ended.
- **Don't** add gradients, drop shadows, or glass blur onto the `#000000` collapsed ears — they must stay optically fused with the physical display bezel.
