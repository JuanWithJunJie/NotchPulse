import AppKit
import Foundation
import SQLite3

/// Monitors local AI coding agents across their real macOS storage formats:
/// 1. DeepSeek Harness 0.2.x (~/.dsh/sessions/*/*/session.v4.jsonl.zstd + session_projcache) & legacy ~/.deepseek
/// 2. Codex CLI / VS Code / Desktop (~/.codex/sessions/YYYY/MM/DD/*.jsonl[.zst] + state_5.sqlite / thread_history_1.sqlite)
/// 3. Claude Code CLI & Desktop (~/.claude/projects/*/*.jsonl + Claude/claude-code-sessions)
/// 4. iTerm2 active coding tabs
final class MultiAgentMonitor {
    private weak var state: AppState?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.notchpulse.multi-agent-monitor", qos: .utility)

    private struct CachedFile {
        var modDate: Date
        var size: UInt64
        var session: AgentSession
        var waitingPrompt: String?
        var completedFlag: Bool
        var errorFlag: Bool = false
        var aborted: Bool = false
        var turnOpen: Bool
        var eventSeq: String
        var sourceHint: String = ""
        var originatorHint: String = ""
    }

    private var claudeCache: [String: CachedFile] = [:]
    private var codexCache: [String: CachedFile] = [:]
    private var deepseekCache: [String: CachedFile] = [:]
    private var inferQuestions = false
    private var showInactiveSessions = false
    private var iTermTimer: DispatchSourceTimer?
    private var lastInventory: (sources: Set<AgentSource>, time: Date, snapshot: AgentLivenessSnapshot)?

    private static let zstdPath: String? = {
        for candidate in ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }()

    init(state: AppState?) {
        self.state = state
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.4, repeating: 2.0)
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        timer.resume()
        self.timer = timer

        // An Apple Events timeout must not delay file-based questions on other sources.
        let iTermQueue = DispatchQueue(label: "com.notchpulse.iterm-monitor", qos: .utility)
        let iTermTimer = DispatchSource.makeTimerSource(queue: iTermQueue)
        iTermTimer.schedule(deadline: .now() + 0.4, repeating: 5)
        iTermTimer.setEventHandler { [weak self] in
            guard let self, DispatchQueue.main.sync(execute: { self.state?.monitorITerm2 == true }) else { return }
            self.scanITermTabs(now: Date())
        }
        iTermTimer.resume()
        self.iTermTimer = iTermTimer
    }

    func stop() {
        timer?.cancel()
        timer = nil
        iTermTimer?.cancel()
        iTermTimer = nil
    }

    private func tick() {
        let now = Date()
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cutoff = AgentSession.activityCutoff(at: now)
        let enabled = DispatchQueue.main.sync {
            (deepSeek: state?.monitorDeepSeek == true, codex: state?.monitorCodexLocal == true,
             claude: state?.monitorClaudeLocal == true, infer: state?.inferReplyQuestions == true,
             showInactive: state?.showInactiveSessions == true)
        }
        inferQuestions = enabled.infer
        showInactiveSessions = enabled.showInactive
        var sources: Set<AgentSource> = []
        if enabled.deepSeek { sources.insert(.deepseekHarness) }
        if enabled.codex { sources.insert(.codex) }
        if enabled.claude { sources.insert(.claudeCode) }
        let liveness: AgentLivenessSnapshot
        if let prior = lastInventory, prior.sources == sources, (0..<6).contains(now.timeIntervalSince(prior.time)) {
            liveness = prior.snapshot
        } else {
            liveness = SessionLivenessService.captureSnapshot(home: home, sources: sources)
            lastInventory = (sources, now, liveness)
            Task { @MainActor [weak self] in
                self?.state?.pruneDeadWebhookSessions(liveness: liveness, now: now)
            }
        }

        if enabled.deepSeek {
            deepseekCache = deepseekCache.filter { $0.value.modDate >= cutoff }
            let sessions = scanDeepSeekHarness(home: home, now: now, liveness: liveness)
            Task { @MainActor [weak self] in self?.state?.updateDeepSeekSessions(sessions) }
        } else {
            deepseekCache.removeAll()
        }
        if enabled.codex {
            codexCache = codexCache.filter { $0.value.modDate >= cutoff }
            let sessions = scanCodexLocal(home: home, now: now, liveness: liveness)
            Task { @MainActor [weak self] in self?.state?.updateCodexLocalSessions(sessions) }
        } else {
            codexCache.removeAll()
        }
        if enabled.claude {
            claudeCache = claudeCache.filter { $0.value.modDate >= cutoff }
            let sessions = scanClaudeLocal(home: home, now: now, liveness: liveness)
            Task { @MainActor [weak self] in self?.state?.updateClaudeLocalSessions(sessions) }
        } else {
            claudeCache.removeAll()
        }
    }

    // MARK: - 1. Claude Code (~/.claude/projects/*/*.jsonl + Claude Desktop claude-code-sessions)

    func scanClaudeLocal(home: URL, now: Date, liveness: AgentLivenessSnapshot = .init()) -> [AgentSession] {
        let inspected = liveness.inspectedSources.contains(.claudeCode)
        let projectsDir = home.appendingPathComponent(".claude/projects", isDirectory: true)
        let activeCutoff = AgentSession.activityCutoff(at: now)

        // Only treat Claude Desktop's built-in Claude Code sessions as open when Claude.app is actually running.
        let desktopMetaByCliId = !inspected || liveness.isClaudeDesktopRunning
            ? loadClaudeDesktopMetadata(home: home, activeCutoff: activeCutoff)
            : [:]

        var results: [AgentSession] = []

        if let projectDirs = try? FileManager.default.contentsOfDirectory(
            at: projectsDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for projDir in projectDirs {
                guard let files = try? FileManager.default.contentsOfDirectory(
                    at: projDir,
                    includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for file in files where file.pathExtension == "jsonl" {
                    let convId = file.deletingPathExtension().lastPathComponent
                    let isLiveCliByRegistry = liveness.liveClaudeCliSessionIds.contains(convId)
                    let desktopMeta = desktopMetaByCliId[convId]
                    let isLiveDesktop = (!inspected || liveness.isClaudeDesktopRunning) && desktopMeta != nil

                    // Fast pre-filter before reading file contents:
                    // If Claude CLI is using ~/.claude/sessions/<pid>.json, only live registry IDs or live Desktop sessions qualify.
                    // When a CLI process is running without a registry entry (e.g., older CLI or `claude -p`), inspect only very recent files.
                    guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                          let modDate = attrs[.modificationDate] as? Date,
                          let size = attrs[.size] as? UInt64 else { continue }

                    // Give fresh local activity time to register before a negative snapshot can hide it.
                    let isRecent = now.timeIntervalSince(modDate) < 90
                    let canFallbackCli = liveness.hasRunningClaudeCLI &&
                        (liveness.liveClaudeCliSessionIds.isEmpty || !liveness.isClaudeRegistryComplete) &&
                        (liveness.earliestClaudeCliStart.map { modDate >= $0.addingTimeInterval(-10) } ?? true)
                    guard !inspected || isRecent || isLiveCliByRegistry || isLiveDesktop || canFallbackCli else { continue }
                    guard modDate >= activeCutoff || (showInactiveSessions && isLiveCliByRegistry) else { continue }

                    let key = file.path
                    let parsed: CachedFile
                    if let cached = claudeCache[key], cached.modDate == modDate && cached.size == size {
                        parsed = cached
                    } else if let fresh = parseClaudeTranscript(
                        file: file,
                        projFolder: projDir.lastPathComponent,
                        modDate: modDate,
                        size: size,
                        desktopMeta: desktopMeta
                    ) {
                        claudeCache[key] = fresh
                        parsed = fresh
                    } else {
                        continue
                    }

                    // For fallback CLI mode without PID registry, avoid resurrecting stale completed turns from before launch.
                    let age = now.timeIntervalSince(modDate)
                    var live = parsed.session
                    live.nativeSessionId = convId
                    if isLiveDesktop, let desktopMeta {
                        live.jumpTargetApp = "Claude"
                        if !desktopMeta.title.isEmpty { live.title = desktopMeta.title }
                        live.jumpWindowHint = live.title
                        if Self.isNativeID(desktopMeta.desktopSessionId) {
                            live.deepLinkURL = "claude://code/continue?session=\(desktopMeta.desktopSessionId)"
                        }
                        live.jumpTTY = nil
                    } else {
                        live.jumpTargetApp = "iTerm2"
                        live.jumpTTY = liveness.claudeCliTTYBySessionId[convId]
                        live.deepLinkURL = nil
                    }
                    if parsed.errorFlag {
                        live.state = .error
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cc-err-\(parsed.eventSeq)"
                    } else if let wp = parsed.waitingPrompt, age < 6 * 3600 {
                        live.state = .waitingApproval
                        live.pendingHumanPrompt = wp
                        live.currentAction = "等待你确认：\(wp)"
                        live.eventToken = "cc-wait-\(parsed.eventSeq)"
                    } else if parsed.turnOpen && age < 90 {
                        live.state = .running
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cc-run-\(parsed.eventSeq)"
                    } else if parsed.completedFlag {
                        live.state = .completed
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cc-done-\(parsed.eventSeq)"
                    } else if age < 45 {
                        live.state = .running
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cc-run-\(parsed.eventSeq)"
                    } else {
                        live.state = .idle
                        live.pendingHumanPrompt = nil
                    }
                    results.append(live)
                }
            }
        }

        return AgentSession.visibleSessions(results, inferQuestions: inferQuestions, now: now)
    }

    private struct ClaudeDesktopMeta {
        let desktopSessionId: String
        let title: String
        let cwd: String
        let lastActivityAt: Date
    }

    private func loadClaudeDesktopMetadata(home: URL, activeCutoff: Date) -> [String: ClaudeDesktopMeta] {
        var map: [String: ClaudeDesktopMeta] = [:]
        let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return map }

        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "json",
                  fileURL.lastPathComponent.hasPrefix("local_"),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                  let modDate = attrs[.modificationDate] as? Date,
                  modDate >= activeCutoff,
                  let data = try? Data(contentsOf: fileURL),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (obj["isArchived"] as? Bool) != true,
                  let cliId = obj["cliSessionId"] as? String, !cliId.isEmpty else { continue }

            let desktopSessionId = (obj["sessionId"] as? String)
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? fileURL.deletingPathExtension().lastPathComponent
            let title = (obj["title"] as? String) ?? ""
            let cwd = (obj["cwd"] as? String) ?? ""
            let tsMs = obj["lastActivityAt"] as? Double
            let actDate = tsMs.map { Date(timeIntervalSince1970: $0 / 1000.0) } ?? modDate
            map[cliId] = ClaudeDesktopMeta(
                desktopSessionId: desktopSessionId,
                title: title,
                cwd: cwd,
                lastActivityAt: actDate
            )
        }
        return map
    }

    private func parseClaudeTranscript(
        file: URL,
        projFolder: String,
        modDate: Date,
        size: UInt64,
        desktopMeta: ClaudeDesktopMeta?
    ) -> CachedFile? {
        guard let window = TranscriptWindow(file: file) else { return nil }

        var customTitle = desktopMeta?.title ?? ""
        var firstPrompt = ""
        var lastPrompt = ""
        var lastAction = "Claude Code 会话"
        var lastAssistantText = ""
        var tasks: [TaskStep] = []
        var pendingToolWait: String?
        var pendingToolID: String?
        var eventID: String?
        var completed = false
        var isApiError = false
        var turnOpen = false

        // Capture initial custom-title or first human prompt even on long sessions (> 160 lines)
        if window.recent.count > 160 || window.recent.first != window.header.first {
            for line in window.header {
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                let t = obj["type"] as? String ?? ""
                if t == "custom-title", let ct = obj["customTitle"] as? String, !ct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    customTitle = ct.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if t == "user", firstPrompt.isEmpty, let msg = obj["message"] as? [String: Any] {
                    if let txt = msg["content"] as? String {
                        let c = cleanOneLine(txt)
                        if !c.isEmpty && !c.hasPrefix("<") { firstPrompt = c }
                    } else if let arr = msg["content"] as? [[String: Any]],
                              !arr.contains(where: { ($0["type"] as? String) == "tool_result" }),
                              let txt = arr.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String {
                        let c = cleanOneLine(txt)
                        if !c.isEmpty && !c.hasPrefix("<") { firstPrompt = c }
                    }
                }
            }
        }

        let projectName: String = {
            if let cwd = desktopMeta?.cwd, !cwd.isEmpty {
                return URL(fileURLWithPath: cwd).lastPathComponent
            }
            return projFolder
                .replacingOccurrences(of: "-", with: "/")
                .split(separator: "/")
                .last
                .map(String.init) ?? projFolder
        }()

        for line in window.recent.suffix(160) {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }

            let type = obj["type"] as? String ?? ""
            let recordID = obj["uuid"] as? String ?? obj["timestamp"] as? String ?? String(line.hashValue)

            if type == "custom-title" {
                if let t = obj["customTitle"] as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    customTitle = t.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                continue
            }

            if type == "last-prompt" {
                // Emitted by Claude Code at the conclusion of a turn
                if !isApiError && pendingToolWait == nil && !lastAssistantText.isEmpty {
                    completed = true
                    turnOpen = false
                }
                continue
            }

            if type == "system" {
                if (obj["subtype"] as? String) == "turn_duration" {
                    turnOpen = false
                    if !isApiError && pendingToolWait == nil {
                        completed = true
                    }
                }
                continue
            }

            if type == "user", let msg = obj["message"] as? [String: Any] {
                if let text = msg["content"] as? String {
                    let clean = cleanOneLine(text)
                    if !clean.isEmpty && !clean.hasPrefix("<") {
                        if firstPrompt.isEmpty { firstPrompt = clean }
                        lastPrompt = clean
                        pendingToolWait = nil
                        completed = false
                        isApiError = false
                        turnOpen = true
                        lastAssistantText = ""
                    }
                } else if let arr = msg["content"] as? [[String: Any]] {
                    let hasToolResult = arr.contains { ($0["type"] as? String) == "tool_result" }
                    let textBlock = arr.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String
                    if hasToolResult {
                        // A different, parallel tool finishing does not answer a pending question.
                        if let pendingToolID, pendingToolWait != nil,
                           !arr.contains(where: { $0["tool_use_id"] as? String == pendingToolID }) { continue }
                        pendingToolWait = nil
                        completed = false
                        isApiError = false
                        turnOpen = true
                    } else if let t = textBlock {
                        let clean = cleanOneLine(t)
                        if !clean.isEmpty && !clean.hasPrefix("<") {
                            if firstPrompt.isEmpty { firstPrompt = clean }
                            lastPrompt = clean
                            pendingToolWait = nil
                            completed = false
                            isApiError = false
                            turnOpen = true
                            lastAssistantText = ""
                        }
                    }
                }
            } else if type == "assistant",
                      let msg = obj["message"] as? [String: Any],
                      let blocks = msg["content"] as? [[String: Any]] {
                let stopReason = msg["stop_reason"] as? String ?? ""
                let msgIsApiErr = (obj["isApiErrorMessage"] as? Bool) == true
                    || ((obj["error"] as? String)?.isEmpty == false)
                var sawToolUse = false
                var textParts: [String] = []

                for block in blocks {
                    let bType = block["type"] as? String ?? ""
                    if bType == "text", let t = block["text"] as? String {
                        let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { textParts.append(trimmed) }
                    } else if bType == "tool_use" {
                        sawToolUse = true
                        let name = block["name"] as? String ?? ""
                        let input = block["input"] as? [String: Any] ?? [:]

                        if name == "TodoWrite", let todos = input["todos"] as? [[String: Any]] {
                            tasks = todos.enumerated().compactMap { idx, item in
                                let title = item["content"] as? String ?? item["title"] as? String ?? ""
                                guard !title.isEmpty else { return nil }
                                return TaskStep(
                                    id: "cc-\(idx)-\(title.hashValue)",
                                    title: title,
                                    status: TaskStepStatus(rawStatus: item["status"] as? String ?? "pending")
                                )
                            }
                        } else if name == "TaskCreate" {
                            let subject = (input["subject"] as? String) ?? (input["description"] as? String) ?? ""
                            if !subject.isEmpty {
                                let stepId = (block["id"] as? String) ?? "cc-task-\(tasks.count)"
                                let step = TaskStep(id: stepId, title: subject, status: .pending)
                                if !tasks.contains(where: { $0.id == stepId }) { tasks.append(step) }
                            }
                        } else if name == "TaskUpdate" {
                            let stRaw = input["status"] as? String
                            let subject = input["subject"] as? String
                            if let tid = input["taskId"] as? String, let idx = Int(tid), idx > 0, idx - 1 < tasks.count {
                                if let stRaw { tasks[idx - 1].status = TaskStepStatus(rawStatus: stRaw) }
                                if let subject, !subject.isEmpty { tasks[idx - 1].title = subject }
                            } else if let subject, let idx = tasks.firstIndex(where: { $0.title == subject }), let stRaw {
                                tasks[idx].status = TaskStepStatus(rawStatus: stRaw)
                            }
                        } else if name == "AskUserQuestion" {
                            let q = ((input["questions"] as? [[String: Any]])?.first?["question"] as? String)
                                ?? "Claude Code 正在等你回答问题"
                            pendingToolID = block["id"] as? String
                            eventID = pendingToolID ?? recordID
                            pendingToolWait = q
                            lastAction = "等待回答：\(q)"
                        } else if name == "ExitPlanMode" {
                            pendingToolID = block["id"] as? String
                            eventID = pendingToolID ?? recordID
                            pendingToolWait = "Claude Code 已完成方案规划，等待你确认执行"
                            lastAction = "等待你确认计划"
                        } else if !name.isEmpty {
                            lastAction = "调用 \(name)"
                        }
                    }
                }

                if !textParts.isEmpty {
                    let combined = textParts.joined(separator: "\n")
                    lastAssistantText = combined
                    if !sawToolUse {
                        let firstClean = cleanMarkdownSummary(combined)
                        if !firstClean.isEmpty { lastAction = firstClean }
                    }
                }

                if pendingToolWait == nil { eventID = recordID }
                if msgIsApiErr || textParts.first?.hasPrefix("API Error:") == true {
                    isApiError = true
                    pendingToolWait = nil
                    completed = false
                    turnOpen = false
                } else if sawToolUse {
                    isApiError = false
                    completed = false
                    turnOpen = (pendingToolWait == nil)
                } else if stopReason == "end_turn" || stopReason == "stop_sequence" {
                    isApiError = false
                    pendingToolWait = nil
                    completed = true
                    turnOpen = false
                }
            }
        }

        if lastPrompt.isEmpty && firstPrompt.isEmpty && customTitle.isEmpty && tasks.isEmpty &&
            pendingToolWait == nil && !isApiError && !completed && !turnOpen { return nil }

        let convId = file.deletingPathExtension().lastPathComponent
        let cleanProjName = (projectName == NSUserName()) ? "" : projectName
        let titlePrompt = firstPrompt.isEmpty ? lastPrompt : firstPrompt
        let title: String
        if !customTitle.isEmpty {
            title = customTitle
        } else if !titlePrompt.isEmpty {
            title = cleanProjName.isEmpty
                ? String(titlePrompt.prefix(36))
                : "\(cleanProjName) · \(String(titlePrompt.prefix(28)))"
        } else {
            title = cleanProjName.isEmpty ? "Claude Code" : "\(cleanProjName) · Claude Code"
        }

        let jumpApp = (desktopMeta != nil) ? "Claude" : "iTerm2"
        let session = AgentSession(
            id: "cc-local-\(convId)",
            title: title,
            source: .claudeCode,
            secondaryBadge: nil,
            promptPreview: lastPrompt.isEmpty ? "" : "你: \(lastPrompt)",
            currentAction: lastAction,
            pendingHumanPrompt: pendingToolWait,
            tasks: tasks,
            state: .idle,
            startedAt: modDate.addingTimeInterval(-120),
            updatedAt: modDate,
            jumpTargetApp: jumpApp,
            jumpWindowHint: projectName,
            inferredQuestion: completed ? AgentSession.trailingQuestion(lastAssistantText) : nil
        )
        return CachedFile(
            modDate: modDate,
            size: size,
            session: session,
            waitingPrompt: pendingToolWait,
            completedFlag: completed,
            errorFlag: isApiError,
            turnOpen: turnOpen,
            eventSeq: eventID ?? String(size)
        )
    }

    // MARK: - 2. Codex (~/.codex/sessions/*.jsonl[.zst] + state_5.sqlite & thread_history_1.sqlite)

    func scanCodexLocal(home: URL, now: Date, liveness: AgentLivenessSnapshot = .init()) -> [AgentSession] {
        let activeCutoff = AgentSession.activityCutoff(at: now)
        var byThreadId: [String: AgentSession] = [:]

        let index = scanCodexSQLite(home: home, now: now, activeCutoff: activeCutoff, liveness: liveness)

        // Path A: Scan live/compressed rollout files from today & yesterday
        let sessionsRoot = home.appendingPathComponent(".codex/sessions", isDirectory: true)
        if FileManager.default.fileExists(atPath: sessionsRoot.path) {
            let cal = Calendar(identifier: .gregorian)
            let candidateDates = [
                cal.date(byAdding: .day, value: 1, to: now) ?? now,
                now,
                cal.date(byAdding: .day, value: -1, to: now) ?? now
            ]

            for date in candidateDates {
                let comps = cal.dateComponents([.year, .month, .day], from: date)
                guard let y = comps.year, let m = comps.month, let d = comps.day else { continue }
                let dayDir = sessionsRoot
                    .appendingPathComponent(String(format: "%04d", y))
                    .appendingPathComponent(String(format: "%02d", m))
                    .appendingPathComponent(String(format: "%02d", d))

                guard let files = try? FileManager.default.contentsOfDirectory(
                    at: dayDir,
                    includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for file in files {
                    let name = file.lastPathComponent
                    guard name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst") else { continue }
                    guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                          let modDate = attrs[.modificationDate] as? Date,
                          let size = attrs[.size] as? UInt64 else { continue }

                    let fileThreadId = extractCodexThreadId(fromFilename: name)
                    let isLockedByFile = liveness.lockedCodexThreadIds.contains(fileThreadId)
                    guard modDate >= activeCutoff || (showInactiveSessions && isLockedByFile) else { continue }

                    let key = file.path
                    let parsed: CachedFile
                    if let cached = codexCache[key], cached.modDate == modDate && cached.size == size {
                        parsed = cached
                    } else if let fresh = parseCodexTranscript(file: file, modDate: modDate, size: size) {
                        codexCache[key] = fresh
                        parsed = fresh
                    } else {
                        continue
                    }

                    var live = parsed.session
                    let rawThreadId = live.id.hasPrefix("codex-") ? String(live.id.dropFirst(6)) : live.id
                    guard !index.archived.contains(rawThreadId) else { continue }
                    let dbMeta = index.metadata[rawThreadId]
                    let effectiveSource = dbMeta.flatMap { $0.source.isEmpty ? nil : $0.source } ?? parsed.sourceHint
                    let effectiveOriginator = dbMeta.flatMap { $0.originator.isEmpty ? nil : $0.originator } ?? parsed.originatorHint

                    // Only show Codex sessions whose owning client is actually open/live
                    guard isCodexThreadLive(
                        threadId: rawThreadId,
                        source: effectiveSource,
                        originator: effectiveOriginator,
                        updatedAt: modDate,
                        turnOpen: parsed.turnOpen || parsed.waitingPrompt != nil,
                        now: now,
                        liveness: liveness
                    ) else { continue }

                    live.jumpTargetApp = codexJumpApp(forSource: effectiveSource, originator: effectiveOriginator)
                    live.nativeSessionId = rawThreadId
                    if (live.jumpTargetApp == "Codex" || live.jumpTargetApp == "ChatGPT"), UUID(uuidString: rawThreadId) != nil {
                        live.deepLinkURL = "codex://threads/\(rawThreadId)"
                    } else if live.jumpTargetApp == "iTerm2" {
                        let folderHint = live.jumpWindowHint ?? ""
                        live.jumpTTY = liveness.codexTuiTTYByCwd[dbMeta?.cwd ?? ""] ??
                            liveness.codexTuiTTYByCwd[folderHint] ?? liveness.fallbackCodexTuiTTY
                    }

                    // Prefer Codex's official sidebar thread name from state_5.sqlite when available
                    if let officialName = dbMeta?.name, !officialName.isEmpty {
                        live.title = String(officialName.prefix(40))
                    }
                    let age = now.timeIntervalSince(modDate)
                    if parsed.aborted {
                        live.state = .idle
                        live.pendingHumanPrompt = nil
                    } else if let wp = parsed.waitingPrompt, age < 6 * 3600 {
                        live.state = .waitingApproval
                        live.pendingHumanPrompt = wp
                        live.currentAction = "等待你确认：\(wp)"
                        live.eventToken = "cx-wait-\(parsed.eventSeq)"
                    } else if parsed.turnOpen && age < 90 {
                        live.state = .running
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cx-run-\(parsed.eventSeq)"
                    } else if parsed.completedFlag {
                        live.state = .completed
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cx-done-\(parsed.eventSeq)"
                    } else if age < 40 {
                        live.state = .running
                        live.pendingHumanPrompt = nil
                        live.eventToken = "cx-run-\(parsed.eventSeq)"
                    } else {
                        live.state = .idle
                        live.pendingHumanPrompt = nil
                    }
                    if byThreadId[live.id].map({ $0.updatedAt > live.updatedAt }) != true {
                        byThreadId[live.id] = live
                    }
                }
            }
        }

        // Path B: Read modern Codex SQLite (~/.codex/state_5.sqlite + thread_history_1.sqlite)
        for s in index.sessions {
            if let existing = byThreadId[s.id] {
                // Metadata-only SQLite updates must not erase an explicit live request or plan.
                if s.updatedAt > existing.updatedAt, s.state != .idle,
                   !(existing.state == .waitingApproval && s.state == .running) {
                    var merged = s
                    merged.tasks = existing.tasks
                    if !existing.promptPreview.isEmpty { merged.promptPreview = existing.promptPreview }
                    byThreadId[s.id] = merged
                }
            } else {
                byThreadId[s.id] = s
            }
        }

        return AgentSession.visibleSessions(Array(byThreadId.values), inferQuestions: inferQuestions, now: now)
    }

    private static func isNativeID(_ raw: String) -> Bool {
        !raw.isEmpty && raw.utf8.count <= 256 && raw.allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
        }
    }

    private func isCodexThreadLive(
        threadId: String,
        source: String,
        originator: String,
        updatedAt: Date,
        turnOpen: Bool,
        now: Date,
        liveness: AgentLivenessSnapshot
    ) -> Bool {
        let src = source.lowercased()
        let orig = originator.lowercased()
        let age = now.timeIntervalSince(updatedAt)
        // Writer locks are stronger evidence than guessing the client from a version-dependent origin.
        if !liveness.inspectedSources.contains(.codex) || liveness.lockedCodexThreadIds.contains(threadId) ||
            (turnOpen && age < 90) || age < 15 { return true }

        // 1. One-shot `codex exec` (non-interactive CLI): only live while `codex exec` is actively running!
        if src == "exec" || orig.contains("codex_exec") || orig == "exec" {
            return liveness.hasRunningCodexExec && turnOpen
        }

        // 2. Interactive `codex` CLI TUI (note: newer Codex CLI connects to app-server with source="vscode" & originator="codex-tui")
        if orig.contains("codex-tui") || orig.contains("tui") || orig == "codex_cli_rs" || (src == "cli" && orig.isEmpty) {
            guard liveness.hasRunningCodexTUI else { return false }
            if !liveness.lockedCodexThreadIds.isEmpty { return false }
            if let start = liveness.earliestCodexTuiStart {
                return updatedAt >= start.addingTimeInterval(-15) || (turnOpen && age < 90)
            }
            return turnOpen
        }

        // 3. Codex Desktop app (`Codex.app`)
        if orig.contains("codex desktop") || orig.contains("desktop") || src.contains("desktop") || src.contains("app") {
            return liveness.isCodexDesktopRunning
        }

        // 4. ChatGPT app custom thread
        if src.contains("chatgpt") || orig.contains("chatgpt") {
            return liveness.isChatGPTRunning
        }

        // 5. VS Code / Cursor extension
        if src.contains("vscode") || src.contains("cursor") || orig.contains("vscode") || orig.contains("cursor") {
            if orig.isEmpty {
                return liveness.isVSCodeOrCursorRunning || liveness.isCodexDesktopRunning
            }
            return liveness.isVSCodeOrCursorRunning
        }

        // Unknown origins can be introduced by newer clients. Keep their recent activity.
        return age < 300 || liveness.hasRunningCodexTUI || liveness.isCodexDesktopRunning
    }

    private func parseCodexTranscript(file: URL, modDate: Date, size: UInt64) -> CachedFile? {
        let compressed = file.pathExtension == "zst"
        guard !compressed || Self.zstdPath != nil,
              let window = TranscriptWindow(file: file, zstd: compressed ? Self.zstdPath : nil) else { return nil }
        var threadId = extractCodexThreadId(fromFilename: file.lastPathComponent)
        var cwdName = "Codex"
        var sourceHint = "cli"
        var originatorHint = ""
        var firstPrompt = ""
        var lastPrompt = ""
        var lastAction = "Codex 会话"
        var lastAssistantText = ""
        var tasks: [TaskStep] = []
        var waitingPrompt: String?
        var completed = false
        var turnOpen = false

        var aborted = false
        var waitingCallID: String?
        var eventID: String?
        for line in window.header {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any] else { continue }
            if obj["type"] as? String == "event_msg", payload["type"] as? String == "user_message",
               let text = payload["message"] as? String, firstPrompt.isEmpty {
                firstPrompt = cleanOneLine(text)
            }
            guard obj["type"] as? String == "session_meta" else { continue }
            if let id = payload["id"] as? String, !id.isEmpty { threadId = id }
            if let cwd = payload["cwd"] as? String, !cwd.isEmpty {
                cwdName = URL(fileURLWithPath: cwd).lastPathComponent
            }
            if let src = payload["source"] as? String, !src.isEmpty {
                sourceHint = src
            }
            if let orig = payload["originator"] as? String, !orig.isEmpty {
                originatorHint = orig
            }
        }

        for line in window.recent.suffix(140) {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            let recordID = obj["timestamp"] as? String ?? String(line.hashValue)

            let topType = obj["type"] as? String ?? ""
            let payload = obj["payload"] as? [String: Any] ?? [:]

            if topType == "event_msg" {
                let evType = payload["type"] as? String ?? ""
                switch evType {
                case "user_message":
                    aborted = false
                    lastAssistantText = ""
                    waitingPrompt = nil
                    completed = false
                    turnOpen = true
                    if let msg = payload["message"] as? String {
                        let clean = cleanOneLine(msg)
                        if !clean.isEmpty {
                            if firstPrompt.isEmpty { firstPrompt = clean }
                            lastPrompt = clean
                        }
                    }
                case "task_started", "turn_started":
                    aborted = false
                    lastAssistantText = ""
                    waitingPrompt = nil
                    turnOpen = true
                    completed = false
                case "task_complete", "turn_complete":
                    aborted = false
                    eventID = payload["turn_id"] as? String ?? recordID
                    waitingPrompt = nil
                    completed = true
                    turnOpen = false
                    if let lastMsg = payload["last_agent_message"] as? String {
                        lastAssistantText = lastMsg
                        let summary = cleanMarkdownSummary(lastMsg)
                        if !summary.isEmpty { lastAction = summary }
                    } else if lastAction == "Codex 会话" {
                        lastAction = "本轮任务已完成"
                    }
                case "turn_aborted":
                    aborted = true
                    completed = false
                    lastAction = "本轮已中断"
                    waitingPrompt = nil
                    turnOpen = false
                case "exec_approval_request", "apply_patch_approval_request":
                    let cmd = (payload["command"] as? [String])?.joined(separator: " ")
                        ?? (payload["reason"] as? String)
                        ?? "Codex 请求执行审批"
                    waitingCallID = payload["call_id"] as? String
                    eventID = waitingCallID ?? recordID
                    waitingPrompt = cmd
                    lastAction = "待审批：\(cmd)"
                case "request_user_input":
                    let q = (payload["question"] as? String) ?? "Codex 正在等待你的输入"
                    waitingCallID = payload["call_id"] as? String
                    eventID = waitingCallID ?? recordID
                    waitingPrompt = q
                    lastAction = "待输入：\(q)"
                default:
                    break
                }
            } else if topType == "response_item" {
                let itemType = payload["type"] as? String ?? ""
                if itemType == "function_call" || itemType == "custom_tool_call" {
                    let name = payload["name"] as? String ?? ""
                    aborted = false
                    completed = false
                    turnOpen = true
                    if name == "update_plan", let argsStr = payload["arguments"] as? String,
                       let argData = argsStr.data(using: .utf8),
                       let argObj = try? JSONSerialization.jsonObject(with: argData) as? [String: Any],
                       let plan = argObj["plan"] as? [[String: Any]] {
                        tasks = plan.enumerated().compactMap { idx, item in
                            guard let step = item["step"] as? String else { return nil }
                            return TaskStep(
                                id: "codex-step-\(idx)",
                                title: step,
                                status: TaskStepStatus(rawStatus: item["status"] as? String ?? "pending")
                            )
                        }
                    } else if name == "request_user_input" {
                        waitingCallID = payload["call_id"] as? String
                        eventID = waitingCallID ?? recordID
                        waitingPrompt = "Codex 正在等待你的选择或输入"
                        if let args = payload["arguments"] as? String,
                           let input = try? JSONSerialization.jsonObject(with: Data(args.utf8)) as? [String: Any],
                           let questions = input["questions"] as? [[String: Any]],
                           let first = questions.first?["question"] as? String, !first.isEmpty {
                            waitingPrompt = first
                        }
                    } else if !name.isEmpty {
                        lastAction = "调用 \(name)"
                    }
                } else if itemType == "function_call_output" || itemType == "custom_tool_call_output" {
                    if waitingCallID == nil || waitingCallID == (payload["call_id"] as? String) {
                        waitingPrompt = nil
                    }
                } else if (payload["role"] as? String) == "assistant",
                          let contentArr = payload["content"] as? [[String: Any]] {
                    let texts = contentArr.compactMap { $0["text"] as? String }
                    if !texts.isEmpty {
                        let joined = texts.joined(separator: "\n")
                        lastAssistantText = joined
                        let summary = cleanMarkdownSummary(joined)
                        if !summary.isEmpty { lastAction = summary }
                    }
                } else if (payload["role"] as? String) == "user",
                          let contentArr = payload["content"] as? [[String: Any]],
                          let text = contentArr.first(where: { ($0["type"] as? String) == "input_text" })?["text"] as? String {
                    let clean = cleanOneLine(text)
                    if !clean.isEmpty && !clean.hasPrefix("#") && !clean.hasPrefix("<") {
                        if firstPrompt.isEmpty { firstPrompt = clean }
                        lastPrompt = clean
                    }
                }
            }
        }

        if lastPrompt.isEmpty && firstPrompt.isEmpty && tasks.isEmpty && waitingPrompt == nil &&
            !completed && !turnOpen && !aborted { return nil }

        let cleanCwd = (cwdName == NSUserName()) ? "" : cwdName
        let titlePrompt = firstPrompt.isEmpty ? lastPrompt : firstPrompt
        let title: String
        if titlePrompt.isEmpty {
            title = cleanCwd.isEmpty ? "Codex" : "\(cleanCwd) · Codex"
        } else {
            title = cleanCwd.isEmpty ? String(titlePrompt.prefix(36)) : "\(cleanCwd) · \(String(titlePrompt.prefix(28)))"
        }
        let session = AgentSession(
            id: "codex-\(threadId)",
            title: title,
            source: .codex,
            secondaryBadge: nil,
            promptPreview: lastPrompt.isEmpty ? "" : "你: \(lastPrompt)",
            currentAction: lastAction,
            pendingHumanPrompt: waitingPrompt,
            tasks: tasks,
            state: .idle,
            startedAt: modDate.addingTimeInterval(-90),
            updatedAt: modDate,
            jumpTargetApp: codexJumpApp(forSource: sourceHint, originator: originatorHint),
            jumpWindowHint: cwdName,
            inferredQuestion: completed ? AgentSession.trailingQuestion(lastAssistantText) : nil
        )
        return CachedFile(
            modDate: modDate,
            size: size,
            session: session,
            waitingPrompt: waitingPrompt,
            completedFlag: completed,
            aborted: aborted,
            turnOpen: turnOpen,
            eventSeq: eventID ?? String(size),
            sourceHint: sourceHint,
            originatorHint: originatorHint
        )
    }

    private struct CodexIndex {
        var metadata: [String: (name: String, source: String, originator: String, cwd: String)] = [:]
        var archived: Set<String> = []
        var sessions: [AgentSession] = []
    }

    private func scanCodexSQLite(home: URL, now: Date, activeCutoff: Date, liveness: AgentLivenessSnapshot) -> CodexIndex {
        var index = CodexIndex()
        let statePath = home.appendingPathComponent(".codex/state_5.sqlite").path
        guard let stateDB = SessionLivenessService.openSQLiteReadOnly(path: statePath) else { return index }
        defer { sqlite3_close(stateDB) }

        // Some versions store the sidebar title in title alone. Only choose fixed SQL fragments.
        let hasName = sqlite3_table_column_metadata(stateDB, nil, "threads", "name", nil, nil, nil, nil, nil) == SQLITE_OK
        let nameColumn = hasName ? "NULLIF(TRIM(name), '')" : "NULL"
        let hasOrigin = sqlite3_table_column_metadata(stateDB, nil, "threads", "originator", nil, nil, nil, nil, nil) == SQLITE_OK
        let originColumn = hasOrigin ? "COALESCE(originator, '')" : "''"
        let hasArchivedAt = sqlite3_table_column_metadata(stateDB, nil, "threads", "archived_at", nil, nil, nil, nil, nil) == SQLITE_OK
        let archivedFilter = hasArchivedAt ? "OR archived_at >= ?1" : ""
        let sql = """
        SELECT id,
               COALESCE(\(nameColumn), NULLIF(TRIM(title), ''), ''),
               COALESCE(first_user_message, ''),
               COALESCE(cwd, ''),
               updated_at,
               COALESCE(source, 'cli'),
               COALESCE(created_at, updated_at),
               COALESCE(archived, 0),
               \(originColumn)
        FROM threads
        WHERE updated_at >= ?1 \(archivedFilter)
        ORDER BY updated_at DESC
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(stateDB, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return index }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(activeCutoff.timeIntervalSince1970))

        func timestamp(_ value: Int64) -> Date {
            let seconds = value > 100_000_000_000 ? Double(value) / 1000 : Double(value)
            return Date(timeIntervalSince1970: seconds)
        }

        struct ThreadRow {
            let id: String
            let title: String
            let firstMsg: String
            let cwd: String
            let updatedAt: Date
            let createdAt: Date
            let source: String
            let originator: String
        }

        var rows: [ThreadRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqliteString(stmt, 0)
            guard !id.isEmpty else { continue }
            let upd = timestamp(sqlite3_column_int64(stmt, 4))
            if sqlite3_column_int(stmt, 7) != 0 {
                index.archived.insert(id)
                continue
            }
            guard upd >= activeCutoff, upd <= now.addingTimeInterval(5) else { continue }
            let title = cleanOneLine(sqliteString(stmt, 1))
            let cwd = sqliteString(stmt, 3)
            let src = sqliteString(stmt, 5)
            let orig = sqliteString(stmt, 8)
            index.metadata[id] = (title, src, orig, cwd)
            guard rows.count < 12 || liveness.lockedCodexThreadIds.contains(id) else { continue }
            let firstMsg = sqliteString(stmt, 2)
            let created = sqlite3_column_int64(stmt, 6)
            let crt = created > 0 ? min(timestamp(created), upd) : upd
            rows.append(ThreadRow(id: id, title: title, firstMsg: firstMsg, cwd: cwd, updatedAt: upd, createdAt: crt, source: src, originator: orig))
        }

        guard !rows.isEmpty else { return index }

        // Enrich latest turn status & last reply from thread_history_1.sqlite if present (WAL-safe)
        let historyPath = home.appendingPathComponent(".codex/thread_history_1.sqlite").path
        let histDB = SessionLivenessService.openSQLiteReadOnly(path: historyPath, busyTimeoutMs: 150)
        defer { if let histDB { sqlite3_close(histDB) } }

        for r in rows {
            let cwdName = r.cwd.isEmpty ? "Codex" : URL(fileURLWithPath: r.cwd).lastPathComponent
            let cleanTitle = cleanOneLine(r.title.isEmpty ? r.firstMsg : r.title)
            let displayTitle = cleanTitle.isEmpty ? "\(cwdName) · Codex" : String(cleanTitle.prefix(34))
            var promptPreview = cleanOneLine(r.firstMsg)
            var currentAction = "Codex 会话"
            var state: SessionActivityState = .idle
            var eventToken = "cx-sql-\(Int(r.updatedAt.timeIntervalSince1970))"
            var inferredQuestion: String?
            var latestUpdated = r.updatedAt
            var turnOpen = false

            if let histDB {
                var turnStmt: OpaquePointer?
                let tSql = """
                SELECT turn_id, COALESCE(status, ''), COALESCE(completed_at, started_at, 0), rollout_ordinal
                FROM thread_turns
                WHERE thread_id = ?
                ORDER BY rollout_ordinal DESC
                LIMIT 1
                """
                if sqlite3_prepare_v2(histDB, tSql, -1, &turnStmt, nil) == SQLITE_OK, let turnStmt {
                    sqlite3_bind_text(turnStmt, 1, r.id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                    if sqlite3_step(turnStmt) == SQLITE_ROW {
                        let turnId = sqliteString(turnStmt, 0)
                        let status = sqliteString(turnStmt, 1)
                        let turnTs = sqlite3_column_int64(turnStmt, 2)
                        let ord = sqlite3_column_int64(turnStmt, 3)
                        if turnTs > 0, timestamp(turnTs) <= now.addingTimeInterval(5) {
                            latestUpdated = max(latestUpdated, timestamp(turnTs))
                        }

                        var lastAgentText = ""
                        var itemStmt: OpaquePointer?
                        let iSql = """
                        SELECT item_type, COALESCE(item_json, '')
                        FROM thread_items
                        WHERE thread_id = ? AND turn_id = ?
                        ORDER BY rollout_ordinal DESC
                        LIMIT 8
                        """
                        if sqlite3_prepare_v2(histDB, iSql, -1, &itemStmt, nil) == SQLITE_OK, let itemStmt {
                            sqlite3_bind_text(itemStmt, 1, r.id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                            sqlite3_bind_text(itemStmt, 2, turnId, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                            while sqlite3_step(itemStmt) == SQLITE_ROW {
                                let itype = sqliteString(itemStmt, 0)
                                let rawJson = sqliteString(itemStmt, 1)
                                guard let jData = rawJson.data(using: .utf8),
                                      let jObj = try? JSONSerialization.jsonObject(with: jData) as? [String: Any] else { continue }

                                if itype == "agentMessage", lastAgentText.isEmpty, let txt = jObj["text"] as? String {
                                    lastAgentText = txt
                                    let summary = cleanMarkdownSummary(txt)
                                    if !summary.isEmpty && currentAction == "Codex 会话" {
                                        currentAction = summary
                                    }
                                } else if itype == "commandExecution", currentAction == "Codex 会话", let cmd = jObj["command"] as? String {
                                    currentAction = "执行 \(String(cleanOneLine(cmd).prefix(52)))"
                                } else if itype == "userMessage", promptPreview.isEmpty,
                                          let cArr = jObj["content"] as? [[String: Any]],
                                          let txt = cArr.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String {
                                    promptPreview = cleanOneLine(txt)
                                }
                            }
                            sqlite3_finalize(itemStmt)
                        }

                        let age = now.timeIntervalSince(latestUpdated)
                        switch status {
                        case "inProgress":
                            turnOpen = true
                            state = age < 300 ? .running : .idle
                            eventToken = "cx-sql-run-\(ord)"
                        case "completed":
                            inferredQuestion = AgentSession.trailingQuestion(lastAgentText)
                            state = .completed
                            eventToken = "cx-sql-done-\(ord)"
                        case "failed":
                            state = .error
                            eventToken = "cx-sql-err-\(ord)"
                        default:
                            state = .idle
                        }
                    }
                    sqlite3_finalize(turnStmt)
                }
            }

            guard isCodexThreadLive(
                threadId: r.id,
                source: r.source,
                originator: r.originator,
                updatedAt: latestUpdated,
                turnOpen: turnOpen,
                now: now,
                liveness: liveness
            ) else { continue }

            let jumpApp = codexJumpApp(forSource: r.source, originator: r.originator)
            let codexDeepLink = (jumpApp == "Codex" || jumpApp == "ChatGPT") && UUID(uuidString: r.id) != nil ? "codex://threads/\(r.id)" : nil
            let codexTTY = (jumpApp == "iTerm2")
                ? (liveness.codexTuiTTYByCwd[r.cwd] ?? liveness.codexTuiTTYByCwd[cwdName] ?? liveness.fallbackCodexTuiTTY)
                : nil

            index.sessions.append(
                AgentSession(
                    id: "codex-\(r.id)",
                    title: displayTitle,
                    source: .codex,
                    secondaryBadge: nil,
                    promptPreview: promptPreview.isEmpty ? "" : "你: \(promptPreview)",
                    currentAction: currentAction,
                    pendingHumanPrompt: nil,
                    tasks: [],
                    state: state,
                    startedAt: r.createdAt,
                    updatedAt: latestUpdated,
                    jumpTargetApp: jumpApp,
                    jumpWindowHint: cwdName,
                    eventToken: eventToken,
                    deepLinkURL: codexDeepLink,
                    jumpTTY: codexTTY,
                    nativeSessionId: r.id,
                    inferredQuestion: inferredQuestion
                )
            )
        }
        return index
    }

    private func codexJumpApp(forSource source: String, originator: String = "") -> String {
        let orig = originator.lowercased()
        if orig.contains("codex-tui") || orig.contains("tui") || orig == "codex_cli_rs" || orig.contains("exec") {
            return "iTerm2"
        }
        if orig.contains("chatgpt") { return "ChatGPT" }
        if orig.contains("desktop") {
            return FileManager.default.fileExists(atPath: "/Applications/Codex.app") ? "Codex" : "ChatGPT"
        }
        if orig.contains("cursor") {
            return "Cursor"
        }
        if orig.contains("vscode") {
            return "Visual Studio Code"
        }
        let lower = source.lowercased()
        if lower.contains("cursor") { return "Cursor" }
        if lower.contains("vscode") {
            return "Visual Studio Code"
        }
        if lower.contains("desktop") || lower.contains("app") {
            if FileManager.default.fileExists(atPath: "/Applications/Codex.app") {
                return "Codex"
            }
            return "ChatGPT"
        }
        if lower.contains("chatgpt") {
            return "ChatGPT"
        }
        return "iTerm2"
    }

    private func extractCodexThreadId(fromFilename name: String) -> String {
        let stripped = name
            .replacingOccurrences(of: ".jsonl.zst", with: "")
            .replacingOccurrences(of: ".jsonl", with: "")
        // rollout-2026-10-14T16-26-34-<uuid> -> grab UUID tail if present
        if stripped.count > 36 {
            let tail = String(stripped.suffix(36))
            if tail.filter({ $0 == "-" }).count == 4 {
                return tail
            }
        }
        return stripped
    }

    // MARK: - 3. DeepSeek Harness (~/.dsh v0.2.x Desktop & CLI + Legacy ~/.deepseek)

    private func loadDshArchivedSessionIds(home: URL) -> Set<String> {
        let wsFile = home.appendingPathComponent(".dsh/storages/workspace.json")
        guard let data = try? Data(contentsOf: wsFile),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let global = obj["global"] as? [String: Any],
              let archived = global["archivedSessionIds"] as? [String] else {
            return []
        }
        return Set(archived)
    }

    func scanDeepSeekHarness(home: URL, now: Date, liveness: AgentLivenessSnapshot = .init()) -> [AgentSession] {
        let activeCutoff = AgentSession.activityCutoff(at: now)
        let archivedSessionIds = loadDshArchivedSessionIds(home: home)
        var bySessionId: [String: AgentSession] = [:]
        var seenV4SessionIds: Set<String> = []

        // Primary Path A: DeepSeek Harness 0.2.x (~/.dsh/sessions/*/*/session.v4.jsonl.zstd + kernel session.lock)
        scanDshV4Sessions(
            home: home,
            now: now,
            activeCutoff: activeCutoff,
            archivedIds: archivedSessionIds,
            liveness: liveness,
            seenV4SessionIds: &seenV4SessionIds,
            into: &bySessionId
        )

        // Primary Path B: Brand-new unmaterialized projcache sessions (only while DeepSeek app/CLI is running)
        if !liveness.inspectedSources.contains(.deepseekHarness) || liveness.isDeepSeekDesktopRunning || liveness.hasRunningDeepSeekCLI {
            scanDshProjCacheOnly(
                home: home,
                now: now,
                activeCutoff: activeCutoff,
                archivedIds: archivedSessionIds,
                seenV4SessionIds: seenV4SessionIds,
                into: &bySessionId
            )

            // Legacy Path C: Older ~/.deepseek/sessions/*.json & tasks/queue.json
            scanLegacyDeepSeek(home: home, now: now, activeCutoff: activeCutoff, into: &bySessionId)
        }

        return AgentSession.visibleSessions(Array(bySessionId.values), inferQuestions: inferQuestions, now: now)
    }

    private func scanDshV4Sessions(
        home: URL,
        now: Date,
        activeCutoff: Date,
        archivedIds: Set<String>,
        liveness: AgentLivenessSnapshot,
        seenV4SessionIds: inout Set<String>,
        into results: inout [String: AgentSession]
    ) {
        let sessionsRoot = home.appendingPathComponent(".dsh/sessions", isDirectory: true)
        guard let workspaceDirs = try? FileManager.default.contentsOfDirectory(
            at: sessionsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let projCacheDir = home.appendingPathComponent(".dsh/storages/session_projcache/sessions", isDirectory: true)

        for wsDir in workspaceDirs {
            guard let sessionDirs = try? FileManager.default.contentsOfDirectory(
                at: wsDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for sDir in sessionDirs {
                let v4File = sDir.appendingPathComponent("session.v4.jsonl.zstd")
                guard let attrs = try? FileManager.default.attributesOfItem(atPath: v4File.path),
                      let modDate = attrs[.modificationDate] as? Date,
                      let size = attrs[.size] as? UInt64 else { continue }

                let sessionId = sDir.lastPathComponent
                seenV4SessionIds.insert(sessionId)

                if archivedIds.contains(sessionId) { continue }

                // DeepSeek Harness holds an active POSIX flock(2) on `session.lock` for every open/live session
                // (Desktop, CLI, and active Web tabs) and releases it immediately on close/teardown/app quit.
                let lockFile = sDir.appendingPathComponent("session.lock")
                let lock = SessionLivenessService.isFileLockedByOtherProcess(path: lockFile.path)
                if lock == false { continue }
                if lock == nil, liveness.inspectedSources.contains(.deepseekHarness) {
                    guard now.timeIntervalSince(modDate) < 300,
                          liveness.isDeepSeekDesktopRunning || liveness.hasRunningDeepSeekCLI ||
                          now.timeIntervalSince(modDate) < 90 else { continue }
                }
                // A writer lock proves the session is open, not that it has recent messages.
                let includeInactive = showInactiveSessions && lock == true

                let cacheFile = projCacheDir.appendingPathComponent("\(sessionId).json")
                let cacheMod = (try? FileManager.default.attributesOfItem(atPath: cacheFile.path)[.modificationDate] as? Date) ?? .distantPast
                // Cache key combines both files so we re-parse on any update,
                // while actual session updatedAt uses v4 modDate / true lastMessageTime (never startup projcache touch!).
                let cacheKeyMod = max(modDate, cacheMod)
                guard cacheKeyMod >= activeCutoff || includeInactive else { continue }
                let combinedSize = size &+ ((try? FileManager.default.attributesOfItem(atPath: cacheFile.path)[.size] as? UInt64) ?? 0)
                let key = v4File.path

                let parsed: CachedFile
                if let cached = deepseekCache[key], cached.modDate == cacheKeyMod && cached.size == combinedSize {
                    parsed = cached
                } else if let fresh = parseDshV4Session(
                    sessionId: sessionId,
                    v4File: v4File,
                    v4ModDate: modDate,
                    projCacheFile: cacheFile,
                    cacheKeyMod: cacheKeyMod,
                    combinedSize: combinedSize
                ) {
                    deepseekCache[key] = fresh
                    parsed = fresh
                } else {
                    continue
                }

                var live = parsed.session
                live.nativeSessionId = sessionId
                live.jumpWindowHint = live.title
                if liveness.hasRunningDeepSeekCLI && !liveness.isDeepSeekDesktopRunning {
                    live.jumpTargetApp = "iTerm2"
                }
                if live.jumpTargetApp == "iTerm2" {
                    live.jumpTTY = liveness.deepSeekCliTTY
                }
                guard live.updatedAt >= activeCutoff || includeInactive else { continue }
                let age = now.timeIntervalSince(live.updatedAt)
                if let wp = parsed.waitingPrompt, age < 6 * 3600 {
                    live.state = .waitingApproval
                    live.pendingHumanPrompt = wp
                    live.currentAction = "等待你确认：\(wp)"
                    live.eventToken = "dsh-wait-\(parsed.eventSeq)"
                } else if parsed.turnOpen && age < 180 {
                    live.state = .running
                    live.pendingHumanPrompt = nil
                    live.eventToken = "dsh-run-\(parsed.eventSeq)"
                } else if parsed.completedFlag {
                    live.state = .completed
                    live.pendingHumanPrompt = nil
                    live.eventToken = "dsh-done-\(parsed.eventSeq)"
                } else if age < 35 {
                    live.state = .running
                    live.pendingHumanPrompt = nil
                    live.eventToken = "dsh-run-\(parsed.eventSeq)"
                } else {
                    live.state = .idle
                    live.pendingHumanPrompt = nil
                }
                results[live.id] = live
            }
        }
    }

    private func parseDshV4Session(
        sessionId: String,
        v4File: URL,
        v4ModDate: Date?,
        projCacheFile: URL,
        cacheKeyMod: Date,
        combinedSize: UInt64
    ) -> CachedFile? {
        var title = ""
        var cwd = ""
        var createdAt = v4ModDate ?? cacheKeyMod
        var trueUpdatedAt: Date? = v4ModDate
        var lastPrompt = ""
        var lastAction = "DeepSeek Harness 会话"
        var lastResponse = ""
        var waitingPrompt: String?
        var waitingToolID: String?
        var questionSeq: Int?
        var tasks: [TaskStep] = []
        var turnOpen = false
        var completed = false
        var lastSeq = 0

        func cacheDate(_ milliseconds: Double) -> Date? {
            guard milliseconds > 0, milliseconds <= (cacheKeyMod.timeIntervalSince1970 + 60) * 1000 else { return nil }
            return Date(timeIntervalSince1970: milliseconds / 1000)
        }

        // 1. Read fast projcache metadata (title, active userQuestions, pending actionCards, todos, cwd)
        if let pData = try? Data(contentsOf: projCacheFile),
           let pObj = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
           let record = pObj["record"] as? [String: Any] {
            if let identity = record["identity"] as? [String: Any] {
                if let c = identity["cwd"] as? String { cwd = c }
                if let ms = identity["createdAt"] as? Double, let date = cacheDate(ms) {
                    createdAt = date
                }
            }
            if let rows = record["rows"] as? [String: Any] {
                // True activity timestamps from inside projcache (immune to app-startup file touch!)
                if let lmt = ((rows["timeContext"] as? [String: Any])?["val"] as? [String: Any])?["lastMessageTime"] as? Double,
                   let d = cacheDate(lmt) {
                    trueUpdatedAt = trueUpdatedAt.map { max($0, d) } ?? d
                }
                if let lpa = ((rows["sessionListMetadata"] as? [String: Any])?["val"] as? [String: Any])?["lastPromptAt"] as? Double,
                   let d = cacheDate(lpa) {
                    trueUpdatedAt = trueUpdatedAt.map { max($0, d) } ?? d
                }
                if let tVal = (rows["title"] as? [String: Any])?["val"] as? String, !tVal.isEmpty {
                    title = tVal
                }
                if let wdVal = (rows["workingDirectory"] as? [String: Any])?["val"] as? String, !wdVal.isEmpty {
                    cwd = wdVal
                }
                if let tbRow = rows["turnBoundary"] as? [String: Any] {
                    lastSeq = max(lastSeq, tbRow["seq"] as? Int ?? 0)
                    if let tbVal = tbRow["val"] as? [String: Any] {
                        let openSeq = tbVal["openTurnStartSeq"]
                        turnOpen = (openSeq != nil && !(openSeq is NSNull))
                        completed = !turnOpen && ((tbVal["lastTurn"] as? Int ?? 0) > 0)
                    }
                }
                if let outlineVal = (rows["turnOutline"] as? [String: Any])?["val"] as? [String: Any],
                   let turns = outlineVal["turns"] as? [[String: Any]],
                   let lastTurn = turns.last {
                    if let p = lastTurn["prompt"] as? String { lastPrompt = cleanOneLine(p) }
                    if let r = lastTurn["response"] as? String {
                        lastResponse = r
                        let summary = cleanMarkdownSummary(r)
                        if !summary.isEmpty { lastAction = summary }
                    }
                }
                // Active human questions
                if let uqVal = (rows["userQuestions"] as? [String: Any])?["val"] as? [String: Any],
                   let qs = uqVal["questions"] as? [String: Any],
                   let active = qs["active"] as? [[String: Any]],
                   let firstQ = active.first {
                    let qText = (firstQ["question"] as? String)
                        ?? (firstQ["prompt"] as? String)
                        ?? (firstQ["title"] as? String)
                        ?? "DeepSeek Harness 正在等待你回答问题"
                    waitingPrompt = cleanOneLine(qText)
                }
                // Pending action / approval cards
                if waitingPrompt == nil,
                   let acVal = (rows["actionCards"] as? [String: Any])?["val"] as? [String: Any],
                   let pending = acVal["pendingStatus"] as? [String: Any],
                   !pending.isEmpty {
                    waitingPrompt = "DeepSeek Harness 有待你确认的操作卡片"
                }
                // Todos checklist
                if let todosVal = (rows["todos"] as? [String: Any])?["val"] {
                    tasks = parseDshTodos(todosVal)
                }
            }
        }

        // 2. Overlay LIVE streaming events from session.v4.jsonl.zstd (tracks in-flight turns immediately!)
        if v4ModDate != nil, let zstd = Self.zstdPath, let window = TranscriptWindow(file: v4File, zstd: zstd) {
            for line in window.recent {
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }

                let evType = obj["type"] as? String ?? ""
                let seq = obj["seq"] as? Int ?? 0
                if seq > lastSeq { lastSeq = seq }
                let data = obj["data"] as? [String: Any] ?? [:]

                switch evType {
                case "session/title":
                    if let t = data["title"] as? String, !t.isEmpty { title = t }

                case "turn/start":
                    lastResponse = ""
                    turnOpen = true
                    completed = false
                    waitingPrompt = nil
                    lastAction = "深度求索中..."

                case "turn/end":
                    turnOpen = false
                    completed = true

                case "user/message":
                    // Ignore internal <system-reminder> injections
                    let srcKind = (data["source"] as? [String: Any])?["kind"] as? String ?? ""
                    if srcKind == "user" || srcKind.isEmpty {
                        if let blocks = data["content"] as? [[String: Any]] {
                            let texts = blocks.compactMap { $0["text"] as? String }
                                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<system-reminder>") }
                            if let first = texts.first {
                                let clean = cleanOneLine(first)
                                if !clean.isEmpty {
                                    lastPrompt = clean
                                    waitingPrompt = nil
                                }
                            }
                        }
                    }

                case "tool/call":
                    let toolName = data["name"] as? String ?? "tool"
                    let desc = extractDshToolDescription(name: toolName, arguments: data["arguments"] as? String)
                    lastAction = desc.isEmpty ? "调用 \(toolName)" : "\(toolName) · \(desc)"
                    let lowerName = toolName.lowercased()
                    if lowerName.contains("ask_user") || lowerName.contains("ask_question") || lowerName.contains("request_user") {
                        waitingToolID = data["id"] as? String ?? data["call_id"] as? String
                        questionSeq = seq
                        waitingPrompt = desc.isEmpty ? "DeepSeek Harness 正在等待你的回复" : desc
                    }

                case "tool/result":
                    let resultID = data["call_id"] as? String ?? data["id"] as? String
                    if waitingToolID == nil || resultID == nil || waitingToolID == resultID {
                        waitingPrompt = nil
                        waitingToolID = nil
                        questionSeq = nil
                    }

                case "assistant/message":
                    if let msg = data["message"] as? [String: Any],
                       let blocks = msg["content"] as? [[String: Any]] {
                        let visible = blocks.compactMap { b -> String? in
                            guard (b["type"] as? String) == "text" else { return nil }
                            return b["text"] as? String
                        }
                        if !visible.isEmpty {
                            let joined = visible.joined(separator: "\n")
                            lastResponse = joined
                            let summary = cleanMarkdownSummary(joined)
                            if !summary.isEmpty { lastAction = summary }
                        } else if turnOpen && lastAction == "DeepSeek Harness 会话" {
                            lastAction = "深度思考中..."
                        }
                    }

                default:
                    break
                }
            }
        }

        let workspaceName = cwd.isEmpty ? "DeepSeek" : URL(fileURLWithPath: cwd).lastPathComponent
        let displayTitle: String
        if !title.isEmpty {
            displayTitle = title
        } else if !lastPrompt.isEmpty {
            displayTitle = String(lastPrompt.prefix(34))
        } else {
            displayTitle = "DeepSeek · \(workspaceName)"
        }

        let jumpApp = FileManager.default.fileExists(atPath: "/Applications/DeepSeek Harness.app")
            ? "DeepSeek Harness"
            : "iTerm2"

        // A project cache touched on startup is not evidence of recent activity.
        guard let finalUpdatedAt = trueUpdatedAt else { return nil }

        let session = AgentSession(
            id: "dsh-\(sessionId)",
            title: displayTitle,
            source: .deepseekHarness,
            secondaryBadge: nil,
            promptPreview: lastPrompt.isEmpty ? "" : "你: \(lastPrompt)",
            currentAction: lastAction,
            pendingHumanPrompt: waitingPrompt,
            tasks: tasks,
            state: .idle,
            startedAt: createdAt,
            updatedAt: finalUpdatedAt,
            jumpTargetApp: jumpApp,
            jumpWindowHint: workspaceName,
            inferredQuestion: completed ? AgentSession.trailingQuestion(lastResponse) : nil
        )

        return CachedFile(
            modDate: cacheKeyMod,
            size: combinedSize,
            session: session,
            waitingPrompt: waitingPrompt,
            completedFlag: completed,
            turnOpen: turnOpen,
            eventSeq: String(waitingPrompt != nil ? questionSeq ?? lastSeq : lastSeq)
        )
    }

    private func scanDshProjCacheOnly(
        home: URL,
        now: Date,
        activeCutoff: Date,
        archivedIds: Set<String>,
        seenV4SessionIds: Set<String>,
        into results: inout [String: AgentSession]
    ) {
        let projCacheDir = home.appendingPathComponent(".dsh/storages/session_projcache/sessions", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: projCacheDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        for file in files where file.pathExtension == "json" {
            let sessionId = file.deletingPathExtension().lastPathComponent
            // Never resurrect a session that already has a v4 file (closed/unlocked) or is archived
            if seenV4SessionIds.contains(sessionId) || archivedIds.contains(sessionId) || results["dsh-\(sessionId)"] != nil {
                continue
            }

            guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                  let modDate = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? UInt64,
                  modDate >= activeCutoff else { continue }

            let key = "proj-\(file.path)"
            let parsed: CachedFile
            if let cached = deepseekCache[key], cached.modDate == modDate && cached.size == size {
                parsed = cached
            } else if let fresh = parseDshV4Session(
                sessionId: sessionId,
                v4File: URL(fileURLWithPath: "/nonexistent"),
                v4ModDate: nil,
                projCacheFile: file,
                cacheKeyMod: modDate,
                combinedSize: size
            ) {
                deepseekCache[key] = fresh
                parsed = fresh
            } else {
                continue
            }

            var live = parsed.session
            live.pendingHumanPrompt = nil
            // Strictly require real message timestamp within 24h (ignores app-startup cache touch on old threads!)
            guard live.updatedAt >= activeCutoff else { continue }
            let age = now.timeIntervalSince(live.updatedAt)
            guard (parsed.turnOpen && age < 180) || age < 120 else { continue }
            if let wp = parsed.waitingPrompt, age < 6 * 3600 {
                live.state = .waitingApproval
                live.pendingHumanPrompt = wp
                live.eventToken = "dsh-wait-\(parsed.eventSeq)"
            } else if parsed.turnOpen && age < 180 {
                live.state = .running
                live.eventToken = "dsh-run-\(parsed.eventSeq)"
            } else if parsed.completedFlag {
                live.state = .completed
                live.eventToken = "dsh-done-\(parsed.eventSeq)"
            } else {
                live.state = .idle
            }
            results[live.id] = live
        }
    }

    private func scanLegacyDeepSeek(
        home: URL,
        now: Date,
        activeCutoff: Date,
        into results: inout [String: AgentSession]
    ) {
        let sessionsDir = home.appendingPathComponent(".deepseek/sessions", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(
            at: sessionsDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            for file in files where file.pathExtension == "json" {
                guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                      let modDate = attrs[.modificationDate] as? Date,
                      let size = attrs[.size] as? UInt64,
                      modDate >= activeCutoff else { continue }

                let key = file.path
                let parsed: CachedFile
                if let cached = deepseekCache[key], cached.modDate == modDate && cached.size == size {
                    parsed = cached
                } else if let fresh = parseLegacyDeepSeekSession(file: file, modDate: modDate, size: size) {
                    deepseekCache[key] = fresh
                    parsed = fresh
                } else {
                    continue
                }

                var live = parsed.session
                live.pendingHumanPrompt = nil
                let age = now.timeIntervalSince(modDate)
                if let wp = parsed.waitingPrompt, age < 6 * 3600 {
                    live.state = .waitingApproval
                    live.pendingHumanPrompt = wp
                    live.eventToken = "ds-wait-\(parsed.size)"
                } else if parsed.completedFlag {
                    live.state = .completed
                    live.eventToken = "ds-done-\(parsed.size)"
                } else if age < 35 {
                    live.state = .running
                    live.eventToken = "ds-run-\(parsed.size)"
                } else {
                    live.state = .idle
                }
                results[live.id] = live
            }
        }

        // Legacy ~/.deepseek/tasks/queue.json
        let queueFile = home.appendingPathComponent(".deepseek/tasks/queue.json")
        if let updated = try? queueFile.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           updated >= activeCutoff,
           let qData = try? Data(contentsOf: queueFile),
           let qObj = try? JSONSerialization.jsonObject(with: qData) as? [String: Any],
           let queueArr = qObj["queue"] as? [[String: Any]], !queueArr.isEmpty {
            let steps: [TaskStep] = queueArr.enumerated().map { idx, item in
                let title = (item["title"] as? String) ?? (item["prompt"] as? String) ?? "Harness Task #\(idx + 1)"
                let st = (item["status"] as? String) ?? "pending"
                return TaskStep(id: "dsh-q-\(idx)", title: title, status: TaskStepStatus(rawStatus: st))
            }
            let running = steps.contains { $0.status == .inProgress }
            results["deepseek-harness-queue"] = AgentSession(
                id: "deepseek-harness-queue",
                title: "DeepSeek Harness · 任务队列",
                source: .deepseekHarness,
                secondaryBadge: nil,
                promptPreview: "后台任务队列（\(steps.count) 项）",
                currentAction: running ? "正在执行队列任务..." : "任务队列等待中",
                pendingHumanPrompt: nil,
                tasks: steps,
                state: running ? .running : .idle,
                startedAt: updated,
                updatedAt: updated,
                jumpTargetApp: FileManager.default.fileExists(atPath: "/Applications/DeepSeek Harness.app") ? "DeepSeek Harness" : "iTerm2",
                jumpWindowHint: "deepseek"
            )
        }
    }

    private func parseLegacyDeepSeekSession(file: URL, modDate: Date, size: UInt64) -> CachedFile? {
        guard let data = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let meta = obj["metadata"] as? [String: Any] ?? [:]
        let id = (meta["id"] as? String) ?? file.deletingPathExtension().lastPathComponent
        let rawTitle = (meta["title"] as? String) ?? ""
        let workspace = (meta["workspace"] as? String) ?? ""
        let workspaceName = workspace.isEmpty ? "DeepSeek" : URL(fileURLWithPath: workspace).lastPathComponent

        let messages = obj["messages"] as? [[String: Any]] ?? []
        var lastPrompt = ""
        var lastAction = "DeepSeek Harness 会话"
        var lastResponse = ""
        var waitingPrompt: String?
        var completed = false

        for msg in messages.suffix(20) {
            let role = msg["role"] as? String ?? ""
            if role == "user" {
                waitingPrompt = nil
                completed = false
                if let text = extractDeepSeekText(msg["content"]), !text.isEmpty {
                    lastPrompt = text
                }
            } else if role == "assistant" {
                if let toolCalls = msg["tool_calls"] as? [[String: Any]], let lastTC = toolCalls.last {
                    let fn = (lastTC["function"] as? [String: Any])?["name"] as? String
                        ?? (lastTC["name"] as? String) ?? "tool"
                    lastAction = "调用 \(fn)"
                    if fn.lowercased().contains("ask") || fn.lowercased().contains("confirm") {
                        waitingPrompt = "DeepSeek Harness 等待你确认：\(fn)"
                    }
                } else if let text = extractDeepSeekText(msg["content"]), !text.isEmpty {
                    completed = true
                    lastResponse = text
                    lastAction = String(text.prefix(56))
                }
            } else if role == "tool" {
                waitingPrompt = nil
            }
        }

        let displayTitle = !rawTitle.isEmpty
            ? rawTitle
            : (!lastPrompt.isEmpty ? "\(workspaceName) · \(String(lastPrompt.prefix(24)))" : "DeepSeek · \(workspaceName)")

        let session = AgentSession(
            id: "dsh-legacy-\(id)",
            title: displayTitle,
            source: .deepseekHarness,
            secondaryBadge: nil,
            promptPreview: lastPrompt.isEmpty ? "" : "你: \(lastPrompt)",
            currentAction: lastAction,
            pendingHumanPrompt: waitingPrompt,
            tasks: [],
            state: .idle,
            startedAt: modDate.addingTimeInterval(-120),
            updatedAt: modDate,
            jumpTargetApp: "iTerm2",
            jumpWindowHint: "deepseek",
            inferredQuestion: completed ? AgentSession.trailingQuestion(lastResponse) : nil
        )
        return CachedFile(modDate: modDate, size: size, session: session, waitingPrompt: waitingPrompt, completedFlag: completed, turnOpen: false, eventSeq: "\(size)")
    }

    private func parseDshTodos(_ val: Any) -> [TaskStep] {
        var rawItems: [[String: Any]] = []
        if let arr = val as? [[String: Any]] {
            rawItems = arr
        } else if let dict = val as? [String: Any] {
            rawItems = (dict["items"] as? [[String: Any]]) ?? (dict["todos"] as? [[String: Any]]) ?? []
        }
        return rawItems.enumerated().compactMap { idx, item in
            let title = (item["content"] as? String) ?? (item["title"] as? String) ?? (item["text"] as? String) ?? ""
            guard !title.isEmpty else { return nil }
            let status = (item["status"] as? String) ?? "pending"
            return TaskStep(id: "dsh-todo-\(idx)-\(title.hashValue)", title: title, status: TaskStepStatus(rawStatus: status))
        }
    }

    private func extractDshToolDescription(name: String, arguments: String?) -> String {
        guard let arguments, let data = arguments.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let d = obj["description"] as? String, !d.isEmpty { return String(cleanOneLine(d).prefix(52)) }
        if let q = obj["question"] as? String, !q.isEmpty { return String(cleanOneLine(q).prefix(72)) }
        if let cmd = obj["command"] as? String, !cmd.isEmpty { return String(cleanOneLine(cmd).prefix(48)) }
        if let path = obj["path"] as? String ?? obj["file_path"] as? String, !path.isEmpty {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return ""
    }

    private func extractDeepSeekText(_ content: Any?) -> String? {
        if let str = content as? String { return stripTurnMeta(str) }
        if let blocks = content as? [[String: Any]] {
            for block in blocks.reversed() {
                if let text = block["text"] as? String {
                    let clean = stripTurnMeta(text)
                    if !clean.isEmpty { return clean }
                }
            }
        }
        return nil
    }

    private func stripTurnMeta(_ raw: String) -> String {
        var s = raw
        while let start = s.range(of: "<turn_meta>"),
              let end = s.range(of: "</turn_meta>", range: start.upperBound..<s.endIndex) {
            s.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return cleanOneLine(s)
    }

    // MARK: - 4. iTerm2 Active Coding Tabs

    private func scanITermTabs(now: Date) {
        guard WindowJumpService.shared.isITermRunning else {
            Task { @MainActor [weak self] in
                self?.state?.updateITermSessions([])
            }
            return
        }

        let scriptSource = """
        tell application id "com.googlecode.iterm2"
            set outList to ""
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set s to current session of t
                        set sName to name of s
                        set sProc to (is processing of s) as string
                        set sId to unique ID of s
                        set sTty to tty of s
                        set outList to outList & sName & "|||" & sProc & "|||" & sId & "|||" & sTty & linefeed
                    end try
                end repeat
            end repeat
            return outList
        end tell
        """

        let output = MonitorProcess.output("/usr/bin/osascript", arguments: ["-e", scriptSource], timeout: 5)
        let raw = output.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        var sessions: [AgentSession] = []
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: true)
        for (idx, line) in lines.enumerated() {
            let parts = line.components(separatedBy: "|||")
            guard parts.count >= 4 else { continue }
            let tabName = parts.dropLast(3).joined(separator: "|||").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tabName.isEmpty else { continue }
            let isProcessing = parts[parts.count - 3].lowercased() == "true"
            let uniqueId = parts[parts.count - 2]
            let tty = parts[parts.count - 1]
            let ttyPath = tty.range(of: #"^/dev/ttys[0-9]+$"#, options: .regularExpression) != nil ? tty : ""

            let lower = tabName.lowercased()
            let looksDevActive = isProcessing ||
                lower.contains("claude") ||
                lower.contains("codex") ||
                lower.contains("deepseek") ||
                lower.contains("dsh") ||
                lower.contains("swift") ||
                lower.contains("node") ||
                lower.contains("python")

            guard looksDevActive else { continue }

            let ttyModDate: Date? = {
                guard !ttyPath.isEmpty,
                      let attrs = try? FileManager.default.attributesOfItem(atPath: ttyPath),
                      let m = attrs[.modificationDate] as? Date else { return nil }
                return min(m, now)
            }()
            let sessionUpdatedAt = ttyModDate ?? (isProcessing ? now : now.addingTimeInterval(-600))

            sessions.append(
                AgentSession(
                    id: uniqueId.isEmpty ? "iterm-tab-\(idx)-\(tabName.hashValue)" : "iterm-\(uniqueId)",
                    title: tabName,
                    source: .iTerm2,
                    secondaryBadge: isProcessing ? "活跃" : nil,
                    promptPreview: "iTerm2 活跃终端会话（点击跳转图标聚焦此 Tab）",
                    currentAction: isProcessing ? "终端输出活跃中..." : "终端等待输入",
                    pendingHumanPrompt: nil,
                    tasks: [],
                    state: isProcessing ? .running : .idle,
                    startedAt: now,
                    updatedAt: sessionUpdatedAt,
                    jumpTargetApp: "iTerm2",
                    jumpWindowHint: tabName,
                    jumpTTY: ttyPath.isEmpty ? nil : ttyPath,
                    nativeSessionId: uniqueId.isEmpty ? nil : uniqueId
                )
            )
        }

        Task { @MainActor [weak self] in
            self?.state?.updateITermSessions(sessions)
        }
    }

    // MARK: - Shared Helpers

    private func sqliteString(_ stmt: OpaquePointer, _ col: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: ptr)
    }

    private func cleanOneLine(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanMarkdownSummary(_ raw: String) -> String {
        for line in raw.split(separator: "\n", omittingEmptySubsequences: true) {
            var s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            while s.hasPrefix("#") || s.hasPrefix(">") || s.hasPrefix("-") || s.hasPrefix("*") {
                s.removeFirst()
                s = s.trimmingCharacters(in: .whitespaces)
            }
            s = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { return String(s.prefix(72)) }
        }
        return ""
    }
}
