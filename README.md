<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/notchpulse-logo-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="brand/notchpulse-logo.svg" />
    <img alt="NotchPulse — MacBook Notch AI Companion" src="brand/notchpulse-logo.svg" width="440" />
  </picture>

  <p><strong>A native, zero-dependency macOS notch HUD for monitoring all your AI coding agents in one glance.</strong></p>

  <p>
    <a href="README.md"><strong>English</strong></a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="DESIGN.md">Design Spec</a> ·
    <a href="https://github.com/JuanWithJunJie/NotchPulse/releases">Releases</a>
  </p>

  <p>
    <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14.0%2B-111318?style=flat-square&logo=apple&logoColor=white" />
    <img alt="Swift 5.9" src="https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white" />
    <img alt="Zero Dependencies" src="https://img.shields.io/badge/Dependencies-Zero-10A37F?style=flat-square" />
    <img alt="MIT License" src="https://img.shields.io/badge/License-MIT-3B82F6?style=flat-square" />
  </p>
</div>

---

## Why NotchPulse?

Running multiple AI coding sessions across **Antigravity**, **Claude Code**, **Codex**, **DeepSeek Harness**, and **iTerm2** means constantly Alt-Tabbing to check who is still thinking, who finished, and who is silently waiting for your confirmation.

**NotchPulse** turns your MacBook notch into a calm, hardware-native status island:
- **Invisible until it matters** — Stays tucked around the camera notch with a subtle pixel-art companion and live `5h / 7d` quota indicator.
- **Auto-peek when you're needed** — Smoothly expands for 10 seconds when an agent asks a question, requests tool approval, or completes a turn, then quietly folds back if untouched.
- **100% Native & Zero Dependencies** — Built purely with Swift, SwiftUI, AppKit (`NSPanel`), `SQLite3`, `Network`, and `AVFoundation`. No Electron, no external Swift packages, minimal memory footprint.

## Supported Agents & Integrations

| Source | Detection Method | Capabilities |
| :--- | :--- | :--- |
| **Antigravity** | Local transcripts, `annotations/*.pbtxt`, `conversation_summaries.db`, `agy usage --json` | Real sidebar titles, live step checklists, confirmation detection, official `5h / 7d` quota sync |
| **Claude Code** | `~/.claude/projects/*/*.jsonl`, Claude Desktop sessions, local Hook bridge (`:17890`) | Live task lists (`TodoWrite` / `TaskCreate`), synchronous `PermissionRequest` Allow/Deny in the notch, API error state |
| **Codex** | `~/.codex/sessions/**/*.jsonl[.zst]` + `state_5.sqlite` & `thread_history_1.sqlite` | Official thread names, live plans, approval & input prompts, smart VS Code / Desktop / iTerm2 jump |
| **DeepSeek Harness** | `~/.dsh/sessions/*/*/session.v4.jsonl.zstd` + `session_projcache` (+ legacy `~/.deepseek`) | Live streaming turns, todo checklists, user questions & action cards, one-click app jump |
| **iTerm2** | Apple Events session inspection | Active coding tab status + direct focus back to the exact window & tab |
| **Custom Agents / Scripts** | Local HTTP API (`127.0.0.1:17890`) | Push arbitrary sessions, task steps, approval prompts, or quota snapshots via `POST /api/event` |

## Highlights

- **Hardware-Aware Notch Geometry**: Automatically docks flush to the MacBook Pro / Air physical notch (avoiding camera occlusion) and centers cleanly at the top edge on external displays.
- **Expressive Pixel Companion**: Distinct animated states for `running` (cyan bounce), `waitingApproval` (amber wave), `completed` (emerald celebration that settles calm after 5m), `error` (coral alert), and `idle`.
- **Clutter-Free Accordion Rows**: Single-line compact rows showing authentic macOS app icons (via `NSWorkspace`), smart recency (`运行中` / `刚刚` / `3m前`), and automatic hiding of already-completed checklists.
- **Built-In Sound Themes**: Procedurally synthesized arcade / chime audio alerts for task completion and human-in-the-loop prompts, with one-click mute.
- **One-Click Jump & Pin**: Jump straight to the owning app/tab, pin the HUD open when juggling parallel sessions, or click the Dock icon to toggle expansion.

## Installation

### Option 1: Download Pre-Built App (Recommended)

1. Download the latest `NotchPulse-v*.zip` from [GitHub Releases](https://github.com/JuanWithJunJie/NotchPulse/releases).
2. Unzip and move `NotchPulse.app` into `/Applications`.
3. Because the release build is ad-hoc signed (not notarized with a paid Apple Developer ID), remove the quarantine flag once before launching:
   ```bash
   xattr -cr /Applications/NotchPulse.app
   open /Applications/NotchPulse.app
   ```

### Option 2: Build from Source

**Requirements:** macOS 14.0+ and Xcode Command Line Tools (`swift` 5.9+).  
*(Optional: install `zstd` via `brew install zstd` if you use DeepSeek Harness 0.2.x or compressed Codex `.zst` logs.)*

```bash
git clone https://github.com/JuanWithJunJie/NotchPulse.git
cd NotchPulse
./scripts/build-app.sh
open /Applications/NotchPulse.app
```

For quick development runs without bundling:
```bash
swift run
```

## Claude Code Synchronous Approval Hooks

NotchPulse can intercept Claude Code `PermissionRequest` prompts so you can click **Allow / Deny** directly in the notch without switching windows:

1. Open NotchPulse → click the ⚙️ **Settings** button in the top-right bar.
2. Click **Copy Claude Code Hooks Config**.
3. Merge the copied `hooks` JSON into `~/.claude/settings.json`.

The bundled hook script (`NotchPulse.app/Contents/Resources/claude-hook.sh`) forwards events to `http://127.0.0.1:17890/api/claude-hook` and holds `PermissionRequest` connections until you respond in the HUD.

## Local HTTP API

NotchPulse listens on `127.0.0.1:17890` (loopback-only):

| Endpoint | Method | Description |
| :--- | :--- | :--- |
| `/api/status` | `GET` | Health check, active sessions, quota snapshot, sound settings |
| `/api/event` | `POST` | Upsert a custom agent session, task checklist, or approval card |
| `/api/claude-hook` | `POST` | Claude Code hook endpoint (supports synchronous `PermissionRequest`) |
| `/api/quota` | `POST` | Push custom `5h` / `7d` quota metrics to the notch header |

Example custom event:
```bash
curl -X POST http://127.0.0.1:17890/api/event \
  -H "Content-Type: application/json" \
  -d '{
    "id": "custom-build-1",
    "title": "Nightly Release Pipeline",
    "source": "Webhook",
    "state": "running",
    "currentAction": "Running integration tests...",
    "tasks": [
      {"title": "Compile Swift binary", "status": "done"},
      {"title": "Run integration suite", "status": "in_progress"}
    ]
  }'
```

## Project Architecture

```text
NotchPulse/
├── Package.swift                 # Zero-dependency SwiftPM manifest (macOS 14+)
├── DESIGN.md                     # Visual language, notch geometry & UX rules
├── brand/                        # AppIcon.icns, SVGs, and brand marks
├── scripts/
│   ├── build-app.sh              # Release build, .app bundler & /Applications installer
│   └── claude-hook.sh            # Claude Code synchronous hook bridge
└── Sources/NotchPulse/
    ├── App/                      # Entry point, AppState, NotchWindowController
    ├── Models/                   # AgentSession, TaskStep, QuotaSnapshot
    ├── Services/                 # Antigravity, MultiAgent, Quota, LocalHTTP, Sound, Jump
    └── Views/                    # NotchRootView, TopBar, SessionCard, PixelMascot, Settings
```

## Privacy & Security

- **100% Local**: NotchPulse never makes outbound network requests. All log reading, SQLite queries (opened read-only with `SQLITE_OPEN_READONLY`), and the local HTTP server (`127.0.0.1`) stay strictly on your Mac.
- **No Telemetry**: Zero analytics, zero crash-reporting SDKs.

## License

Released under the [MIT License](LICENSE). Copyright © 2026 [JuanWithJunJie](https://github.com/JuanWithJunJie).
