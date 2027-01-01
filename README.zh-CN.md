<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/art/midnight.svg" />
  <source media="(prefers-color-scheme: light)" srcset="docs/art/sunset.svg" />
  <img src="docs/art/sunset.svg" width="100%" alt="NotchPulse · 刘海里的饭团伙伴举起提醒" />
</picture>

[English](README.md) · **[下载应用](https://github.com/JuanWithJunJie/NotchPulse/releases/latest)** · [同步审批](#接入-claude-code-同步审批-hooks) · [API](#本地-http-api)

**NotchPulse** 把编程助手的状态放在 MacBook 刘海旁。面板收起时，精灵跟随优先会话。外接显示器上，精灵会出现在屏幕顶部中央。

任务完成、需要输入或等待审批时，面板自动展开 **10 秒**，键盘焦点仍留在编辑器里。错过了提醒，按 **⌥ Space** 就能再看一眼。

## 快速开始

1. 在 macOS 14 或更高版本上，[下载安装包](https://github.com/JuanWithJunJie/NotchPulse/releases/latest)或[从源码编译](#从源码编译)。首次打开前请阅读[签名说明](#下载应用)。
2. 打开「设置 → 监听源」，勾选你使用的客户端。如果只想读取本地数据，关闭所有联网同步开关，包括默认开启的 Antigravity。
3. 进入「设置 → 通用 → 效果预览」，先听听完成提示音，看看伙伴收到审批请求时的动作。

本文介绍 `main` 分支。发布包中的伙伴、设置和集成选项可能较少。

## 试发一条本地通知

启动当前分支构建的应用，在终端里执行下面两条命令。即使还没连接编程助手，也可以测试。

```bash
curl -fsS http://127.0.0.1:17890/health
curl -fsS http://127.0.0.1:17890/api/event \
  -H 'Content-Type: application/json' \
  -d '{"id":"demo-tests","source":"Webhook","title":"Unit tests","state":"completed"}'
```

展开面板，找到 **Unit tests**。要移除这条记录，用同一个 ID 再发送一次请求，并将 `closed` 设为 `true`。

## 核心特性

- **回到对应窗口。** 点会话可切换到客户端或对应的 iTerm2 窗格。追踪长任务时可以固定面板，步骤全部完成后清单自动收起。
- **按精灵认出 Agent。** Codex 用猫耳机甲，DeepSeek 用圆肚鲸，Antigravity 用双子星，Claude Code 用静态小螃蟹，iTerm2 用口袋终端，Webhook 用信使。蓝色代表运行，琥珀色代表待处理，绿色代表完成，红色代表出错，灰色代表空闲。
- **预览五种状态。** 在「设置 → 伙伴」中点选精灵和状态。开启系统的「减少动态效果」即可停用循环动效。关闭「按 Agent 显示软糖精灵」可恢复原来的像素伙伴，仍可选择饭团课长、气鼓河豚、八爪码农和暴走萝卜。
- **决定哪些事值得响一声。** 默认音效是「琉璃」，也能选「街机」「灵动」「竹韵」或「微触」。打开「仅重要提醒」后，只有任务完成或需要你处理时才响。静音时仍能看动作。
- **找彩蛋。** 在预览或空列表里点三次伙伴，依次触发爱心、流星和角色专属彩蛋。静态小螃蟹显示独立图标。「琉璃」和「街机」会随角色改变音效，循环动作不发声。

应用使用 SwiftUI 和 AppKit 实现，无第三方 Swift 包依赖。

## 支持的来源

| 来源 | 可查看或执行的操作 |
| --- | --- |
| **Antigravity** | 查看对话标题、任务清单、确认请求和官方额度。 |
| **Claude Code** | 跟踪任务和 API 错误。接入 Hooks 后可在刘海里允许或拒绝工具请求。 |
| **Codex** | 查看会话标题、计划、输入和审批请求，跳转到对应客户端。 |
| **DeepSeek Harness** | 跟踪流式输出、待办清单和操作卡片，切回对应应用。 |
| **iTerm2** | 按会话 ID、终端设备或唯一标题定位窗格。 |
| **自定义脚本** | 通过 `/api/event` 推送任务和审批卡，通过 `/api/quota` 推送用量。 |

<details>
<summary>查看数据来源与文件路径</summary>

- **Antigravity** · 本地 `transcript.jsonl`、`annotations/*.pbtxt`、`conversation_summaries.db` 与 `agy usage --json`
- **Claude Code** · `~/.claude/projects/*/*.jsonl`、Claude Desktop 会话与本地 Hook 桥接（`:17890`）
- **Codex** · `~/.codex/sessions/**/*.jsonl[.zst]` + `state_5.sqlite` & `thread_history_1.sqlite`
- **DeepSeek Harness** · `~/.dsh/sessions/*/*/session.v4.jsonl.zstd` + `session_projcache`（兼容旧版 `~/.deepseek`）
- **iTerm2** · Apple Events 终端会话读取
- **自定义脚本** · 本地 HTTP API（`127.0.0.1:17890`）

</details>

## 安装使用

### 下载应用

1. 前往 [GitHub Releases](https://github.com/JuanWithJunJie/NotchPulse/releases) 下载最新 `NotchPulse-v*.zip`。
2. 解压后将 `NotchPulse.app` 拖入 `/Applications` 文件夹。
3. 发布包采用本地 ad-hoc 签名，未经 Apple 公证。请先核对下载来源。遇到系统提示时，请参阅 [Apple 安全打开应用指南](https://support.apple.com/zh-cn/102445)。

### 从源码编译

需要 macOS 14.0+ 和 Xcode Command Line Tools（Swift 5.9+）。
*若需监控 DeepSeek Harness 0.2.x 或 Codex `.zst` 压缩日志，建议先执行 `brew install zstd`。*

```bash
git clone https://github.com/JuanWithJunJie/NotchPulse.git
cd NotchPulse
swift test
./scripts/build-app.sh
open dist/NotchPulse.app
```

构建脚本会验证签名并保留已有安装。首次安装可用 `./scripts/build-app.sh --install`。升级时请退出应用，在 Finder 中替换旧版本。应用移到最终位置后再复制 Hook 配置。

开发调试时可以跳过打包，直接运行应用。

```bash
swift run
```

## 接入 Claude Code 同步审批 Hooks

把应用移到最终安装位置后再配置。收到 Claude Code 的 `PermissionRequest` 时，就能直接在刘海里选「允许」或「拒绝」。

1. 打开 NotchPulse 右上角的「设置」。
2. 点击 **「复制 Claude Code Hooks 配置」**。
3. 将复制出的 `hooks` 字段合并到 `~/.claude/settings.json` 即可。

自动展开和悬停不会抢走当前应用的键盘焦点。可直接点选决定，或按 ⌥Space 聚焦审批卡，用 ←/→ 切换请求，回车允许，Esc 拒绝。设置和额度详情页禁用审批快捷键。10 秒后悬浮岛收起，同步审批仍可等待至 120 秒，超时返回拒绝。若桥接服务离线，脚本不返回决定，由 Claude Code 自行处理权限请求。参见 [Claude Code Hooks 文档](https://code.claude.com/docs/en/hooks#permissionrequest)。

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

## 本地 HTTP API

服务监听 `127.0.0.1:17890`。本机进程可以免认证读取状态和发送事件，请勿转发此端口。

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

下面的命令会显示一条构建任务。实际构建由你自己的脚本执行。

```bash
curl http://127.0.0.1:17890/api/event \
  -H 'Content-Type: application/json' \
  -d '{"id":"custom-build-1","title":"夜间构建","state":"running","tasks":[{"title":"编译","status":"done"},{"title":"集成测试","status":"in_progress"}]}'
```

## 项目结构

[应用入口](Sources/NotchPulse/App) · [本地服务](Sources/NotchPulse/Services) · [界面与伙伴](Sources/NotchPulse/Views) · [测试](Tests/NotchPulseTests)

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

---

[Jero](https://github.com/JuanWithJunJie) · [设计规范](DESIGN.md) · 想让两个模型分工写代码和审查补丁？试试 [multi-agent-dev](https://github.com/JuanWithJunJie/multi-agent-dev)。
