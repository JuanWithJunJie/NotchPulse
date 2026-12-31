import Foundation
import SQLite3

final class AntigravityMonitor {
    private weak var state: AppState?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.notchpulse.antigravity-monitor", qos: .utility)

    private struct ConversationMeta {
        var title: String = ""
        var preview: String = ""
        var isSubagent: Bool = false
        var isArchived: Bool = false
    }

    private struct CachedTranscript {
        var modDate: Date
        var fileSize: UInt64
        var session: AgentSession
        var firstUserPrompt: String
        var waitingQuestion: String?
        var waitingRunningStep: Bool
        var turnFinished: Bool
        var turnEndedWithQuestion: String?
        var latestEventStepIndex: Int
        var hasSession: Bool
        var usage: TokenHistory
    }

    /// Suffix sums make both windows cheap to recompute as time passes without a file write.
    private struct TokenHistory {
        var records: [(date: Date, tokens: Int)] = []

        mutating func prepare() {
            records.sort { $0.date < $1.date }
            var total = 0
            for index in records.indices.reversed() {
                total += records[index].tokens
                records[index].tokens = total
            }
        }

        func after(_ cutoff: Date) -> (date: Date, tokens: Int)? {
            var low = 0
            var high = records.count
            while low < high {
                let mid = low + (high - low) / 2
                if records[mid].date <= cutoff { low = mid + 1 } else { high = mid }
            }
            return low < records.count ? records[low] : nil
        }
    }

    private var cache: [String: CachedTranscript] = [:]
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoFormatterBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    init(state: AppState?) {
        self.state = state
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.2, repeating: 1.0)
        timer.setEventHandler { [weak self] in
            self?.scan()
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func scan() {
        guard DispatchQueue.main.sync(execute: { state?.monitorAntigravity == true }) else {
            cache.removeAll()
            return
        }
        let result = snapshot(home: FileManager.default.homeDirectoryForCurrentUser, now: Date())
        Task { @MainActor [weak self] in
            self?.state?.updateAntigravitySessions(result.sessions, computedQuota: result.quota)
        }
    }

    func snapshot(home: URL, now: Date) -> (sessions: [AgentSession], quota: QuotaSnapshot?) {
        let brainDir = home.appendingPathComponent(".gemini/antigravity/brain", isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: brainDir,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            cache.removeAll()
            return ([], nil)
        }

        let cutoff7d = now.addingTimeInterval(-7 * 24 * 3600)
        let cutoff5h = now.addingTimeInterval(-5 * 3600)
        let activeCutoff = now.addingTimeInterval(-24 * 3600)

        var scannedIds = Set<String>()

        var sessions: [AgentSession] = []
        var totalTokens5h = 0
        var totalTokens7d = 0
        var earliest5h: Date?
        var earliest7d: Date?

        for dir in entries {
            let logFile = dir
                .appendingPathComponent(".system_generated", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("transcript.jsonl")

            guard let attrs = try? FileManager.default.attributesOfItem(atPath: logFile.path),
                  let modDate = attrs[.modificationDate] as? Date,
                  let fileSize = attrs[.size] as? UInt64 else {
                continue
            }

            if modDate < cutoff7d { continue }

            let convId = dir.lastPathComponent
            scannedIds.insert(convId)
            let parsed: CachedTranscript
            if let existing = cache[convId], existing.modDate == modDate && existing.fileSize == fileSize {
                parsed = existing
            } else if let fresh = parseTranscript(
                convId: convId,
                url: logFile,
                modDate: modDate,
                fileSize: fileSize,
                cutoff7d: cutoff7d,
                now: now
            ) {
                cache[convId] = fresh
                parsed = fresh
            } else {
                continue
            }

            if let usage = parsed.usage.after(cutoff5h) {
                totalTokens5h += usage.tokens
                earliest5h = min(earliest5h ?? usage.date, usage.date)
            }
            if let usage = parsed.usage.after(cutoff7d) {
                totalTokens7d += usage.tokens
                earliest7d = min(earliest7d ?? usage.date, usage.date)
            }
        }
        cache = cache.filter { scannedIds.contains($0.key) }
        let active = cache.filter { $0.value.hasSession && $0.value.modDate >= activeCutoff }
        let metaByConv = loadConversationMetadata(home: home, ids: Set(active.keys))
        for (convId, parsed) in active {
            // Internal and archived conversations count toward usage but stay out of the HUD.
            let meta = metaByConv[convId]
            if meta?.isSubagent == true || meta?.isArchived == true { continue }
            let modDate = parsed.modDate
            var session = parsed.session
            // Dynamically refresh title from Antigravity annotations & conversation_summaries.db
            session.title = resolveSessionTitle(
                convId: convId,
                meta: meta,
                firstUserPrompt: parsed.firstUserPrompt,
                fallbackTitle: session.title
            )
            let age = now.timeIntervalSince(modDate)

            // Priority 1: Explicit unanswered ask_question / RequestFeedback / WAITING_FOR_USER
            if let q = parsed.waitingQuestion, age < 6 * 3600 {
                session.state = .waitingApproval
                session.pendingHumanPrompt = q
                session.currentAction = "等待你回答：\(q)"
                session.eventToken = "wait-ask-\(parsed.latestEventStepIndex)"
            }
            // Priority 2: Explicit WAITING state from Antigravity runtime (NOT normal RUNNING commands in Turbo mode)
            else if parsed.waitingRunningStep && age < 1800 {
                session.state = .waitingApproval
                session.pendingHumanPrompt = session.pendingHumanPrompt ?? "Antigravity 正在等待你的意见或反馈"
                session.currentAction = "等待你回复..."
                session.eventToken = "wait-state-\(parsed.latestEventStepIndex)"
            }
            // Priority 3: Agent finished speaking this turn (final text-only PLANNER_RESPONSE)
            else if parsed.turnFinished {
                if let plainQ = parsed.turnEndedWithQuestion, age < 3600 {
                    session.state = .waitingApproval
                    session.pendingHumanPrompt = plainQ
                    session.currentAction = "有疑问待你回复：\(plainQ)"
                    session.eventToken = "wait-q-\(parsed.latestEventStepIndex)"
                } else {
                    session.state = .completed
                    session.pendingHumanPrompt = nil
                    session.eventToken = "done-\(parsed.latestEventStepIndex)"
                }
            }
            // Priority 4: Actively working on current turn (USER_INPUT or tool calls in flight)
            else if age < 90 {
                session.state = .running
                session.pendingHumanPrompt = nil
                session.eventToken = "run-\(parsed.latestEventStepIndex)"
            } else {
                session.state = .idle
                session.pendingHumanPrompt = nil
                session.eventToken = "idle-\(parsed.latestEventStepIndex)"
            }

            sessions.append(session)
        }

        let reset5h = earliest5h.map { formatCountdown(until: $0.addingTimeInterval(5 * 3600), from: now) } ?? ""
        let reset7d = earliest7d.map { formatCountdown(until: $0.addingTimeInterval(7 * 24 * 3600), from: now) } ?? ""
        let quota = QuotaSnapshot(
            shortWindow: QuotaWindow(label: "5h", percentUsed: nil, percentRemaining: nil, displayValue: Self.formatTokens(totalTokens5h), resetCountdown: reset5h),
            longWindow: QuotaWindow(label: "7d", percentUsed: nil, percentRemaining: nil, displayValue: Self.formatTokens(totalTokens7d), resetCountdown: reset7d),
            groups: [],
            provider: .antigravity,
            sourceLabel: "本地实测 Token",
            isOfficial: false,
            lastUpdated: now
        )
        return (AgentSession.visibleSessions(sessions, limit: 6), quota)
    }

    private func parseTranscript(
        convId: String,
        url: URL,
        modDate: Date,
        fileSize: UInt64,
        cutoff7d: Date,
        now: Date
    ) -> CachedTranscript? {
        guard let data = try? Data(contentsOf: url) else { return nil }

        var firstDate: Date?
        var firstUserPrompt = ""
        var latestUserPrompt = ""
        var latestFocus = ""
        var latestToolName = ""
        var latestTasks: [TaskStep] = []
        var usage = TokenHistory()

        var pendingAskQuestion: String?
        var lastNonErrorType = ""
        var lastNonErrorStatus = "DONE"
        var lastPlannerHasToolCalls = false
        var lastPlannerContent = ""
        var latestStepIdx = 0

        for lineData in data.split(separator: 10) {
            guard let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }

            let stepIdx = obj["step_index"] as? Int ?? latestStepIdx
            latestStepIdx = max(latestStepIdx, stepIdx)

            let createdAtStr = obj["created_at"] as? String
            let createdDate = createdAtStr.flatMap { parseDate($0) }
            if let d = createdDate {
                if firstDate == nil { firstDate = d }
                let inTok = obj["input_tokens"] as? Int ?? 0
                let outTok = obj["output_tokens"] as? Int ?? 0
                // Ignore malformed counts before addition. A single step cannot contain billions of tokens.
                if d > cutoff7d, d <= now, UInt32(exactly: inTok) != nil, UInt32(exactly: outTok) != nil,
                   inTok + outTok > 0 {
                    usage.records.append((d, inTok + outTok))
                }
            }

            let type = obj["type"] as? String ?? ""
            let status = (obj["status"] as? String ?? "DONE").uppercased()
            if type != "ERROR_MESSAGE" {
                lastNonErrorType = type
                lastNonErrorStatus = status
            }

            if type == "USER_INPUT", let raw = obj["content"] as? String {
                pendingAskQuestion = nil
                lastPlannerHasToolCalls = false
                lastPlannerContent = ""
                let cleaned = extractUserRequest(raw)
                if !cleaned.isEmpty {
                    if firstUserPrompt.isEmpty {
                        firstUserPrompt = cleaned
                    }
                    latestUserPrompt = cleaned
                }
            } else if type == "GENERIC" {
                if status == "DONE" {
                    pendingAskQuestion = nil
                }
            }

            if type == "PLANNER_RESPONSE" {
                let calls = obj["tool_calls"] as? [[String: Any]] ?? []
                lastPlannerHasToolCalls = !calls.isEmpty
                if let text = obj["content"] as? String {
                    lastPlannerContent = text
                }

                if !calls.isEmpty {
                    for call in calls {
                        let name = call["name"] as? String ?? ""
                        let args = call["args"] as? [String: Any] ?? [:]

                        if name == "update_steps", let stepsStr = args["steps"] as? String {
                            if let parsed = parseStepsJSON(stepsStr) {
                                latestTasks = parsed
                            }
                        } else if name == "update_focus", let focusStr = args["focus"] as? String {
                            latestFocus = unquoteJSONString(focusStr)
                        } else if name == "ask_question" {
                            let q = extractFirstQuestion(from: args) ?? "请前往 Antigravity 回答提问"
                            pendingAskQuestion = q
                            latestToolName = "等待用户回答问题"
                        } else if name == "write_file" || name == "edit_file" {
                            // Only treat artifact edits with explicit RequestFeedback=true as waiting for user review
                            if let metaStr = args["ArtifactMetadata"] as? String,
                               metaStr.contains("\"RequestFeedback\":true") || metaStr.contains("\"RequestFeedback\": true") {
                                pendingAskQuestion = "请前往 Antigravity 审阅方案并点击 Proceed"
                                latestToolName = "等待方案审阅"
                            } else {
                                latestToolName = "Editing files"
                            }
                        } else if !name.isEmpty {
                            if let summary = args["toolSummary"] as? String {
                                latestToolName = unquoteJSONString(summary)
                            } else {
                                latestToolName = "Running \(name)"
                            }
                        }
                    }
                }
            }
        }

        let hasSession = !latestUserPrompt.isEmpty || !latestTasks.isEmpty || pendingAskQuestion != nil
        usage.prepare()

        // Only explicit WAITING states (never normal RUNNING commands in Turbo mode!)
        let waitingRunning = (lastNonErrorType == "GENERIC" && (lastNonErrorStatus == "WAITING" || lastNonErrorStatus == "WAITING_FOR_USER"))
        let turnFinished = (lastNonErrorType == "PLANNER_RESPONSE" && lastNonErrorStatus == "DONE" && !lastPlannerHasToolCalls)
        let plainQuestion = turnFinished ? detectTrailingQuestion(in: lastPlannerContent) : nil

        let shortId = String(convId.prefix(8))
        let basePrompt = firstUserPrompt.isEmpty ? latestUserPrompt : firstUserPrompt
        let titleBase = basePrompt.isEmpty ? "Session \(shortId)" : String(stripMarkdownLinks(basePrompt).prefix(42))
        let action: String
        if turnFinished {
            let summaryLine = lastPlannerContent
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { cleanMarkdownLine(String($0)) }
                .first { !$0.isEmpty } ?? "本轮已完成"
            action = String(summaryLine.prefix(72))
        } else {
            action = !latestFocus.isEmpty ? latestFocus : (!latestToolName.isEmpty ? latestToolName : "正在处理...")
        }
        let promptLine = latestUserPrompt.isEmpty ? "" : "你: \(latestUserPrompt)"

        let session = AgentSession(
            id: "ag-\(convId)",
            title: titleBase,
            source: .antigravity,
            secondaryBadge: nil,
            promptPreview: promptLine,
            currentAction: action,
            pendingHumanPrompt: pendingAskQuestion ?? plainQuestion,
            tasks: latestTasks,
            state: .idle,
            startedAt: firstDate ?? modDate,
            updatedAt: modDate,
            jumpTargetApp: "Antigravity",
            jumpWindowHint: nil,
            eventToken: nil
        )

        return CachedTranscript(
            modDate: modDate,
            fileSize: fileSize,
            session: session,
            firstUserPrompt: firstUserPrompt,
            waitingQuestion: pendingAskQuestion,
            waitingRunningStep: waitingRunning,
            turnFinished: turnFinished,
            turnEndedWithQuestion: plainQuestion,
            latestEventStepIndex: latestStepIdx,
            hasSession: hasSession,
            usage: usage
        )
    }

    // MARK: - Antigravity Sidebar Metadata (annotations/*.pbtxt + conversation_summaries.db)

    private func loadConversationMetadata(home: URL, ids: Set<String>) -> [String: ConversationMeta] {
        guard !ids.isEmpty else { return [:] }
        var map: [String: ConversationMeta] = [:]

        // 1. Read ~/.gemini/antigravity/conversation_summaries.db (official title, preview, parent_conversation_id)
        let dbPath = home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db").path
        if FileManager.default.fileExists(atPath: dbPath) {
            var db: OpaquePointer?
            if sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db {
                defer { sqlite3_close(db) }
                sqlite3_busy_timeout(db, 120)
                let sql = """
                SELECT conversation_id, COALESCE(title, ''), COALESCE(preview, ''), COALESCE(parent_conversation_id, '')
                FROM conversation_summaries
                """
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                    defer { sqlite3_finalize(stmt) }
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        let cid = sqliteString(stmt, 0)
                        guard ids.contains(cid) else { continue }
                        let title = sqliteString(stmt, 1).trimmingCharacters(in: .whitespacesAndNewlines)
                        let preview = sqliteString(stmt, 2).trimmingCharacters(in: .whitespacesAndNewlines)
                        let parentId = sqliteString(stmt, 3).trimmingCharacters(in: .whitespacesAndNewlines)
                        map[cid] = ConversationMeta(
                            title: title,
                            preview: preview,
                            isSubagent: !parentId.isEmpty,
                            isArchived: false
                        )
                    }
                }
            } else if let db {
                sqlite3_close(db)
            }
        }

        // 2. Overlay ~/.gemini/antigravity/annotations/<convId>.pbtxt (sidebar titles & archived flag)
        let annDir = home.appendingPathComponent(".gemini/antigravity/annotations", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(
            at: annDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for file in files where file.pathExtension == "pbtxt" {
                let cid = file.deletingPathExtension().lastPathComponent
                guard ids.contains(cid), let content = try? String(contentsOf: file, encoding: .utf8) else { continue }
                let (pbTitle, archived) = parsePbtxtAnnotation(content)
                var existing = map[cid] ?? ConversationMeta()
                if !pbTitle.isEmpty {
                    existing.title = pbTitle
                }
                if archived {
                    existing.isArchived = true
                }
                map[cid] = existing
            }
        }

        return map
    }

    private func parsePbtxtAnnotation(_ raw: String) -> (title: String, archived: Bool) {
        let archived = raw.contains("archived:true") || raw.contains("archived: true")
        guard let keyRange = raw.range(of: "title:") else {
            return ("", archived)
        }
        var idx = keyRange.upperBound
        while idx < raw.endIndex && raw[idx].isWhitespace {
            idx = raw.index(after: idx)
        }
        guard idx < raw.endIndex, raw[idx] == "\"" else {
            return ("", archived)
        }
        idx = raw.index(after: idx)

        var bytes: [UInt8] = []
        while idx < raw.endIndex {
            let ch = raw[idx]
            if ch == "\"" { break }
            if ch == "\\" {
                let nextIdx = raw.index(after: idx)
                guard nextIdx < raw.endIndex else { break }
                let esc = raw[nextIdx]
                if esc >= "0" && esc <= "7" {
                    // Up to 3 octal digits (protobuf text UTF-8 byte escape)
                    var octStr = String(esc)
                    var cur = raw.index(after: nextIdx)
                    for _ in 0..<2 {
                        if cur < raw.endIndex, raw[cur] >= "0" && raw[cur] <= "7" {
                            octStr.append(raw[cur])
                            cur = raw.index(after: cur)
                        } else {
                            break
                        }
                    }
                    if let byte = UInt8(octStr, radix: 8) {
                        bytes.append(byte)
                    }
                    idx = cur
                    continue
                } else {
                    switch esc {
                    case "n": bytes.append(UInt8(ascii: " "))
                    case "t": bytes.append(UInt8(ascii: " "))
                    case "\"": bytes.append(UInt8(ascii: "\""))
                    case "\\": bytes.append(UInt8(ascii: "\\"))
                    default: bytes.append(contentsOf: String(esc).utf8)
                    }
                    idx = raw.index(after: nextIdx)
                    continue
                }
            }
            bytes.append(contentsOf: String(ch).utf8)
            idx = raw.index(after: idx)
        }

        let decoded = (String(bytes: bytes, encoding: .utf8) ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (decoded, archived)
    }

    private func resolveSessionTitle(
        convId: String,
        meta: ConversationMeta?,
        firstUserPrompt: String,
        fallbackTitle: String
    ) -> String {
        if let t = meta?.title, !t.isEmpty {
            return String(stripMarkdownLinks(t).prefix(42))
        }
        if let p = meta?.preview, !p.isEmpty {
            let cleaned = stripMarkdownLinks(p)
            if !cleaned.isEmpty {
                return String(cleaned.prefix(42))
            }
        }
        if !firstUserPrompt.isEmpty {
            return String(stripMarkdownLinks(firstUserPrompt).prefix(42))
        }
        return fallbackTitle.isEmpty ? "Session \(String(convId.prefix(8)))" : fallbackTitle
    }

    private func stripMarkdownLinks(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]+\)"#) {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sqliteString(_ stmt: OpaquePointer, _ col: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: ptr)
    }

    /// Detects if the agent's final reply ends by asking the user a direct question / confirmation,
    /// including closing paragraphs like "你看看这套方案是否合适？确认后我就可以直接按这个方案同步更新..."
    private func detectTrailingQuestion(in text: String) -> String? {
        let lines = text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { cleanMarkdownLine(stripMarkdownLinks(String($0))) }
            .filter { line in
                !line.isEmpty &&
                line != "---" &&
                line != "***" &&
                line != "___" &&
                !line.hasPrefix("```")
            }
        guard let lastLine = lines.last else { return nil }

        // Direct trailing question mark
        if lastLine.hasSuffix("？") || lastLine.hasSuffix("?") {
            return String(lastLine.prefix(96))
        }

        // Closing confirmation paragraph: question sentence followed by an action-after-confirm clause
        let confirmationCues = [
            "确认后", "告诉我", "是否", "你觉得", "你看看", "希望我", "可以吗", "要不要",
            "选哪个", "哪几个", "回复", "同意", "继续吗", "需要我", "要我",
            "confirm", "proceed", "let me know", "would you like", "should i", "which one", "do you want"
        ]
        let lower = lastLine.lowercased()
        guard confirmationCues.contains(where: { lower.contains($0) }) else {
            return nil
        }

        // Find the last sentence-ending question mark (excluding URL query strings like ?foo=bar)
        var lastQIdx: String.Index?
        var cursor = lastLine.startIndex
        while cursor < lastLine.endIndex {
            let ch = lastLine[cursor]
            if ch == "？" {
                lastQIdx = cursor
            } else if ch == "?" {
                let next = lastLine.index(after: cursor)
                if next == lastLine.endIndex || lastLine[next].isWhitespace || "」』\"'）)".contains(lastLine[next]) {
                    lastQIdx = cursor
                }
            }
            cursor = lastLine.index(after: cursor)
        }

        guard let qIdx = lastQIdx else { return nil }
        let prefixUpToQ = String(lastLine[...qIdx])
        // Trim any earlier completed sentences before this question
        let boundaries: [Character] = ["。", "！", "\n"]
        var startIdx = prefixUpToQ.startIndex
        for b in boundaries {
            if let range = prefixUpToQ.range(of: String(b), options: .backwards) {
                if range.upperBound > startIdx {
                    startIdx = range.upperBound
                }
            }
        }
        let question = String(prefixUpToQ[startIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard question.count >= 4 else { return nil }
        return String(question.prefix(96))
    }

    private func extractFirstQuestion(from args: [String: Any]) -> String? {
        guard let rawQ = args["questions"] as? String,
              let data = rawQ.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = arr.first?["question"] as? String else {
            return nil
        }
        return first.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseDate(_ raw: String) -> Date? {
        isoFormatter.date(from: raw) ?? isoFormatterBasic.date(from: raw)
    }

    private func extractUserRequest(_ raw: String) -> String {
        var text = raw
        if let startRange = text.range(of: "<USER_REQUEST>"),
           let endRange = text.range(of: "</USER_REQUEST>", range: startRange.upperBound..<text.endIndex) {
            text = String(text[startRange.upperBound..<endRange.lowerBound])
        }
        return text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func unquoteJSONString(_ raw: String) -> String {
        if let data = raw.data(using: .utf8),
           let decoded = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? String {
            return decoded
        }
        return raw.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    private func parseStepsJSON(_ raw: String) -> [TaskStep]? {
        guard let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        return arr.enumerated().compactMap { idx, item in
            guard let title = item["title"] as? String else { return nil }
            let statusStr = item["status"] as? String ?? "pending"
            return TaskStep(id: "step-\(idx)-\(title.hashValue)", title: title, status: TaskStepStatus(rawStatus: statusStr))
        }
    }

    private static func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        } else if count >= 1_000 {
            return "\(count / 1_000)K"
        }
        return "\(count)"
    }

    private func cleanMarkdownLine(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("#") || s.hasPrefix(">") || s.hasPrefix("-") || s.hasPrefix("*") {
            s.removeFirst()
            s = s.trimmingCharacters(in: .whitespaces)
        }
        s = s.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: "`", with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func formatCountdown(until target: Date, from now: Date) -> String {
        let diff = max(0, Int(target.timeIntervalSince(now)))
        if diff < 60 { return "<1m" }
        let mins = diff / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        let remMins = mins % 60
        if hours < 48 { return "\(hours)h\(String(format: "%02d", remMins))m" }
        let days = hours / 24
        let remHours = hours % 24
        return "\(days)d\(remHours)h"
    }
}
