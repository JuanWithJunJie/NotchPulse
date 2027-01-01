import Foundation
import XCTest
@testable import NotchPulse

@MainActor
final class WebhookTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw URLError(.timedOut)
    }

    private func start(_ state: AppState, timeout: TimeInterval = 10) async throws -> LocalWebhookServer {
        let server = LocalWebhookServer(state: state, port: 0, approvalTimeout: timeout)
        server.start()
        try await waitUntil { state.serverRunning }
        return server
    }

    private func request(_ port: UInt16, _ path: String, body: String? = nil, status: Int = 200) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/\(path)")!, timeoutInterval: 5)
        if let body {
            req.httpMethod = "POST"
            req.httpBody = Data(body.utf8)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, status, path)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testLoopbackHealthAndStatus() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        let bindings = try XCTUnwrap(MonitorProcess.output(
            "/usr/sbin/lsof", arguments: ["-nP", "-a", "-p", "\(ProcessInfo.processInfo.processIdentifier)",
                                       "-iTCP:\(port)", "-sTCP:LISTEN", "-Fn"], timeout: 5))
        let addresses = String(decoding: bindings, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("n") }
        XCTAssertEqual(addresses.map(String.init), ["n127.0.0.1:\(port)"])
        _ = try await request(port, "api/event", body: #"{"id":"build","title":"编译","tasks":[{"title":"test","status":"done"}]}"#)
        XCTAssertEqual(state.sessions.first?.doneCount, 1)
        let health = try await request(port, "health")
        XCTAssertEqual(health as? [String: Bool], ["ok": true])
        let status = try await request(port, "api/status")
        XCTAssertEqual(status["sessionsCount"] as? Int, 1)
        XCTAssertEqual(status["port"] as? Int, Int(port))
        _ = try await request(port, "api/event", body: #"{"id":"codex-1"}"#, status: 400)
        _ = try await request(port, "api/event", body: #"{"id":"build","state":"unknown"}"#, status: 400)
        XCTAssertEqual(state.sessions.first?.title, "编译")
    }

    func testInvalidQuotaCannotReplaceCustomSnapshot() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        _ = try await request(port, "api/quota", body: #"{"percent5h":0,"percent7d":88,"provider":"Codex"}"#)
        let pushed = state.quota
        XCTAssertEqual(pushed.longWindow.percentRemaining, 12)
        XCTAssertEqual(pushed.shortWindow.percentRemaining, 100)
        XCTAssertFalse(pushed.isOfficial)
        for body in ["{}", #"{"percent5h":true,"percent7d":10}"#, #"{"percent5h":101,"percent7d":10}"#] {
            _ = try await request(port, "api/quota", body: body, status: 400)
            XCTAssertEqual(state.quota, pushed)
        }
    }

    func testDuplicateApprovalDoesNotReplacePendingDecisionOrSession() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        let body = #"{"id":"one","state":"waitingApproval","approval":{"id":"test","wait":true}}"#
        var peeks = 0
        state.onRequestAutoExpand = { _ in peeks += 1 }
        let first = Task { try await request(port, "api/event", body: body) }
        try await waitUntil { state.activeApproval != nil }
        _ = try await request(port, "api/event", body: #"{"id":"two","approval":{"id":"test"}}"#, status: 409)
        XCTAssertEqual(state.sessions.map(\.id), ["one"])
        XCTAssertEqual(peeks, 1)
        state.resolveActiveApproval(.allow)
        let response = try await first.value
        XCTAssertEqual(response["decision"] as? String, "allow")
        XCTAssertTrue(state.pendingApprovals.isEmpty)
    }

    func testTimeoutDeniesAndDisconnectCleansUp() async throws {
        let state = makeState()
        let server = try await start(state, timeout: 0.1)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        let body = #"{"id":"one","approval":{"id":"test","wait":true}}"#
        let denied = try await request(port, "api/event", body: body)
        XCTAssertEqual(denied["decision"] as? String, "deny")
        XCTAssertNil(state.activeApproval)
        server.stop()
        let another = try await start(state)
        defer { another.stop() }
        let otherPort = try XCTUnwrap(another.listeningPort)
        let second = Task { try await request(otherPort, "api/event", body: body) }
        try await waitUntil { state.activeApproval != nil }
        second.cancel()
        _ = await second.result
        try await waitUntil { state.activeApproval == nil }
        XCTAssertEqual(state.waitingHumanCount, 0)
    }

    func testFileApprovalShowsEditedContentAndStopCancelsTheRequest() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        let body = #"{"hook_event_name":"PermissionRequest","session_id":"s","tool_name":"Edit","tool_input":{"file_path":"/tmp/file","old_string":"before","new_string":"after"}}"#
        let first = Task { try await request(port, "api/claude-hook", body: body) }
        try await waitUntil { state.activeApproval != nil }
        let detail = try XCTUnwrap(state.activeApproval?.detail)
        for part in ["/tmp/file", "before", "after"] { XCTAssertTrue(detail.contains(part)) }
        _ = try await request(port, "api/claude-hook", body: #"{"hook_event_name":"Stop","session_id":"s"}"#)
        let response = try await first.value
        let output = try XCTUnwrap(response["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual((output["decision"] as? [String: String])?["behavior"], "deny")
        XCTAssertEqual(state.sessions.first?.state, .completed)
        XCTAssertNil(state.activeApproval)
    }

    func testParallelHooksKeepQuestionsUntilTheirOwnResult() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        func hook(_ event: String, _ name: String, _ id: String) async throws {
            let body = #"{"hook_event_name":"\#(event)","session_id":"s","tool_name":"\#(name)","tool_use_id":"\#(id)","tool_input":{"questions":[{"question":"\#(id)?"}]}}"#
            _ = try await request(port, "api/claude-hook", body: body)
        }
        try await hook("PreToolUse", "AskUserQuestion", "first")
        try await hook("PreToolUse", "Bash", "parallel")
        XCTAssertEqual(state.sessions.first?.pendingHumanPrompt, "first?")
        try await hook("PostToolUse", "Bash", "parallel")
        XCTAssertEqual(state.waitingHumanCount, 1)
        try await hook("PreToolUse", "AskUserQuestion", "second")
        try await hook("PostToolUse", "AskUserQuestion", "first")
        XCTAssertEqual(state.sessions.first?.pendingHumanPrompt, "second?")
        let body = #"{"hook_event_name":"PermissionRequest","session_id":"s","tool_name":"Bash","tool_input":{"command":"test"}}"#
        let pending = Task { try await request(port, "api/claude-hook", body: body) }
        try await waitUntil { state.activeApproval != nil }
        state.resolveActiveApproval(.allow)
        _ = try await pending.value
        XCTAssertEqual(state.sessions.first?.pendingHumanPrompt, "second?")
        try await hook("PostToolUseFailure", "AskUserQuestion", "second")
        XCTAssertEqual(state.waitingHumanCount, 0)
        try await hook("PreToolUse", "ExitPlanMode", "plan")
        try await hook("Interrupt", "", "")
        try await hook("UserPromptSubmit", "", "")
        XCTAssertNil(state.sessions.first?.pendingHumanPrompt)
    }

    func testDeniedPlanCannotRemoveAnUnrelatedQuestion() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        _ = try await request(port, "api/claude-hook", body: #"{"hook_event_name":"PreToolUse","session_id":"s","tool_name":"ExitPlanMode"}"#)
        _ = try await request(port, "api/claude-hook", body: #"{"hook_event_name":"PreToolUse","session_id":"s","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Still here?"}]}}"#)
        let body = #"{"hook_event_name":"PermissionRequest","session_id":"s","tool_name":"ExitPlanMode","tool_input":{}}"#
        let pending = Task { try await request(port, "api/claude-hook", body: body) }
        try await waitUntil { state.activeApproval != nil }
        state.resolveActiveApproval(.deny)
        _ = try await pending.value
        XCTAssertEqual(state.sessions.first?.pendingHumanPrompt, "Still here?")
        _ = try await request(port, "api/claude-hook", body: #"{"hook_event_name":"PostToolUse","session_id":"s","tool_name":"AskUserQuestion"}"#)
        XCTAssertEqual(state.waitingHumanCount, 0)
    }

    func testMalformedApprovalDoesNotBecomeAnUntrackedEvent() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        for body in [#"{"approval":true}"#, #"{"approval":{"wait":"true"}}"#, #"{"approval":{"wait":1}}"#] {
            _ = try await request(port, "api/event", body: body, status: 400)
        }
        XCTAssertTrue(state.sessions.isEmpty)
        XCTAssertNil(state.activeApproval)
    }

    func testBundledScriptReturnsOnlyClaudeDecision() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/claude-hook.sh")
        var peeks = 0
        state.onRequestAutoExpand = { _ in peeks += 1 }
        let payload = #"{"hook_event_name":"PermissionRequest","tool_name":"Bash","session_id":"123","tool_input":{"command":"swift test"}}"#
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = script
        process.standardInput = input
        process.standardOutput = output
        process.environment = ["NOTCHPULSE_PORT": "\(port)", "PATH": "/usr/bin:/bin"]
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try input.fileHandleForWriting.close()
        try await waitUntil { state.activeApproval != nil }
        XCTAssertEqual(peeks, 1)
        XCTAssertEqual(state.activeApproval?.detail, "swift test")
        state.resolveActiveApproval(.allow)
        try await waitUntil { !process.isRunning }
        XCTAssertEqual(process.terminationStatus, 0)
        let response = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(response, #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"# + "\n")
    }

    func testCopiedConfigQuotesPathsAndAllowsEnoughTime() throws {
        let text = try ClaudeHookConfiguration.snippet(path: "/A B/it's \"local\".sh", port: 54321)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let events = try XCTUnwrap(json["hooks"] as? [String: [[String: Any]]])
        XCTAssertNotNil(events["PostToolUseFailure"])
        let request = try XCTUnwrap(events["PermissionRequest"]?.first?["hooks"] as? [[String: Any]])
        XCTAssertEqual(request.first?["command"] as? String, #"NOTCHPULSE_PORT=54321 '/A B/it'\''s "local".sh'"#)
        XCTAssertGreaterThan(try XCTUnwrap(request.first?["timeout"] as? Int), 125)
    }

    func testCloseAliasesRespectReservedIDsAndReturnOneDenial() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        let first = Task {
            try await request(port, "api/event", body: #"{"id":"alpha","approval":{"id":"a","wait":true}}"#)
        }
        try await waitUntil { state.activeApproval != nil }
        for body in [#"{"id":"claude-x","closed":true}"#, #"{"closed":true}"#,
                     #"{"id":"alpha","state":"closed","approval":{}}"#, #"{"id":"alpha","closed":1}"#,
                     #"{"id":"beta","sessionId":"alpha","closed":true}"#] {
            _ = try await request(port, "api/event", body: body, status: 400)
        }
        XCTAssertEqual(state.activeApproval?.id, "a")
        let result = try await request(port, "api/event", body: #"{"id":"alpha","closed":true}"#)
        XCTAssertEqual(result["closed"] as? Bool, true)
        let decision = try await first.value
        XCTAssertEqual(decision["decision"] as? String, "deny")
        XCTAssertNil(state.activeApproval)
        for alias in ["closed", "ended", "session_end", "SessionEnd", "terminated"] {
            _ = try await request(port, "api/event", body: #"{"sessionId":"beta"}"#)
            _ = try await request(port, "api/event", body: #"{"sessionId":"beta","state":"\#(alias)"}"#)
            XCTAssertTrue(state.sessions.isEmpty)
        }
    }

    func testClaudeStopFinishesButSessionEndRemovesAndDeniesPending() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        _ = try await request(port, "api/claude-hook", body: #"{"session_id":"abc","hook_event_name":"Stop"}"#)
        XCTAssertEqual(state.sessions.first?.state, .completed)
        let pending = Task {
            try await request(port, "api/claude-hook", body: #"{"session_id":"abc","hook_event_name":"PermissionRequest","tool_name":"Read","tool_input":{"file_path":"fixture"}}"#)
        }
        try await waitUntil { state.activeApproval != nil }
        _ = try await request(port, "api/claude-hook", body: #"{"session_id":"abc","hook_event_name":"SessionEnd"}"#)
        let result = try await pending.value
        let output = try XCTUnwrap(result["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual((output["decision"] as? [String: String])?["behavior"], "deny")
        XCTAssertTrue(state.sessions.isEmpty)
        XCTAssertTrue(state.pendingApprovals.isEmpty)
    }

    func testStatusIncludesPerProviderSummariesAndHealthRemainsMinimal() async throws {
        let state = makeState()
        let server = try await start(state)
        defer { server.stop() }
        let port = try XCTUnwrap(server.listeningPort)
        _ = try await request(port, "api/quota", body: #"{"percent5h":15,"percent7d":42}"#)
        _ = try await request(port, "api/quota", body: #"{"percent5h":20,"percent7d":75,"provider":"Codex"}"#)
        let health = try await request(port, "health")
        XCTAssertEqual(health as? [String: Bool], ["ok": true])
        let result = try await request(port, "api/status")
        let map = try XCTUnwrap(result["quotas"] as? [String: [String: Any]])
        XCTAssertEqual(map["Codex"]?["shortValue"] as? String, "80%")
        XCTAssertEqual(map["Webhook"]?["longValue"] as? String, "58%")
        XCTAssertEqual(result["carouselCurrentProvider"] as? String, "Codex")
        XCTAssertEqual(result["carouselQuotaProviders"] as? [String], [])
        XCTAssertEqual(result["port"] as? Int, Int(port))
        XCTAssertNotNil(result["accessibilityTrusted"])
    }
}
