import SwiftUI

struct TaskListView: View {
    @EnvironmentObject var state: AppState
    let session: AgentSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse: Bool = false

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
            Text(headerSummary)
                .font(.system(size: 10.2, weight: .medium))
                .foregroundColor(.white.opacity(0.48))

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
                    if state.soundEnabled { SoundService.shared.playClick() }
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                        state.expandAllTasks.toggle()
                    }
                } label: {
                    Text(state.expandAllTasks ? "收起部分任务" : "... +\(hiddenCount) 更多任务")
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundColor(.white.opacity(0.42))
                        .padding(.leading, 16)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.white.opacity(0.06), lineWidth: 0.8)
                )
        )
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    @ViewBuilder
    private func statusIndicator(for status: TaskStepStatus) -> some View {
        switch status {
        case .inProgress:
            ZStack {
                Circle()
                    .fill(Color(red: 0.30, green: 0.58, blue: 1.0).opacity(pulse && !reduceMotion ? 0.35 : 0.12))
                    .frame(width: 12, height: 12)
                Circle()
                    .fill(Color(red: 0.35, green: 0.64, blue: 1.0))
                    .frame(width: 5.5, height: 5.5)
            }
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
                .foregroundColor(.white.opacity(0.32))
                .frame(width: 12, height: 12)

        case .pending:
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .stroke(Color.white.opacity(0.30), lineWidth: 1.1)
                .frame(width: 10, height: 10)
                .frame(width: 12, height: 12)
        }
    }

    private func textColor(for status: TaskStepStatus) -> Color {
        switch status {
        case .inProgress: return .white.opacity(0.95)
        case .pending: return .white.opacity(0.66)
        case .done: return .white.opacity(0.44)
        case .failed: return Color(red: 0.98, green: 0.55, blue: 0.55)
        case .skipped: return .white.opacity(0.36)
        }
    }
}
