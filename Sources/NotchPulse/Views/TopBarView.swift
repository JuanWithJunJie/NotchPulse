import SwiftUI

/// Notch-aware split top bar:
/// Left Wing = auto-carouseling official subscription/balance quotas (click opens UsageDetailView on that provider)
/// Center = exact physical MacBook camera dead-zone
/// Right Wing = Sound, Pin, Settings, Collapse
struct TopBarView: View {
    @EnvironmentObject var state: AppState
    var onCollapse: () -> Void

    private var eligibleProviders: [AgentSource] {
        state.carouselQuotaProviders
    }

    private var displayedQuota: QuotaSnapshot {
        state.quotaSnapshot(for: state.currentCarouselQuotaProvider)
    }

    private func quotaColor(_ window: QuotaWindow) -> Color {
        if let remain = window.percentRemaining {
            if remain <= 15 { return Color(red: 0.96, green: 0.42, blue: 0.38) }
            if remain <= 40 { return Color(red: 0.96, green: 0.75, blue: 0.32) }
            return Color(red: 0.30, green: 0.84, blue: 0.54)
        }
        return Color(red: 0.36, green: 0.84, blue: 0.68)
    }

    private var deadZoneWidth: CGFloat {
        state.hasHardwareNotch ? (state.hardwareNotchWidth + 24) : 12
    }

    private var barHeight: CGFloat {
        state.hasHardwareNotch ? max(32, state.hardwareNotchHeight) : 30
    }

    private var quotaTooltip: String {
        let lines: [String] = state.availableQuotaProviders.compactMap { provider in
            guard let snapshot = state.quotasByProvider[provider], snapshot.hasReadout else { return nil }
            let badge = snapshot.planBadge.map { "（\($0)）" } ?? ""
            let windows = [snapshot.shortWindow, snapshot.longWindow]
            let values = windows.map { $0.summary(remaining: state.showQuotaRemaining) }
            return ([snapshot.sourceLabel + badge] + values).joined(separator: " · ")
        }
        return (["点击查看各平台额度"] + lines).joined(separator: "\n")
    }

    var body: some View {
        HStack(spacing: 0) {
            // LEFT WING: auto-carouseling official subscription/balance quota summary
            let currentQuota = displayedQuota
            let eligible = eligibleProviders

            Button {
                if state.soundEnabled { SoundService.shared.playClick() }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    if !state.showUsageDetail {
                        state.selectedQuotaProvider = currentQuota.provider
                    }
                    state.showUsageDetail.toggle()
                    if state.showUsageDetail {
                        state.showSettings = false
                        if state.quotaAccess(for: currentQuota.provider).canRefresh && !state.isRefreshingQuota {
                            state.onRequestQuotaRefresh?()
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    HStack(spacing: 5) {
                        AgentLogoView(source: currentQuota.provider, state: .idle, size: 14)
                            .opacity(state.isRefreshingQuota ? 0.65 : 1.0)

                        compactQuotaSegment(currentQuota.shortWindow, showReset: !state.hasHardwareNotch)

                        Text("·")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white.opacity(0.28))

                        compactQuotaSegment(currentQuota.longWindow, showReset: !state.hasHardwareNotch)
                    }
                    .id(currentQuota.provider)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .move(edge: .top).combined(with: .opacity)
                        )
                    )

                    if eligible.count > 1, eligible.contains(currentQuota.provider), !state.showUsageDetail {
                        HStack(spacing: 2.5) {
                            ForEach(eligible, id: \.self) { provider in
                                Circle()
                                    .fill(
                                        provider == currentQuota.provider
                                            ? Color.white.opacity(0.75)
                                            : Color.white.opacity(0.22)
                                    )
                                    .frame(width: 3, height: 3)
                            }
                        }
                        .padding(.leading, 1)
                    }
                }
                .animation(.easeInOut(duration: 0.32), value: currentQuota.provider)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(state.showUsageDetail ? Color.white.opacity(0.11) : Color.clear)
                )
                .clipped()
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                state.isHoveringQuotaCarousel = hovering
            }
            .onDisappear {
                state.isHoveringQuotaCarousel = false
            }
            .padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(1)
            .accessibilityLabel(quotaTooltip)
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
        let valueStr = window.readout(remaining: state.showQuotaRemaining)
        let hideCurrencyLabel = (window.label == "余额" && (valueStr.hasPrefix("¥") || valueStr.hasPrefix("$")))

        return HStack(spacing: 3) {
            if !hideCurrencyLabel {
                Text(window.label)
                    .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.84))
                    .lineLimit(1)
            }

            Text(valueStr)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(quotaColor(window))
                .lineLimit(1)

            if showReset && !window.resetCountdown.isEmpty {
                Text(window.resetCountdown)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.40))
                    .lineLimit(1)
            }
        }
        .minimumScaleFactor(0.8)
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
        .accessibilityLabel(helpText)
        .help(helpText)
    }
}
