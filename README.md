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
- **Invisible until it matters** — Stays tucked around the camera notch with a pixel companion and activity indicator. Expand to see `5h / 7d` usage.
- **Auto-peek when you're needed** — Smoothly expands for 10 seconds when an agent asks a question, requests tool approval, or completes a turn, then quietly folds back if untouched.
- **100% Native & Zero Dependencies** — Built purely with Swift, SwiftUI, AppKit (`NSPanel`), `SQLite3`, `Network`, and native macOS audio tools. No Electron, no external Swift packages, minimal memory footprint.

## Supported Agents & Integrations

| Source | Detection Method | Capabilities |
| :--- | :--- | :--- |
| **Antigravity** | Local transcripts, `annotations/*.pbtxt`, `conversation_summaries.db`, `agy usage --json` | Real sidebar titles, live step checklists, confirmation detection, official `5h / 7d` quota sync |
| **Claude Code** | `~/.claude/projects/*/*.jsonl`, Claude Desktop sessions, local Hook bridge (`:17890`) | Live task lists (`TodoWrite` / `TaskCreate`), synchronous `PermissionRequest` Allow/Deny in the notch, API error state |
| **Codex** | `~/.codex/sessions/**/*.jsonl[.zst]` + `state_5.sqlite` & `thread_history_1.sqlite` | Official thread names, live plans, approval & input prompts, smart VS Code / Desktop / iTerm2 jump |
| **DeepSeek Harness** | `~/.dsh/sessions/*/*/session.v4.jsonl.zstd` + `session_projcache` (+ legacy `~/.deepseek`) | Live streaming turns, todo checklists, user questions & action cards, one-click app jump |
| **iTerm2** | Apple Events session inspection | Active coding tab status and best-effort focus by tab name |
| **Custom Agents / Scripts** | Local HTTP API (`127.0.0.1:17890`) | Push sessions, tasks and approvals to `/api/event` and usage to `/api/quota` |

## Highlights

- **Hardware-Aware Notch Geometry**: Automatically docks flush to the MacBook Pro / Air physical notch (avoiding camera occlusion) and centers cleanly at the top edge on external displays.
- **Expressive Pixel Companion**: Distinct animated states for `running` (cyan bounce), `waitingApproval` (amber wave), `completed` (25s celebration at the notch, 5m in the session row), `error` (coral alert), and `idle`.
- **Clutter-Free Accordion Rows**: Single-line compact rows showing authentic macOS app icons (via `NSWorkspace`), smart recency (`运行中` / `刚刚` / `3m前`), and automatic hiding of already-completed checklists.
- **Built-In Sound Themes**: Four sound themes using synthesized arcade cues and macOS sounds for task completion and human-in-the-loop prompts, with one-click mute.
- **One-Click Jump & Pin**: Focus the client app or a matching iTerm2 tab and pin the HUD. Use the menu bar or ⌥Space to toggle it.

## Installation

### Option 1: Download Pre-Built App (Recommended)

1. Download the latest `NotchPulse-v*.zip` from [GitHub Releases](https://github.com/JuanWithJunJie/NotchPulse/releases).
2. Unzip and move `NotchPulse.app` into `/Applications`.
3. Release builds are ad-hoc signed and have no Apple notarization. Verify the download source before opening. See [Apple’s guidance](https://support.apple.com/en-us/102445) if macOS displays a warning.

The downloadable release may predate these changes. Build this branch to try the current behavior.

### Option 2: Build from Source

**Requirements** include macOS 14.0+ and Xcode Command Line Tools (`swift` 5.9+).
*(Optional: install `zstd` via `brew install zstd` if you use DeepSeek Harness 0.2.x or compressed Codex `.zst` logs.)*

```bash
git clone https://github.com/JuanWithJunJie/NotchPulse.git
cd NotchPulse
swift test
./scripts/build-app.sh
open dist/NotchPulse.app
```

The build verifies the signature and leaves existing installations untouched. Use `./scripts/build-app.sh --install` for a first install. To upgrade, quit the running app and replace it in Finder. Copy the hook configuration **after** moving the app to its final location.

To run without bundling, use
```bash
swift run
```

## Claude Code Synchronous Approval Hooks

NotchPulse can intercept Claude Code `PermissionRequest` prompts so you can click **Allow / Deny** directly in the notch without switching windows:

1. Open NotchPulse → click the ⚙️ **Settings** button in the top-right bar.
2. Click **Copy Claude Code Hooks Config**.
3. Merge the copied `hooks` JSON into `~/.claude/settings.json`.

The bundled script forwards events to `/api/claude-hook`. Automatic expansion and hover leave keyboard focus with your current app. Click a decision, or focus the visible approval with ⌥Space. Use ←/→ to switch requests, Return to allow and Escape to deny. Settings and usage details suspend approval shortcuts. The HUD folds after 10 seconds, while pending synchronous requests wait up to 120 seconds before denial. If the bridge is offline the script emits no decision. Claude Code handles the request through its own permission flow. See the [Claude Code hooks reference](https://code.claude.com/docs/en/hooks#permissionrequest).

## Local HTTP API

NotchPulse listens on `127.0.0.1:17890` (loopback-only):

| Endpoint | Method | Description |
| :--- | :--- | :--- |
| `/health` | `GET` | Minimal liveness response |
| `/api/status` | `GET` | Session summaries, quota snapshot, sound settings |
| `/api/event` | `POST` | Upsert a custom agent session, task checklist, or approval card |
| `/api/claude-hook` | `POST` | Claude Code hook endpoint (supports synchronous `PermissionRequest`) |
| `/api/quota` | `POST` | Push custom `5h` / `7d` quota metrics to the notch header |

Use a native HTTP client with a loopback Host header. POST requests require fixed-length JSON (`Content-Type: application/json`, 1 MiB maximum, headers up to 16 KiB). Browser requests with Origin or Sec-Fetch-Site and chunked requests are rejected.

- Give each event a stable ID, up to 256 UTF-8 bytes. Reserve `ag-`, `cc-local-`, `claude-`, `codex-`, `dsh-`, `iterm-tab-` and `deepseek-harness-queue` prefixes for built-in sources. Up to 100 pushed sessions are retained in memory. Pending decisions are preserved.
- Use `running`, `waitingApproval`, `completed`, `idle` or `error` and up to 500 steps. Add `"approval":{"id":"build-1","detail":"Deploy?","wait":true}` to wait for an allow/deny response. Pending IDs must be unique (409 on conflict). The queue holds 32 requests.
- Send **used** percentages such as `{"percent5h":20,"percent7d":45,"provider":"Codex"}` to `/api/quota`. Both must be integers from 0 through 100. The snapshot is labeled custom and remains until the next successful official refresh or restart.

To submit a build, run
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
│   ├── build-app.sh              # Build, sign, verify and optionally install
│   └── claude-hook.sh            # Claude Code synchronous hook bridge
└── Sources/NotchPulse/
    ├── App/                      # Entry point and AppState
    ├── Models/                   # AgentSession, TaskStep, QuotaSnapshot
    ├── Services/                 # Antigravity, MultiAgent, Quota, LocalHTTP, Sound, Jump
    ├── Window/                   # NSPanel, focus, screens and shortcuts
    └── Views/                    # NotchRootView, TopBar, SessionCard, PixelMascot, Settings
```

## Privacy & Security

- Local monitors read logs and open SQLite databases read-only. Switch off individual monitors in Settings to stop subsequent scans. Claude hooks remain independent of the local log toggle.
- The listener binds to IPv4 loopback. Local processes can submit events and read `/api/status`, including session titles, without authentication. Use only on a trusted Mac. Keep the port private and verify approval details.
- The optional `agy usage --json` command may contact the provider. It runs by default when installed. Disable official quota sync under Settings → Sources to stop future calls. Local token counts remain available when Antigravity log monitoring is enabled.
- No analytics or crash-reporting SDKs.

See the [review and acceptance checks (Chinese)](docs/review.zh-CN.md) for test coverage, sampling limits and manual checks.

## License

Released under the [MIT License](LICENSE). Copyright © 2026 [JuanWithJunJie](https://github.com/JuanWithJunJie).
