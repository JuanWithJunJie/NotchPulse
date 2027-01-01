import AppKit
import SwiftUI

/// Renders the authentic macOS app icon for Google Antigravity (loaded from /Applications/Antigravity.app)
/// and crisp brand marks for Claude Code, Codex, DeepSeek Harness, and iTerm2.
struct AgentLogoView: View {
    @EnvironmentObject private var model: AppState
    let source: AgentSource
    var state: SessionActivityState = .idle
    var size: CGFloat = 18

    private static let antigravityIcon: NSImage? = {
        let candidates = [
            "/Applications/Antigravity.app",
            NSHomeDirectory() + "/Applications/Antigravity.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }()

    private static let iTermIcon: NSImage? = {
        let candidates = [
            "/Applications/iTerm.app",
            NSHomeDirectory() + "/Applications/iTerm.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }()

    private static let claudeIcon: NSImage? = {
        let candidates = [
            "/Applications/Claude.app",
            NSHomeDirectory() + "/Applications/Claude.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }()

    private static let codexIcon: NSImage? = {
        let candidates = [
            "/Applications/Codex.app",
            NSHomeDirectory() + "/Applications/Codex.app",
            "/Applications/ChatGPT.app",
            NSHomeDirectory() + "/Applications/ChatGPT.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }()

    private static let deepSeekIcon: NSImage? = {
        let candidates = [
            "/Applications/DeepSeek Harness.app",
            NSHomeDirectory() + "/Applications/DeepSeek Harness.app",
            "/Applications/DeepSeek.app",
            NSHomeDirectory() + "/Applications/DeepSeek.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }()

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            mainIcon
                .frame(width: size, height: size)

            // Subtle live status ring dot at bottom-right for all non-idle sessions
            if state != .idle {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: max(5, size * 0.30), height: max(5, size * 0.30))
                    .overlay(
                        Circle()
                            .stroke(Color(red: 0.05, green: 0.055, blue: 0.07), lineWidth: 1.1)
                    )
                    .offset(x: 1.5, y: 1.5)
            }
        }
        .frame(width: size, height: size)
    }

    private var statusDotColor: Color {
        switch state {
        case .waitingApproval: return Color(red: 0.98, green: 0.76, blue: 0.28)
        case .running: return Color(red: 0.35, green: 0.65, blue: 1.0)
        case .completed: return Color(red: 0.28, green: 0.84, blue: 0.54)
        case .error: return Color(red: 0.95, green: 0.38, blue: 0.38)
        case .idle: return .clear
        }
    }

    @ViewBuilder
    private var mainIcon: some View {
        switch source {
        case .antigravity:
            if let img = Self.antigravityIcon {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                // Crisp Google 4-color Antigravity A-prism fallback
                Image(systemName: "triangle.fill")
                    .font(.system(size: size * 0.78, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color(hex: 0x4285F4),
                                Color(hex: 0xEA4335),
                                Color(hex: 0xFBBC05),
                                Color(hex: 0x34A853)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

        case .claudeCode:
            if let img = Self.claudeIcon {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(Color(hex: 0xD97757).opacity(0.22))
                    Image(systemName: "sparkle")
                        .font(.system(size: size * 0.60, weight: .bold))
                        .foregroundColor(Color(hex: 0xE68A6B))
                }
            }

        case .codex:
            if let img = Self.codexIcon {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(Color(hex: 0x10B981).opacity(0.20))
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: size * 0.56, weight: .semibold))
                        .foregroundColor(Color(hex: 0x34D399))
                }
            }

        case .deepseekHarness:
            if let img = Self.deepSeekIcon {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(Color(hex: 0x4D6BFE).opacity(0.24))
                    Image(systemName: "water.waves")
                        .font(.system(size: size * 0.56, weight: .bold))
                        .foregroundColor(Color(hex: 0x6B88FF))
                }
            }

        case .iTerm2:
            if let img = Self.iTermIcon {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(Color.white.opacity(0.10))
                    Image(systemName: "terminal.fill")
                        .font(.system(size: size * 0.56))
                        .foregroundColor(.white.opacity(0.8))
                }
            }

        case .webhook:
            // Keep the small source mark static, using the same colours as its row.
            PixelSprite(companion: model.companion, pose: CompanionPose(activity: state),
                        size: size, source: .webhook)
        }
    }
}
