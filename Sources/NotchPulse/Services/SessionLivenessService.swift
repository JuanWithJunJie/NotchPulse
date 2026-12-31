import AppKit
import Darwin
import Foundation
import SQLite3

// Bind BSD flock(2) at file scope since `Darwin.flock` resolves to `struct flock` in Swift.
@_silgen_name("flock")
private func bsdFlock(_ fd: Int32, _ operation: Int32) -> Int32

/// Snapshot of currently running desktop apps, CLI processes, and kernel/registry session locks.
/// Uses native Darwin syscalls (`proc_listpids`, `proc_pidpath`, `KERN_PROCARGS2`, `flock`)
/// and `NSWorkspace` with zero subprocess forks.
struct AgentLivenessSnapshot {
    // Missing evidence never proves a process exited. Disabled sources are not inspected.
    var inspectedSources: Set<AgentSource> = []
    var isClaudeRegistryComplete = false

    // Running macOS GUI apps
    var isAntigravityDesktopRunning: Bool = false
    var isClaudeDesktopRunning: Bool = false
    var isCodexDesktopRunning: Bool = false
    var isVSCodeOrCursorRunning: Bool = false
    var isChatGPTRunning: Bool = false
    var isDeepSeekDesktopRunning: Bool = false

    // Running CLI processes
    var hasRunningAgyCLI: Bool = false
    var agyCliTTY: String? = nil
    var hasRunningClaudeCLI: Bool = false
    var earliestClaudeCliStart: Date? = nil

    var hasRunningCodexTUI: Bool = false
    var earliestCodexTuiStart: Date? = nil
    var codexTuiTTYByCwd: [String: String] = [:]
    var fallbackCodexTuiTTY: String? = nil
    var hasRunningCodexExec: Bool = false

    var hasRunningDeepSeekCLI: Bool = false
    var deepSeekCliTTY: String? = nil

    // Ground-truth per-session liveness sets & TTY mappings
    /// Live Claude Code CLI `sessionId`s from `~/.claude/sessions/<pid>.json` whose PID is still alive.
    var liveClaudeCliSessionIds: Set<String> = []
    /// Controlling TTY path (`/dev/ttysNNN`) keyed by Claude CLI `sessionId`.
    var claudeCliTTYBySessionId: [String: String] = [:]
    /// Live Codex thread IDs currently holding a kernel lock in `~/.codex/thread-writer-locks/`.
    var lockedCodexThreadIds: Set<String> = []
}

enum SessionLivenessService {

    /// Only inspect opted-in sources. The monitor owns the cache on its serial worker queue.
    static func captureSnapshot(home: URL, sources: Set<AgentSource>) -> AgentLivenessSnapshot {
        var snap = AgentLivenessSnapshot()
        guard !sources.isEmpty else { return snap }
        inspectRunningGUIApps(into: &snap)
        inspectRunningCLIProcesses(sources: sources, into: &snap)
        if sources.contains(.claudeCode) {
            let registry = loadLiveClaudeCliSessions(home: home)
            snap.liveClaudeCliSessionIds = registry.sessionIds
            snap.claudeCliTTYBySessionId = registry.ttyBySessionId
            snap.isClaudeRegistryComplete = registry.complete
        }
        if sources.contains(.codex) {
            snap.lockedCodexThreadIds = loadLockedCodexThreadIds(home: home)
        }
        return snap
    }

    // MARK: - 1. GUI Apps (NSWorkspace)

    private static func inspectRunningGUIApps(into snap: inout AgentLivenessSnapshot) {
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            let bundleId = (app.bundleIdentifier ?? "").lowercased()
            let name = (app.localizedName ?? "").lowercased()
            let bundlePath = (app.bundleURL?.path ?? "").lowercased()

            // Skip helper binaries nested inside Contents/Helpers or Contents/Frameworks
            if bundlePath.contains("/contents/helpers/") || bundlePath.contains("/contents/frameworks/") {
                continue
            }

            if bundleId.contains("antigravity") || name == "antigravity" || bundlePath.hasSuffix("/antigravity.app") {
                snap.isAntigravityDesktopRunning = true
            }
            if bundleId == "com.anthropic.claudefordesktop" || name == "claude" || bundlePath.hasSuffix("/claude.app") {
                snap.isClaudeDesktopRunning = true
            }
            if bundleId == "com.openai.codex" || name == "codex" || bundlePath.hasSuffix("/codex.app") {
                snap.isCodexDesktopRunning = true
            }
            if bundleId == "com.microsoft.vscode"
                || bundleId == "com.microsoft.vscodeinsiders"
                || bundleId == "com.todesktop.230313mzl4w4u92"
                || name == "code"
                || name == "visual studio code"
                || name == "code - insiders"
                || name == "cursor"
                || bundlePath.hasSuffix("/visual studio code.app")
                || bundlePath.hasSuffix("/cursor.app") {
                snap.isVSCodeOrCursorRunning = true
            }
            if bundleId == "com.openai.chat" || name == "chatgpt" || bundlePath.hasSuffix("/chatgpt.app") {
                snap.isChatGPTRunning = true
            }
            if bundleId.contains("deepseek")
                || bundleId.contains("dsh-desktop")
                || name == "deepseek harness"
                || name == "deepseek gui"
                || bundlePath.hasSuffix("/deepseek harness.app")
                || bundlePath.hasSuffix("/deepseek gui.app") {
                snap.isDeepSeekDesktopRunning = true
            }
        }
    }

    // MARK: - 2. CLI Processes (Darwin libproc + KERN_PROCARGS2)

    private static func inspectRunningCLIProcesses(sources: Set<AgentSource>, into snap: inout AgentLivenessSnapshot) {
        // proc_listpids returns bytes. Limit the inventory to our own uid.
        let kind = UInt32(PROC_UID_ONLY)
        let stride = MemoryLayout<pid_t>.stride
        let estimate = proc_listpids(kind, getuid(), nil, 0)
        guard estimate > 0 else { return }
        var pids = [pid_t](repeating: 0, count: Int(estimate) / stride + 128)
        let bytes = Int32(pids.count * stride)
        let count = proc_listpids(kind, getuid(), &pids, bytes)
        guard count > 0, count < bytes else { return }
        snap.inspectedSources = sources
        var codexTTYs: Set<String> = []
        var agyTTYs: Set<String> = []
        var deepSeekTTYs: Set<String> = []
        var ambiguousFolders: Set<String> = []
        for pid in pids.prefix(Int(count) / stride) where pid > 0 && pid != getpid() {
            guard let execPath = executablePath(for: pid), !execPath.isEmpty else { continue }
            let lowerPath = execPath.lowercased()

            // Ignore crashpad / Electron helpers / browser native messaging hosts
            if lowerPath.contains("crashpad") || lowerPath.contains(".app/contents/macos/")
                || lowerPath.contains("/contents/helpers/")
                || lowerPath.contains("/contents/frameworks/") {
                continue
            }

            let baseName = URL(fileURLWithPath: lowerPath).lastPathComponent

            let candidate: AgentSource
            switch baseName {
            case "claude", "claude.exe": candidate = .claudeCode
            case "agy": candidate = .antigravity
            case "dsh", "deepseek": candidate = .deepseekHarness
            case "node", "bun", "deno":
                // Avoid retrieving the arguments of every unrelated Node/Bun/Deno process.
                var name = [CChar](repeating: 0, count: 256)
                guard proc_name(pid, &name, 256) > 0 else { continue }
                let label = String(cString: name).lowercased()
                if label.contains("claude") { candidate = .claudeCode }
                else if label.contains("codex") { candidate = .codex }
                else if label.contains("deepseek") || label == "dsh" { candidate = .deepseekHarness }
                else { continue }
            default:
                if lowerPath.contains("/claude/versions/") {
                    candidate = .claudeCode
                } else if baseName == "codex" || baseName.hasPrefix("codex-") {
                    candidate = .codex
                } else {
                    continue
                }
            }
            guard sources.contains(candidate) else { continue }
            let argsLower = processArguments(for: pid).map { $0.lowercased() }
            guard !argsLower.isEmpty else {
                snap.inspectedSources.remove(candidate)
                continue
            }

            // 2a. Claude Code CLI
            if candidate == .claudeCode, isClaudeCLIProcess(baseName: baseName, lowerPath: lowerPath, argsLower: argsLower) {
                snap.hasRunningClaudeCLI = true
                if let start = processStartDate(for: pid) {
                    snap.earliestClaudeCliStart = snap.earliestClaudeCliStart.map { min($0, start) } ?? start
                }
                continue
            }

            // 2b. Codex CLI (distinguishing interactive TUI vs one-shot `exec` vs background `app-server` daemon!)
            if candidate == .codex, let codexKind = classifyCodexProcess(baseName: baseName, lowerPath: lowerPath, argsLower: argsLower) {
                switch codexKind {
                case .tui:
                    snap.hasRunningCodexTUI = true
                    if let start = processStartDate(for: pid) {
                        snap.earliestCodexTuiStart = snap.earliestCodexTuiStart.map { min($0, start) } ?? start
                    }
                    if let tty = processTTY(for: pid) {
                        codexTTYs.insert(tty)
                        if let cwd = processCwd(for: pid), !cwd.isEmpty {
                            for key in [cwd, URL(fileURLWithPath: cwd).lastPathComponent] where !key.isEmpty {
                                if let previous = snap.codexTuiTTYByCwd[key], previous != tty {
                                    ambiguousFolders.insert(key)
                                }
                                snap.codexTuiTTYByCwd[key] = tty
                            }
                        }
                    }
                case .exec:
                    snap.hasRunningCodexExec = true
                case .daemonOrUtility:
                    break
                }
                continue
            }

            // 2c. Antigravity `agy` CLI (excluding NotchPulse's own `agy usage` polling!)
            if baseName == "agy" {
                let firstSubcmd = firstSubcommand(from: argsLower)
                let utilitySubcmds: Set<String> = ["usage", "version", "help", "--version", "-v", "--help", "-h"]
                if !argsLower.contains("--version")
                    && !argsLower.contains("--help")
                    && !utilitySubcmds.contains(firstSubcmd ?? "") {
                    snap.hasRunningAgyCLI = true
                    if let tty = processTTY(for: pid) { agyTTYs.insert(tty) }
                }
                continue
            }

            // 2d. DeepSeek Harness CLI (excluding background `dsh web --no-open` daemon!)
            if candidate == .deepseekHarness, isDeepSeekCLIProcess(baseName: baseName, argsLower: argsLower) {
                snap.hasRunningDeepSeekCLI = true
                if let tty = processTTY(for: pid) { deepSeekTTYs.insert(tty) }
                continue
            }
        }
        for key in ambiguousFolders { snap.codexTuiTTYByCwd[key] = nil }
        if agyTTYs.count == 1 { snap.agyCliTTY = agyTTYs.first }
        if deepSeekTTYs.count == 1 { snap.deepSeekCliTTY = deepSeekTTYs.first }
        if codexTTYs.count == 1 { snap.fallbackCodexTuiTTY = codexTTYs.first }
    }

    enum CodexProcessKind {
        case tui
        case exec
        case daemonOrUtility
    }

    static func isClaudeCLIProcess(baseName: String, lowerPath: String, argsLower: [String]) -> Bool {
        let matched: Bool
        if baseName == "claude" || baseName == "claude.exe" ||
            lowerPath.contains("@anthropic-ai/claude-code") || lowerPath.contains("/claude/versions/") {
            matched = true
        } else if (baseName == "node" || baseName == "bun" || baseName == "deno"), argsLower.count >= 2 {
            let scriptArg = argsLower[1]
            matched = scriptArg.contains("@anthropic-ai/claude-code") || scriptArg.hasSuffix("/claude")
        } else {
            matched = false
        }
        guard matched else { return false }

        if argsLower.contains("--version") || argsLower.contains("-v") || argsLower.contains("--help") || argsLower.contains("-h") {
            return false
        }
        let argv = ["node", "bun", "deno"].contains(baseName) ? Array(argsLower.dropFirst()) : argsLower
        if let sub = firstSubcommand(from: argv),
           ["update", "doctor", "mcp", "config", "auth", "logout", "setup-token"].contains(sub) {
            return false
        }
        return true
    }

    static func classifyCodexProcess(baseName: String, lowerPath: String, argsLower: [String]) -> CodexProcessKind? {
        let isCodex: Bool
        let subcmdStartIndex: Int
        if baseName == "codex" || baseName.hasPrefix("codex-") {
            isCodex = true
            subcmdStartIndex = 1
        } else if (baseName == "node" || baseName == "bun" || baseName == "deno"), argsLower.count >= 2 {
            let scriptArg = argsLower[1]
            if scriptArg.contains("@openai/codex") || scriptArg.hasSuffix("/codex") {
                isCodex = true
                subcmdStartIndex = 2
            } else {
                isCodex = false
                subcmdStartIndex = 1
            }
        } else {
            isCodex = false
            subcmdStartIndex = 1
        }
        guard isCodex else { return nil }

        let rest = argsLower.count > subcmdStartIndex ? Array(argsLower[subcmdStartIndex...]) : []

        // Explicitly ignore persistent background app-server daemon & maintenance helpers!
        if rest.contains("app-server")
            || rest.contains("--managed-daemon")
            || rest.contains("pid-update-loop")
            || rest.contains("mcp-server")
            || rest.contains("--version")
            || rest.contains("-v")
            || rest.contains("--help")
            || rest.contains("-h") {
            return .daemonOrUtility
        }

        let firstSub = firstSubcommand(from: ["codex"] + rest)
        if let firstSub {
            if ["daemon", "login", "logout", "completion", "mcp", "sandbox", "features", "debug"].contains(firstSub) {
                return .daemonOrUtility
            }
            if firstSub == "exec" || firstSub == "e" {
                return .exec
            }
        }
        return .tui
    }

    static func isDeepSeekCLIProcess(baseName: String, argsLower: [String]) -> Bool {
        let isDsh: Bool
        let subcmdStartIndex: Int
        if baseName == "dsh" || baseName == "deepseek" {
            isDsh = true
            subcmdStartIndex = 1
        } else if (baseName == "node" || baseName == "bun" || baseName == "deno"), argsLower.count >= 2 {
            let scriptArg = argsLower[1]
            if scriptArg.hasSuffix("/dsh") || scriptArg.contains("@deepseek-ai/dsh") || scriptArg.hasSuffix("/deepseek") {
                isDsh = true
                subcmdStartIndex = 2
            } else {
                isDsh = false
                subcmdStartIndex = 1
            }
        } else {
            isDsh = false
            subcmdStartIndex = 1
        }
        guard isDsh else { return false }

        let rest = argsLower.count > subcmdStartIndex ? Array(argsLower[subcmdStartIndex...]) : []
        // Background `dsh web --no-open` stays running indefinitely even with zero open sessions
        if rest.contains("web") || rest.contains("--version") || rest.contains("--help") {
            return false
        }
        return true
    }

    private static func firstSubcommand(from argsLower: [String]) -> String? {
        var args = argsLower.dropFirst().makeIterator()
        while let arg = args.next() {
            if ["-c", "--config", "--cd", "--profile", "-p", "--model", "-m", "--sandbox", "-s"].contains(arg) {
                _ = args.next()
            } else if !arg.hasPrefix("-") {
                return arg
            }
        }
        return nil
    }

    // MARK: - 3. Claude Code Live Session Registry (~/.claude/sessions/<pid>.json)

    static func loadLiveClaudeCliSessions(
        home: URL,
        inspect: (pid_t) -> (alive: Bool, tty: String?)? = inspectClaudeProcess
    ) -> (sessionIds: Set<String>, ttyBySessionId: [String: String], complete: Bool) {
        var ids: Set<String> = []
        var ttyMap: [String: String] = [:]
        var complete = true
        let dir = home.appendingPathComponent(".claude/sessions", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return (ids, ttyMap, false) }

        for file in files where file.pathExtension == "json" {
            guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) <= 256 * 1024,
                  let data = try? Data(contentsOf: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sessionId = obj["sessionId"] as? String, !sessionId.isEmpty,
                  let pidValue = (obj["pid"] as? Int) ?? Int(file.deletingPathExtension().lastPathComponent),
                  let pid = pid_t(exactly: pidValue), pid > 0,
                  let status = inspect(pid) else {
                complete = false
                continue
            }
            guard status.alive else { continue }
            ids.insert(sessionId)
            ttyMap[sessionId] = status.tty
        }
        return (ids, ttyMap, complete)
    }

    private static func inspectClaudeProcess(_ pid: pid_t) -> (alive: Bool, tty: String?)? {
        guard isProcessAlive(pid) else { return (false, nil) }
        guard let path = executablePath(for: pid)?.lowercased() else { return nil }
        let name = URL(fileURLWithPath: path).lastPathComponent
        let runtime = ["node", "bun", "deno"].contains(name)
        let args = runtime ? processArguments(for: pid).map { $0.lowercased() } : []
        if runtime && args.isEmpty { return nil }
        guard isClaudeCLIProcess(baseName: name, lowerPath: path, argsLower: args) else { return (false, nil) }
        return (true, processTTY(for: pid))
    }

    // MARK: - 4. Codex Live Thread Writer Locks (~/.codex/thread-writer-locks/)

    static func loadLockedCodexThreadIds(home: URL) -> Set<String> {
        var ids: Set<String> = []
        let dir = home.appendingPathComponent(".codex/thread-writer-locks", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return ids }

        let uuidRegex = try? NSRegularExpression(
            pattern: "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
        )

        for file in files {
            let name = file.lastPathComponent
            if name.hasPrefix(".") { continue }
            guard isFileLockedByOtherProcess(path: file.path) == true else { continue }

            if let uuidRegex,
               let match = uuidRegex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
               let range = Range(match.range, in: name) {
                ids.insert(String(name[range]))
            } else {
                let stripped = name.hasSuffix(".lock") ? String(name.dropLast(5)) : name
                if !stripped.isEmpty {
                    ids.insert(stripped)
                }
            }
        }
        return ids
    }

    // MARK: - 5. Kernel File-Lock Probe (flock + fcntl F_GETLK)

    /// Returns true if another live process currently holds a kernel `flock(2)` or `fcntl` lock on `path`.
    /// Unknown is distinct from unlocked (for example when the directory is inaccessible).
    static func isFileLockedByOtherProcess(path: String) -> Bool? {
        let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }

        // Check 1: BSD flock(2) (used by DeepSeek Harness `session.lock` and Rust `File::try_lock`)
        if bsdFlock(fd, LOCK_EX | LOCK_NB) == 0 {
            _ = bsdFlock(fd, LOCK_UN)
        } else if errno == EWOULDBLOCK || errno == EAGAIN {
            return true
        } else {
            return nil
        }

        // Check 2: POSIX fcntl byte-range lock (non-blocking query only)
        var fl = Darwin.flock(
            l_start: 0,
            l_len: 0,
            l_pid: 0,
            l_type: Int16(F_WRLCK),
            l_whence: Int16(SEEK_SET)
        )
        guard Darwin.fcntl(fd, F_GETLK, &fl) == 0 else { return nil }
        return fl.l_type != Int16(F_UNLCK)
    }

    /// Never escalate to a writable connection. If a live WAL cannot be read, the
    /// caller falls back to the transcript rather than a possibly stale snapshot.
    static func openSQLiteReadOnly(path: String, busyTimeoutMs: Int32 = 150) -> OpaquePointer? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let handle = db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        sqlite3_busy_timeout(handle, busyTimeoutMs)
        return handle
    }

    // MARK: - Darwin Process Inspection Primitives

    static func isProcessAlive(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        if Darwin.kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    private static func executablePath(for pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        guard len > 0 else { return nil }
        return String(cString: buf)
    }

    private static func processCwd(for pid: pid_t) -> String? {
        var vnodeInfo = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        let ret = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnodeInfo, size)
        guard ret == size else { return nil }
        return withUnsafePointer(to: &vnodeInfo.pvi_cdir.vip_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { cstr in
                String(cString: cstr)
            }
        }
    }

    private static func processStartDate(for pid: pid_t) -> Date? {
        var bsdInfo = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, size)
        guard ret == size else { return nil }
        let sec = Double(bsdInfo.pbi_start_tvsec) + Double(bsdInfo.pbi_start_tvusec) / 1_000_000.0
        guard sec > 0 else { return nil }
        return Date(timeIntervalSince1970: sec)
    }

    static func processTTY(for pid: pid_t) -> String? {
        var bsdInfo = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, size)
        guard ret == size else { return nil }
        let tdev = dev_t(bitPattern: bsdInfo.e_tdev)
        var device = [CChar](repeating: 0, count: 128)
        guard tdev != 0 && tdev != -1, devname_r(tdev, S_IFCHR, &device, 128) != nil else { return nil }
        return "/dev/\(String(cString: device))"
    }

    /// Reads argv of `pid` using `sysctl(CTL_KERN, KERN_PROCARGS2, pid)`.
    private static func processArguments(for pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0,
              size > MemoryLayout<Int32>.size, size <= 1024 * 1024 else {
            return []
        }

        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
            return []
        }

        let argc: Int32 = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0, argc < 256 else { return [] }

        var cursor = MemoryLayout<Int32>.size
        // Skip exec_path C string
        while cursor < size && buffer[cursor] != 0 { cursor += 1 }
        // Skip trailing NUL padding between exec_path and argv[0]
        while cursor < size && buffer[cursor] == 0 { cursor += 1 }

        var args: [String] = []
        args.reserveCapacity(Int(min(argc, 8)))

        for _ in 0..<Int(min(argc, 8)) {
            guard cursor < size else { break }
            let start = cursor
            while cursor < size && buffer[cursor] != 0 { cursor += 1 }
            if cursor - start <= 512, let str = String(bytes: buffer[start..<cursor], encoding: .utf8) {
                args.append(str)
            } else {
                args.append("")
            }
            cursor += 1
        }
        return args
    }
}
