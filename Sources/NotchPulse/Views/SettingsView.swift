import SwiftUI
import AppKit

private enum SettingsTab: String, CaseIterable {
    case general = "通用"
    case sources = "监听源"
    case hooks = "Hooks & 测试"
}

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedTab: SettingsTab = .general

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar
            Divider().background(Color.white.opacity(0.1))
            activeTabContent
        }
        .padding(12)
        .background(cardBackground)
        .padding(.horizontal, 14)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(Color.white.opacity(0.045))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 1)
            )
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(SettingsTab.allCases, id: \.self) { tab in
                    tabButton(tab)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )

            Spacer()

            Text(state.serverRunning ? ":\(String(state.serverPort)) 在线" : "HTTP 离线")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(state.serverRunning ? Color(red: 0.32, green: 0.86, blue: 0.56) : .orange)
        }
    }

    private func tabButton(_ tab: SettingsTab) -> some View {
        let active = selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedTab = tab
            }
        } label: {
            Text(tab.rawValue)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundColor(active ? .white : .white.opacity(0.55))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? Color.white.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var activeTabContent: some View {
        switch selectedTab {
        case .general:
            generalTab
        case .sources:
            sourcesTab
        case .hooks:
            hooksTab
        }
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Toggle("提示音（任务完成 / 待审批）", isOn: $state.soundEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))
                Spacer()
                Toggle("新事件自动轻探提示", isOn: $state.autoPeekOnEvents)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))
            }

            HStack {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.toggleLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.86))

                Text("(\(LaunchAtLoginService.shared.statusDescription))")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.42))

                Spacer()

                HStack(spacing: 4) {
                    Text("全局呼出")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                    Text(HotKeyService.shared.isRegistered ? "⌥Space" : "⌥Space 不可用")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.82))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.09)))
                }
            }

            // Sound theme selector + volume & preview
            HStack(spacing: 6) {
                Text("音效风格")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.68))
                    .frame(width: 66, alignment: .leading)

                HStack(spacing: 4) {
                    ForEach(SoundTheme.allCases, id: \.self) { theme in
                        let selected = state.soundTheme == theme
                        Button {
                            state.soundTheme = theme
                            if state.soundEnabled {
                                SoundService.shared.playStepDone()
                            }
                        } label: {
                            Text(theme.rawValue)
                                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                .foregroundColor(selected ? .white : .white.opacity(0.58))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(selected ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    previewChip("完成") { SoundService.shared.playTaskCompleted() }
                    previewChip("待处理") { SoundService.shared.playApprovalRequested() }
                    previewChip("微触") { SoundService.shared.playClick() }
                }
            }

            HStack(spacing: 8) {
                Text("提示音音量")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.68))
                    .frame(width: 66, alignment: .leading)
                Slider(value: $state.soundVolume, in: 0.15...1.0, step: 0.05)
                    .controlSize(.mini)
                Text("\(Int(state.soundVolume * 100))%")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.white.opacity(0.62))
                    .frame(width: 34, alignment: .trailing)
            }

            // Hover sensitivity sliders
            VStack(spacing: 6) {
                HStack {
                    Text("悬停展开延迟")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.68))
                        .frame(width: 78, alignment: .leading)
                    Slider(value: $state.hoverExpandDelayMs, in: 20...180, step: 15)
                        .controlSize(.mini)
                    Text("\(Int(state.hoverExpandDelayMs))ms")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.white.opacity(0.62))
                        .frame(width: 42, alignment: .trailing)
                }

                HStack {
                    Text("移出缩回延迟")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.68))
                        .frame(width: 78, alignment: .leading)
                    Slider(value: $state.hoverCollapseDelayMs, in: 120...500, step: 20)
                        .controlSize(.mini)
                    Text("\(Int(state.hoverCollapseDelayMs))ms")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.white.opacity(0.62))
                        .frame(width: 42, alignment: .trailing)
                }
            }
            Divider().background(Color.white.opacity(0.08))

            Toggle("显示超过 24 小时未活跃的会话", isOn: $state.showInactiveSessions)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.86))
                .help("仅显示仍被监听的会话。隐藏会话不会删除历史记录或影响额度统计。")

            Toggle("按最近更新排序", isOn: $state.sortSessionsByRecency)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.86))
            Text("仅改变会话列表顺序。关闭时优先显示待处理会话。")
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.65))

            Toggle("将回复末尾的问句也标为待处理", isOn: $state.inferReplyQuestions)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.86))
                .help("仅从本地日志推断。关闭后仍会显示明确的问询和审批。")

            HStack(spacing: 8) {
                let trusted = WindowJumpService.shared.isAccessibilityTrusted
                Circle()
                    .fill(trusted ? Color(hex: 0x3DDB8F) : Color(hex: 0xFABD3D))
                    .frame(width: 6, height: 6)
                Text(trusted ? "辅助功能已授权，可定位应用窗口和会话" : "辅助功能未授权，部分会话仅能切换应用")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.80))
                Spacer()
                if !trusted {
                    actionButton("前往系统设置", icon: "hand.raised.fill") {
                        WindowJumpService.shared.openAccessibilitySettings()
                    }
                }
            }
        }
    }

    private var sourcesTab: some View {
        VStack(alignment: .leading, spacing: 9) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                Toggle("Antigravity 本地日志", isOn: $state.monitorAntigravity)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))

                Toggle("Claude Code 本地日志", isOn: $state.monitorClaudeLocal)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))

                Toggle("Codex 本地会话", isOn: $state.monitorCodexLocal)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))

                Toggle("DeepSeek Harness", isOn: $state.monitorDeepSeek)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))

                Toggle("iTerm2 活跃 Tab 同步", isOn: $state.monitorITerm2)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.86))
            }

            Divider().background(Color.white.opacity(0.08))

            HStack(spacing: 8) {
                Text("联网同步订阅额度和余额")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                Spacer()
                actionButton(state.isRefreshingQuota ? "同步中…" : "立即同步", icon: "arrow.clockwise") {
                    if state.soundEnabled { SoundService.shared.playClick() }
                    state.onRequestQuotaRefresh?()
                }
                .disabled(state.isRefreshingQuota || !AppState.quotaProviders.contains { state.quotaAccess(for: $0).canRefresh })
                .help("同步所有已启用的额度来源")
            }

            Text("开启后约每 90 秒使用本机登录凭据或 API 密钥访问对应服务。Antigravity 通过 agy usage 同步。关闭联网同步仍可使用上方的本地日志。")
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 7) {
                Toggle("Antigravity", isOn: $state.monitorAgyQuota)
                Toggle("Codex", isOn: $state.syncCodexQuota)
                Toggle("Claude Code", isOn: $state.syncClaudeQuota)
                Toggle("DeepSeek 余额", isOn: $state.syncDeepSeekQuota)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 11.5))
            .foregroundColor(.white.opacity(0.86))

            QuotaProviderSwitcher()
        }
    }

    private var hooksTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本地接口：http://127.0.0.1:\(String(state.serverPort))/api/event  |  /api/claude-hook")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.white.opacity(0.55))

            HStack(spacing: 8) {
                actionButton("复制 Claude Hooks 配置", icon: "doc.on.doc") {
                    copyClaudeHookSnippet()
                }

                Spacer()

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("退出")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Color(red: 0.98, green: 0.50, blue: 0.50))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.red.opacity(0.14))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func previewChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.84))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.09)))
        }
        .buttonStyle(.plain)
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(.white.opacity(0.86))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
    }

    private func copyClaudeHookSnippet() {
        let hookScriptPath = Bundle.main.url(forResource: "claude-hook", withExtension: "sh")?.path
            ?? "/Applications/NotchPulse.app/Contents/Resources/claude-hook.sh"
        guard FileManager.default.isExecutableFile(atPath: hookScriptPath),
              let snippet = try? ClaudeHookConfiguration.snippet(path: hookScriptPath, port: state.serverPort) else {
            state.showToast("未找到可用的 Hook 脚本，请使用打包的 NotchPulse.app")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snippet, forType: .string)
        state.showToast("已复制 Claude Code settings.json 配置")
    }
}

enum ClaudeHookConfiguration {
    static func snippet(path: String, port: UInt16) throws -> String {
        let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let command = "NOTCHPULSE_PORT=\(port) \(quoted)"
        var events: [String: Any] = [:]
        for event in ["UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                      "PermissionRequest", "Stop", "StopFailure", "Interrupt", "SessionEnd"] {
            var hook: [String: Any] = ["type": "command", "command": command]
            if event == "PermissionRequest" { hook["timeout"] = 130 }
            events[event] = [["hooks": [hook]]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["hooks": events],
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}
