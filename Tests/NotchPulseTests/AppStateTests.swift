import XCTest
@testable import NotchPulse

extension XCTestCase {
    @MainActor
    func makeState() -> AppState {
        let suite = "NotchPulseTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "np.soundEnabled")
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return AppState(defaults: defaults)
    }
}

@MainActor
final class AppStateTests: XCTestCase {
    private func session(_ id: String = "build", _ state: SessionActivityState = .running,
                         age: TimeInterval = 0, token: String? = nil) -> AgentSession {
        AgentSession(id: id, title: id, source: .webhook, promptPreview: "", currentAction: "work",
                     tasks: [], state: state, startedAt: Date().addingTimeInterval(-60),
                     updatedAt: Date().addingTimeInterval(-age), jumpTargetApp: "iTerm2", eventToken: token)
    }

    private func approval(_ id: String, session: String = "build") -> PendingApproval {
        PendingApproval(id: id, sessionId: session, title: id, detail: "Review \(id)")
    }

    func testNewFailuresStayLocalAndYieldToRunningWorkAndRequests() {
        let state = makeState()
        state.onRequestAutoExpand = { _ in XCTFail("Failure opened the drawer") }
        state.upsertWebhookSession(session("old", .error))
        XCTAssertEqual(state.islandActivity, .idle)
        state.upsertWebhookSession(session())
        state.upsertWebhookSession(session("build", .error))
        let reaction = state.lastReaction
        XCTAssertEqual(reaction?.cue, .failure)
        XCTAssertEqual(reaction?.sessionID, "build")
        XCTAssertEqual(state.islandActivity, .error)
        state.upsertWebhookSession(session("build", .error))
        XCTAssertEqual(state.lastReaction, reaction)
        state.upsertWebhookSession(session("other", .running))
        XCTAssertEqual(state.islandActivity, .running)
        state.autoPeekOnEvents = false
        state.enqueueApproval(approval("a", session: "review"))
        let approval = state.lastReaction
        state.upsertWebhookSession(session("other", .error))
        XCTAssertEqual(state.lastReaction, approval)
        XCTAssertEqual(state.islandActivity, .waitingApproval)
        XCTAssertNil(state.activePeekEvent)
    }

    func testFirstMonitorScanAndRepeatedErrorsAreSilent() {
        let state = makeState()
        state.updateClaudeLocalSessions([session("a", .error)])
        XCTAssertNil(state.lastReaction)
        state.updateClaudeLocalSessions([session("a", .running)])
        state.updateClaudeLocalSessions([session("a", .error)])
        let failure = state.lastReaction
        XCTAssertEqual(failure?.cue, .failure)
        state.updateClaudeLocalSessions([session("a", .error)])
        XCTAssertEqual(state.lastReaction, failure)
        state.updateClaudeLocalSessions([])
        XCTAssertEqual(state.islandActivity, .idle)
    }

    func testQueueKeepsSelectionAndResolvesEachRequestOnce() {
        let state = makeState()
        var decisions: [String] = []
        state.upsertWebhookSession(session())
        state.enqueueApproval(approval("a")) { decisions.append("a-\($0)") }
        state.enqueueApproval(approval("b")) { decisions.append("b-\($0)") }
        XCTAssertEqual(state.activeApproval?.id, "a")
        XCTAssertFalse(state.enqueueApproval(approval("a")) { _ in XCTFail("replaced callback") })
        state.selectNextApproval(delta: 1)
        XCTAssertEqual(state.activeApproval?.id, "b")
        state.resolveActiveApproval(.allow)
        state.resolveApproval(id: "b", decision: .deny)
        XCTAssertEqual(state.sessions.first?.state, .waitingApproval)
        XCTAssertEqual(state.sessions.first?.pendingHumanPrompt, "Review a")
        state.resolveActiveApproval(.deny)
        XCTAssertEqual(decisions, ["b-allow", "a-deny"])
        XCTAssertEqual(state.sessions.first?.state, .idle)
        XCTAssertNil(state.sessions.first?.pendingHumanPrompt)
        XCTAssertEqual(state.waitingHumanCount, 0)
    }

    func testApprovalNavigationAndBackgroundRemovalKeepTheVisibleRequest() {
        let state = makeState()
        for id in ["a", "b", "c"] {
            state.upsertWebhookSession(session(id))
            state.enqueueApproval(approval(id, session: id))
        }
        state.selectNextApproval(delta: 1)
        XCTAssertEqual(state.activeSession?.id, "b")
        state.resolveApproval(id: "a", decision: .deny)
        XCTAssertEqual(state.activeApproval?.id, "b")
        state.upsertWebhookSession(session("d", .waitingApproval))
        XCTAssertEqual(state.activeSession?.id, "b")
        state.resolveActiveApproval(.allow)
        XCTAssertEqual(state.activeSession?.id, "c")
    }

    func testFinishingASessionCancelsOnlyItsOwnApprovals() {
        let state = makeState()
        var decisions: [ApprovalDecision] = []
        state.upsertWebhookSession(session())
        state.enqueueApproval(approval("1")) { decisions.append($0) }
        state.upsertWebhookSession(session("other"))
        state.enqueueApproval(approval("2", session: "other"))
        state.upsertWebhookSession(session("build", .completed))
        state.resolveApproval(id: "1", decision: .allow)
        XCTAssertEqual(decisions, [.deny])
        XCTAssertEqual(state.activeApproval?.id, "2")
        XCTAssertEqual(state.sessions.first { $0.id == "build" }?.state, .completed)
    }

    func testColdStartAndDisabledSourcesAreQuiet() {
        let state = makeState()
        var peeks = 0
        state.onRequestAutoExpand = { _ in peeks += 1 }
        state.updateCodexLocalSessions([session("x", .waitingApproval)])
        state.monitorCodexLocal = false
        state.updateCodexLocalSessions([session("x", .completed)])
        state.monitorCodexLocal = true
        XCTAssertTrue(state.sessions.isEmpty)
        state.updateCodexLocalSessions([session("x", .completed)])
        XCTAssertEqual(peeks, 0)
        state.updateCodexLocalSessions([session("x", .waitingApproval)])
        state.updateCodexLocalSessions([session("x", .waitingApproval)])
        XCTAssertEqual(peeks, 1)
    }

    func testClaudeLocalAndHookDoNotNotifyTwice() {
        let state = makeState()
        var peeks = 0
        state.onRequestAutoExpand = { _ in peeks += 1 }
        state.updateClaudeLocalSessions([session("cc-local-x")])
        state.upsertWebhookSession(session("claude-x", .waitingApproval))
        state.updateClaudeLocalSessions([session("cc-local-x", .waitingApproval)])
        XCTAssertEqual(peeks, 1)
        XCTAssertEqual(state.sessions.map(\.id), ["claude-x"])
        XCTAssertEqual(state.selectedSessionId, "claude-x")
    }

    func testNewestWaitingSessionWinsAndStaleChangesDoNotPeek() {
        let state = makeState()
        state.updateCodexLocalSessions([])
        state.updateCodexLocalSessions([session("new", .waitingApproval), session("old", .waitingApproval, age: 10),
                                        session("done", .completed)])
        XCTAssertEqual(state.activeSession?.id, "new")
        var peeks = 0
        state.onRequestAutoExpand = { _ in peeks += 1 }
        state.updateCodexLocalSessions([session("old", .completed, age: 7200), session("past", .waitingApproval, age: 7200)])
        XCTAssertEqual(peeks, 0)
        XCTAssertEqual(session("done", .completed, age: 50).recencyText, "刚刚")
    }

    func testQuotaSourcePriorityAndFallback() {
        let state = makeState()
        var local = QuotaSnapshot.initial
        local.sourceLabel = "local"
        var official = local
        official.sourceLabel = "official"
        official.isOfficial = true
        var custom = local
        custom.sourceLabel = "custom"
        state.updateAgyQuota(official)
        state.updateAntigravitySessions([], computedQuota: local)
        XCTAssertEqual(state.quota, official)
        state.updateAgyQuota(nil)
        XCTAssertEqual(state.quota, local)
        state.updateQuota(custom)
        state.updateAntigravitySessions([], computedQuota: local)
        state.updateAgyQuota(nil)
        XCTAssertEqual(state.quota, custom)
        state.monitorAgyQuota = false
        state.updateAgyQuota(official)
        XCTAssertEqual(state.quota, custom)
    }

    func testTransientScanGapAndCompletionDoNotStealAQuestion() {
        let state = makeState()
        var peeks = 0
        state.onRequestAutoExpand = { _ in peeks += 1 }
        state.updateClaudeLocalSessions([])
        let question = session("cc-local-1", .waitingApproval, token: "ask-1")
        state.updateClaudeLocalSessions([question])
        state.updateClaudeLocalSessions([])
        state.updateClaudeLocalSessions([question])
        XCTAssertEqual(peeks, 1)
        state.updateClaudeLocalSessions([session("cc-local-1", .waitingApproval, token: "ask-2")])
        XCTAssertEqual(peeks, 2)
        state.upsertWebhookSession(session("build"))
        state.upsertWebhookSession(session("build", .completed))
        XCTAssertEqual(state.selectedSessionId, "cc-local-1")
    }

    func testSessionStorageIsBoundedAndKeepsPendingApprovals() {
        let state = makeState()
        state.upsertWebhookSession(session("important", age: 3600))
        state.enqueueApproval(approval("approve", session: "important"))
        for i in 0...105 { state.upsertWebhookSession(session("job-\(i)")) }
        XCTAssertEqual(state.sessions.count, 100)
        XCTAssertEqual(state.activeSession?.id, "important")
        XCTAssertEqual(state.activeApproval?.id, "approve")
        XCTAssertEqual(state.sessions.first?.id, "important")
    }

    func testHiddenSourcesDiscardInFlightResultsAndLocalUsage() {
        let state = makeState()
        state.monitorDeepSeek = false
        state.monitorITerm2 = false
        state.monitorAntigravity = false
        state.monitorClaudeLocal = false
        let hidden = [session("hidden", .waitingApproval)]
        var local = QuotaSnapshot.initial
        local.sourceLabel = "stale"
        state.updateAntigravitySessions(hidden, computedQuota: local)
        state.updateDeepSeekSessions(hidden)
        state.updateITermSessions(hidden)
        state.updateClaudeLocalSessions(hidden)
        state.monitorDeepSeek = true
        state.monitorITerm2 = true
        state.monitorAntigravity = true
        state.monitorClaudeLocal = true
        XCTAssertTrue(state.sessions.isEmpty)
        XCTAssertEqual(state.quota, .initial)
        XCTAssertNil(state.activePeekEvent)
    }
}
