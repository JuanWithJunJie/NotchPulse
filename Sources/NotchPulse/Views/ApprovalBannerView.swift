import SwiftUI

struct ApprovalBannerView: View {
    @EnvironmentObject var state: AppState
    let approval: PendingApproval

    private var session: AgentSession? {
        state.sessions.first { $0.id == approval.sessionId }
    }

    private var queueCount: Int { state.pendingApprovals.count }
    private var currentIndex: Int {
        min(max(0, state.selectedApprovalIndex), max(0, queueCount - 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header row: shield icon, title, tool badge, queue switcher
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.95, green: 0.72, blue: 0.25).opacity(0.18))
                        .frame(width: 24, height: 24)
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 0.98, green: 0.78, blue: 0.34))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(approval.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.95))
                        .help(approval.title)
                    if let session, session.title != approval.title {
                        Text(session.title)
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.70))
                            .help(session.title)
                    }
                }
                .lineLimit(1)

                if let tool = approval.toolName, !tool.isEmpty {
                    Text(tool)
                        .lineLimit(1)
                        .help(tool)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.40))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(red: 0.95, green: 0.72, blue: 0.25).opacity(0.16))
                        )
                }

                Spacer(minLength: 4)

                // Queue pagination controls when > 1 pending approval
                if queueCount > 1 {
                    HStack(spacing: 4) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                state.selectNextApproval(delta: -1)
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("上一条审批")

                        Text("\(currentIndex + 1)/\(queueCount)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(red: 0.98, green: 0.82, blue: 0.46))

                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                state.selectNextApproval(delta: 1)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("下一条审批")
                    }
                }
            }

            // Syntax-highlighted command / detail preview pill
            if !approval.detail.isEmpty {
                ViewThatFits(in: .vertical) {
                    detailText
                    VStack(alignment: .leading, spacing: 2) {
                        ScrollView(.vertical) { detailText }
                        Text("滚动查看完整内容")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.68))
                            .padding([.leading, .bottom], 6)
                    }
                }
                .frame(maxHeight: 126)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.black.opacity(0.42))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.white.opacity(0.07), lineWidth: 1)
                        )
                )
            }

            // Footer action row: keyboard hints + Jump / Deny / Allow
            HStack(spacing: 6) {
                if !approval.isReadOnlyJump {
                    Text(HotKeyService.shared.isRegistered ? "点击或按 ⌥Space 聚焦" : "点击面板聚焦")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.65))
                    keyCap("↵")
                    Text("允许")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.42))
                    keyCap("⎋")
                    Text("拒绝")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.42))
                }

                Spacer(minLength: 6)

                if let targetApp = approval.targetApp ?? session?.jumpTargetApp, !targetApp.isEmpty {
                    Button {
                        if let session, session.jumpTargetApp == targetApp {
                            state.jumpToSession(session)
                        } else if !WindowJumpService.shared.jump(appName: targetApp, windowHint: nil) {
                            state.showToast("未找到运行中的 \(targetApp)")
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.forward.app")
                                .font(.system(size: 10))
                            Text("跳转")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(.white.opacity(0.76))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("跳转到 \(targetApp)")
                }

                if !approval.isReadOnlyJump {
                    Button {
                        guard state.activeApproval == approval else { return }
                        state.resolveApproval(id: approval.id, decision: .deny)
                    } label: {
                        Text("拒绝")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.84))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white.opacity(0.10))
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        guard state.activeApproval == approval else { return }
                        state.resolveApproval(id: approval.id, decision: .allow)
                    } label: {
                        Text("允许")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color(red: 0.12, green: 0.09, blue: 0.02))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color(red: 0.96, green: 0.78, blue: 0.40))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.18, green: 0.14, blue: 0.07).opacity(0.88),
                            Color(red: 0.11, green: 0.09, blue: 0.055).opacity(0.90)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color(red: 0.95, green: 0.74, blue: 0.30).opacity(0.40), lineWidth: 0.9)
                )
        )
    }

    private var detailText: some View {
        // Preserve every line. For large payloads skip token styling, which
        // otherwise rebuilds thousands of attributed runs on each HUD update.
        Text(approval.detail.utf8.count > 4096 ? AttributedString(approval.detail) : highlightedCommand(approval.detail))
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundColor(.white.opacity(0.86))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
    }

    private func keyCap(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundColor(.white.opacity(0.65))
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(Color.white.opacity(0.09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                    )
            )
    }

    /// Lightweight token-based syntax tinting for shell commands & tool arguments.
    private func highlightedCommand(_ command: String) -> AttributedString {
        var result = AttributedString()
        let tokens = command.split(separator: " ", omittingEmptySubsequences: false)
        var expectCommandVerb = true

        for (index, rawToken) in tokens.enumerated() {
            if index > 0 { result.append(AttributedString(" ")) }
            let token = String(rawToken)
            var part = AttributedString(token)

            if ["&&", "||", "|", ";", ">", ">>"].contains(token) {
                part.foregroundColor = Color(red: 0.96, green: 0.56, blue: 0.42)
                expectCommandVerb = true
            } else if expectCommandVerb {
                part.foregroundColor = Color(red: 0.48, green: 0.80, blue: 1.0)
                expectCommandVerb = false
            } else if token.hasPrefix("-") {
                part.foregroundColor = Color(red: 0.82, green: 0.66, blue: 1.0)
            } else if token.hasPrefix("/") || token.hasPrefix("./") || token.hasPrefix("~/") || token.contains("/") {
                part.foregroundColor = Color(red: 0.45, green: 0.88, blue: 0.64)
            } else if token.hasPrefix("\"") || token.hasPrefix("'") {
                part.foregroundColor = Color(red: 0.98, green: 0.82, blue: 0.46)
            } else {
                part.foregroundColor = Color.white.opacity(0.86)
            }

            result.append(part)
        }
        return result
    }
}
