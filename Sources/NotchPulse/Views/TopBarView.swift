import SwiftUI

/// Notch-aware split top bar:
/// Left Wing = clickable official Antigravity 5h / 7d quota (opens UsageDetailView)
/// Center = exact physical MacBook camera dead-zone
/// Right Wing = Sound, Pin, Settings, Collapse
struct TopBarView: View {
    @EnvironmentObject var state: AppState
    var onCollapse: () -> Void

    private func quotaColor(_ window: QuotaWindow) -> Color {
        if let remain = window.percentRemaining {
            if remain <= 15 { return Color(red: 0.96, green: 0.42, blue: 0.38) }
            if remain <= 40 { return Color(red: 0.96, green: 0.75, blue: 0.32) }
            return Color(red: 0.30, green: 0.84, blue: 0.54)
        }
        return Color(red: 0.36, green: 0.84, blue: 0.68)
    }

    private func formattedValue(_ window: QuotaWindow) -> String {
        if state.showQuotaRemaining, let remain = window.percentRemaining {
            return "\(remain)%"
        }
        if !state.showQuotaRemaining, let used = window.percentUsed {
            return "\(used)%"
        }
        return window.displayValue
    }

    private var deadZoneWidth: CGFloat {
        state.hasHardwareNotch ? (state.hardwareNotchWidth + 24) : 12
    }

    private var barHeight: CGFloat {
        state.hasHardwareNotch ? max(32, state.hardwareNotchHeight) : 30
    }

    private var quotaTooltip: String {
        let s = state.quota.shortWindow
        let l = state.quota.longWindow
        let mode = state.showQuotaRemaining ? "剩余" : "已用"
        return "\(state.quota.sourceLabel)（点击查看详情）· 5h \(mode) \(formattedValue(s))（\(s.resetCountdown)） · 7d \(mode) \(formattedValue(l))（\(l.resetCountdown)）"
    }

    var body: some View {
        HStack(spacing: 0) {
            // LEFT WING: clickable official quota summary
            Button {
                if state.soundEnabled { SoundService.shared.playClick() }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    state.showUsageDetail.toggle()
                    if state.showUsageDetail {
                        state.showSettings = false
                        state.onRequestQuotaRefresh?()
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    AgentLogoView(source: state.quota.provider, state: .idle, size: 14)
                        .opacity(state.isRefreshingQuota ? 0.65 : 1.0)

                    compactQuotaSegment(state.quota.shortWindow, showReset: !state.hasHardwareNotch)

                    Text("·")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.28))

                    compactQuotaSegment(state.quota.longWindow, showReset: !state.hasHardwareNotch)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(state.showUsageDetail ? Color.white.opacity(0.11) : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(quotaTooltip)

            // CENTER DEAD-ZONE: physical camera notch exclusion area
            Color.clear
                .frame(width: deadZoneWidth, height: barHeight)

            // RIGHT WING: controls
            HStack(spacing: 4) {
                Spacer(minLength: 0)

                iconButton(
                    systemName: state.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    active: state.soundEnabled,
                    helpText: state.soundEnabled ? "关闭提示音" : "开启提示音"
                ) {
                    state.soundEnabled.toggle()
                    if state.soundEnabled {
                        SoundService.shared.playStepDone()
                    }
                }

                iconButton(
                    systemName: state.isPinned ? "pin.fill" : "pin",
                    active: state.isPinned,
                    helpText: state.isPinned ? "取消固定（移出自动收起）" : "固定展开状态"
                ) {
                    if state.soundEnabled { SoundService.shared.playClick() }
                    state.isPinned.toggle()
                }

                iconButton(
                    systemName: "gearshape.fill",
                    active: state.showSettings,
                    helpText: "设置与监听源"
                ) {
                    if state.soundEnabled { SoundService.shared.playClick() }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        state.showSettings.toggle()
                        if state.showSettings {
                            state.showUsageDetail = false
                        }
                    }
                }

                iconButton(
                    systemName: "chevron.up",
                    active: false,
                    helpText: "收起到刘海"
                ) {
                    onCollapse()
                }
            }
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
    }

    private func compactQuotaSegment(_ window: QuotaWindow, showReset: Bool) -> some View {
        HStack(spacing: 3) {
            Text(window.label)
                .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.84))

            Text(formattedValue(window))
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(quotaColor(window))

            if showReset && !window.resetCountdown.isEmpty {
                Text(window.resetCountdown)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.40))
            }
        }
    }

    private func iconButton(
        systemName: String,
        active: Bool,
        activeTint: Color? = nil,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(
                    active
                        ? (activeTint ?? .white.opacity(0.94))
                        : .white.opacity(0.55)
                )
                .frame(width: 24, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            active
                                ? (activeTint?.opacity(0.20) ?? Color.white.opacity(0.12))
                                : Color.clear
                        )
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}
