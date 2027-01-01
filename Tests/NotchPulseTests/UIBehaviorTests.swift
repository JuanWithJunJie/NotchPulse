import AppKit
import Carbon
import XCTest
@testable import NotchPulse

final class UIBehaviorTests: XCTestCase {
    private let request = PendingApproval(id: "a", sessionId: "same", title: "first", detail: "Review first")

    private func action(_ key: UInt16, focused: Bool = true, showingDetails: Bool = false,
                        modifiers: NSEvent.ModifierFlags = [], repeatKey: Bool = false,
                        displayed: PendingApproval? = nil) -> IslandShortcut? {
        IslandShortcut.action(keyCode: key, modifiers: modifiers, isRepeat: repeatKey,
                              focused: focused, showingDetails: showingDetails,
                              active: request, displayed: displayed ?? request, queueCount: 2)
    }

    func testShortcutsRequireFocusAndVisibleRequest() {
        let other = PendingApproval(id: "b", sessionId: "same", title: "second", detail: "Review second")
        for key: UInt16 in [36, 76, 53, 123, 124] {
            XCTAssertNil(action(key, focused: false))
            XCTAssertNil(action(key, displayed: other))
            XCTAssertNil(action(key, modifiers: .command))
            XCTAssertNil(action(key, repeatKey: true))
        }
        XCTAssertNil(action(36, showingDetails: true))
        XCTAssertNil(action(124, showingDetails: true))
        XCTAssertEqual(action(53, showingDetails: true), .closeDetails)
    }

    func testVisibleRequestOwnsShortcuts() {
        XCTAssertEqual(action(36), .allow("a"))
        XCTAssertEqual(action(76, modifiers: .numericPad), .allow("a"))
        XCTAssertEqual(action(53), .deny("a"))
        XCTAssertEqual(action(123, modifiers: .function), .previous)
        XCTAssertEqual(action(124), .next)
        var readOnly = request
        readOnly.isReadOnlyJump = true
        XCTAssertNil(IslandShortcut.action(keyCode: 36, modifiers: [], isRepeat: false,
                                           focused: true, showingDetails: false, active: readOnly,
                                           displayed: readOnly, queueCount: 1))
    }

    func testJumpTreatsTabHintAsOneLiteralArgument() throws {
        let hint = "项目 \"demo\" \\ • \n tab"
        let event = WindowJumpService.selectionEvent(hint: hint)
        let arguments = try XCTUnwrap(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
        XCTAssertEqual(arguments.numberOfItems, 1)
        XCTAssertEqual(arguments.atIndex(1)?.stringValue, hint)
        XCTAssertEqual(event.paramDescriptor(forKeyword: AEKeyword(keyASSubroutineName))?.stringValue, "selectsession")
        XCTAssertEqual(WindowJumpService.knownApplicationFile(for: "iTerm2"), "iTerm.app")
        XCTAssertEqual(WindowJumpService.knownApplicationFile(for: "codex"), "Codex.app")
        XCTAssertNil(WindowJumpService.knownApplicationFile(for: "Codex Helper"))
        XCTAssertNil(WindowJumpService.knownApplicationFile(for: "/Applications/Codex.app"))
    }

    @MainActor
    func testSelectedEventRemainsVisibleAfterRanking() {
        let sessions = (1...10).map { index in
            AgentSession(id: String(index), title: "Session", source: .webhook, promptPreview: "",
                         currentAction: "", tasks: [], state: index == 10 ? .completed : .running,
                         startedAt: Date(), updatedAt: Date(), jumpTargetApp: "iTerm2")
        }
        let selected = NotchRootView.visibleSessions(sessions, selected: sessions.last)
        XCTAssertEqual(selected.count, 8)
        XCTAssertEqual(selected.last?.id, "10")
        XCTAssertEqual(NotchRootView.visibleSessions(sessions, selected: sessions.first), Array(sessions.prefix(8)))
        XCTAssertEqual(NotchRootView.visibleSessions([], selected: nil), [])
    }

    func testHoverAndStepSoundsDoNotInterruptAlerts() {
        for (hover, step, completed, waiting) in [
            ("expand", "stepDone", "taskCompleted", "approval"),
            ("retro-expand", "retro-coin", "retro-stageClear", "retro-questionBlock")
        ] {
            XCTAssertLessThan(SoundService.priority(for: hover), SoundService.priority(for: step))
            XCTAssertLessThan(SoundService.priority(for: step), SoundService.priority(for: completed))
            XCTAssertLessThan(SoundService.priority(for: completed), SoundService.priority(for: waiting))
        }
    }

    func testUsageReadoutDistinguishesTokensFromQuota() {
        let local = QuotaWindow(label: "5h", percentUsed: nil, percentRemaining: nil,
                                displayValue: "2.5M", resetCountdown: "")
        XCTAssertEqual(local.summary(remaining: true), "5h 2.5M")
        XCTAssertEqual(local.summary(remaining: false), "5h 2.5M")
        let custom = QuotaWindow(label: "7d", percentUsed: 90, percentRemaining: 10,
                                 displayValue: "10%", resetCountdown: "2h")
        XCTAssertEqual(custom.summary(remaining: true), "7d 剩余 10%（2h）")
        XCTAssertEqual(custom.summary(remaining: false), "7d 已用 90%（2h）")
    }

    func testMissingResetDateDoesNotImplyFullQuota() {
        var bucket = QuotaBucketDetail(id: "1", name: "Model", window: "5h", remainingFraction: 0.999,
                                       resetTime: nil, resetCountdown: "未知")
        XCTAssertEqual(bucket.resetLabel, "重置时间未知")
        bucket.remainingFraction = 1
        XCTAssertEqual(bucket.resetLabel, "满额")
        bucket.resetTime = Date()
        bucket.resetCountdown = "即将重置"
        XCTAssertEqual(bucket.resetLabel, "即将重置")
    }
}
