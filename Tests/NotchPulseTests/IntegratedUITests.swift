import Carbon
import SwiftUI
import XCTest
@testable import NotchPulse

final class IntegratedUITests: XCTestCase {
    private let id = "01234567-89ab-cdef-0123-456789abcdef"

    private func session(source: AgentSource = .codex, app: String = "Codex", link: String) -> AgentSession {
        AgentSession(id: "fixture", title: "Demo", source: source, promptPreview: "",
                     currentAction: "", tasks: [], state: .running, startedAt: Date(),
                     updatedAt: Date(), jumpTargetApp: app, deepLinkURL: link, nativeSessionId: id)
    }

    func testCodexLinkMustMatchSourceClientAndThread() {
        let link = "codex://threads/\(id)"
        for app in ["Codex", "ChatGPT"] {
            let route = WindowJumpService.deepLink(for: session(app: app, link: link))
            XCTAssertEqual(route?.client, .codex)
            XCTAssertEqual(route?.url.absoluteString, link)
        }
        for invalid in ["codex://settings/\(id)", "https://threads/\(id)", "\(link)?key=foo",
                        "\(link)#other", "codex://threads/\(UUID().uuidString)", "file:///tmp/example"] {
            XCTAssertNil(WindowJumpService.deepLink(for: session(link: invalid)))
        }
        XCTAssertNil(WindowJumpService.deepLink(for: session(source: .webhook, link: link)))
        XCTAssertNil(WindowJumpService.deepLink(for: session(app: "iTerm2", link: link)))
        var malformed = session(link: "codex://threads/../settings")
        malformed.nativeSessionId = "../settings"
        XCTAssertNil(WindowJumpService.deepLink(for: malformed))
    }

    func testClaudeLinkOnlyAcceptsOneDesktopSessionIdentifier() {
        let prefix = "claude://code/continue?session="
        let route = WindowJumpService.deepLink(for: session(source: .claudeCode, app: "Claude",
                                                            link: prefix + "local_abc-123"))
        XCTAssertEqual(route?.client, .claude)
        for invalid in ["abc", "local_", "local_a&next=123", "local_../b", "local_a%2Fb", "local_中文"] {
            XCTAssertNil(WindowJumpService.deepLink(for: session(source: .claudeCode, app: "Claude",
                                                                 link: prefix + invalid)))
        }
    }

    func testSidebarRevealRejectsAmbiguousButtonNamesAndUnknownToggleState() {
        func matches(_ label: String, toolbar: Bool = true, expanded: Bool? = nil) -> Bool {
            WindowJumpService.canRevealSidebar(role: "AXButton", inToolbar: toolbar, label: label, expanded: expanded)
        }
        XCTAssertTrue(matches("Show Sidebar"))
        XCTAssertTrue(matches("切换侧边栏", expanded: false))
        XCTAssertFalse(matches("Hide Sidebar"))
        XCTAssertFalse(matches("Toggle Sidebar"))
        XCTAssertFalse(matches("Show Sidebar", toolbar: false))
        XCTAssertFalse(matches("Show Sidebar", expanded: true))
        XCTAssertFalse(matches("Reset Sidebar"))
    }

    func testOnlyLocalApplicationsAreCandidatesForVerification() {
        XCTAssertTrue(WindowJumpService.isInstalledClient(URL(fileURLWithPath: "/Applications/Codex.app")))
        for path in ["/tmp/Codex.app", "/ApplicationsFake/Codex.app", "/Applications/Codex",
                     "/Applications/../tmp/Codex.app"] {
            XCTAssertFalse(WindowJumpService.isInstalledClient(URL(fileURLWithPath: path)))
        }
        XCTAssertFalse(WindowJumpService.isInstalledClient(URL(string: "https://example.invalid/Applications/Codex.app")!))
    }

    func testAntigravityMatchingRequiresExactConversationURL() throws {
        let local = "http://127.0.0.1:3000/c/\(id)"
        XCTAssertTrue(WindowJumpService.matchesConversation(try XCTUnwrap(URL(string: local)), id: id))
        for invalid in ["https://example.invalid/c/\(id)", "http://localhost/c/\(UUID().uuidString)",
                        "\(local)/other", "\(local)?redirect=other", "\(local)#other",
                        "http://localhost/%63/\(id)", "http://user@localhost/c/\(id)"] {
            XCTAssertFalse(WindowJumpService.matchesConversation(try XCTUnwrap(URL(string: invalid)), id: id))
        }
    }

    func testSidebarSelectionRequiresAConversationRowAndTheWholeTitle() {
        func matches(_ role: String, _ listName: String?, _ title: String) -> Bool {
            WindowJumpService.matchesSessionRow(role: role, listName: listName,
                                                 title: title, sessionTitle: "Session demo")
        }
        XCTAssertTrue(matches("AXRow", "Conversations", "Session demo"))
        XCTAssertTrue(matches("AXRow", "会话列表", "Session demo"))
        XCTAssertFalse(matches("AXButton", "Conversations", "Session demo"))
        XCTAssertFalse(matches("AXLink", "Conversations", "Session demo"))
        XCTAssertFalse(matches("AXRow", nil, "Session demo"))
        XCTAssertFalse(matches("AXRow", "Files", "Session demo"))
        XCTAssertFalse(matches("AXRow", "Chats", "Session demo 2"))
    }

    func testITermPaneArgumentsRemainSeparateLiteralValues() throws {
        let hint = "demo \"workspace\"\nTab"
        let tty = "/dev/ttys007"
        let event = WindowJumpService.selectionEvent(hint: hint, sessionID: id, tty: tty)
        XCTAssertEqual(event.paramDescriptor(forKeyword: AEKeyword(keyASSubroutineName))?.stringValue, "selectpane")
        let arguments = try XCTUnwrap(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
        XCTAssertEqual(arguments.numberOfItems, 3)
        XCTAssertEqual((1...3).compactMap { arguments.atIndex($0)?.stringValue }, [hint, id, tty])
    }

    func testQuotaReadoutsKeepMissingWindowsAndRealUnits() {
        var snapshot = QuotaSnapshot.placeholder(for: .deepseekHarness)
        XCTAssertEqual(snapshot.compactSummary(remaining: true), "--")
        snapshot.shortWindow.displayValue = "¥12.34"
        XCTAssertFalse(snapshot.supportsPercentageMode)
        XCTAssertEqual(snapshot.compactSummary(remaining: false), "¥12.34 · --")
        let detail = QuotaBucketDetail(id: "balance", name: "Balance", window: "balance", remainingFraction: 1,
                                       resetTime: nil, resetCountdown: "", customDisplayValue: "¥12.34",
                                       subtitle: "充值余额")
        XCTAssertEqual(detail.resetLabel, "充值余额")
        snapshot.longWindow = QuotaWindow(label: "7d", percentUsed: 20, percentRemaining: 80,
                                          displayValue: "80%", resetCountdown: "")
        XCTAssertTrue(snapshot.supportsPercentageMode)
        XCTAssertEqual(snapshot.compactSummary(remaining: false), "¥12.34 · 20%")
    }

    @MainActor
    func testCustomPushesCanBeDisplayedWithoutEnablingAnyRemoteService() {
        _ = NSApplication.shared
        let state = makeState()
        for provider: AgentSource in [.iTerm2, .webhook] {
            var custom = QuotaSnapshot.placeholder(for: provider)
            custom.shortWindow.displayValue = "2.3M"
            custom.statusNote = nil
            state.updateQuota(custom)
            XCTAssertTrue(state.availableQuotaProviders.contains(provider))
            XCTAssertFalse(state.quotaAccess(for: provider).canRefresh)
            state.selectedQuotaProvider = provider
            state.showUsageDetail = true
            XCTAssertEqual(state.currentCarouselQuotaProvider, provider)
            XCTAssertEqual(state.quotaSnapshot(for: provider), custom)
        }
        XCTAssertEqual(state.availableQuotaProviders.count, AppState.quotaProviders.count + 2)
        let view = NSHostingView(rootView: UsageDetailView().environmentObject(state).frame(width: 480))
        XCTAssertGreaterThan(view.fittingSize.height, 0)
    }
}
