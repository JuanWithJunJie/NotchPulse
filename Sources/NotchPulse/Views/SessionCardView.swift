import SwiftUI

/// Unified compact in-place accordion row for a single session.
/// Uses authentic AgentLogoView (Google Antigravity app icon, Claude, Codex, DeepSeek, iTerm2).
struct SessionAccordionRowView: View {
    @EnvironmentObject var state: AppState
    let session: AgentSession
    let isExpanded: Bool
    let hasPendingApproval: Bool
    var onToggle: () -> Void

    @State private var isHovering: Bool = false

    private var needsHumanAction: Bool {
        hasPendingApproval || session.state == .waitingApproval
    }

    private var showsActionCard: Bool {
        hasPendingApproval || (session.state == .waitingApproval && session.pendingHumanPrompt != nil)
    }

    /// Prompt text stripped of the leading "你: " label for deduplication comparison.
    private var cleanPrompt: String {
        var text = session.promptPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["你: ", "你:", "你： ", "你："] {
            if text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return text
    }

    /// True when the card title is simply a truncated copy of promptPreview (e.g., Antigravity).
    private var promptMatchesTitle: Bool {
        guard !cleanPrompt.isEmpty else { return false }
        let normTitle = session.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "...", with: "")
            .replacingOccurrences(of: "…", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normTitle.isEmpty else { return false }
        let sampleLen = min(normTitle.count, 14)
        let prefix = String(normTitle.prefix(sampleLen))
        return cleanPrompt.hasPrefix(prefix) || normTitle.hasPrefix(String(cleanPrompt.prefix(sampleLen)))
    }

    /// Only render a separate prompt line when it conveys context not already in the title.
    private var hasDistinctPrompt: Bool {
        !cleanPrompt.isEmpty && !promptMatchesTitle
    }

    /// When expanded and title came from promptPreview, let the full prompt breathe cleanly in the title slot.
    private var displayedTitle: String {
        if isExpanded && promptMatchesTitle && !cleanPrompt.isEmpty {
            return cleanPrompt
        }
        return session.title
    }

    /// Hide completed checklists completely once all steps are done (unfinishedCount == 0).
    private var shouldShowTasks: Bool {
        session.unfinishedCount > 0
    }

    /// Suppress muted status text whenever the amber action/approval card already surfaces the prompt.
    private var shouldShowActionLine: Bool {
        !showsActionCard && !session.currentAction.isEmpty
    }

    private var isCalmCompleted: Bool {
        session.state == .completed && !session.isFreshlyCompleted
    }

    var body: some View {
        // The monitors skip publishing identical snapshots. Refresh relative
        // times and the five-minute celebration even while a pinned row is idle.
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerRow

            if isExpanded {
                expandedBody
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(cardBorderColor, lineWidth: isExpanded || needsHumanAction ? 1.0 : 0.75)
        )
        .padding(.horizontal, 12)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(
                needsHumanAction && !isExpanded
                    ? Color(red: 0.22, green: 0.16, blue: 0.06).opacity(isHovering ? 0.50 : 0.34)
                    : (isExpanded
                        ? Color.white.opacity(0.055)
                        : Color.white.opacity(isHovering ? 0.068 : 0.026))
            )
    }

    private var cardBorderColor: Color {
        if needsHumanAction {
            return Color(red: 0.96, green: 0.74, blue: 0.28).opacity(isExpanded ? 0.52 : 0.40)
        }
        if isExpanded {
            return Color.white.opacity(0.13)
        }
        return Color.white.opacity(isHovering ? 0.11 : 0.055)
    }

    // MARK: - Single-Line Header Row

    private var headerRow: some View {
        HStack(alignment: isExpanded ? .top : .center, spacing: 8) {
            // Left side: unified pixel-art companion (serene/calm on stale completed rows).
            PixelMascotView(
                state: session.state,
                size: isExpanded ? 24 : 20,
                calm: isCalmCompleted
            )
            .padding(.top, isExpanded ? 1 : 0)

            Text(displayedTitle)
                .font(.system(size: isExpanded ? 12.4 : 11.8, weight: isExpanded || needsHumanAction ? .semibold : .medium))
                .foregroundColor(.white.opacity(isExpanded || needsHumanAction ? 0.96 : (isHovering ? 0.94 : 0.78)))
                .lineLimit(isExpanded ? 2 : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if needsHumanAction {
                    Text("待处理")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.38))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(red: 0.95, green: 0.72, blue: 0.25).opacity(0.22))
                        )
                } else if session.state == .error {
                    Text("错误")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(red: 0.98, green: 0.50, blue: 0.52))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(red: 0.96, green: 0.38, blue: 0.40).opacity(0.22))
                        )
                }

                // Only display progress ratio on collapsed rows when unfinished work remains.
                if shouldShowTasks && !isExpanded {
                    Text("\(session.doneCount)/\(session.tasks.count)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.66))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.white.opacity(0.07))
                        )
                }

                sourceBadgeWithLogo(source: session.source)

                if let secondary = session.secondaryBadge, !secondary.isEmpty {
                    badgePill(
                        text: secondary,
                        color: Color.white.opacity(0.18),
                        foreground: Color.white.opacity(0.74)
                    )
                }

                Text(session.recencyText)
                    .font(.system(size: 9.8, design: .monospaced))
                    .foregroundColor(
                        session.state == .running
                            ? Color(red: 0.48, green: 0.78, blue: 1.0).opacity(0.88)
                            : .white.opacity(0.44)
                    )
                    .frame(minWidth: 26, alignment: .trailing)

                // Hide header jump button when expanded card already shows prominent action/approval CTA.
                if (isHovering || isExpanded || needsHumanAction) && !(isExpanded && showsActionCard) {
                    Button {
                        if state.soundEnabled { SoundService.shared.playClick() }
                        state.jumpToSession(session)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 10))
                            .foregroundColor(isHovering || needsHumanAction ? Color(red: 0.56, green: 0.78, blue: 1.0) : .white.opacity(0.55))
                            .frame(width: 20, height: 18)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(Color.white.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("跳转到 \(session.jumpTargetApp)")
                    .help("一键跳转到 \(session.jumpTargetApp)")
                }

                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white.opacity(0.35))
                    .frame(width: 10)
            }
            .padding(.top, isExpanded ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, isExpanded ? 7.5 : 6)
        .contentShape(Rectangle())
        .onTapGesture { onToggle() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: isExpanded ? "收起会话" : "展开会话") { onToggle() }
    }

    // MARK: - In-Place Expanded Detail Body

    private var expandedBody: some View {
        let hasTextSection = hasDistinctPrompt || shouldShowActionLine
        let hasAnyBodyContent = hasTextSection || showsActionCard || shouldShowTasks

        return VStack(alignment: .leading, spacing: 6) {
            Divider()
                .background(Color.white.opacity(0.06))
                .padding(.horizontal, 10)

            if hasTextSection {
                VStack(alignment: .leading, spacing: 3) {
                    if hasDistinctPrompt {
                        Text(session.promptPreview)
                            .font(.system(size: 11.2, weight: .regular))
                            .foregroundColor(.white.opacity(0.80))
                            .lineLimit(2)
                            .truncationMode(.tail)
                    }

                    if shouldShowActionLine {
                        Text(session.currentAction)
                            .font(.system(size: 10.8, weight: .regular))
                            .foregroundColor(.white.opacity(0.56))
                            .lineLimit(2)
                            .truncationMode(.tail)
                    }
                }
                .padding(.horizontal, 10)
            }

            // Waiting for human answer / confirmation banner (e.g., Antigravity ask_question, Codex/Claude input)
            if !hasPendingApproval, session.state == .waitingApproval, let prompt = session.pendingHumanPrompt {
                waitingHumanCard(prompt: prompt)
                    .padding(.horizontal, 8)
            }

            // Only show checklist when unfinished steps remain (zero clutter on completed sessions!)
            if shouldShowTasks {
                TaskListView(session: session)
                    .padding(.horizontal, 8)
            }

            // Clean fallback when manually expanding a completed session with no remaining tasks or actions
            if !hasAnyBodyContent && session.state == .completed {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(Color(red: 0.28, green: 0.84, blue: 0.54).opacity(0.85))
                    Text("本轮任务已全部完成 · \(session.recencyText)")
                        .font(.system(size: 10.8))
                        .foregroundColor(.white.opacity(0.52))
                    Spacer()
                }
                .padding(.horizontal, 10)
            }
        }
        .padding(.bottom, 8)
    }

    private func waitingHumanCard(prompt: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "questionmark.circle.fill")
                .font(.system(size: 14))
                .foregroundColor(Color(red: 0.98, green: 0.78, blue: 0.32))

            VStack(alignment: .leading, spacing: 2) {
                Text("等待你处理")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.38))
                Text(prompt)
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundColor(.white.opacity(0.90))
                    .lineLimit(2)
            }

            Spacer(minLength: 6)

            Button {
                if state.soundEnabled { SoundService.shared.playClick() }
                state.jumpToSession(session)
            } label: {
                HStack(spacing: 4) {
                    Text("去处理")
                        .font(.system(size: 11, weight: .bold))
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 9.5, weight: .bold))
                }
                .foregroundColor(Color(red: 0.12, green: 0.09, blue: 0.02))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(red: 0.96, green: 0.78, blue: 0.40))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(red: 0.20, green: 0.15, blue: 0.06).opacity(0.86))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color(red: 0.96, green: 0.74, blue: 0.28).opacity(0.45), lineWidth: 0.9)
                )
        )
    }

    private func sourceBadgeWithLogo(source: AgentSource) -> some View {
        let color = Color(hex: source.badgeColorHex)
        return HStack(spacing: 4) {
            AgentLogoView(source: source, state: .idle, size: 12)
            Text(source.rawValue)
                .font(.system(size: 9.8, weight: .medium))
                .foregroundColor(color.opacity(0.96))
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 1.5)
        .background(
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(color.opacity(0.20))
        )
    }

    private func badgePill(text: String, color: Color, foreground: Color) -> some View {
        Text(text)
            .font(.system(size: 9.8, weight: .medium))
            .foregroundColor(foreground)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(color.opacity(0.20))
            )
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
