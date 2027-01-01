import SwiftUI

struct TaskListView: View {
    @EnvironmentObject var state: AppState
    let session: AgentSession

    private let maxCollapsedCount = 4

    private var prioritizedTasks: [TaskStep] {
        session.tasks.enumerated().sorted { lhs, rhs in
            let lp = sortPriority(lhs.element.status)
            let rp = sortPriority(rhs.element.status)
            if lp != rp { return lp < rp }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private func sortPriority(_ status: TaskStepStatus) -> Int {
        switch status {
        case .inProgress: return 0
        case .failed: return 1
        case .pending: return 2
        case .done: return 3
        case .skipped: return 4
        }
    }

    private var headerSummary: String {
        var parts: [String] = []
        if session.inProgressCount > 0 { parts.append("\(session.inProgressCount) 进行中") }
        let failedCount = session.tasks.filter { $0.status == .failed }.count
        if failedCount > 0 { parts.append("\(failedCount) 异常") }
        if session.pendingCount > 0 { parts.append("\(session.pendingCount) 待处理") }
        let base = "任务进度 \(session.doneCount)/\(session.tasks.count)"
        return parts.isEmpty ? base : "\(base) · \(parts.joined(separator: " · "))"
    }

    var body: some View {
        let tasks = prioritizedTasks
        let visibleTasks = state.expandAllTasks ? tasks : Array(tasks.prefix(maxCollapsedCount))
        let hiddenCount = max(0, tasks.count - visibleTasks.count)

        VStack(alignment: .leading, spacing: 5) {
            Divider()
                .padding(.vertical, 2)

            Text(headerSummary)
                .monospacedDigit()
                .font(.system(size: 10.2, weight: .medium))
                .foregroundColor(.white.opacity(0.67))

            VStack(alignment: .leading, spacing: 4.5) {
                ForEach(visibleTasks) { step in
                    HStack(spacing: 7) {
                        statusIndicator(for: step.status)

                        Text(step.title)
                            .font(.system(size: 11.5, weight: step.status == .inProgress ? .semibold : .regular))
                            .foregroundColor(textColor(for: step.status))
                            .strikethrough(step.status == .done || step.status == .skipped, color: .white.opacity(0.30))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 0)
                    }
                }
            }

            if hiddenCount > 0 || (state.expandAllTasks && tasks.count > maxCollapsedCount) {
                Button {
                    if state.soundEnabled { SoundService.shared.play(.click) }
                    state.expandAllTasks.toggle()
                } label: {
                    Text(state.expandAllTasks ? "收起任务" : "展开其余 \(hiddenCount) 项")
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(Color(hex: 0x9ED0FF))
                        .frame(minHeight: 18)
                        .padding(.leading, 19)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func statusIndicator(for status: TaskStepStatus) -> some View {
        switch status {
        case .inProgress:
            Image(systemName: "circle.inset.filled")
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: 0x76B9FF))
                .frame(width: 12, height: 12)

        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundColor(Color(red: 0.28, green: 0.82, blue: 0.54))
                .frame(width: 12, height: 12)

        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 11))
                .foregroundColor(Color(red: 0.95, green: 0.38, blue: 0.38))
                .frame(width: 12, height: 12)

        case .skipped:
            Image(systemName: "minus.circle")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.56))
                .frame(width: 12, height: 12)

        case .pending:
            Circle()
                .stroke(Color.white.opacity(0.5), lineWidth: 1.1)
                .frame(width: 10, height: 10)
                .frame(width: 12, height: 12)
        }
    }

    private func textColor(for status: TaskStepStatus) -> Color {
        switch status {
        case .inProgress: return .white.opacity(0.95)
        case .pending: return .white.opacity(0.66)
        case .done: return .white.opacity(0.60)
        case .failed: return Color(red: 0.98, green: 0.55, blue: 0.55)
        case .skipped: return .white.opacity(0.56)
        }
    }
}
