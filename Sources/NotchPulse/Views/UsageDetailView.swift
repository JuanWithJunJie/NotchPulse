import SwiftUI

extension QuotaWindow {
    func readout(remaining: Bool, includeMode: Bool = false) -> String {
        guard let value = remaining ? percentRemaining : percentUsed else { return displayValue }
        let mode = remaining ? "剩余 " : "已用 "
        return (includeMode ? mode : "") + "\(value)%"
    }

    func summary(remaining: Bool) -> String {
        let value = readout(remaining: remaining, includeMode: true)
        return "\(label) \(value)" + (resetCountdown.isEmpty ? "" : "（\(resetCountdown)）")
    }
}

extension QuotaBucketDetail {
    var resetLabel: String {
        if let subtitle, !subtitle.isEmpty { return subtitle }
        guard isPercentage else { return "" }
        guard resetTime != nil else { return remainingFraction == 1 ? "满额" : "重置时间未知" }
        return resetCountdown == "即将重置" ? resetCountdown : "\(resetCountdown) 后重置"
    }
}

extension QuotaSnapshot {
    var supportsPercentageMode: Bool {
        shortWindow.percentRemaining != nil || longWindow.percentRemaining != nil ||
            groups.contains { $0.buckets.contains(where: \.isPercentage) }
    }

    func compactSummary(remaining: Bool) -> String {
        let short = shortWindow.readout(remaining: remaining)
        let long = longWindow.readout(remaining: remaining)
        if short == "--" && long == "--" { return "--" }
        return "\(short) · \(long)"
    }
}

/// Shared by Settings and the usage drawer. Custom pushes are included only
/// when present. Additional sources wrap to keep each provider name readable.
struct QuotaProviderSwitcher: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let providers = state.availableQuotaProviders
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: providers.count > 4 ? 3 : 4)
        LazyVGrid(columns: columns, spacing: 5) {
            ForEach(providers, id: \.self) { provider in
                providerTab(provider)
            }
        }
    }

    private func providerTab(_ provider: AgentSource) -> some View {
        let selected = (state.selectedQuotaProvider == provider)
        let snap = state.quotaSnapshot(for: provider)
        let shortName: String = {
            switch provider {
            case .antigravity: return "Antigravity"
            case .codex: return "Codex"
            case .claudeCode: return "Claude"
            case .deepseekHarness: return "DeepSeek"
            default: return provider.rawValue
            }
        }()
        let summary = snap.compactSummary(remaining: state.showQuotaRemaining)

        return Button {
            if state.soundEnabled { SoundService.shared.playClick() }
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                state.selectedQuotaProvider = provider
                state.showSettings = false
                state.showUsageDetail = true
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4.5) {
                    AgentLogoView(source: provider, state: .idle, size: 12)
                    Text(shortName)
                        .font(.system(size: 10.2, weight: selected ? .semibold : .medium))
                        .foregroundColor(selected ? .white.opacity(0.96) : .white.opacity(0.68))
                        .lineLimit(1)
                }

                Text(summary)
                    .font(.system(size: 10.2, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(snap.hasReadout ? 0.86 : 0.48))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.11) : Color.black.opacity(0.24))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .stroke(
                                selected
                                    ? Color(hex: provider.badgeColorHex).opacity(0.55)
                                    : Color.white.opacity(0.06),
                                lineWidth: selected ? 1.0 : 0.75
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(provider.rawValue) 额度，\(summary)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("切换查看 \(provider.rawValue) 额度")
    }
}

struct UsageDetailView: View {
    @EnvironmentObject var state: AppState

    private var activeQuota: QuotaSnapshot {
        state.quotaSnapshot(for: state.selectedQuotaProvider)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            QuotaProviderSwitcher()
            let canRefresh = state.quotaAccess(for: activeQuota.provider).canRefresh
            HStack(spacing: 6) {
                AgentLogoView(source: activeQuota.provider, state: .idle, size: 15)
                Text(activeQuota.sourceLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))

                if let badge = activeQuota.planBadge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Color(hex: activeQuota.provider.badgeColorHex).opacity(0.98))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(Color(hex: activeQuota.provider.badgeColorHex).opacity(0.20))
                        )
                }

                Spacer()

                if activeQuota.supportsPercentageMode {
                    HStack(spacing: 2) {
                        modeChip("剩余%", active: state.showQuotaRemaining) {
                            state.showQuotaRemaining = true
                        }
                        modeChip("已用%", active: !state.showQuotaRemaining) {
                            state.showQuotaRemaining = false
                        }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                }

                Button {
                    if state.soundEnabled { SoundService.shared.playClick() }
                    state.onRequestQuotaRefresh?()
                } label: {
                    Image(systemName: state.isRefreshingQuota ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(state.isRefreshingQuota ? 0.95 : 0.7))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(!canRefresh || state.isRefreshingQuota)
                .accessibilityLabel("同步已启用的额度来源")
                .help(canRefresh ? "同步已启用的额度来源" : "此来源未启用同步或仅接收外部推送")
            }

            Divider().background(Color.white.opacity(0.09))

            if activeQuota.groups.isEmpty {
                HStack(spacing: 8) {
                    if activeQuota.hasReadout {
                        Text(activeQuota.shortWindow.summary(remaining: state.showQuotaRemaining))
                        Spacer()
                        Text(activeQuota.longWindow.summary(remaining: state.showQuotaRemaining))
                    } else if state.isRefreshingQuota && canRefresh {
                        ProgressView().controlSize(.small)
                        Text("正在更新额度…")
                    } else {
                        Text(activeQuota.statusNote ?? "暂无可用额度数据")
                    }
                }
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.78))
                .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(activeQuota.groups) { group in
                        VStack(alignment: .leading, spacing: 5.5) {
                            Text(group.name)
                                .font(.system(size: 11.2, weight: .semibold))
                                .foregroundColor(.white.opacity(0.86))

                            let columns = Array(repeating: GridItem(.flexible()), count: min(2, max(1, group.buckets.count)))
                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(group.buckets) { bucket in
                                    bucketTile(bucket)
                                }
                            }
                        }
                    }
                }

            }

            if activeQuota.hasReadout, let note = activeQuota.statusNote, !note.isEmpty {
                Label(note, systemImage: "info.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 1)
                )
        )
        .padding(.horizontal, 12)
    }

    private func bucketTile(_ bucket: QuotaBucketDetail) -> some View {
        let remain = bucket.remainingPercent
        let used = bucket.usedPercent
        let ringFraction = state.showQuotaRemaining ? bucket.remainingFraction : (1.0 - bucket.remainingFraction)
        let color = bucket.isPercentage
            ? ringColor(remainingPercent: remain)
            : (bucket.window == "balance" ? ringColor(remainingPercent: remain) : Color(red: 0.45, green: 0.76, blue: 1.0))

        let title: String = {
            if !bucket.name.isEmpty { return bucket.name }
            if bucket.window == "5h" { return "5h 额度" }
            if bucket.window == "weekly" { return "7d 周限" }
            if bucket.window == "balance" { return "账户余额" }
            return bucket.window
        }()

        let primaryReadout: String = {
            if let custom = bucket.customDisplayValue {
                return custom
            }
            return state.showQuotaRemaining ? "剩余 \(remain)%" : "已用 \(used)%"
        }()

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.62))
                    .lineLimit(1)

                Text(primaryReadout)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                    .lineLimit(1)

                if !bucket.resetLabel.isEmpty {
                    Text(bucket.resetLabel)
                        .font(.system(size: 9.6, design: .monospaced))
                        .foregroundColor(.white.opacity(0.58))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            if bucket.isPercentage {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.12), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0, min(1.0, ringFraction))))
                        .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 22, height: 22)
            } else {
                Image(systemName: bucket.window == "balance" ? "creditcard.fill" : "chart.bar.fill")
                    .font(.system(size: 13))
                    .foregroundColor(color.opacity(0.85))
                    .frame(width: 22, height: 22)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.white.opacity(0.06), lineWidth: 0.8)
                )
        )
    }

    private func ringColor(remainingPercent: Int) -> Color {
        if remainingPercent <= 15 { return Color(red: 0.96, green: 0.42, blue: 0.38) }
        if remainingPercent <= 40 { return Color(red: 0.96, green: 0.75, blue: 0.32) }
        return Color(red: 0.30, green: 0.84, blue: 0.54)
    }

    private func modeChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.8, weight: active ? .semibold : .regular))
                .foregroundColor(active ? .white : .white.opacity(0.55))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(RoundedRectangle(cornerRadius: 4.5).fill(active ? Color.white.opacity(0.15) : Color.clear))
        }
        .buttonStyle(.plain)
    }
}
