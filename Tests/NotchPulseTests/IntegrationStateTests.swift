import XCTest
@testable import NotchPulse

@MainActor
final class IntegrationStateTests: XCTestCase {
    private func session(_ id: String, source: AgentSource = .webhook, age: TimeInterval = 0) -> AgentSession {
        AgentSession(id: id, title: id, source: source, promptPreview: "", currentAction: "", tasks: [],
                     state: .running, startedAt: Date(), updatedAt: Date().addingTimeInterval(-age),
                     jumpTargetApp: "iTerm2")
    }

    private func quota(_ provider: AgentSource, official: Bool = true) -> QuotaSnapshot {
        var snapshot = QuotaSnapshot.placeholder(for: provider)
        snapshot.shortWindow.displayValue = official ? "45%" : "1K"
        snapshot.isOfficial = official
        snapshot.statusNote = nil
        return snapshot
    }

    func testClosingOtherSessionsPreservesSelectionAndResolvesEachRequestOnce() {
        let state = makeState()
        var log: [String] = []
        for id in ["a", "b", "a", "c"] {
            let approval = PendingApproval(sessionId: id, title: id, detail: id)
            state.upsertWebhookSession(session(id))
            state.enqueueApproval(approval) { log.append(id + $0.rawValue) }
        }
        state.selectNextApproval(delta: 1)
        state.removeWebhookSession(id: "a")
        state.removeWebhookSession(id: "a")
        XCTAssertEqual(state.activeApproval?.sessionId, "b")
        XCTAssertEqual(state.selectedSessionId, "b")
        XCTAssertEqual(log, ["adeny", "adeny"])
        state.resolveActiveApproval(.allow)
        XCTAssertEqual(state.activeApproval?.sessionId, "c")
        XCTAssertEqual(log.last, "ballow")
    }

    func testHookEnrichmentAndClosedSessionSuppressOldLogsUntilARealNewTurn() {
        let state = makeState()
        var transcript = session("cc-local-x", source: .claudeCode, age: 20)
        transcript.jumpTTY = "/dev/ttys007"
        state.updateClaudeLocalSessions([transcript])
        state.upsertWebhookSession(session("claude-x", source: .claudeCode))
        XCTAssertEqual(state.sessions.count, 1)
        XCTAssertEqual(state.sessions.first?.jumpTTY, transcript.jumpTTY)
        state.monitorClaudeLocal = false
        XCTAssertNil(state.sessions.first?.jumpTTY)
        state.monitorClaudeLocal = true
        state.updateClaudeLocalSessions([transcript])
        state.removeWebhookSession(id: "claude-x")
        state.updateClaudeLocalSessions([transcript])
        XCTAssertTrue(state.sessions.isEmpty)
        transcript.updatedAt = Date().addingTimeInterval(1)
        state.updateClaudeLocalSessions([transcript])
        XCTAssertEqual(state.sessions.first?.id, "cc-local-x")
    }

    func testIncompleteInventoryAndRunningApprovalsAreProtectedDuringPruning() {
        let state = makeState()
        var live = AgentLivenessSnapshot()
        state.upsertWebhookSession(session("claude-a", source: .claudeCode, age: 60))
        state.upsertWebhookSession(session("remote", source: .codex, age: 60))
        state.pruneDeadWebhookSessions(liveness: live, now: Date())
        live.inspectedSources = [.claudeCode, .codex]
        state.pruneDeadWebhookSessions(liveness: live, now: Date())
        XCTAssertEqual(state.sessions.count, 2)
        live.isClaudeRegistryComplete = true
        live.hasRunningClaudeCLI = true
        live.liveClaudeCliSessionIds = ["a"]
        state.pruneDeadWebhookSessions(liveness: live, now: Date())
        live.liveClaudeCliSessionIds = ["b"]
        let approval = PendingApproval(sessionId: "claude-a", title: "A", detail: "confirm")
        state.enqueueApproval(approval)
        state.pruneDeadWebhookSessions(liveness: live, now: Date().addingTimeInterval(60))
        XCTAssertEqual(state.pendingApprovals, [approval])
        state.resolveActiveApproval(.allow)
        state.pruneDeadWebhookSessions(liveness: live, now: Date())
        XCTAssertEqual(state.sessions.count, 2)
        state.pruneDeadWebhookSessions(liveness: live, now: Date().addingTimeInterval(60))
        XCTAssertEqual(state.sessions.map(\.id), ["remote"])
    }

    func testTextQuestionDetectionIsOptionalAndCannotCreateApprovals() {
        let state = makeState()
        XCTAssertFalse(state.inferReplyQuestions)
        var reply = session("question", age: 30)
        reply.state = .completed
        reply.inferredQuestion = AgentSession.trailingQuestion("已完成。是否继续？确认后执行。")
        XCTAssertEqual(AgentSession.visibleSessions([reply]).first?.state, .completed)
        let visible = AgentSession.visibleSessions([reply], inferQuestions: true)
        XCTAssertEqual(visible.first?.pendingHumanPrompt, "是否继续？")
        state.updateCodexLocalSessions(visible)
        XCTAssertEqual(state.waitingHumanCount, 1)
        XCTAssertNil(state.activeApproval)
        XCTAssertNil(AgentSession.trailingQuestion("Check https://example.invalid/page?confirm=true"))
        XCTAssertEqual(AgentSession.visibleSessions([reply], inferQuestions: true,
                                                    now: Date().addingTimeInterval(21_600)).first?.state, .completed)
    }

    func testInactiveSessionsAreHiddenBeforeRankingAndCanBeShownAgain() {
        let state = makeState()
        XCTAssertFalse(state.showInactiveSessions)
        var old = session("old", source: .deepseekHarness, age: 11 * 86_400)
        old.state = .completed
        state.updateDeepSeekSessions([old])
        let terminals = (0..<4).map { session("tty-\($0)", source: .iTerm2, age: 86_401) }
        state.updateITermSessions(terminals + [session("recent", source: .iTerm2)])
        XCTAssertEqual(state.sessions.map(\.id), ["recent"])
        state.showInactiveSessions = true
        XCTAssertTrue(state.sessions.contains { $0.id == "old" })
        state.selectedSessionId = "old"
        state.sortSessionsByRecency = true
        state.showInactiveSessions = false
        XCTAssertNil(state.activeSession)
        XCTAssertEqual(state.sessions.map(\.id), ["recent"])
        old.updatedAt = Date()
        state.updateDeepSeekSessions([old])
        XCTAssertTrue(state.sessions.contains { $0.id == "old" })
    }

    func testWebhookExpiryWithoutWritesPreservesPendingApprovalAndHookData() {
        let state = makeState()
        let item = session("remote")
        state.upsertWebhookSession(item)
        state.upsertWebhookSession(session("pending"))
        let request = PendingApproval(sessionId: "pending", title: "Test", detail: "Review")
        state.enqueueApproval(request)
        let boundary = item.updatedAt.addingTimeInterval(86_400)
        state.pruneDeadWebhookSessions(liveness: .init(), now: boundary)
        XCTAssertEqual(state.sessions.count, 2)
        state.pruneDeadWebhookSessions(liveness: .init(), now: boundary.addingTimeInterval(1))
        XCTAssertEqual(state.sessions.map(\.id), ["pending"])
        XCTAssertNotNil(state.webhookSession(id: "remote"))
        XCTAssertEqual(state.activeApproval, request)
    }

    func testExpiredClaudeHookCannotMaskNewLocalActivity() {
        let state = makeState()
        var hook = session("claude-a", source: .claudeCode, age: 86_401)
        hook.state = .waitingApproval
        state.upsertWebhookSession(hook)
        XCTAssertNil(state.activePeekEvent)
        XCTAssertEqual(state.waitingHumanCount, 0)
        state.updateClaudeLocalSessions([session("cc-local-a", source: .claudeCode)])
        XCTAssertEqual(state.sessions.map(\.id), ["cc-local-a"])
    }

    func testBothSessionOrdersRemainAvailable() {
        let state = makeState()
        var waiting = session("older", age: 100)
        waiting.state = .waitingApproval
        state.upsertWebhookSession(waiting)
        state.upsertWebhookSession(session("latest"))
        XCTAssertEqual(state.sessions.first?.id, "older")
        state.sortSessionsByRecency = true
        XCTAssertEqual(state.sessions.first?.id, "latest")
        XCTAssertEqual(state.waitingHumanCount, 1)
        state.sortSessionsByRecency = false
        XCTAssertEqual(state.sessions.first?.id, "older")
    }

    func testCarouselPausesAndSourcesStayIndependent() {
        let state = makeState()
        XCTAssertFalse(state.syncClaudeQuota || state.syncDeepSeekQuota || state.syncCodexQuota)
        state.syncClaudeQuota = true
        state.syncCodexQuota = true
        state.updateSubscription(.codex, snapshot: quota(.codex))
        state.updateSubscription(.claudeCode, snapshot: quota(.claudeCode))
        state.updateSubscription(.deepseekHarness, snapshot: quota(.deepseekHarness, official: false))
        XCTAssertEqual(state.carouselQuotaProviders, [.codex, .claudeCode])
        state.advanceQuotaCarousel()
        XCTAssertEqual(state.currentCarouselQuotaProvider, .codex)
        state.isExpanded = true
        state.advanceQuotaCarousel()
        XCTAssertEqual(state.currentCarouselQuotaProvider, .claudeCode)
        state.isHoveringQuotaCarousel = true
        state.advanceQuotaCarousel()
        XCTAssertEqual(state.currentCarouselQuotaProvider, .claudeCode)
        state.isHoveringQuotaCarousel = false
        state.showUsageDetail = true
        state.selectedQuotaProvider = .codex
        state.advanceQuotaCarousel()
        XCTAssertEqual(state.currentCarouselQuotaProvider, .codex)
        state.showUsageDetail = false
        state.updateQuota(quota(.codex, official: false))
        state.updateAgyQuota(quota(.antigravity))
        XCTAssertEqual(state.quota.shortWindow.displayValue, "1K")
        XCTAssertEqual(state.currentCarouselQuotaProvider, .codex)
        state.updateSubscription(.codex, snapshot: quota(.codex))
        XCTAssertEqual(state.quota.shortWindow.displayValue, "45%")
        state.syncCodexQuota = false
        XCTAssertNil(state.quotasByProvider[.codex])
        state.updateSubscription(.codex, snapshot: quota(.codex))
        XCTAssertNil(state.quotasByProvider[.codex])
        XCTAssertEqual(state.carouselQuotaProviders, [.antigravity, .claudeCode])
        state.isExpanded = false
    }

    func testCancelledRefreshCannotPublishAfterReenableOrStop() async throws {
        let state = makeState()
        state.monitorAgyQuota = false
        state.monitorDeepSeek = false
        state.monitorCodexLocal = false
        state.monitorClaudeLocal = false
        state.syncCodexQuota = true
        var requests = 0
        var continuations: [CheckedContinuation<QuotaSnapshot?, Never>] = []
        let poller = SubscriptionQuotaService(state: state) { source, access in
            XCTAssertEqual(source, .codex)
            XCTAssertTrue(access.remote)
            requests += 1
            return await withCheckedContinuation { continuations.append($0) }
        }
        defer {
            poller.stop()
            continuations.forEach { $0.resume(returning: nil) }
        }
        func waitFor(_ condition: () -> Bool) async throws {
            for _ in 0..<200 {
                if condition() { return }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw URLError(.timedOut)
        }
        state.onQuotaAccessChanged = { [weak poller] in poller?.accessChanged(for: $0) }
        poller.start()
        poller.refreshNow(force: true)
        try await waitFor { requests == 1 }
        state.syncCodexQuota = false
        XCTAssertFalse(state.isRefreshingQuota)
        state.syncCodexQuota = true
        try await waitFor { requests == 2 }
        continuations.removeFirst().resume(returning: quota(.codex))
        continuations.removeFirst().resume(returning: nil)
        try await waitFor { !state.isRefreshingQuota }
        XCTAssertNil(state.quotasByProvider[.codex])
        poller.refreshNow(force: true)
        try await waitFor { requests == 3 }
        poller.stop()
        continuations.removeFirst().resume(returning: quota(.codex))
        await Task.yield()
        XCTAssertNil(state.quotasByProvider[.codex])
        XCTAssertFalse(state.isRefreshingQuota)
    }
}
