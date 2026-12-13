import SwiftUI

/// Inline Antigravity-style Usage detail panel opened by clicking the top-left quota readout.
struct UsageDetailView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    AgentLogoView(source: state.quota.provider, state: .idle, size: 15)
                    Text(state.quota.sourceLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                }

                Spacer()

                // Toggle between Remaining % (matches Antigravity View Usage) and Used %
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
                .help("立即同步官方额度 (agy usage)")
            }

            Divider().background(Color.white.opacity(0.09))

            if state.quota.groups.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在通过 agy usage 拉取官方实时额度...")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(state.quota.groups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.name)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.88))

                            HStack(spacing: 8) {
                                ForEach(group.buckets) { bucket in
                                    bucketTile(bucket)
                                }
                            }
                        }
                    }
                }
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
        let color = ringColor(remainingPercent: remain)
        let title = bucket.window == "5h" ? "5h 额度" : "7d 周限"

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.62))

                Text(state.showQuotaRemaining ? "剩余 \(remain)%" : "已用 \(used)%")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundColor(color)

                Text(bucket.resetTime == nil ? "满额未使用" : "\(bucket.resetCountdown) 后重置")
                    .font(.system(size: 9.8, design: .monospaced))
                    .foregroundColor(.white.opacity(0.42))
            }

            Spacer(minLength: 4)

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.02, min(1.0, ringFraction))))
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 22, height: 22)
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
