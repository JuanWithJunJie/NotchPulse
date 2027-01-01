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
- **平时安静贴合刘海**：默认收缩在刘海两侧，展示像素伙伴和活动状态，展开后可查看 `5h / 7d` 用量；
- **需要你时自动弹出 10 秒**：当某个 Agent 提出问询、等待审批或刚完成任务时，状态岛自动展开并播放提示音；如果你手头忙着没理它，10 秒后自动收回；
- **100% 原生零依赖**：纯 Swift + SwiftUI + AppKit (`NSPanel`) + `SQLite3` + `Network` + macOS 原生音频工具 编写，无 Electron、无第三方 Swift 包、资源占用极低。

## 支持的五大监控源

| 监控源 | 数据采集方式 | 核心能力 |
| :--- | :--- | :--- |
| **Antigravity** | 本地 `transcript.jsonl`、`annotations/*.pbtxt`、`conversation_summaries.db` 与 `agy usage --json` | 实时同步侧边栏真实标题、步骤清单、问询确认检测、官方 `5h / 7d` 额度同步 |
| **Claude Code** | `~/.claude/projects/*/*.jsonl`、Claude Desktop 会话与本地 Hook 桥接（`:17890`） | 任务清单同步（`TodoWrite` / `TaskCreate`）、刘海内直接 **允许 / 拒绝** 同步审批、API 错误态识别 |
| **Codex** | `~/.codex/sessions/**/*.jsonl[.zst]` + `state_5.sqlite` & `thread_history_1.sqlite` | 同步官方会话名、执行计划、审批与输入请求、按来源智能跳转 VS Code / Desktop / iTerm2 |
| **DeepSeek Harness** | `~/.dsh/sessions/*/*/session.v4.jsonl.zstd` + `session_projcache`（兼容旧版 `~/.deepseek`） | 实时流式轮次监控、Todo 清单、问询与待确认操作卡片、一键跳转应用 |
| **iTerm2** | Apple Events 终端会话读取 | 活跃开发 Tab 状态追踪 + 按会话 ID、终端设备或唯一标题定位窗格 |
| **自定义 Webhook** | 本地 HTTP API（`127.0.0.1:17890`） | 任意脚本或自建 Agent 均可通过 `POST /api/event` 推送会话与任务进度 |

## 核心特性

- **物理刘海自适应布局**：自动避让 MacBook 刘海遮挡区域（外接显示器自动居中顶部），跨桌面 Space 与全屏应用悬浮可见。
- **像素伙伴**可在「设置 → 像素伙伴」中切换。默认是饭团课长，还可选气鼓河豚、八爪码农、暴走萝卜。选择后自动保存，可以预览运行、待处理、完成、报错、空闲五种状态。开启系统的「减少动态效果」后只显示关键姿势。
- **高信噪比手风琴列表**：一行一会话，右侧展示系统真实 App 图标（`NSWorkspace`）与诚实的相对活跃时间（`运行中` / `刚刚` / `3m前`）；所有步骤完成后自动隐藏冗余清单。
- **声音与动作**可在「设置 → 通用 → 效果预览」中一起试听。未选过主题时默认使用「琉璃」，也可选择「街机」「灵动」「竹韵」「微触」。打开「仅重要提醒」后，只有任务完成和需要处理的事件会自动发声。静音时仍能预览动作。
- **小彩蛋**藏在设置预览和空列表里的像素伙伴身上。点三次依次触发爱心、流星和角色专属动作。「琉璃」和「街机」会随角色变化，分别有盖章、气泡、按键和鞋底音效。
- **一键跳转与固定**：支持一键聚焦对应客户端或 iTerm2 Tab，支持固定展开，可通过菜单栏或 ⌥Space 切换收放。

## 会话与额度

列表默认隐藏超过 24 小时未活跃的会话。收到新消息或任务更新后，会话会重新出现。要查看仍在监听的旧会话，请在「设置 → 通用」开启「显示超过 24 小时未活跃的会话」。隐藏会话不会删除历史记录、清除未决审批或改变用量统计。

在「设置 → 通用」可切换待处理优先或按最近更新排序。默认只提醒明确的问询和审批。开启问句识别后，本地日志中以问句结尾的回复也可能被标为待处理，但不会生成允许或拒绝按钮。

点击左上角用量可查看各平台详情。展开时每 3.5 秒轮换有账户数据的平台。鼠标悬停、打开详情或设置时暂停。缺失的窗口显示 `--`。在「设置 → 监听源」分别管理本地读取和联网同步。

| 平台 | 联网同步 | 本地数据 |
| --- | --- | --- |
| Antigravity | 默认启用，已安装时运行 `agy usage --json` | 近 5 小时和 7 天的 Token 用量 |
| Codex | 默认关闭，可读取套餐、用量、代码审查配额和 Credits | 最近会话的额度缓存，已过重置时间的窗口失效 |
| Claude Code | 默认关闭，可读取订阅、分模型周限和额外用量 | 按消息去重的 Token 用量 |
| DeepSeek | 默认关闭，可读取账户余额及充值和赠送明细 | 按最后活跃时间归类的会话总量，仅为估算 |

启用的来源约每 90 秒刷新，也可手动刷新。连接失败时会尝试已开启的本地来源。Codex 和 Claude 的账户接口可能随客户端版本变化。DeepSeek 的响应字段见[余额接口说明](https://api-docs.deepseek.com/api/get-user-balance/)。

跳转优先使用已验证客户端的会话链接或 iTerm2 窗格标识。部分桌面客户端需要在「通用」中前往系统设置授权辅助功能。客户端未通过校验或目标不唯一时，可能仅切换应用或提示无法定位。请在实际客户端确认目标。

## 安装使用

### 方式一：直接下载安装包（推荐）

1. 前往 [GitHub Releases](https://github.com/JuanWithJunJie/NotchPulse/releases) 下载最新 `NotchPulse-v*.zip`。
2. 解压后将 `NotchPulse.app` 拖入 `/Applications` 文件夹。
3. 发布包采用本地 ad-hoc 签名，未经 Apple 公证。请先核对下载来源。遇到系统提示时，请参阅 [Apple 安全打开应用指南](https://support.apple.com/zh-cn/102445)。

已发布的安装包可能早于本文描述的改动，体验当前分支请从源码编译。

### 方式二：从源码编译

**环境要求**：macOS 14.0+ 与 Xcode Command Line Tools（Swift 5.9+）。  
*（可选：若需监控 DeepSeek Harness 0.2.x 或 Codex `.zst` 压缩日志，建议先执行 `brew install zstd`。）*

```bash
git clone https://github.com/JuanWithJunJie/NotchPulse.git
cd NotchPulse
swift test
./scripts/build-app.sh
open dist/NotchPulse.app
```

构建脚本会验证签名并保留已有安装。首次安装可用 `./scripts/build-app.sh --install`。升级时请退出应用，在 Finder 中替换旧版本。应用移到最终位置后再复制 Hook 配置。

开发调试可直接运行
```bash
swift run
```

## 接入 Claude Code 同步审批 Hooks

配置后，Claude Code 触发 `PermissionRequest` 时会直接弹出在刘海里，点击「允许 / 拒绝」即可同步返回结果：

1. 打开 NotchPulse → 点击右上角 ⚙️ **设置**；
2. 点击 **「复制 Claude Code Hooks 配置」**；
3. 将复制出的 `hooks` 字段合并到 `~/.claude/settings.json` 即可。

自动展开和悬停不会抢走当前应用的键盘焦点。可直接点选决定，或按 ⌥Space 聚焦审批卡，用 ←/→ 切换请求，回车允许，Esc 拒绝。设置和额度详情页禁用审批快捷键。10 秒后悬浮岛收起，同步审批仍可等待至 120 秒，超时返回拒绝。若桥接服务离线，脚本不返回决定，由 Claude Code 自行处理权限请求。参见 [Claude Code Hooks 文档](https://code.claude.com/docs/en/hooks#permissionrequest)。

## 本地 HTTP API

NotchPulse 仅在本地回环地址 `127.0.0.1:17890` 监听：

| 接口 | 方法 | 说明 |
| :--- | :--- | :--- |
| `/health` | `GET` | 仅返回服务是否在线 |
| `/api/status` | `GET` | 查看运行状态、当前会话列表、额度快照与音效状态 |
| `/api/event` | `POST` | 推送自定义 Agent 会话、任务清单或审批卡片 |
| `/api/claude-hook` | `POST` | Claude Code Hooks 专用入口（支持 `PermissionRequest` 同步等待） |
| `/api/quota` | `POST` | 自定义更新顶部 `5h` / `7d` 额度显示 |

请使用本机 HTTP 客户端和回环地址 Host。POST 必须带 `Content-Type: application/json` 和准确的 `Content-Length`，正文最大 1 MiB，请求头最大 16 KiB。不接受带 Origin 或 Sec-Fetch-Site 的浏览器请求及分块传输。

- 事件 ID 最长 256 字节。内置来源保留 `ag-`、`cc-local-`、`claude-`、`codex-`、`dsh-`、`iterm-tab-` 和 `deepseek-harness-queue` 前缀。内存最多保留 100 条推送会话，优先保留待审批项。
- 状态可用 `running`、`waitingApproval`、`completed`、`idle` 或 `error`，每次最多 500 步。添加 `"approval":{"id":"build-1","detail":"发布？","wait":true}` 可同步等待决定。待处理 ID 重复时返回 409，队列最多 32 项。
- 向 `/api/quota` 推送两个窗口的**已用**百分比，例如 `{"percent5h":20,"percent7d":45,"provider":"Codex"}`。两项都须为 0 至 100 的整数。自定义额度按平台保留到该平台下一次成功同步账户额度或应用重启。省略平台时归入 Webhook。
- 向 `/api/event` 发送 `{"id":"custom-build-1","closed":true}` 可关闭对应会话，并拒绝其未决审批。也可将 `state` 设为 `closed`、`ended`、`session_end`、`sessionend` 或 `terminated`。Claude 的 `Stop` 结束本轮，`SessionEnd` 移除会话。

推送示例

```bash
curl http://127.0.0.1:17890/api/event \
  -H 'Content-Type: application/json' \
  -d '{"id":"custom-build-1","title":"夜间构建","state":"running","tasks":[{"title":"编译","status":"done"},{"title":"集成测试","status":"in_progress"}]}'
```

## 隐私与安全

- 日志在本机解析，SQLite 以只读方式打开。关闭某个监听源后，后续轮询会跳过该来源。Claude Hook 和本地日志开关相互独立。
- HTTP 只绑定 IPv4 回环地址。本机进程可免认证推送事件，也可从 `/api/status` 读取会话标题、客户端与终端标识、跳转链接、额度及余额摘要。请只在可信 Mac 上使用，避免转发端口，批准前核对操作内容。
- 启用本地监听后，应用会检查正在运行的客户端、当前用户的相关进程及有限启动参数、终端归属、会话注册表和锁文件，用于过滤已退出的会话。iTerm2 通过 Apple Events 访问。
- 账户同步按平台单独控制。开启 Codex 后使用 `~/.codex/auth.json` 中的登录信息访问 `chatgpt.com`。开启 Claude 后使用 `~/.claude/.credentials.json` 或系统允许无交互读取的钥匙串条目访问 `api.anthropic.com`。开启 DeepSeek 后使用环境变量或 `~/.dsh/.credentials.yaml` 中的 API 密钥访问 `api.deepseek.com`。应用直接发出的账户查询使用固定 HTTPS 地址，不跟随重定向。
- 如需仅使用本地数据，请将「联网同步订阅额度和余额」下的所有开关关闭，包括默认启用的 Antigravity。关闭后取消该来源正在进行的刷新，忽略迟到结果，已经发出的请求可能仍会完成。
- 不包含统计分析或崩溃上报 SDK。

[代码审查与验收记录](docs/review.zh-CN.md) 包含测试覆盖、采样限制与手动验证清单。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。Copyright © 2026 [JuanWithJunJie](https://github.com/JuanWithJunJie)。
