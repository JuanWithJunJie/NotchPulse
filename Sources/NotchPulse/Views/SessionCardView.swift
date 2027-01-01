import SwiftUI

/// Keep distinct instructions visible even when two prompts share an opening sentence.
struct SessionRowText {
    let title: String
    let prompt: String?
    let action: String?
    let recency: String

    init(session: AgentSession, expanded: Bool, showsActionCard: Bool) {
        // The approval queue can arrive before the next monitor snapshot.
        recency = session.recencyText(for: showsActionCard ? .waitingApproval : session.state)
        let trim = CharacterSet.whitespacesAndNewlines
        let original = session.title.trimmingCharacters(in: trim)
        var preview = session.promptPreview.trimmingCharacters(in: trim)
        if preview.hasPrefix("你:") || preview.hasPrefix("你：") {
            preview = String(preview.dropFirst(2)).trimmingCharacters(in: trim)
        }

        // Some monitors truncate at a character limit without adding an ellipsis.
        let suffix = original.hasSuffix("...") ? 3 : (original.hasSuffix("…") ? 1 : 0)
        let stem = String(original.dropLast(suffix)).trimmingCharacters(in: trim)
        let isTitle = !stem.isEmpty && preview.hasPrefix(stem)
        title = expanded && isTitle ? preview : original
        prompt = isTitle || preview.isEmpty ? nil : session.promptPreview

        let current = session.currentAction.trimmingCharacters(in: trim)
        action = showsActionCard || current.isEmpty || current == title || current == preview
            ? nil : current
    }
}

struct SessionAccordionRowView: View {
    @EnvironmentObject var state: AppState
    let session: AgentSession
    let isExpanded: Bool
    let hasPendingApproval: Bool
    var onToggle: () -> Void

    @State private var isHovering = false
    @State private var tap: PixelReaction?

    private var needsHumanAction: Bool {
        hasPendingApproval || session.state == .waitingApproval
    }

    private var question: String? {
        guard !hasPendingApproval, session.state == .waitingApproval else { return nil }
        return session.pendingHumanPrompt
    }

    private var showsActionCard: Bool { hasPendingApproval || question != nil }
    private var showJump: Bool {
        (isHovering || isExpanded || needsHumanAction) && !(isExpanded && showsActionCard)
    }

    private var rowFill: Color {
        if needsHumanAction && state.activeApproval?.sessionId != session.id {
            return Color(hex: 0x2C220F).opacity(isExpanded || isHovering ? 1 : 0.65)
        }
        if isExpanded { return Color(hex: 0x1C1F26) }
        return isHovering ? Color(hex: 0x15171C) : .clear
    }

    var body: some View {
        // Update timestamps and the calm pose even on an idle pinned panel.
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            let text = SessionRowText(session: session, expanded: isExpanded, showsActionCard: showsActionCard)
            VStack(alignment: .leading, spacing: 0) {
                header(text)
                if isExpanded {
                    details(text)
                        .transition(.opacity)
                }
            }
            .clipped()
            .background(rowFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
            }
            .padding(.horizontal, 12)
        }
    }

    // Reserve the same trailing columns in every row, even when the shortcut is hidden.
    private static let metadataWidth: CGFloat = 148
    private static let jumpWidth: CGFloat = 26

    private func header(_ text: SessionRowText) -> some View {
        Button {
            if session.state == .running && !needsHumanAction {
                tap = PixelReaction(.click)
            }
            onToggle()
        } label: {
            HStack(spacing: 0) {
                let calm = !needsHumanAction && session.state == .completed && !session.isFreshlyCompleted
                let activity = needsHumanAction ? SessionActivityState.waitingApproval : session.state
                let reaction = activity == .running ? tap : state.reaction(for: activity, sessionID: session.id)
                Group {
                    if state.softAgents {
                        SoftMascotView(source: session.source, activity: activity, size: 20,
                                       sessionID: session.id, reaction: reaction)
                    } else {
                        PixelMascotView(state: activity, size: 20, calm: calm, reaction: reaction,
                                        sessionMotion: SessionCompanionMotion(sessionID: session.id, source: session.source))
                    }
                }
                .opacity(calm && !isExpanded && !isHovering ? 0.74 : 1)
                .accessibilityHidden(true)
                .padding(.trailing, 8)

                Text(text.title)
                    .font(.system(size: 12.5, weight: isExpanded || needsHumanAction ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(isExpanded || needsHumanAction || isHovering ? 0.97 : 0.85))
                    .lineLimit(isExpanded ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .help(text.title)

                Spacer(minLength: 6)
                indicators
                metadata(text.recency)
                    .padding(.leading, Self.jumpWidth)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "已展开" : "已收起")
        .accessibilityHint(isExpanded ? "收起会话" : "展开会话")
        .overlay(alignment: .trailing) {
            // A sibling button owns the shortcut. A jump must never toggle the accordion.
            if showJump {
                Button(action: jump) {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: needsHumanAction ? 0xF5C766 : 0x9ED0FF))
                        .frame(width: Self.jumpWidth, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("跳转到 \(session.jumpTargetApp)")
                .help("一键跳转到 \(session.jumpTargetApp)")
                .padding(.trailing, Self.metadataWidth + 10)
                .transition(.opacity)
            }
        }
    }

    private var indicators: some View {
        HStack(spacing: 8) {
            if let secondary = session.secondaryBadge, !secondary.isEmpty {
                Text(secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 60, alignment: .trailing)
                    .help(secondary)
            }
            if session.unfinishedCount > 0 && !isExpanded {
                Text("\(session.doneCount)/\(session.tasks.count)")
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityLabel("完成 \(session.doneCount) 项，共 \(session.tasks.count) 项")
            }
            if needsHumanAction {
                Text("待处理").foregroundStyle(Color(hex: 0xF5C766)).fixedSize()
            } else if session.state == .error {
                Text("错误").foregroundStyle(Color(hex: 0xFF8387)).fixedSize()
            }
        }
        .foregroundStyle(Color(hex: 0xB8C0CC))
        .font(.system(size: 10.5, weight: .medium))
    }

    private func metadata(_ recency: String) -> some View {
        HStack(spacing: 0) {
            AgentLogoView(source: session.source, size: 14)
                .accessibilityHidden(true)
                .padding(.trailing, 5)
            Text(session.source.rawValue)
                .foregroundStyle(Color(hex: 0xB8C0CC))
            Spacer(minLength: 3)
            Text(recency)
                .monospacedDigit()
                .foregroundStyle(Color(hex: session.state == .running && !needsHumanAction ? 0x76B9FF : 0xA2ACBB))
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(isExpanded || isHovering ? 0.78 : 0.42))
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .frame(width: 10)
                .padding(.leading, 10)
                .accessibilityHidden(true)
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
        .frame(width: Self.metadataWidth)
        .fixedSize()
    }

    @ViewBuilder
    private func details(_ text: SessionRowText) -> some View {
        let showTasks = session.unfinishedCount > 0
        let showCompletion = session.state == .completed && !showsActionCard
            && text.prompt == nil && text.action == nil && !showTasks
        if text.prompt != nil || text.action != nil || question != nil || showTasks || showCompletion {
            VStack(alignment: .leading, spacing: 5) {
                if let prompt = text.prompt {
                    Text(prompt)
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(2)
                        .help(prompt)
                }
                if let action = text.action {
                    Text(action)
                        .foregroundStyle(Color(hex: 0xB8C0CC))
                        .lineLimit(2)
                        .help(action)
                }
                if let question {
                    waitingPrompt(question)
                }
                if showTasks {
                    TaskListView(session: session)
                }
                if showCompletion {
                    Label("本轮任务已全部完成", systemImage: "checkmark.circle")
                        .foregroundStyle(Color(hex: 0xB8C0CC))
                }
            }
            .font(.system(size: 11.5))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 38)
            .padding(.trailing, 12)
            .padding(.bottom, 11)
        }
    }

    private func waitingPrompt(_ prompt: String) -> some View {
        HStack(spacing: 10) {
            Text(prompt)
                .foregroundStyle(Color(hex: 0xFFF2D5))
                .lineLimit(2)
                .help(prompt)
            Spacer(minLength: 0)
            Button(action: jump) {
                HStack(spacing: 4) {
                    Text("去处理")
                    Image(systemName: "arrow.up.forward")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(hex: 0x1F1705))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Color(hex: 0xF5C766), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("跳转到 \(session.jumpTargetApp)")
        }
    }

    private func jump() {
        state.play(.click, source: session.source)
        state.jumpToSession(session)
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
