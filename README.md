<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/art/midnight.svg" />
  <source media="(prefers-color-scheme: light)" srcset="docs/art/sunset.svg" />
  <img src="docs/art/sunset.svg" width="100%" alt="NotchPulse — a rice ball companion flags a request in the MacBook notch" />
</picture>

[简体中文](README.zh-CN.md) · **[Get for macOS](https://github.com/JuanWithJunJie/NotchPulse/releases/latest)** · [Hooks](#claude-code-synchronous-approval-hooks) · [API](#local-http-api)

**NotchPulse** shows which coding session needs you without pulling you out of your editor. A companion sits beside the MacBook camera and follows the priority session. On an external display, it moves to the top center.

When a task finishes or an agent asks a question, the panel opens for **10 seconds**. Your current app keeps keyboard focus. Press **⌥ Space** to bring the panel back.

## Quick start

1. [Download the macOS build](https://github.com/JuanWithJunJie/NotchPulse/releases/latest) or [build from source](#build-from-source) on macOS 14 or later. Read the [signing notes](#download-the-app) before opening a release.
2. Open NotchPulse and choose the sessions to monitor in **Settings → Sources**. For local data only, turn off every account sync switch, including Antigravity.
3. Open **Settings → General → 效果预览** to try the animations and sounds before starting a coding session.

This guide covers `main`. A packaged release may have fewer companions, settings or integrations.

## Try a local event

With the current build running, send a test result from Terminal. You can do this before connecting an agent.

```bash
curl -fsS http://127.0.0.1:17890/health
curl -fsS http://127.0.0.1:17890/api/event \
  -H 'Content-Type: application/json' \
  -d '{"id":"demo-tests","source":"Webhook","title":"Unit tests","state":"completed"}'
```

Look for **Unit tests** in the panel. To clear that row, send the same ID with `"closed":true`.

## Highlights

- **Find the right window.** Select a session to return to its app or iTerm2 pane. Pin the panel to follow a running task. Completed checklists collapse automatically.
- **Recognize the agent.** Codex has a cat helmet, DeepSeek a whale, Antigravity twin stars, Claude Code a static crab, iTerm2 a pocket terminal and Webhook a winged envelope. Blue means running, amber needs attention, green marks completion, red signals an error and grey means idle.
- **Preview all five states** in **Settings → 伙伴**. Reduce Motion stops ambient animation. Turn off 按 Agent 显示软糖精灵 to restore your saved pixel companion. 饭团课长, 气鼓河豚, 八爪码农 and 暴走萝卜 remain available.
- **Choose what makes a sound.** 琉璃 is the default. Try 街机, 灵动, 竹韵 or 微触, enable 仅重要提醒 for completions and requests, or mute audio and keep the visual cues.
- **Find the easter eggs.** Click the character three times in the preview or empty list for a heart, a star and a character-specific surprise. The static crab uses separate badges. 琉璃 and 街机 pair each character with a distinct sound. Ambient motion stays silent.

The app uses SwiftUI and AppKit, with no external Swift packages.

## Supported Agents & Integrations

| Source | What you can do |
| --- | --- |
| **Antigravity** | Follow conversation titles, task lists, confirmations and account usage. |
| **Claude Code** | See task updates and API errors. With hooks enabled, allow or deny tool requests in the notch. |
| **Codex** | Read thread titles, plans and requests for input or approval. Jump back to the client. |
| **DeepSeek Harness** | Follow streaming turns, checklists and action cards. Jump to the app. |
| **iTerm2** | Find a pane by session ID, terminal device or unique title. |
| **Custom scripts** | Send sessions and approvals to `/api/event` and usage to `/api/quota`. |

<details>
<summary>Data sources and file paths</summary>

- **Antigravity** · Local transcripts, `annotations/*.pbtxt`, `conversation_summaries.db`, `agy usage --json`
- **Claude Code** · `~/.claude/projects/*/*.jsonl`, Claude Desktop sessions, local Hook bridge (`:17890`)
- **Codex** · `~/.codex/sessions/**/*.jsonl[.zst]` + `state_5.sqlite` & `thread_history_1.sqlite`
- **DeepSeek Harness** · `~/.dsh/sessions/*/*/session.v4.jsonl.zstd` + `session_projcache` (+ legacy `~/.deepseek`)
- **iTerm2** · Apple Events session inspection
- **Custom scripts** · Local HTTP API (`127.0.0.1:17890`)

</details>

## Installation

### Download the app

1. Download the latest `NotchPulse-v*.zip` from [GitHub Releases](https://github.com/JuanWithJunJie/NotchPulse/releases).
2. Unzip and move `NotchPulse.app` into `/Applications`.
3. Release builds are ad-hoc signed and have no Apple notarization. Verify the download source before opening. See [Apple’s guidance](https://support.apple.com/en-us/102445) if macOS displays a warning.

### Build from source

You need macOS 14.0+ and Xcode Command Line Tools (`swift` 5.9+).
*If needed, install `zstd` via `brew install zstd` if you use DeepSeek Harness 0.2.x or compressed Codex `.zst` logs.*

```bash
git clone https://github.com/JuanWithJunJie/NotchPulse.git
cd NotchPulse
swift test
./scripts/build-app.sh
open dist/NotchPulse.app
```

The build verifies the signature and leaves existing installations untouched. Use `./scripts/build-app.sh --install` for a first install. To upgrade, quit the running app and replace it in Finder. Copy the hook configuration **after** moving the app to its final location.

For a development build, run the app directly.

```bash
swift run
```

## Claude Code Synchronous Approval Hooks

To answer a Claude Code `PermissionRequest` in the notch, set up the bridge after moving the app to its final location.

1. Open **Settings** in NotchPulse.
2. Click **Copy Claude Code Hooks Config**.
3. Merge the copied `hooks` JSON into `~/.claude/settings.json`.

The bundled script forwards events to `/api/claude-hook`. Automatic expansion and hover leave keyboard focus with your current app. Click a decision, or focus the visible approval with ⌥Space. Use ←/→ to switch requests, Return to allow and Escape to deny. Settings and usage details suspend approval shortcuts. The HUD folds after 10 seconds, while pending synchronous requests wait up to 120 seconds before denial. If the bridge is offline the script emits no decision. Claude Code handles the request through its own permission flow. See the [Claude Code hooks reference](https://code.claude.com/docs/en/hooks#permissionrequest).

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

## Local HTTP API

The listener uses `127.0.0.1:17890`. Local clients can read status and send events without authentication. Keep this port private.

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

To display a build that is already running, send this event.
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

---

[Jero](https://github.com/JuanWithJunJie) · [Design](DESIGN.md) · For a second opinion on a patch, try [multi-agent-dev](https://github.com/JuanWithJunJie/multi-agent-dev).
