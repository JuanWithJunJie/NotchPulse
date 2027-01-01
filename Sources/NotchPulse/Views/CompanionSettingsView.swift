import SwiftUI

struct CompanionSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var selectedActivity: SessionActivityState?
    @State private var preview: PixelReaction?

    @State private var agent: AgentSource = .codex
    private let agents: [AgentSource] = [.claudeCode, .codex, .deepseekHarness, .antigravity, .iTerm2, .webhook]

    private let activities: [(SessionActivityState, String)] = [
        (.running, "运行"), (.waitingApproval, "待处理"), (.completed, "完成"),
        (.error, "报错"), (.idle, "空闲")
    ]

    private var activity: SessionActivityState { selectedActivity ?? (state.softAgents ? .running : state.companion.signature) }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Toggle("按 Agent 显示软糖精灵", isOn: $state.softAgents)
                    .font(.system(size: 12, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Spacer()
                Text(state.softAgents ? "点选下方图标预览" : "点选下方图标更换伙伴")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.65))
            }
            .onChange(of: state.softAgents) { _, _ in
                selectedActivity = nil
                preview = nil
            }
            HStack(spacing: 5) {
                if state.softAgents {
                    ForEach(agents, id: \.self) { source in
                        tile(source.rawValue, selected: agent == source) {
                            agent = source
                            demonstrate(activity, agent: source)
                        } icon: {
                            SoftMascotView(source: source, activity: .running, size: 33, still: true)
                        }
                    }
                } else {
                    ForEach(Companion.allCases, id: \.self) { companion in
                        tile(companion.name, selected: companion == state.companion) {
                            state.companion = companion
                            demonstrate(companion.signature)
                        } icon: {
                            PixelSprite(companion: companion, pose: CompanionPose(activity: .running), size: 33)
                        }
                    }
                }
            }
            HStack(spacing: 14) {
                CompanionButton(size: 66, preview: preview, activity: activity, demo: true, agent: agent)
                    .id(state.softAgents ? agent.rawValue : state.companion.rawValue)
                VStack(alignment: .leading, spacing: 7) {
                    Text(state.softAgents ? agent.softName + " · " + agent.rawValue : state.companion.quip)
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
                Text(state.softAgents && agent == .claudeCode ? "静态精灵 · 点大图试试彩蛋" : "点击大图，试试连续三次的彩蛋")
                Spacer()
                Text(state.soundEnabled ? "音效 · \(state.soundTheme.rawValue)" : "已静音，仅预览动作")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.white.opacity(0.65))
        }
        .padding(.bottom, 6)
    }

    private func tile<Icon: View>(_ title: String, selected: Bool, action: @escaping () -> Void,
                                  @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                icon()
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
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
        .foregroundStyle(selected && state.softAgents ? Color(hex: value.softColor) : .white.opacity(selected ? 1 : 0.68))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func demonstrate(_ value: SessionActivityState, agent source: AgentSource? = nil) {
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
        state.play(cue, source: source ?? agent, preview: true)
    }
}
