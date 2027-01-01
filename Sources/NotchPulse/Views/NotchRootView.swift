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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PulseBars(color: color, animated: !reduceMotion)
            .frame(width: 9.6, height: 11)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Let the compositor animate the bars without driving the drawer's layout.
private struct PulseBars: NSViewRepresentable {
    let color: Color
    let animated: Bool
    private static let heights = [(0.4, 0.8), (1.0, 0.45), (0.45, 0.9)]

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 9.6, height: 11))
        view.wantsLayer = true
        for index in Self.heights.indices {
            let bar = CALayer()
            bar.bounds = CGRect(x: 0, y: 0, width: 2, height: 11)
            bar.position = CGPoint(x: 1 + CGFloat(index) * 3.8, y: 5.5)
            bar.cornerRadius = 1
            view.layer?.addSublayer(bar)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tint = NSColor(color).cgColor
        for (bar, heights) in zip(view.layer?.sublayers ?? [], Self.heights) {
            bar.backgroundColor = tint
            bar.transform = CATransform3DMakeScale(1, heights.0, 1)
            guard animated else {
                bar.removeAnimation(forKey: "pulse")
                continue
            }
            guard bar.animation(forKey: "pulse") == nil else { continue }
            let motion = CABasicAnimation(keyPath: "transform.scale.y")
            motion.fromValue = heights.0
            motion.toValue = heights.1
            motion.duration = 0.55
            motion.autoreverses = true
            motion.repeatCount = .infinity
            motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(motion, forKey: "pulse")
        }
    }
}

private struct PeekProgress: View {
    let interval: DateInterval
    let attention: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: interval.start, by: reduceMotion ? 1 : 0.1)) { tick in
            let fraction = interval.end.timeIntervalSince(tick.date) / interval.duration
            Capsule()
                .fill(Color(hex: attention ? 0xFABD3D : 0x3DDB8F))
                .scaleEffect(x: min(1, max(0, fraction)), anchor: .leading)
                .animation(reduceMotion ? nil : .linear(duration: 0.1), value: fraction)
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

struct NotchRootView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onVisualSizeChanged: (CGSize) -> Void
    var onCollapse: () -> Void
    var onTapCollapsed: () -> Void
    var onApprovalVisibilityChanged: (PendingApproval, Bool) -> Void

    private var primarySessionForEar: AgentSession? { state.islandSession }

    private var earActivityState: SessionActivityState { state.islandActivity }

    private var collapsedWidth: CGFloat {
        (state.hasHardwareNotch ? state.hardwareNotchWidth : 154) + 118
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

    // Give the bezel time to clear the outer controls before showing the text.
    private var drawerTransition: AnyTransition {
        guard !reduceMotion, state.activeApproval == nil else { return .identity }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.12).delay(0.11)),
            removal: .opacity.animation(.easeOut(duration: 0.07))
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            if state.isExpanded {
                expandedContent
                    .frame(width: expandedWidth - topFlare * 2)
                    .padding(.horizontal, topFlare)
                    .transition(drawerTransition)
            } else {
                collapsedContent
                    .frame(width: collapsedWidth - topFlare * 2, height: collapsedHeight)
                    .padding(.horizontal, topFlare)
                    .transition(reduceMotion ? .identity : .opacity.animation(.easeOut(duration: 0.10)))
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
            if state.isExpanded, let interval = state.autoCollapseInterval {
                PeekProgress(interval: interval, attention: state.waitingHumanCount > 0)
                    .id(interval)
                    .padding(.horizontal, topFlare + 16)
            }
        }
        .clipShape(notchShape)
        .overlay(
            notchShape
                .stroke(
                    borderColor,
                    lineWidth: state.isExpanded ? 1.0 : 0.85
                )
        )
        .shadow(
            color: Color.black.opacity(state.isExpanded ? 0.60 : 0.30),
            radius: state.isExpanded ? 24 : 6,
            x: 0,
            y: state.isExpanded ? 10 : 2
        )
        // Keep the active approval visible as soon as its shortcuts are registered.
        .animation(state.activeApproval == nil ? .smooth(duration: 0.26) : nil, value: state.isExpanded)
        .animation(.smooth(duration: 0.20), value: state.selectedSessionId)
        .animation(.smooth(duration: 0.20), value: state.sessions.count)
        .animation(.smooth(duration: 0.20), value: state.expandAllTasks)
        .animation(.smooth(duration: 0.20), value: state.showSettings)
        .animation(.smooth(duration: 0.20), value: state.showUsageDetail)
        .onTapGesture {
            if !state.isExpanded {
                onTapCollapsed()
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
            Group {
                if state.softAgents {
                    let session = primarySessionForEar
                    SoftMascotView(source: session?.source ?? .codex, activity: earActivityState, size: 22,
                                   sessionID: session?.id ?? "",
                                   reaction: state.reaction(for: earActivityState, sessionID: session?.id))
                } else {
                    PixelMascotView(state: earActivityState, size: 22, reaction: state.reaction(for: earActivityState))
                }
            }
            .frame(width: 40)

            Spacer(minLength: state.hasHardwareNotch ? (state.hardwareNotchWidth + 8) : 44)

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
                } else if earActivityState == .error {
                    Label("错误", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(hex: 0xFF8387))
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
                            .foregroundColor(.white.opacity(0.62))
                    }
                }
            }
            .frame(width: 54, alignment: .center)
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
                .transition(.opacity)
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
            .id(drawerPage)
            .transition(.opacity)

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

    private enum DrawerPage { case settings, usage, sessions }

    private var drawerPage: DrawerPage {
        if state.showSettings { return .settings }
        if state.showUsageDetail { return .usage }
        return .sessions
    }

    @ViewBuilder
    private var drawerContent: some View {
        switch drawerPage {
        case .settings:
            SettingsView()
        case .usage:
            UsageDetailView()
        case .sessions where !state.sessions.isEmpty:
            let visibleSessions = Self.visibleSessions(state.sessions, selected: state.activeSession)
            VStack(spacing: 1) {
                ForEach(visibleSessions) { session in
                    let approvalIndex = state.pendingApprovals.firstIndex { $0.sessionId == session.id }
                    SessionAccordionRowView(
                        session: session,
                        isExpanded: session.id == state.selectedSessionId,
                        hasPendingApproval: approvalIndex != nil
                    ) {
                        state.play(.click, source: session.source)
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
        case .sessions:
            if state.activeApproval == nil { emptyStateView }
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
            CompanionButton(size: 32)
            Text("暂无活跃会话")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
            Text("在设置中选择要监听的应用")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.62))
        }
        .padding(.vertical, 16)
    }
}
