import SwiftUI

struct NotchShape: Shape {
    var topFlareRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topFlareRadius, bottomCornerRadius) }
        set {
            topFlareRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let t = min(topFlareRadius, rect.height / 2, rect.width / 6)
        let b = min(bottomCornerRadius, rect.height / 2, (rect.width - 2 * t) / 2)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        path.addQuadCurve(
            to: CGPoint(x: rect.minX + t, y: rect.minY + t),
            control: CGPoint(x: rect.minX + t, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
            control: CGPoint(x: rect.minX + t, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
            control: CGPoint(x: rect.maxX - t, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - t, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

struct MiniPulseWaveform: View {
    let color: Color
    @State private var phase: Bool = false

    var body: some View {
        HStack(spacing: 1.8) {
            Capsule()
                .fill(color)
                .frame(width: 2, height: phase ? 9 : 4)
            Capsule()
                .fill(color)
                .frame(width: 2, height: phase ? 5 : 11)
            Capsule()
                .fill(color)
                .frame(width: 2, height: phase ? 10 : 5)
        }
        .frame(height: 12)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
    }
}

struct NotchRootView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onVisualSizeChanged: (CGSize) -> Void
    var onCollapse: () -> Void
    var onTapCollapsed: () -> Void
    var onApprovalVisibilityChanged: (PendingApproval, Bool) -> Void

    /// Strictly prioritizes live actionable states for the collapsed notch ears:
    /// 1. Waiting / Asking (问询) -> amber asking pixel animation
    /// 2. Running (运行中) -> blue working pixel animation + live waveform
    /// 3. Recently Completed (完成) -> emerald celebrating pixel animation
    private var primarySessionForEar: AgentSession? {
        if let waiting = state.sessions.first(where: { $0.state == .waitingApproval }) {
            return waiting
        }
        if let running = state.sessions.first(where: { $0.state == .running }) {
            return running
        }
        if state.hasRecentlyCompleted, let done = state.sessions.first(where: { $0.state == .completed }) {
            return done
        }
        return state.activeSession ?? state.sessions.first
    }

    private var earActivityState: SessionActivityState {
        if state.waitingHumanCount > 0 { return .waitingApproval }
        if state.sessions.contains(where: { $0.state == .running }) { return .running }
        if state.hasRecentlyCompleted { return .completed }
        // Return cleanly to serene resting idle once nothing is running/waiting/recently completed.
        return .idle
    }

    /// ALWAYS keep the sleek notch ears visible so the companion never looks vanished/hidden!
    private var shouldShowEars: Bool { true }

    private var collapsedWidth: CGFloat {
        let base = state.hasHardwareNotch ? state.hardwareNotchWidth : 154
        if shouldShowEars {
            return base + 118
        }
        return state.hasHardwareNotch ? base : 138
    }

    private var collapsedHeight: CGFloat {
        state.hasHardwareNotch ? max(30, state.hardwareNotchHeight) : 28
    }

    private var expandedWidth: CGFloat {
        state.hasHardwareNotch ? max(560, state.hardwareNotchWidth + 368) : 520
    }

    private var topFlare: CGFloat {
        state.isExpanded ? 14 : 8
    }

    private var bottomRadius: CGFloat {
        state.isExpanded ? 20 : 12
    }

    private var notchShape: NotchShape {
        NotchShape(topFlareRadius: topFlare, bottomCornerRadius: bottomRadius)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Dynamic intrinsic container: NEVER manually clips expanded height!
            Group {
                if state.isExpanded {
                    expandedContent
                        .frame(width: expandedWidth - topFlare * 2)
                        .padding(.horizontal, topFlare)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    collapsedContent
                        .frame(width: collapsedWidth - topFlare * 2, height: collapsedHeight)
                        .padding(.horizontal, topFlare)
                        .transition(.opacity)
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { reportSize(proxy.size) }
                        .onChange(of: proxy.size) { _, newSize in reportSize(newSize) }
                }
            )
            .background(
                notchShape
                    .fill(
                        state.isExpanded
                            ? Color(red: 0.045, green: 0.05, blue: 0.062).opacity(0.985)
                            : Color.black
                    )
            )
            .overlay(alignment: .bottom) {
                if state.isExpanded, let progress = state.autoCollapseProgress {
                    GeometryReader { geo in
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        state.waitingHumanCount > 0 ? Color(hex: 0xF59E0B) : Color(hex: 0x34D399),
                                        Color(hex: 0x60A5FA)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(0, geo.size.width * progress), height: 2)
                            .animation(.linear(duration: 0.1), value: progress)
                    }
                    .frame(height: 2)
                    .padding(.horizontal, topFlare + 16)
                }
            }
            .clipShape(notchShape)
            .overlay(
                notchShape
                    .stroke(
                        borderColor,
                        lineWidth: state.isExpanded ? 1.0 : (shouldShowEars ? 0.85 : 0.0)
                    )
            )
            .shadow(
                color: Color.black.opacity(state.isExpanded ? 0.60 : (shouldShowEars ? 0.30 : 0.0)),
                radius: state.isExpanded ? 24 : 6,
                x: 0,
                y: state.isExpanded ? 10 : 2
            )
            .animation(.spring(response: 0.30, dampingFraction: 0.84), value: state.isExpanded)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: state.selectedSessionId)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: state.sessions.count)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: state.showSettings)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: state.showUsageDetail)
            .animation(.spring(response: 0.30, dampingFraction: 0.84), value: shouldShowEars)
            .onTapGesture {
                if !state.isExpanded {
                    onTapCollapsed()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }

    private func reportSize(_ size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        DispatchQueue.main.async {
            onVisualSizeChanged(size)
        }
    }

    private var borderColor: Color {
        if state.waitingHumanCount > 0 {
            return Color(red: 0.96, green: 0.74, blue: 0.28).opacity(state.isExpanded ? 0.48 : 0.65)
        }
        if !state.isExpanded && earActivityState == .completed {
            return Color(red: 0.26, green: 0.84, blue: 0.56).opacity(0.55)
        }
        if !state.isExpanded && earActivityState == .running {
            return Color(red: 0.36, green: 0.66, blue: 1.0).opacity(0.42)
        }
        return Color.white.opacity(state.isExpanded ? 0.11 : 0.08)
    }

    private var collapsedContent: some View {
        HStack(spacing: 0) {
            if shouldShowEars {
                // Left ear: ALWAYS the animated pixel-art companion (running / asking / completed)!
                HStack(spacing: 4) {
                    PixelMascotView(state: earActivityState, size: 22)
                }
                .frame(width: 40, alignment: .center)

                Spacer(minLength: state.hasHardwareNotch ? (state.hardwareNotchWidth + 8) : 44)

                // Right ear: matching live status indicator for all 3 states
                HStack(spacing: 4) {
                    if state.waitingHumanCount > 0 {
                        Circle()
                            .fill(Color(red: 0.98, green: 0.78, blue: 0.32))
                            .frame(width: 6, height: 6)
                        Text(state.waitingHumanCount > 1 ? "待\(state.waitingHumanCount)" : "问询")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.38))
                    } else if earActivityState == .running {
                        MiniPulseWaveform(color: Color(red: 0.40, green: 0.68, blue: 1.0))
                        if let session = primarySessionForEar, session.unfinishedCount > 0 {
                            Text("\(session.doneCount)/\(session.tasks.count)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.86))
                        } else {
                            Text("运行")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(Color(red: 0.58, green: 0.80, blue: 1.0))
                        }
                    } else if earActivityState == .completed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(Color(red: 0.28, green: 0.86, blue: 0.56))
                        Text("完成")
                            .font(.system(size: 9.8, weight: .bold))
                            .foregroundColor(Color(red: 0.36, green: 0.90, blue: 0.62))
                    } else {
                        // Calm resting indicator when idle/all-done so the notch never turns empty black
                        if !state.sessions.isEmpty {
                            Circle()
                                .fill(Color(red: 0.32, green: 0.82, blue: 0.56).opacity(0.75))
                                .frame(width: 5.5, height: 5.5)
                            Text("\(state.sessions.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.68))
                        } else {
                            Circle()
                                .fill(Color.white.opacity(0.30))
                                .frame(width: 5, height: 5)
                            Text("待命")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                }
                .frame(width: 54, alignment: .center)
            } else if !state.hasHardwareNotch {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: 5, height: 5)
                    Text("NotchPulse")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                }
            } else {
                Color.clear
            }
        }
        .padding(.horizontal, 4)
    }

    private var expandedContent: some View {
        VStack(spacing: 6) {
            TopBarView(onCollapse: onCollapse)

            // Only show top peek toast when the target session card isn't already open directly beneath it.
            if let peek = state.activePeekEvent,
               (state.showSettings || state.showUsageDetail || state.activeSession == nil) {
                HStack(spacing: 6) {
                    Image(systemName: peek.icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color(hex: peek.accentHex))
                    Text(peek.message)
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundColor(.white.opacity(0.90))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: peek.accentHex).opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color(hex: peek.accentHex).opacity(0.28), lineWidth: 0.8)
                        )
                )
                .padding(.horizontal, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // A single, stationary banner keeps mouse and keyboard decisions
            // on the same request, even for multiple requests in one session.
            if !state.showSettings, !state.showUsageDetail, let approval = state.activeApproval {
                ApprovalBannerView(approval: approval)
                    .padding(.horizontal, 12)
                    .onAppear { onApprovalVisibilityChanged(approval, true) }
                    .onDisappear { onApprovalVisibilityChanged(approval, false) }
                    .id(approval)
                    .transaction { $0.animation = nil }
            }

            // Fit short content exactly, then let long task lists scroll inside
            // the display bounds while the controls and approval stay visible.
            ViewThatFits(in: .vertical) {
                drawerContent.fixedSize(horizontal: false, vertical: true)
                ScrollView(.vertical) { drawerContent }
            }

            if let toast = state.lastToastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.6))
                    Text(toast)
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.78))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 1)
                .transition(.opacity)
            }
        }
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var drawerContent: some View {
        if state.showSettings {
            SettingsView()
        } else if state.showUsageDetail {
            UsageDetailView()
        } else if !state.sessions.isEmpty {
            let visibleSessions = Self.visibleSessions(state.sessions, selected: state.activeSession)
            VStack(spacing: 4.5) {
                ForEach(visibleSessions) { session in
                    let approvalIndex = state.pendingApprovals.firstIndex { $0.sessionId == session.id }
                    SessionAccordionRowView(
                        session: session,
                        isExpanded: session.id == state.selectedSessionId,
                        hasPendingApproval: approvalIndex != nil
                    ) {
                        if state.soundEnabled { SoundService.shared.playClick() }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            if state.selectedSessionId == session.id {
                                state.selectedSessionId = ""
                            } else {
                                if let approvalIndex, state.activeApproval?.sessionId != session.id {
                                    state.selectNextApproval(delta: approvalIndex - state.selectedApprovalIndex)
                                }
                                state.selectedSessionId = session.id
                                state.expandAllTasks = false
                            }
                        }
                    }
                }
            }
        } else if state.activeApproval == nil {
            emptyStateView
        }
    }

    // A completion can rank below eight running sessions. Keep the selected
    // event visible instead of suppressing its peek and dropping its row.
    static func visibleSessions(_ sessions: [AgentSession], selected: AgentSession?) -> [AgentSession] {
        var visible = Array(sessions.prefix(8))
        if let selected, sessions.count > visible.count, !visible.contains(where: { $0.id == selected.id }) {
            visible[visible.count - 1] = selected
        }
        return visible
    }

    private var emptyStateView: some View {
        VStack(spacing: 7) {
            PixelMascotView(state: .idle, size: 30)
            Text("暂无活跃 Agent 会话")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
            Text("可在设置中选择监听源")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.45))
        }
        .padding(.vertical, 16)
    }
}
