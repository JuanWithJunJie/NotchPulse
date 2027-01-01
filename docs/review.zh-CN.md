# NotchPulse 代码审查与验收

审查基线为 [`66e32dd`](https://github.com/JuanWithJunJie/NotchPulse/tree/66e32dd)。覆盖该版本全部 21 个应用 Swift 文件、`Package.swift`（合计 7,434 行 Swift）、两个 Shell 脚本，以及中英文说明、设计约定、资源引用和打包路径。下文行号均指基线。

## 产品判断

NotchPulse 最有价值的场景是多会话并行时，用户能把注意力留在当前任务，等到确实需要回复才切换。**一次误批比一次漏报更难挽回。** 修复顺序因此是先确保每次授权对应屏幕上的操作，再保证等待状态与用量可信，最后减少常驻成本并让构建可复验。

值得保留的设计有三处。

- `NotchWindowController` 读取屏幕安全区和两侧可用区域，`TopBarView` 留出摄像头空间。常驻指示、10 秒自动展开、主动固定三种模式照顾了不同的注意力需求。
- `AgentSession` 和 `TaskStep` 把不同来源的状态统一起来。`SessionCardView` 和 `TaskListView` 只在有未完成事项时展开进度，优先显示进行中和失败步骤。
- `AppState` 在主线程集中管理界面状态，采集在后台执行。SwiftPM 没有第三方包，SQLite 以只读方式打开。已有日志可以提供只读提醒，主动接入 Hook 才能同步回传决定。

## 发现、需求与验收

P1 表示可能误授权、暴露信息、崩溃或错过需要干预的事件。P2 表示可能误导用户、增加常驻开销或造成交付风险。置信度衡量基线证据充分程度。自动化用例位于 [Tests/NotchPulseTests](../Tests/NotchPulseTests)。

| 优先级与置信度 | 基线证据与影响 | 本次设计和验收依据 |
| --- | --- | --- |
| P1 · 10/10 | `NotchRootView.swift:351` 显示同会话第一条审批，`NotchWindowController.swift:255` 回车处理当前索引。自动展开还会抢焦点。 | 固定展示唯一的当前审批。键盘须已聚焦、卡片已显示、请求内容一致。设置、额度、长按及组合键暂停决策。见 `UIBehaviorTests.testShortcutsRequireFocusAndVisibleRequest`。 |
| P1 · 10/10 | `AppState.swift:413–465` 重复 ID 可覆盖回调，提前清掉同会话其他等待。`LocalWebhookServer.swift:331–344` 同一审批触发两次提示。 | 保留当前选择，新请求排在队尾。冲突在写会话前返回 409。超时、断开或任务结束回收回调，每条请求至多一次决定。见 `AppStateTests.testQueueKeepsSelectionAndResolvesEachRequestOnce` 和 `WebhookTests`。 |
| P1 · 10/10 | `ApprovalBannerView.swift:82–85` 只显示首行。`LocalWebhookServer.swift:432–439` 文件编辑只显示文件名。 | 短命令按内容适配，长命令可滚动、可选择。多字段操作展示完整参数。见 `RenderSmokeTests` 和 `WebhookTests.testFileApprovalShowsEditedContentAndStopCancelsTheRequest`。 |
| P1 · 10/10 | `LocalWebhookServer.swift:17–20,58–117` 只指定端口，未落实回环约束。请求缺少上限，半包可被提前处理，健康探测返回会话标题。 | 仅绑定 127.0.0.1，限制连接、请求时长及大小，拒绝歧义长度和浏览器来源。`/health` 只报告存活。`HTTPRequestTests` 检查分片和错误输入，`WebhookTests.testLoopbackHealthAndStatus` 用 lsof 核对实际监听地址。 |
| P1 · 9/10 | `claude-hook.sh:14–26` 在整个载荷里搜索事件名，把正文放进命令参数。`SettingsView.swift:337–349` 拼接路径，未处理路径引号和端口。 | 解析顶层事件名，通过标准输入传输，只输出合法的允许或拒绝决定。配置按 Shell 和 JSON 两层转义，超时依次为 120、125、130 秒。见 `WebhookTests.testBundledScriptReturnsOnlyClaudeDecision` 和配置测试。 |
| P1 · 9/10 | `WindowJumpService.swift:28–54` 模糊匹配进程，将外部名称拼入 AppleScript。 | 只按准确的运行应用名或 Bundle ID 激活，未运行时仅尝试已知客户端。iTerm2 脚本固定，传入独立的字符串参数。见 `UIBehaviorTests.testJumpTreatsTabHintAsOneLiteralArgument`。 |
| P1 · 10/10 | `AppState.swift:278–319,359–388` 被隐藏或与 Hook 重复的会话仍触发通知。先遍历到的新问询也可能被更旧的覆盖。 | 各源在读取前检查开关，返回时再次检查。重新开启首轮静默，同轮等待优先、同类取最新，暂时消失后不重放。见 `AppStateTests` 的关闭、去重、短暂缺失与排序测试。 |
| P1 · 10/10 | `LocalWebhookServer.swift:324`、`MultiAgentMonitor.swift:296,633–678,1553` 其他工具结果会清掉问询，取消后还可能显示运行。`AntigravityMonitor.swift:634` 结束标签在前时可构造无效范围。 | 日志和 Hook 按调用 ID 关联结果，审批结束后恢复其他待答问题。区分中断和新轮次，在起点之后查找结束标签。见 `MonitorTests` 和 `WebhookTests.testParallelHooksKeepQuestionsUntilTheirOwnResult`。 |
| P2 · 9/10 | `MultiAgentMonitor.swift:150,199,540,564,699,1647` 先截取最近会话会挤掉问询，长日志全量读取，元数据更新可能覆盖真实请求。 | 按状态再按时间排序，首尾分段取样，逐行容忍半写记录，合并 SQLite 标题与归档信息。使用 3 MB 非压缩、5 MB 压缩前数据及临时数据库验收。 |
| P2 · 10/10 | `AntigravityMonitor.swift:101–124` 将滚动用量和文件一起缓存，文件不再更新时过期用量仍在。 | 缓存按时间排序的累计值，每轮按当前时间重算两个窗口。见 `MonitorTests.testAntigravityCachedUsageExpiresWithoutFileWrites`。 |
| P2 · 10/10 | `AgyQuotaService.swift:88–98,141–175` 等待进程退出才读管道，缺失额度可能显示为满额或复制其他窗口。`UsageDetailView.swift:47` 无分组时始终加载。 | 边运行边读，限制输出与时间。区分官方、自定义和本地统计。缺值显示 `--`，失败可回退，官方同步可独立关闭。见 `QuotaTests`、`AppStateTests.testQuotaSourcePriorityAndFallback` 和 `WebhookTests.testInvalidQuotaCannotReplaceCustomSnapshot`。 |
| P2 · 9/10 | `NotchRootView.swift:346` 选中项可能落到前八条之外，长列表被截。`AgentModels.swift:129` 在 45 至 59 秒显示 0 分钟。 | 选中项保留在列表中，超长内容可滚动。定期刷新相对时间，iTerm2 空闲时不再编造时间。见 `UIBehaviorTests.testSelectedEventRemainsVisibleAfterRanking` 和 `AppStateTests`。 |
| P2 · 9/10 | `SoundService.swift:29,236` 启动重写音效，多个播放器可能重叠。`NotchPulseApp.swift:25` 常驻高时效模式，主监控队列还可能等待 Apple Events。 | 按需生成缓存，重要通知优先，移除常驻最高时效要求，独立轮询 iTerm2。检查快捷键注册、登录项真实状态及减少动态效果。声音优先级见 `UIBehaviorTests`，真机验证项见下。 |
| P2 · 10/10 | `Package.swift:12–17` 无测试目标。`build-app.sh:65–85` 忽略签名失败并自动删除已安装应用。说明与安装、联网和声音行为不一致。 | SwiftPM 增加测试目标，macOS CI 运行测试和发布打包。脚本验证签名，默认只输出到 dist，显式安装也不会替换已有应用。同步两个 README 和设计文档。 |

## 验收方法与边界

在 macOS 上运行以下命令。安装 zstd 后会执行两项压缩日志用例，未安装时这两项明确跳过。

```bash
swift test
swift test -c release
bash -n scripts/claude-hook.sh
bash -n scripts/build-app.sh
./scripts/build-app.sh
codesign --verify --deep --strict dist/NotchPulse.app
```

测试使用临时偏好域、合成日志、临时 SQLite 和随机回环端口。Hook 测试实际运行仓库脚本。离屏检查覆盖收起态、设置、缺失额度、同会话多审批、两行命令和四十行命令。未采集真实用户会话，也未向外部 Agent 发送审批。

- **权限与真机**。在有刘海和外接显示器上分别检查全屏、切换桌面、睡眠唤醒。原应用输入时触发审批，确认焦点保留。显式聚焦后分页，核对操作再按回车或 Esc。用真实 iTerm2 验证授权、拒绝授权和重名标签，另验登录项与音效。
- **数据边界**。本机 HTTP 信任同机进程，无调用方身份认证。不能将该端口转发到外网。日志推断和终端标题匹配仍有不确定性。[Claude 的 PermissionRequest](https://code.claude.com/docs/en/hooks#permissionrequest-input) 不带调用 ID，拒绝时只在同名问询唯一时清除，歧义时等待后续结果或轮次结束。日志开关只控制该来源后续扫描，已启动的外部调用可能运行至截止时间。
- **资源边界**。Claude、Codex 取文件开头 512 KiB 和末尾 2 MiB，再按来源检查最近记录。超出采样范围的历史任务可能不完整。zstd 解压需遍历压缩流。Antigravity 文件变动后仍会重读该文件。后续应在大规模真实工作区测量 CPU、内存与耗电，再判断是否引入增量索引。

## 本地改动的二次审查与整合

以 `66e32dd` 上的 13 个已修改 Swift 文件和 2 个新增服务为输入，与第一轮审查后的 [`beccdca`](https://github.com/JuanWithJunJie/NotchPulse/tree/beccdca) 做三方合并。本节行号指整合前的本地文件，表中的测试名指合并后的版本。

10 个文件需要手动处理冲突。状态和事件链涉及 `AppState`、`LocalWebhookServer`、`MultiAgentMonitor`、`AntigravityMonitor`，服务涉及 `AgyQuotaService`、`WindowJumpService`，界面涉及 `ApprovalBannerView`、`SettingsView`、`TopBarView`、`UsageDetailView`。另核对了自动合并的 `NotchPulseApp`、`AgentModels` 和 `NotchWindowController` 的启动、字段与键盘事件。新增的 `SessionLivenessService` 负责存活证据，`SubscriptionQuotaService` 负责调度，账户请求、数值解析和本地统计分离到独立文件。

| 优先级 | 本地版本的风险 | 合并后的规则与验收 |
| --- | --- | --- |
| P1 | `AppState.swift:447–508` 批量清理会话可能改变当前审批，未完成的回调可能一直等待。 | 明确关闭时逐条拒绝该会话的未决请求，保留其他会话的选择。Claude 的 Stop 只结束一轮，SessionEnd 移除会话，旧日志不能立即恢复它。推断清理保护待审批项，通用 Webhook 可来自远程。见 `IntegrationStateTests`、`WebhookTests`。 |
| P1 | `SessionLivenessService.swift:118–158,367,488` 检查过多进程参数，异常 PID 可能溢出，数据库访问可能回退为可写。 | 只检查当前用户相关进程，按已开启的来源采集。核对 Claude 注册信息、Codex 写锁、DeepSeek 归档与投影、Antigravity 结束状态。数据库保持只读，保留已关闭会话对历史用量的贡献。见 `LivenessTests` 和 `MonitorTests`。 |
| P1 | `WindowJumpService.swift:43–53,236–246,371–416` 跳转链接与会话归属缺少交叉校验，模糊匹配可能按错控件。 | 校验客户端签名、链接格式及会话标识。侧栏要求唯一会话行，展开按钮必须有明确语义或折叠状态。iTerm2 依次尝试窗格标识、终端设备、唯一标题。歧义时只激活客户端或报告无法定位。见 `IntegratedUITests` 和 `UIBehaviorTests`。 |
| P1 | `SubscriptionQuotaService.swift:37–147,407–414,483–525,707–724` 账户请求、凭据访问与启动轮询耦合，用户难以单独选择联网来源。 | Codex、Claude、DeepSeek 联网按平台主动开启，Antigravity 保留原有开关。账户查询只使用固定 HTTPS 端点，禁用重定向和持久缓存，限制响应大小。切换开关取消在途刷新，晚到结果不能覆盖新设置。见 `SubscriptionTests`。 |
| P2 | `SubscriptionQuotaService.swift:278–321,543–555,651–700,785–801,838–902` 缺失或失效的窗口易与真实零值混淆，重复消息影响统计。 | 逐窗口判断失效时间和有效范围，保留真实零值。Claude 按消息去重，Codex 从近期记录回退，DeepSeek 估算 Token 与账户余额分开。agy 输出受限且已返回完整结果时无需等进程自行退出。见 `SubscriptionTests`、`QuotaTests`。 |
| P2 | `AppState.swift:510–547` 平台间的状态可能互相覆盖，刷新失败后旧额度遮挡可用数据。 | 各平台独立刷新与回退。自定义推送保留到同平台成功同步或重启。展开后每 3.5 秒轮换，悬停、设置和详情暂停。见 `IntegrationStateTests.testCarouselPausesAndSourcesStayIndependent` 和 `IntegratedUITests`。 |
| P2 | `AppState.swift:304–309` 按时间排序会把仍在等回复的会话挤到列表下方。两版对普通问句的提醒也不同。 | 默认待处理优先，可切换为最近更新优先。默认只识别明确问询，可按需启用回复末尾问句识别，推断结果不能生成审批。见 `IntegrationStateTests.testBothSessionOrdersRemainAvailable`、`testTextQuestionDetectionIsOptionalAndCannotCreateApprovals`。 |

**复验结果**。本地 Debug 和 Release 分别通过 77 项测试，较第一轮新增 35 项。发布包通过签名、Info.plist、可执行权限及资源一致性检查。另用合成数据离屏查看了 Claude 分模型额度、DeepSeek 余额和设置页。

**仍需真机核对**。测试使用模拟账户响应和凭据，未访问真实账户余额或操作真实客户端。外部客户端更新可能改变链接、辅助功能结构及账户字段。缺少注册信息、锁和可识别进程的会话可能漏检。请对照真实账户检查窗口重置、客户端跳转及拒绝授权后的回退。上节的多屏和能耗验证仍适用。
