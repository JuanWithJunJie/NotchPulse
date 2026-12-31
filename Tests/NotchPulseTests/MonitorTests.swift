import Foundation
import SQLite3
import XCTest
@testable import NotchPulse

final class MonitorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let monitor = MultiAgentMonitor(state: nil)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: home.path) {
            try FileManager.default.removeItem(at: home)
        }
    }

    private func write(_ text: String, at path: String, age: TimeInterval = 0) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
    }

    private var rollout: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        return ".codex/sessions/\(formatter.string(from: now))/rollout.jsonl"
    }

    func testLongCodexSessionKeepsMetadataAndPendingQuestionThroughPartialWrites() throws {
        let title = """
        {"type":"session_meta","payload":{"id":"long","source":"cursor","cwd":"/tmp/work"}}
        {"type":"event_msg","payload":{"type":"user_message","message":"Start building"}}
        """
        let middle = String(repeating: #"{"type":"event_msg","payload":{"type":"token_count"}}"# + "\n", count: 230)
        let giant = String(repeating: "x", count: 3_000_000)
        let question = #"""
        {"type":"response_item","payload":{"type":"function_call","name":"request_user_input","call_id":"pending","arguments":"{\"questions\":[{\"question\":\"继续吗？\"}]}"}}
        """#
        let prefix = title + "\n" + middle + giant + "\n" + question + "\n"
        try write(prefix, at: rollout)
        let first = try XCTUnwrap(monitor.scanCodexLocal(home: home, now: now).first)
        XCTAssertEqual(first.id, "codex-long")
        XCTAssertEqual(first.jumpTargetApp, "Cursor")
        XCTAssertTrue(first.title.contains("Start building"))
        XCTAssertEqual(first.pendingHumanPrompt, "继续吗？")
        let parallel = #"{"type":"response_item","payload":{"type":"function_call_output","call_id":"other"}}"#
        try write(prefix + parallel + "\n", at: rollout)
        let url = home.appendingPathComponent(rollout)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x7b, 0xf0, 0x9f]))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
        let second = try XCTUnwrap(monitor.scanCodexLocal(home: home, now: now).first)
        XCTAssertEqual(second.state, .waitingApproval)
        XCTAssertEqual(first.eventToken, second.eventToken)
        let resolved = #"{"type":"response_item","payload":{"type":"function_call_output","call_id":"pending"}}"#
        try write(prefix + resolved, at: rollout)
        XCTAssertEqual(monitor.scanCodexLocal(home: home, now: now).first?.state, .running)
    }

    func testCodexAbortAndNewTurnClearStaleQuestion() throws {
        let request = """
        {"type":"event_msg","payload":{"type":"user_message","message":"review"}}
        {"type":"event_msg","payload":{"type":"exec_approval_request","command":["swift","test"]}}
        """
        try write(request, at: rollout)
        XCTAssertEqual(monitor.scanCodexLocal(home: home, now: now).first?.pendingHumanPrompt, "swift test")
        let interrupted = request + "\n" + #"{"type":"event_msg","payload":{"type":"turn_aborted"}}"#
        try write(interrupted, at: rollout)
        let aborted = try XCTUnwrap(monitor.scanCodexLocal(home: home, now: now).first)
        XCTAssertEqual(aborted.state, .idle)
        XCTAssertNil(aborted.pendingHumanPrompt)
        try write(interrupted + "\n" + #"{"type":"event_msg","payload":{"type":"turn_started"}}"#, at: rollout)
        XCTAssertEqual(monitor.scanCodexLocal(home: home, now: now).first?.state, .running)
    }

    func testClaudeQuestionSurvivesParallelOutputAndNewerSessions() throws {
        let request = """
        {"type":"user","message":{"content":"review"}}
        {"type":"assistant","message":{"content":[{"type":"tool_use","name":"AskUserQuestion","id":"one","input":{"questions":[{"question":"Proceed?"}]}}]}}
        {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"two"}]}}
        """
        let folder = ".claude/projects/work/"
        try write(request, at: folder + "question.jsonl", age: 60)
        for i in 1...5 {
            try write(#"{"type":"user","message":{"content":"start"}}"#, at: folder + "\(i).jsonl")
        }
        let sessions = monitor.scanClaudeLocal(home: home, now: now)
        XCTAssertEqual(sessions.count, 4)
        XCTAssertEqual(sessions.first?.pendingHumanPrompt, "Proceed?")
        XCTAssertEqual(sessions.first?.state, .waitingApproval)
        try write(request + "\n" + #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"one"}]}}"#,
                  at: folder + "question.jsonl")
        XCTAssertFalse(monitor.scanClaudeLocal(home: home, now: now).contains { $0.state == .waitingApproval })
    }

    func testAntigravityCachedUsageExpiresWithoutFileWrites() throws {
        let ag = AntigravityMonitor(state: nil)
        func sample(age: TimeInterval, tokens: Int) -> String {
            let date = ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))
            return #"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(date)","input_tokens":\#(tokens),"output_tokens":2}"#
        }
        let path = ".gemini/antigravity/brain/a/.system_generated/logs/transcript.jsonl"
        let records = [
            #"{"type":"USER_INPUT","content":"</USER_REQUEST> <USER_REQUEST>real text</USER_REQUEST>"}"#,
            sample(age: 5 * 3600 - 1, tokens: 8),
            sample(age: 7 * 86400 - 1, tokens: 18),
            sample(age: 10, tokens: 28),
            sample(age: 0, tokens: Int.max)
        ]
        try write(records.joined(separator: "\n"), at: path)
        let initial = ag.snapshot(home: home, now: now)
        XCTAssertEqual(initial.sessions.first?.title, "real text")
        XCTAssertEqual(initial.quota?.shortWindow.displayValue, "40")
        XCTAssertEqual(initial.quota?.longWindow.displayValue, "60")
        let later = ag.snapshot(home: home, now: now.addingTimeInterval(1))
        XCTAssertEqual(later.quota?.shortWindow.displayValue, "30")
        XCTAssertEqual(later.quota?.longWindow.displayValue, "40")
        let tomorrow = ag.snapshot(home: home, now: now.addingTimeInterval(86401))
        XCTAssertTrue(tomorrow.sessions.isEmpty)
        XCTAssertEqual(tomorrow.quota?.shortWindow.displayValue, "0")
        XCTAssertEqual(tomorrow.quota?.shortWindow.resetCountdown, "")
        XCTAssertEqual(tomorrow.quota?.longWindow.displayValue, "40")
    }

    func testDeepSeekIgnoresCacheTouchAndHandlesReversedMetadataTags() throws {
        let legacy = #"{"messages":[{"role":"user","content":"</turn_meta> <turn_meta>private</turn_meta> visible"}]}"#
        try write(legacy, at: ".deepseek/sessions/legacy.json")
        try write(#"{"queue":[{"title":"stale","status":"running"}]}"#, at: ".deepseek/tasks/queue.json", age: 86401)
        let cache = #"{"record":{"rows":{"title":{"val":"stale"}}}}"#
        try write(cache, at: ".dsh/storages/session_projcache/sessions/stale.json")
        let invalid = #"{"record":{"rows":{"timeContext":{"val":{"lastMessageTime":1e90}}}}}"#
        try write(invalid, at: ".dsh/storages/session_projcache/sessions/invalid.json")
        let sessions = monitor.scanDeepSeekHarness(home: home, now: now)
        XCTAssertEqual(sessions.count, 1)
        XCTAssertTrue(sessions.first?.promptPreview.contains("visible") == true)
        XCTAssertFalse(sessions.first?.promptPreview.contains("private") == true)
    }

    func testCodexMetadataKeepsRequestsAndHidesArchivedRollouts() throws {
        let request = """
        {"type":"session_meta","payload":{"id":"live"}}
        {"type":"event_msg","payload":{"type":"exec_approval_request","command":["swift","test"]}}
        """
        try write(request, at: rollout, age: 5)
        try write(request.replacingOccurrences(of: "live", with: "old"), at: rollout + "-old.jsonl", age: 5)
        let path = home.appendingPathComponent(".codex/state_5.sqlite").path
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE threads (id TEXT, title TEXT, first_user_message TEXT, cwd TEXT, updated_at INTEGER,
                              source TEXT, created_at INTEGER, archived INTEGER);
        INSERT INTO threads VALUES ('live','Official title','','',1800000000,'cli',1799990000,0);
        INSERT INTO threads VALUES ('old','Archived','','',1800000000,'cli',1799990000,1);
        INSERT INTO threads VALUES ('recent','Recent','','',1799999999000,'cli',1799990000000,0);
        INSERT INTO threads VALUES ('corrupt','Bad date','','',9223372036854775807,'cli',0,0);
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let sessions = monitor.scanCodexLocal(home: home, now: now)
        XCTAssertEqual(sessions.map(\.id), ["codex-live", "codex-recent"])
        XCTAssertEqual(sessions.first?.title, "Official title")
        XCTAssertEqual(sessions.first?.state, .waitingApproval)
        XCTAssertEqual(sessions.last?.updatedAt, now.addingTimeInterval(-1))
    }

    func testCompressedCodexLogRetainsMetadataAndRecentCompletion() throws {
        let paths = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"]
        guard let zstd = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw XCTSkip("Optional zstd tool is not installed")
        }
        let header = #"{"type":"session_meta","payload":{"id":"compressed"}}"#
        let done = #"{"type":"event_msg","payload":{"type":"turn_complete","last_agent_message":"Ready."}}"#
        let middle = String(repeating: "x", count: 5_000_000)
        try write(header + "\n" + middle + "\n" + done, at: "raw")
        let args = ["-q", "-c", home.appendingPathComponent("raw").path]
        let encoded = try XCTUnwrap(MonitorProcess.output(zstd, arguments: args, timeout: 5))
        try write("", at: rollout + ".zst")
        let file = home.appendingPathComponent(rollout + ".zst")
        try encoded.write(to: file)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        let session = try XCTUnwrap(monitor.scanCodexLocal(home: home, now: now).first)
        XCTAssertEqual(session.id, "codex-compressed")
        XCTAssertEqual(session.state, .completed)
        XCTAssertEqual(session.currentAction, "Ready.")
    }

    func testDeepSeekQuestionSurvivesAnUnrelatedToolResult() throws {
        let paths = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"]
        guard let zstd = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw XCTSkip("Optional zstd tool is not installed")
        }
        let path = ".dsh/sessions/project/one/session.v4.jsonl.zstd"
        let records = #"""
        {"type":"turn/start","seq":1}
        {"type":"tool/call","seq":2,"data":{"name":"ask_user","id":"q","arguments":"{\"question\":\"Publish?\"}"}}
        {"type":"tool/result","seq":3,"data":{"call_id":"other"}}
        """#
        func load(_ text: String) throws -> AgentSession {
            try write(text, at: "raw")
            let args = ["-q", "-c", home.appendingPathComponent("raw").path]
            let data = try XCTUnwrap(MonitorProcess.output(zstd, arguments: args, timeout: 5))
            try write("", at: path)
            let url = home.appendingPathComponent(path)
            try data.write(to: url)
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
            return try XCTUnwrap(monitor.scanDeepSeekHarness(home: home, now: now).first)
        }
        let waiting = try load(records)
        XCTAssertEqual(waiting.pendingHumanPrompt, "Publish?")
        XCTAssertEqual(waiting.state, .waitingApproval)
        let resumed = try load(records + "\n" + #"{"type":"tool/result","seq":4,"data":{"call_id":"q"}}"#)
        XCTAssertEqual(resumed.state, .running)
    }
}
