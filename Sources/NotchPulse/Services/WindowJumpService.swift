import AppKit
import ApplicationServices
import Carbon
import Security

struct SessionJumpResult {
    let activatedApp: Bool
    let focusedExactSession: Bool
    let needsAccessibilityPermission: Bool
    let message: String
}

final class WindowJumpService: Sendable {
    static let shared = WindowJumpService()
    private init() {}

    private let jumpQueue = DispatchQueue(label: "com.notchpulse.window-jump", qos: .userInitiated)
    private static let iTermID = "com.googlecode.iterm2"
    private var iTerm: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.iTermID).first
    }
    var isITermRunning: Bool { iTerm != nil }
    var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// Only the explicit Settings button may request permission.
    @MainActor
    func openAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    enum Client: String {
        case codex = "com.openai.codex"
        case claude = "com.anthropic.claudefordesktop"
        case antigravity = "com.google.antigravity"
        case deepseek = "com.deepseek.dsh"
        case vsCode = "com.microsoft.VSCode"
        case cursor = "com.todesktop.230313mzl4w4u92"

        private var team: String {
            switch self {
            case .codex: return "2DC432GLL2"
            case .claude: return "Q6L2SF6YDW"
            case .antigravity: return "EQHXZ8M8AV"
            case .deepseek: return "NAN929V4UM"
            case .vsCode: return "UBF8T346G9"
            case .cursor: return "VDXQ22DGB9"
            }
        }

        // Bundle IDs alone do not establish who signed the URL handler.
        private var signingRequirement: SecRequirement? {
            var requirement: SecRequirement?
            let rule = "anchor apple generic and identifier \"\(rawValue)\" and certificate leaf[subject.OU] = \"\(team)\""
            guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else {
                return nil
            }
            return requirement
        }

        func verifies(_ application: URL) -> Bool {
            var code: SecStaticCode?
            guard WindowJumpService.isInstalledClient(application), let signingRequirement,
                  SecStaticCodeCreateWithPath(application as CFURL, [], &code) == errSecSuccess,
                  let code else { return false }
            return SecStaticCodeCheckValidity(code, [], signingRequirement) == errSecSuccess
        }

        func verifies(pid: pid_t) -> Bool {
            let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
            var code: SecCode?
            guard let signingRequirement,
                  SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess,
                  let code else { return false }
            return SecCodeCheckValidity(code, [], signingRequirement) == errSecSuccess
        }
    }

    static func isInstalledClient(_ url: URL) -> Bool {
        guard url.isFileURL, url.pathExtension == "app",
              url.host == nil || url.host == "" || url.host == "localhost" else { return false }
        let parent = url.standardizedFileURL.deletingLastPathComponent().path
        return ["/Applications", NSHomeDirectory() + "/Applications"].contains {
            parent == $0 || parent.hasPrefix($0 + "/")
        }
    }

    /// Accept only the two canonical routes emitted by local monitors. Claude's
    /// desktop session ID is distinct from its CLI transcript ID.
    static func deepLink(for session: AgentSession) -> (client: Client, url: URL)? {
        guard let raw = session.deepLinkURL, raw.utf8.count < 200,
              let url = URL(string: raw) else { return nil }
        switch (session.source, session.jumpTargetApp) {
        case (.codex, "Codex"), (.codex, "ChatGPT"):
            guard let id = session.nativeSessionId, UUID(uuidString: id) != nil,
                  raw == "codex://threads/\(id)" else { return nil }
            return (.codex, url)
        case (.claudeCode, "Claude"):
            let prefix = "claude://code/continue?session="
            guard raw.hasPrefix(prefix) else { return nil }
            let id = String(raw.dropFirst(prefix.count))
            let localID = id.hasPrefix("local_") && id.count > 6 && id.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
            }
            guard localID || UUID(uuidString: id) != nil else { return nil }
            return (.claude, url)
        default:
            return nil
        }
    }

    @MainActor
    func jump(to session: AgentSession, completion: @escaping @MainActor (SessionJumpResult) -> Void) {
        guard let link = Self.deepLink(for: session) else {
            focusApplication(for: session, completion: completion)
            return
        }
        let unverified = SessionJumpResult(activatedApp: false, focusedExactSession: false,
                                           needsAccessibilityPermission: false,
                                           message: "未找到可验证的 \(session.jumpTargetApp) 客户端")
        guard let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: link.client.rawValue) else {
            completion(unverified)
            return
        }
        // Resolve an explicit, signed client instead of the system's default
        // scheme handler. Hand-off does not prove a thread became visible.
        jumpQueue.async {
            let application = application.resolvingSymlinksInPath()
            let trusted = link.client.verifies(application)
            DispatchQueue.main.async {
                guard trusted else {
                    completion(unverified)
                    return
                }
                NSWorkspace.shared.open([link.url], withApplicationAt: application, configuration: .init()) { app, error in
                    Task { @MainActor in
                        if app != nil && error == nil {
                            completion(SessionJumpResult(activatedApp: true, focusedExactSession: false,
                                                         needsAccessibilityPermission: false,
                                                         message: "已向 \(session.jumpTargetApp) 发送会话链接"))
                        } else {
                            self.focusApplication(for: session, completion: completion)
                        }
                    }
                }
            }
        }
    }

    @MainActor
    private func focusApplication(for session: AgentSession,
                                  completion: @escaping @MainActor (SessionJumpResult) -> Void) {
        let name = session.jumpTargetApp.trimmingCharacters(in: .whitespacesAndNewlines)
        let hint = session.jumpWindowHint ?? session.title
        func result(activated: Bool, exact: Bool = false, needsPermission: Bool = false) -> SessionJumpResult {
            let message: String
            if !activated { message = "未找到可用的 \(name)" }
            else if exact { message = "已直达 \(name) · \(session.title.prefix(24))" }
            else if needsPermission { message = "已切至 \(name)，可在设置中授权辅助功能以定位会话" }
            else { message = "已切至 \(name)" }
            return SessionJumpResult(activatedApp: activated, focusedExactSession: exact,
                                     needsAccessibilityPermission: needsPermission, message: message)
        }

        if Self.isITerm(name), let app = iTerm {
            let match = selectPane(hint: hint, sessionID: session.source == .iTerm2 ? session.nativeSessionId : nil,
                                   tty: session.jumpTTY)
            completion(result(activated: match != nil || app.activate(options: [.activateAllWindows]),
                              exact: match == "exact"))
            return
        }
        guard let app = runningApp(named: name) else {
            completion(result(activated: openKnownApplication(name)))
            return
        }
        let activated = app.isActive || app.activate(options: [.activateAllWindows])
        let antigravity = session.source == .antigravity && app.bundleIdentifier == Client.antigravity.rawValue
        guard activated, Self.knownApplicationFile(for: name) != nil,
              session.source != .webhook, isAccessibilityTrusted else {
            completion(result(activated: activated, needsPermission: activated && antigravity && !isAccessibilityTrusted))
            return
        }
        let pid = app.processIdentifier
        let client = app.bundleIdentifier.flatMap(Client.init(rawValue:))
        jumpQueue.async {
            let verified = client.flatMap { $0.verifies(pid: pid) ? $0 : nil }
            let exact = self.focusWindow(pid: pid, session: session, verified: verified)
            DispatchQueue.main.async { completion(result(activated: true, exact: exact)) }
        }
    }

    @discardableResult
    func jump(appName: String, windowHint: String?) -> Bool {
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.isITerm(name), let app = iTerm {
            if let hint = windowHint, !hint.isEmpty, selectPane(hint: hint) != nil { return true }
            return app.activate(options: [.activateAllWindows])
        }
        if let app = runningApp(named: name) { return app.activate(options: [.activateAllWindows]) }
        return openKnownApplication(name)
    }

    private func runningApp(named name: String) -> NSRunningApplication? {
        guard !name.isEmpty else { return nil }
        let file = Self.knownApplicationFile(for: name)
        return NSWorkspace.shared.runningApplications.first {
            guard !$0.isTerminated, $0.activationPolicy != .prohibited else { return false }
            return $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame ||
                $0.bundleIdentifier?.caseInsensitiveCompare(name) == .orderedSame ||
                (file != nil && $0.bundleURL?.lastPathComponent == file)
        }
    }

    private func openKnownApplication(_ name: String) -> Bool {
        guard let file = Self.knownApplicationFile(for: name) else { return false }
        for folder in ["/Applications", NSHomeDirectory() + "/Applications"] {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(file).resolvingSymlinksInPath()
            if Self.isInstalledClient(url), FileManager.default.fileExists(atPath: url.path) {
                return NSWorkspace.shared.open(url)
            }
        }
        return false
    }

    private static func isITerm(_ name: String) -> Bool {
        ["iterm", "iterm2", iTermID].contains(name.lowercased())
    }

    static func knownApplicationFile(for name: String) -> String? {
        if isITerm(name) { return "iTerm.app" }
        let names = ["Antigravity", "Claude", "Codex", "ChatGPT", "Visual Studio Code", "Cursor", "DeepSeek Harness", "DeepSeek"]
        return names.first { $0.caseInsensitiveCompare(name) == .orderedSame }.map { $0 + ".app" }
    }

    // MARK: - iTerm2

    private func selectPane(hint: String, sessionID: String? = nil, tty: String? = nil) -> String? {
        guard let script = NSAppleScript(source: Self.selectSession) else { return nil }
        var error: NSDictionary?
        let event = Self.selectionEvent(hint: hint, sessionID: sessionID, tty: tty)
        let response = script.executeAppleEvent(event, error: &error)
        guard error == nil, let value = response.stringValue, value == "exact" || value == "hint" else { return nil }
        return value
    }

    static func selectionEvent(hint: String, sessionID: String? = nil, tty: String? = nil) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite),
            eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        let arguments = NSAppleEventDescriptor.list()
        let hasIdentifiers = sessionID != nil || tty != nil
        let values = hasIdentifiers ? [hint, sessionID ?? "", tty ?? ""] : [hint]
        for (index, value) in values.enumerated() {
            arguments.insert(NSAppleEventDescriptor(string: value), at: index + 1)
        }
        let handler = hasIdentifiers ? "selectpane" : "selectsession"
        event.setParam(NSAppleEventDescriptor(string: handler), forKeyword: AEKeyword(keyASSubroutineName))
        event.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    private static let selectSession = """
    on selectsession(sessionHint)
        return my selectpane(sessionHint, "", "")
    end selectsession

    on selectpane(sessionHint, targetID, targetTTY)
        with timeout of 2 seconds
            set searchUntil to (current date) + 2
            tell application id "com.googlecode.iterm2"
                repeat with criterion in {"id", "tty", "name"}
                    set selectorName to contents of criterion
                    if (selectorName is "id" and targetID is not "") or (selectorName is "tty" and targetTTY is not "") or (selectorName is "name" and sessionHint is not "") then
                        set chosenPane to missing value
                        repeat with w in windows
                            repeat with t in tabs of w
                                repeat with s in sessions of t
                                    if (current date) > searchUntil then return "none"
                                    set matched to false
                                    if selectorName is "id" then
                                        set matched to ((unique ID of s) is targetID)
                                    else if selectorName is "tty" then
                                        set matched to ((tty of s) is targetTTY)
                                    else
                                        set matched to ((name of s) contains sessionHint)
                                    end if
                                    if matched then
                                        if chosenPane is not missing value then return "none"
                                        set chosenWindow to contents of w
                                        set chosenTab to contents of t
                                        set chosenPane to contents of s
                                    end if
                                end repeat
                            end repeat
                        end repeat
                        if chosenPane is not missing value then
                            activate
                            select chosenWindow
                            select chosenTab
                            select chosenPane
                            if selectorName is "name" then return "hint"
                            return "exact"
                        end if
                    end if
                end repeat
            end tell
        end timeout
        return "none"
    end selectpane
    """

    // MARK: - Accessibility

    static func matchesConversation(_ url: URL, id: String) -> Bool {
        guard UUID(uuidString: id) != nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              url.path(percentEncoded: true).lowercased() == "/c/" + id.lowercased() else { return false }
        switch (url.scheme?.lowercased(), url.host?.lowercased()) {
        case ("https", "antigravity.google"): return url.port == nil || url.port == 443
        case ("antigravity", "app"), ("app", "antigravity"): return url.port == nil
        case ("http", "127.0.0.1"), ("http", "localhost"): return true
        default: return false
        }
    }

    /// An AX row can only be selected inside a named conversation list.
    /// Generic buttons, workspace names and partial title matches are excluded.
    static func matchesSessionRow(role: String, listName: String?, title: String, sessionTitle: String) -> Bool {
        let names = ["conversations", "sessions", "threads", "chats", "recent chats",
                     "会话", "会话列表", "对话", "聊天", "最近会话"]
        guard role == "AXRow", let listName, names.contains(listName.lowercased()),
              sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return false }
        return title == sessionTitle
    }

    /// Only a verified client's native toolbar can expose the sidebar. A generic
    /// toggle without a known collapsed state could just as easily hide it.
    static func canRevealSidebar(role: String, inToolbar: Bool, label: String, expanded: Bool?) -> Bool {
        guard role == "AXButton", inToolbar, expanded != true else { return false }
        let action = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["show sidebar", "show side bar", "显示侧边栏", "显示边栏"].contains(action) ||
            (expanded == false && ["toggle sidebar", "toggle side bar", "切换侧边栏"].contains(action))
    }

    private struct NavigationItem {
        let window: AXUIElement
        let element: AXUIElement
    }

    private func focusWindow(pid: pid_t, session: AgentSession, verified: Client?) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let id = session.nativeSessionId ?? (session.id.hasPrefix("ag-") ? String(session.id.dropFirst(3)) : "")
        let link = Self.deepLink(for: session)
        func matchesLink(_ url: URL) -> Bool {
            if verified == .antigravity && session.source == .antigravity {
                return Self.matchesConversation(url, id: id)
            }
            guard let link else { return false }
            return link.client == verified && link.url.absoluteString == url.absoluteString
        }
        if verified != nil {
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        let hints = [session.title, session.jumpWindowHint ?? ""].filter { $0.count >= 3 }
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        let nodeLimit = 3000
        var remaining = nodeLimit
        var matchedWindows = [AXUIElement]()
        var links = [NavigationItem]()
        var rows = [NavigationItem]()
        var revealButtons = [AXUIElement]()
        var sawConversationLink = false
        var revealed = false
        func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
            var value: AnyObject?
            AXUIElementCopyAttributeValue(element, key as CFString, &value)
            return value
        }
        func title(_ node: AXUIElement) -> String {
            let title = attribute(node, kAXTitleAttribute) as? String ?? ""
            return title.isEmpty ? attribute(node, kAXDescriptionAttribute) as? String ?? "" : title
        }
        func matchesURL(_ node: AXUIElement) -> Bool {
            let raw = attribute(node, kAXURLAttribute)
            let url = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
            return url.map(matchesLink) ?? false
        }
        func isRevealButton(_ node: AXUIElement, role: String) -> Bool {
            Self.canRevealSidebar(role: role, inToolbar: true, label: title(node),
                                  expanded: attribute(node, kAXExpandedAttribute) as? Bool)
        }
        func search(_ node: AXUIElement, window: AXUIElement, listName: String?, depth: Int, inToolbar: Bool = false) {
            guard depth < 40, remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else {
                remaining = 0
                return
            }
            remaining -= 1
            let role = attribute(node, kAXRoleAttribute) as? String ?? ""
            var container = listName
            switch role {
            case "AXLink":
                if matchesURL(node) { links.append(.init(window: window, element: node)) }
                if verified == .antigravity,
                   let raw = attribute(node, kAXURLAttribute), String(describing: raw).contains("/c/") {
                    sawConversationLink = true
                }
            case "AXButton" where inToolbar && verified == .antigravity && session.source == .antigravity:
                if isRevealButton(node, role: role) { revealButtons.append(node) }
            case "AXList", "AXOutline", "AXTable":
                container = title(node)
            case "AXRow":
                if Self.matchesSessionRow(role: role, listName: listName, title: title(node), sessionTitle: session.title) {
                    rows.append(.init(window: window, element: node))
                }
            default: break
            }
            if let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] {
                for child in children {
                    search(child, window: window, listName: container, depth: depth + 1,
                           inToolbar: role == "AXToolbar" || (inToolbar && role == "AXGroup"))
                    if remaining <= 0 { break }
                }
            }
        }

        // Electron can expose an empty tree immediately after activation.
        // Allow one warm-up retry and at most one explicit Show Sidebar action.
        for attempt in 0...2 {
            matchedWindows.removeAll()
            links.removeAll()
            rows.removeAll()
            revealButtons.removeAll()
            sawConversationLink = false
            let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
            for window in windows {
                if let name = attribute(window, kAXTitleAttribute) as? String,
                   hints.contains(where: { name.localizedCaseInsensitiveContains($0) }) {
                    matchedWindows.append(window)
                }
                if verified != nil { search(window, window: window, listName: nil, depth: 0) }
                guard remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else { return false }
            }
            guard verified != nil, links.isEmpty, rows.isEmpty else { break }
            if attempt == 0, nodeLimit - remaining < 40 {
                Thread.sleep(forTimeInterval: 0.2)
                continue
            }
            guard attempt < 2, !revealed, !sawConversationLink, UUID(uuidString: id) != nil,
                  revealButtons.count == 1, let button = revealButtons.first,
                  NSRunningApplication(processIdentifier: pid)?.isActive == true,
                  isRevealButton(button, role: attribute(button, kAXRoleAttribute) as? String ?? ""),
                  AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { break }
            revealed = true
            Thread.sleep(forTimeInterval: 0.25)
        }
        guard NSRunningApplication(processIdentifier: pid)?.isActive == true else { return false }
        if links.count == 1, let item = links.first {
            AXUIElementPerformAction(item.window, kAXRaiseAction as CFString)
            AXUIElementPerformAction(item.element, "AXScrollToVisible" as CFString)
            // Scrolling can recycle a virtualized row. Recheck before acting.
            guard attribute(item.element, kAXRoleAttribute) as? String == "AXLink",
                  matchesURL(item.element) else { return false }
            return AXUIElementPerformAction(item.element, kAXPressAction as CFString) == .success
        }
        if links.isEmpty, rows.count == 1, let item = rows.first {
            AXUIElementPerformAction(item.window, kAXRaiseAction as CFString)
            // A title cannot prove native session identity. Only change selection.
            if title(item.element) == session.title {
                AXUIElementSetAttributeValue(item.element, kAXSelectedAttribute as CFString, kCFBooleanTrue)
            }
        } else if matchedWindows.count == 1, let window = matchedWindows.first {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        return false
    }
}
