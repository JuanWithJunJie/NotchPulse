<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/notchpulse-logo-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="brand/notchpulse-logo.svg" />
    <img alt="NotchPulse — MacBook 刘海 AI 状态岛" src="brand/notchpulse-logo.svg" width="440" />
  </picture>

  <p><strong>原生、零第三方依赖的 macOS 刘海悬浮状态岛，一眼掌控你的全部 AI Coding Agent。</strong></p>

  <p>
    <a href="README.md">English</a> ·
    <a href="README.zh-CN.md"><strong>简体中文</strong></a> ·
    <a href="DESIGN.md">设计规范</a> ·
    <a href="https://github.com/JuanWithJunJie/NotchPulse/releases">版本下载</a>
  </p>

  <p>
    <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14.0%2B-111318?style=flat-square&logo=apple&logoColor=white" />
    <img alt="Swift 5.9" src="https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white" />
    <img alt="零第三方依赖" src="https://img.shields.io/badge/%E7%AC%AC%E4%B8%89%E6%96%B9%E4%BE%9D%E8%B5%96-0-10A37F?style=flat-square" />
    <img alt="MIT 开源协议" src="https://img.shields.io/badge/License-MIT-3B82F6?style=flat-square" />
  </p>
</div>

---

## 为什么做 NotchPulse？

当你同时开着 **Antigravity**、**Claude Code**、**Codex**、**DeepSeek Harness** 和 **iTerm2** 跑多个 AI 任务时，最打断心流的事情就是不停切窗口确认：谁还在思考？谁已经写完？谁正卡在问询或审批上等你点头？

**NotchPulse** 把 MacBook 顶部的物理刘海变成克制、顺滑的原生 AI 状态岛：
- **平时安静贴合刘海**：默认收缩在刘海两侧，只展示像素风小人状态动效与实时 `5h / 7d` 额度；
- **需要你时自动弹出 10 秒**：当某个 Agent 提出问询、等待审批或刚完成任务时，状态岛自动展开并播放提示音；如果你手头忙着没理它，10 秒后自动收回；
- **100% 原生零依赖**：纯 Swift + SwiftUI + AppKit (`NSPanel`) + `SQLite3` + `Network` + `AVFoundation` 编写，无 Electron、无第三方 Swift 包、资源占用极低。

## 支持的五大监控源

| 监控源 | 数据采集方式 | 核心能力 |
| :--- | :--- | :--- |
| **Antigravity** | 本地 `transcript.jsonl`、`annotations/*.pbtxt`、`conversation_summaries.db` 与 `agy usage --json` | 实时同步侧边栏真实标题、步骤清单、问询确认检测、官方 `5h / 7d` 额度同步 |
| **Claude Code** | `~/.claude/projects/*/*.jsonl`、Claude Desktop 会话与本地 Hook 桥接（`:17890`） | 任务清单同步（`TodoWrite` / `TaskCreate`）、刘海内直接 **允许 / 拒绝** 同步审批、API 错误态识别 |
| **Codex** | `~/.codex/sessions/**/*.jsonl[.zst]` + `state_5.sqlite` & `thread_history_1.sqlite` | 同步官方会话名、执行计划、审批与输入请求、按来源智能跳转 VS Code / Desktop / iTerm2 |
| **DeepSeek Harness** | `~/.dsh/sessions/*/*/session.v4.jsonl.zstd` + `session_projcache`（兼容旧版 `~/.deepseek`） | 实时流式轮次监控、Todo 清单、问询与待确认操作卡片、一键跳转应用 |
| **iTerm2** | Apple Events 终端会话读取 | 活跃开发 Tab 状态追踪 + 一键切回对应窗口与 Tab |
| **自定义 Webhook** | 本地 HTTP API（`127.0.0.1:17890`） | 任意脚本或自建 Agent 均可通过 `POST /api/event` 推送会话与任务进度 |

## 核心特性

- **物理刘海自适应布局**：自动避让 MacBook 刘海遮挡区域（外接显示器自动居中顶部），跨桌面 Space 与全屏应用悬浮可见。
- **像素风伙伴状态动效**：内置运行中（青蓝跃动）、待处理（琥珀招手）、已完成（翡翠庆祝，5 分钟后自动进入宁静常驻态）、错误（珊瑚红提醒）与待机五套像素动画。
- **高信噪比手风琴列表**：一行一会话，右侧展示系统真实 App 图标（`NSWorkspace`）与诚实的相对活跃时间（`运行中` / `刚刚` / `3m前`）；所有步骤完成后自动隐藏冗余清单。
- **内置合成提示音**：自带街机 / 轻柔两套纯代码合成音效，完成与待处理即时提醒，支持一键静音。
- **一键跳转与固定**：支持一键聚焦对应客户端或 iTerm2 Tab，支持固定展开，点击程序坞图标也可快速切换收放。

## 安装使用

### 方式一：直接下载安装包（推荐）

1. 前往 [GitHub Releases](https://github.com/JuanWithJunJie/NotchPulse/releases) 下载最新 `NotchPulse-v*.zip`。
2. 解压后将 `NotchPulse.app` 拖入 `/Applications` 文件夹。
3. 由于开源发布包使用本地 ad-hoc 签名（未经过 Apple 公证），首次运行前在终端执行一次解除隔离即可：
   ```bash
   xattr -cr /Applications/NotchPulse.app
   open /Applications/NotchPulse.app
   ```

### 方式二：从源码编译

**环境要求**：macOS 14.0+ 与 Xcode Command Line Tools（Swift 5.9+）。  
*（可选：若需监控 DeepSeek Harness 0.2.x 或 Codex `.zst` 压缩日志，建议先执行 `brew install zstd`。）*

```bash
git clone https://github.com/JuanWithJunJie/NotchPulse.git
cd NotchPulse
./scripts/build-app.sh
open /Applications/NotchPulse.app
```

开发调试可直接运行：
```bash
swift run
```

## 接入 Claude Code 同步审批 Hooks

配置后，Claude Code 触发 `PermissionRequest` 时会直接弹出在刘海里，点击「允许 / 拒绝」即可同步返回结果：

1. 打开 NotchPulse → 点击右上角 ⚙️ **设置**；
2. 点击 **「复制 Claude Code Hooks 配置」**；
3. 将复制出的 `hooks` 字段合并到 `~/.claude/settings.json` 即可。

## 本地 HTTP API

NotchPulse 仅在本地回环地址 `127.0.0.1:17890` 监听：

| 接口 | 方法 | 说明 |
| :--- | :--- | :--- |
| `/api/status` | `GET` | 查看运行状态、当前会话列表、额度快照与音效状态 |
| `/api/event` | `POST` | 推送自定义 Agent 会话、任务清单或审批卡片 |
| `/api/claude-hook` | `POST` | Claude Code Hooks 专用入口（支持 `PermissionRequest` 同步等待） |
| `/api/quota` | `POST` | 自定义更新顶部 `5h` / `7d` 额度显示 |

## 隐私与安全

- **100% 本地运行**：不发起任何外网请求，所有日志解析、只读 SQLite 查询（`SQLITE_OPEN_READONLY`）与本地 HTTP 监听均严格停留在你的 Mac 本机。
- **零埋点**：不包含任何统计分析或崩溃上报 SDK。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。Copyright © 2026 [JuanWithJunJie](https://github.com/JuanWithJunJie)。
