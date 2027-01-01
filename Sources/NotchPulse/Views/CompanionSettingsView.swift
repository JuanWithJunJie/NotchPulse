import SwiftUI

struct CompanionSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var selectedActivity: SessionActivityState?
    @State private var preview: PixelReaction?

    private let activities: [(SessionActivityState, String)] = [
        (.running, "运行"), (.waitingApproval, "待处理"), (.completed, "完成"),
        (.error, "报错"), (.idle, "空闲")
    ]

    private var activity: SessionActivityState { selectedActivity ?? state.companion.signature }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(Companion.allCases, id: \.self) { companion in
                    choice(companion)
                }
            }
            HStack(spacing: 14) {
                CompanionButton(size: 66, preview: preview, activity: activity, demo: true)
                    .id(state.companion)
                VStack(alignment: .leading, spacing: 7) {
                    Text(state.companion.quip)
                        .font(.system(size: 12, weight: .medium))
                    HStack(spacing: 4) {
                        ForEach(activities, id: \.0) { item in
                            stateButton(item.0, item.1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.045)))
            HStack {
                Text("点击大图，试试连续三次的彩蛋")
                Spacer()
                Text(state.soundEnabled ? "音效 · \(state.soundTheme.rawValue)" : "已静音，仅预览动作")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.white.opacity(0.65))
        }
        .padding(.bottom, 6)
    }

    private func choice(_ companion: Companion) -> some View {
        let selected = companion == state.companion
        return Button {
            state.companion = companion
            demonstrate(companion.signature)
        } label: {
            VStack(spacing: 5) {
                PixelSprite(companion: companion, pose: CompanionPose(activity: .running), size: 33)
                Text(companion.name).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(selected ? Color(hex: 0xA4F3D3) : .white.opacity(0.83))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9)
                .fill(selected ? Color(hex: 0x45C592).opacity(0.12) : .white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(selected ? Color(hex: 0x81E3BB).opacity(0.65) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func stateButton(_ value: SessionActivityState, _ title: String) -> some View {
        let selected = value == activity
        return Button { demonstrate(value) } label: {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(selected ? 0.17 : 0.045)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(selected ? 1 : 0.68))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func demonstrate(_ value: SessionActivityState) {
        selectedActivity = value
        let cue: PixelCue
        switch value {
        case .running: cue = .click
        case .waitingApproval: cue = .approval
        case .completed: cue = .taskCompleted
        case .error: cue = .failure
        case .idle:
            preview = nil
            return
        }
        preview = PixelReaction(cue)
        if state.soundEnabled { SoundService.shared.play(cue, preview: true) }
    }
}
