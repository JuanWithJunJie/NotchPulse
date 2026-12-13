import AppKit
import Foundation

final class WindowJumpService {
    static let shared = WindowJumpService()
    private init() {}

    var isITermRunning: Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.googlecode.iterm2" || $0.localizedName == "iTerm2"
        }
    }

    @discardableResult
    func jump(appName: String, windowHint: String?) -> Bool {
        let normalized = appName.lowercased()

        // Specialized iTerm2 tab/session targeting via AppleScript
        if normalized.contains("iterm") {
            if focusITerm2(matching: windowHint) {
                return true
            }
        }

        // Try exact or partial match among currently running apps
        let running = NSWorkspace.shared.runningApplications
        if let app = running.first(where: { candidate in
            let name = (candidate.localizedName ?? "").lowercased()
            let bundle = (candidate.bundleIdentifier ?? "").lowercased()
            return name == normalized || name.contains(normalized) || bundle.contains(normalized)
        }) {
            return app.activate(options: [.activateAllWindows])
        }

        // Fallback: try launching/activating by application name via AppleScript
        let escaped = appName.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"\(escaped)\" to activate"
        return runAppleScript(script)
    }

    private func focusITerm2(matching hint: String?) -> Bool {
        guard isITermRunning else { return false }

        if let hint = hint, !hint.isEmpty {
            let escapedHint = hint.replacingOccurrences(of: "\"", with: "\\\"")
            let script = """
            tell application "iTerm2"
                activate
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            try
                                if (name of s) contains "\(escapedHint)" then
                                    select w
                                    select t
                                    select s
                                    return true
                                end if
                            end try
                        end repeat
                    end repeat
                end repeat
            end tell
            """
            if runAppleScript(script) {
                return true
            }
        }

        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.googlecode.iterm2" }) {
            return app.activate(options: [.activateAllWindows])
        }
        return false
    }

    @discardableResult
    private func runAppleScript(_ source: String) -> Bool {
        var errorDict: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return false }
        script.executeAndReturnError(&errorDict)
        return errorDict == nil
    }
}
