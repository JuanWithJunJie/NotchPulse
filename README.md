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
| **iTerm2** | Apple Events session inspection | Active coding tab status and pane selection by session ID, terminal device or unique title |
| **Custom Agents / Scripts** | Local HTTP API (`127.0.0.1:17890`) | Push sessions, tasks and approvals to `/api/event` and usage to `/api/quota` |

## Highlights

- **Hardware-Aware Notch Geometry**: Automatically docks flush to the MacBook Pro / Air physical notch (avoiding camera occlusion) and centers cleanly at the top edge on external displays.
- **Pixel companions** can be changed in Settings → 像素伙伴. Pick 饭团课长 (default), 气鼓河豚, 八爪码农 or 暴走萝卜 and preview five states. The choice persists independently of sound settings. Reduce Motion keeps the key pose.
- **Clutter-Free Accordion Rows**: Single-line compact rows showing authentic macOS app icons (via `NSWorkspace`), smart recency (`运行中` / `刚刚` / `3m前`), and automatic hiding of already-completed checklists.
- **Sound and motion** can be previewed together in Settings → General → 效果预览. The new 琉璃 theme is the default when no choice is saved. 街机, 灵动, 竹韵 and 微触 remain available. Turn on 仅重要提醒 to restrict automatic sounds to completions and requests for input. Mute keeps the visual preview available.
- **Three surprises** are hidden in the Settings preview and the empty list. Click the character three times for a heart, a star and its own special move. 琉璃 and 街机 pair each character with a distinct short sound.
- **One-Click Jump & Pin**: Focus the client app or a matching iTerm2 tab and pin the HUD. Use the menu bar or ⌥Space to toggle it.

## Sessions and usage

Sessions with more than 24 hours of inactivity are hidden by default. New messages or task updates bring them back. To include older sessions that are still monitored, turn on “显示超过 24 小时未活跃的会话” in Settings → General. Hiding sessions preserves history, pending approvals and usage totals.

Settings → General lets you prioritize pending requests or sort by recent activity. Explicit questions and approvals are tracked by default. Optional detection of questions at the end of a reply can mark a local session as waiting. It never creates an actionable approval.

Click the usage readout for per-provider details. The expanded header cycles through available account results every 3.5 seconds and pauses on hover, in settings or in the usage drawer. Missing windows show `--`. Settings → Sources has separate local and remote switches.

| Provider | Account sync | Local data |
| --- | --- | --- |
| Antigravity | On by default, runs `agy usage --json` when installed | Rolling 5h and 7d token counts |
| Codex | Off by default. Plan, usage, code review limits and credits | Recent cached limits until their reset time |
| Claude Code | Off by default. Plan, per-model weekly limits and extra usage | Token counts deduplicated by message ID |
| DeepSeek | Off by default. Account, top-up and granted balances | Estimated totals for sessions active in each window |

Enabled providers refresh about every 90 seconds and on demand. Local fallback depends on the corresponding log switch. Codex and Claude account interfaces may change across client versions. See the [DeepSeek balance reference](https://api-docs.deepseek.com/api/get-user-balance/) for the balance fields.

Jump uses a verified client link or an iTerm2 pane identifier when available. Some desktop clients need Accessibility permission, available from General settings. An unverified client or an ambiguous target can limit navigation to app activation or prevent the jump.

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
- Send **used** percentages such as `{"percent5h":20,"percent7d":45,"provider":"Codex"}` to `/api/quota`. Both must be integers from 0 through 100. The custom snapshot stays until the same provider refreshes successfully or the app restarts. The default provider is Webhook.
- Send `{"id":"custom-build-1","closed":true}` to `/api/event` to remove a session and deny its outstanding approvals. The `state` aliases are `closed`, `ended`, `session_end`, `sessionend` and `terminated`. Claude's `Stop` completes a turn. `SessionEnd` removes the session.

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
- The listener binds to IPv4 loopback. Local processes can submit events and read `/api/status`, including titles, terminal and client identifiers, deep links, quota and balance summaries, without authentication. Use only on a trusted Mac. Keep the port private and verify approval details.
- Enabled monitors inspect running apps, relevant processes for the current user, limited launch arguments, terminal ownership, session registries and locks to filter closed sessions. iTerm2 uses Apple Events.
- Optional Codex sync uses `~/.codex/auth.json` with `chatgpt.com`. Claude uses `~/.claude/.credentials.json` or a Keychain entry accessible without user interaction with `api.anthropic.com`. DeepSeek uses an API key from the environment or `~/.dsh/.credentials.yaml` with `api.deepseek.com`. Direct account queries use fixed HTTPS endpoints and refuse redirects.
- For local-only usage, turn off all account sync switches in Settings → Sources, including Antigravity. Disabling a provider cancels its refresh and discards late results. Requests already sent may still complete.
- No analytics or crash-reporting SDKs.

See the [review and acceptance checks (Chinese)](docs/review.zh-CN.md) for test coverage, sampling limits and manual checks.

## License

Released under the [MIT License](LICENSE). Copyright © 2026 [JuanWithJunJie](https://github.com/JuanWithJunJie).
