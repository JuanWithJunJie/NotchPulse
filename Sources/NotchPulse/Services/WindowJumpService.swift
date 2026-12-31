import AppKit
import Carbon

final class WindowJumpService {
    static let shared = WindowJumpService()
    private init() {}

    private static let iTermID = "com.googlecode.iterm2"
    private var iTerm: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.iTermID).first
    }
    var isITermRunning: Bool { iTerm != nil }

    @discardableResult
    func jump(appName: String, windowHint: String?) -> Bool {
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        if ["iterm", "iterm2", Self.iTermID].contains(name.lowercased()), let app = iTerm {
            if let hint = windowHint, !hint.isEmpty,
               let script = NSAppleScript(source: Self.selectSession) {
                var error: NSDictionary?
                let result = script.executeAppleEvent(Self.selectionEvent(hint: hint), error: &error)
                if error == nil && result.booleanValue { return true }
            }
            return app.activate(options: [.activateAllWindows])
        }

        // Webhooks can provide names. Never interpolate them into AppleScript or
        // fall back to a partial match such as a similarly named helper process.
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame ||
                $0.bundleIdentifier?.caseInsensitiveCompare(name) == .orderedSame
        }) {
            return app.activate(options: [.activateAllWindows])
        }

        guard let file = Self.knownApplicationFile(for: name) else { return false }
        for folder in ["/Applications", NSHomeDirectory() + "/Applications"] {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: url.path) {
                return NSWorkspace.shared.open(url)
            }
        }
        return false
    }

    static func knownApplicationFile(for name: String) -> String? {
        if ["iterm", "iterm2", iTermID].contains(name.lowercased()) { return "iTerm.app" }
        let names = ["Antigravity", "Claude", "Codex", "ChatGPT", "Visual Studio Code", "Cursor", "DeepSeek Harness", "DeepSeek"]
        return names.first { $0.caseInsensitiveCompare(name) == .orderedSame }.map { $0 + ".app" }
    }

    // The script is fixed. The project or tab name travels as a string descriptor,
    // preserving literal quotes, backslashes, newlines and Unicode.
    static func selectionEvent(hint: String) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite),
            eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        let arguments = NSAppleEventDescriptor.list()
        arguments.insert(NSAppleEventDescriptor(string: hint), at: 1)
        event.setParam(NSAppleEventDescriptor(string: "selectsession"), forKeyword: AEKeyword(keyASSubroutineName))
        event.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    private static let selectSession = """
    on selectsession(sessionHint)
        tell application id "com.googlecode.iterm2"
            activate
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        try
                            if (name of s) contains sessionHint then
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
        return false
    end selectsession
    """
}
