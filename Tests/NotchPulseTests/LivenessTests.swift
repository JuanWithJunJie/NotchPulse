import Darwin
import Foundation
import SQLite3
import XCTest
@testable import NotchPulse

/// All process facts are synthetic. No scan starts a timer or reads the actual home directory.
final class LivenessTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let monitor = MultiAgentMonitor(state: nil)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: home.path) {
            try FileManager.default.removeItem(at: home)
        }
    }

    @discardableResult
    private func write(_ text: String, _ path: String, age: TimeInterval = 120) throws -> URL {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: file.path)
        return file
    }

    func testUnknownOrIncompleteRegistryDoesNotProveSessionDeath() throws {
        let dir = ".claude/sessions/"
        try write(#"{"sessionId":"valid","pid":21}"#, dir + "21.json")
        try write(#"{"sessionId":"exited","pid":22}"#, dir + "22.json")
        try write(#"{"sessionId":"too-big","pid":9223372036854775807}"#, dir + "23.json")
        try write("{", dir + "24.json")
        var checked: Set<Int32> = []
        let registry = SessionLivenessService.loadLiveClaudeCliSessions(home: home) { pid in
            checked.insert(pid)
            return (pid == 21, "/dev/ttys031")
        }
        XCTAssertFalse(registry.complete)
        XCTAssertEqual(checked, [21, 22])
        XCTAssertEqual(registry.sessionIds, ["valid"])
        XCTAssertEqual(registry.ttyBySessionId["valid"], "/dev/ttys031")
    }

    func testClaudeExplicitQuestionsAndDesktopLinksUseTheCorrectOwner() throws {
        let text = """
        {"type":"user","message":{"content":"test"}}
        {"type":"assistant","message":{"content":[{"type":"text","text":"Anything else?"}],"stop_reason":"end_turn"}}
        """
        try write(text, ".claude/projects/work/cli.jsonl")
        let request = """
        {"type":"user","message":{"content":"test"}}
        {"type":"assistant","message":{"content":[{"type":"tool_use","name":"AskUserQuestion","id":"question","input":{"questions":[{"question":"Proceed?"}]}}]}}
        """
        try write(request, ".claude/projects/work/desktop.jsonl")
        try write(#"{"cliSessionId":"desktop","sessionId":"local_a","title":"From Desktop"}"#,
                  "Library/Application Support/Claude/claude-code-sessions/local_a.json")
        var live = AgentLivenessSnapshot()
        XCTAssertEqual(monitor.scanClaudeLocal(home: home, now: now, liveness: live).count, 2)
        live.inspectedSources = [.claudeCode]
        live.isClaudeRegistryComplete = true
        live.liveClaudeCliSessionIds = ["cli"]
        live.claudeCliTTYBySessionId = ["cli": "/dev/ttys031"]
        let cli = try XCTUnwrap(monitor.scanClaudeLocal(home: home, now: now, liveness: live).first)
        XCTAssertEqual(cli.nativeSessionId, "cli")
        XCTAssertEqual(cli.state, .completed)
        XCTAssertEqual(cli.jumpTTY, "/dev/ttys031")
        live.isClaudeDesktopRunning = true
        let desktop = try XCTUnwrap(monitor.scanClaudeLocal(home: home, now: now, liveness: live).first)
        XCTAssertEqual(desktop.state, .waitingApproval)
        XCTAssertEqual(desktop.deepLinkURL, "claude://code/continue?session=local_a")
        XCTAssertEqual(desktop.jumpTargetApp, "Claude")
    }

    func testCodexWriterLockAndOriginatorOverrideGenericSource() throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let folder = ".codex/sessions/\(formatter.string(from: now))/"
        let text = """
        {"type":"session_meta","payload":{"id":"thread","originator":"codex-tui","source":"vscode","cwd":"/tmp/work"}}
        {"type":"event_msg","payload":{"type":"task_complete","last_agent_message":"Anything else?"}}
        """
        try write(text, folder + "thread.jsonl")
        var live = AgentLivenessSnapshot()
        live.inspectedSources = [.codex]
        live.isVSCodeOrCursorRunning = true
        XCTAssertTrue(monitor.scanCodexLocal(home: home, now: now, liveness: live).isEmpty)
        live.lockedCodexThreadIds = ["thread"]
        live.codexTuiTTYByCwd = ["work": "/dev/ttys032"]
        let tui = try XCTUnwrap(monitor.scanCodexLocal(home: home, now: now, liveness: live).first)
        XCTAssertEqual(tui.nativeSessionId, "thread")
        XCTAssertEqual(tui.state, .completed)
        XCTAssertEqual(tui.jumpTargetApp, "iTerm2")
        XCTAssertEqual(tui.jumpTTY, "/dev/ttys032")
        let id = UUID().uuidString
        let desktop = text.replacingOccurrences(of: "codex-tui", with: "Codex Desktop")
            .replacingOccurrences(of: "thread", with: id)
        live.isCodexDesktopRunning = true
        try write(desktop, folder + "thread.jsonl")
        XCTAssertEqual(monitor.scanCodexLocal(home: home, now: now, liveness: live).first?.deepLinkURL, "codex://threads/\(id)")
    }

    func testWriterLocksAreProbedWithoutCreatingOrChangingFiles() throws {
        let id = UUID().uuidString
        let file = try write("fixture", ".codex/thread-writer-locks/rollout-\(id).lock")
        XCTAssertTrue(SessionLivenessService.loadLockedCodexThreadIds(home: home).isEmpty)
        let fd = Darwin.open(file.path, O_RDWR | O_EXLOCK | O_NONBLOCK)
        guard fd >= 0 else { return XCTFail("Could not create a synthetic writer lock") }
        defer { Darwin.close(fd) }
        XCTAssertEqual(SessionLivenessService.loadLockedCodexThreadIds(home: home), [id])
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "fixture")
    }

    func testDeepSeekLockAndCacheTouchDoNotCountAsActivity() throws {
        let dir = ".dsh/sessions/project/old/"
        let file = try write("", dir + "session.v4.jsonl.zstd", age: 86_400)
        let lock = try write("", dir + "session.lock", age: 1)
        let fd = Darwin.open(lock.path, O_RDWR | O_EXLOCK | O_NONBLOCK)
        guard fd >= 0 else { return XCTFail("Could not lock the test session") }
        defer { Darwin.close(fd) }
        let cache = ".dsh/storages/session_projcache/sessions/old.json"
        try write(#"{"record":{"rows":{"title":{"val":"Reopened"}}}}"#, cache, age: 0)
        XCTAssertEqual(monitor.scanDeepSeekHarness(home: home, now: now).map(\.id), ["dsh-old"])
        XCTAssertTrue(monitor.scanDeepSeekHarness(home: home, now: now.addingTimeInterval(1)).isEmpty)

        // A real message in the projection can precede the next transcript flush.
        try write(#"{"record":{"rows":{"timeContext":{"val":{"lastMessageTime":1800000000000}}}}}"#,
                  cache, age: 0)
        let resumed = monitor.scanDeepSeekHarness(home: home, now: now.addingTimeInterval(2))
        XCTAssertEqual(resumed.first?.updatedAt, now)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testLiveClientDoesNotKeepStaleClaudeAndCodexLogsVisible() throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let rollout = """
        {"type":"session_meta","payload":{"id":"thread","originator":"codex-tui"}}
        {"type":"event_msg","payload":{"type":"task_complete","last_agent_message":"done"}}
        """
        try write(rollout, ".codex/sessions/\(formatter.string(from: now))/thread.jsonl", age: 86_401)
        try write(#"{"type":"user","message":{"content":"old"}}"#,
                  ".claude/projects/work/cli.jsonl", age: 86_401)
        var live = AgentLivenessSnapshot()
        live.inspectedSources = [.codex, .claudeCode]
        live.liveClaudeCliSessionIds = ["cli"]
        live.lockedCodexThreadIds = ["thread"]
        let earlier = now.addingTimeInterval(-2)
        XCTAssertEqual(monitor.scanCodexLocal(home: home, now: earlier, liveness: live).count, 1)
        XCTAssertEqual(monitor.scanClaudeLocal(home: home, now: earlier, liveness: live).count, 1)
        XCTAssertTrue(monitor.scanCodexLocal(home: home, now: now, liveness: live).isEmpty)
        XCTAssertTrue(monitor.scanClaudeLocal(home: home, now: now, liveness: live).isEmpty)
    }

    func testDeepSeekDoesNotResurrectClosedOrArchivedThreadsFromProjection() throws {
        let contents = #"{"record":{"rows":{"timeContext":{"val":{"lastMessageTime":1799999999000}}}}}"#
        for id in ["closed", "archived", "active"] {
            try write(contents, ".dsh/storages/session_projcache/sessions/\(id).json", age: 1)
        }
        try write(#"{"global":{"archivedSessionIds":["archived"]}}"#, ".dsh/storages/workspace.json")
        try write("", ".dsh/sessions/project/closed/session.v4.jsonl.zstd")
        let lock = try write("", ".dsh/sessions/project/closed/session.lock")
        XCTAssertEqual(SessionLivenessService.isFileLockedByOtherProcess(path: lock.path), false)
        XCTAssertNil(SessionLivenessService.isFileLockedByOtherProcess(path: lock.path + ".absent"))
        var live = AgentLivenessSnapshot()
        live.inspectedSources = [.deepseekHarness]
        live.isDeepSeekDesktopRunning = true
        XCTAssertEqual(monitor.scanDeepSeekHarness(home: home, now: now, liveness: live).map(\.id), ["dsh-active"])
    }

    func testAntigravityKilledAndClosedThreadsStayHiddenButCountTowardsUsage() throws {
        let text = """
        {"type":"USER_INPUT","content":"test","created_at":"2027-01-15T07:59:00Z","input_tokens":2}
        {"type":"PLANNER_RESPONSE","status":"DONE","content":"Anything else?"}
        """
        for id in ["cli", "desktop", "killed"] {
            try write(text, ".gemini/antigravity/brain/\(id)/.system_generated/logs/transcript.jsonl")
        }
        let file = home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, preview TEXT,
                     parent_conversation_id TEXT, killed INTEGER, source TEXT);
        INSERT INTO conversation_summaries VALUES ('cli','Command line','','',0,'CLI');
        INSERT INTO conversation_summaries VALUES ('desktop','Desktop','','',0,'DESKTOP');
        INSERT INTO conversation_summaries VALUES ('killed','Killed','','',1,'CLI');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let readOnly = try XCTUnwrap(SessionLivenessService.openSQLiteReadOnly(path: file.path))
        defer { sqlite3_close(readOnly) }
        XCTAssertEqual(sqlite3_db_readonly(readOnly, "main"), 1)
        var live = AgentLivenessSnapshot()
        live.inspectedSources = [.antigravity]
        live.hasRunningAgyCLI = true
        live.agyCliTTY = "/dev/ttys008"
        let result = AntigravityMonitor(state: nil).snapshot(home: home, now: now, liveness: live)
        XCTAssertEqual(result.sessions.map(\.id), ["ag-cli"])
        XCTAssertEqual(result.sessions.first?.state, .completed)
        XCTAssertEqual(result.sessions.first?.jumpTTY, "/dev/ttys008")
        XCTAssertEqual(result.quota?.shortWindow.displayValue, "6")
    }

    func testDaemonAndHelpCommandsAreNotInteractiveClients() {
        func classify(_ args: [String]) -> SessionLivenessService.CodexProcessKind? {
            SessionLivenessService.classifyCodexProcess(baseName: "codex", lowerPath: "/bin/codex", argsLower: args)
        }
        XCTAssertEqual(classify(["codex", "app-server", "--managed-daemon"]), .daemonOrUtility)
        XCTAssertEqual(classify(["codex", "exec", "request"]), .exec)
        XCTAssertEqual(classify(["codex", "--cd", "/tmp/test", "exec", "request"]), .exec)
        XCTAssertEqual(classify(["codex"]), .tui)
        XCTAssertFalse(SessionLivenessService.isDeepSeekCLIProcess(baseName: "dsh", argsLower: ["dsh", "web", "--no-open"]))
        XCTAssertFalse(SessionLivenessService.isClaudeCLIProcess(baseName: "claude", lowerPath: "/bin/claude", argsLower: ["claude", "--version"]))
        XCTAssertTrue(SessionLivenessService.isClaudeCLIProcess(
            baseName: "2.1.0", lowerPath: "/fixture/.local/share/claude/versions/2.1.0", argsLower: ["claude"]
        ))
    }
}
