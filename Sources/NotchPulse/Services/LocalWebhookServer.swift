import Foundation
import Network

@MainActor
final class LocalWebhookServer {
    private let state: AppState
    private let port: UInt16
    private let approvalTimeout: TimeInterval
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.notchpulse.http-server", qos: .userInitiated)
    private var clients: [ObjectIdentifier: LocalHTTPConnection] = [:]
    var listeningPort: UInt16? { listener?.port?.rawValue }

    init(state: AppState, port: UInt16 = 17890, approvalTimeout: TimeInterval = 120) {
        self.state = state
        self.port = port
        self.approvalTimeout = approvalTimeout
    }

    func start() {
        guard listener == nil, let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let params = NWParameters.tcp
            params.requiredInterfaceType = .loopback
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
            let listener = try NWListener(using: params)
            listener.stateUpdateHandler = { [weak self, weak listener] status in
                DispatchQueue.main.async {
                    guard let self, let listener, self.listener === listener else { return }
                    switch status {
                    case .ready: self.state.serverRunning = true
                    case .failed, .cancelled: self.stop()
                    default: self.state.serverRunning = false
                    }
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] socket in
                DispatchQueue.main.async {
                    guard let self, let listener, self.listener === listener, self.clients.count < 32 else {
                        socket.cancel()
                        return
                    }
                    self.accept(socket)
                }
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            state.serverRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        state.serverRunning = false
        for client in clients.values { client.close() }
    }

    private func accept(_ socket: NWConnection) {
        let id = ObjectIdentifier(socket)
        let client = LocalHTTPConnection(socket) { [weak self] in self?.clients[id] = nil }
        clients[id] = client
        client.start(on: queue) { [weak self, weak client] request in
            guard let self, let client else { return }
            self.route(request, client)
        }
    }

    private func route(_ request: LocalHTTPRequest, _ client: LocalHTTPConnection) {
        switch (request.method, request.path) {
        case ("GET", "/health"):
            client.send(["ok": true])
        case ("GET", "/api/status"):
            let sessionSummaries: [[String: Any]] = state.sessions.map { s in
                [
                    "id": s.id,
                    "title": s.title,
                    "source": s.source.rawValue,
                    "state": s.state.rawValue,
                    "eventToken": s.eventToken ?? "",
                    "jumpTargetApp": s.jumpTargetApp,
                    "nativeSessionId": s.nativeSessionId ?? "",
                    "jumpTTY": s.jumpTTY ?? "",
                    "deepLinkURL": s.deepLinkURL ?? "",
                    "updatedAt": Int(exactly: s.updatedAt.timeIntervalSince1970.rounded(.down)) ?? 0,
                    "recency": s.recencyText
                ]
            }
            var quotas: [String: [String: Any]] = [:]
            for (provider, q) in state.quotasByProvider {
                quotas[provider.rawValue] = [
                    "source": q.sourceLabel, "planBadge": q.planBadge ?? "", "isOfficial": q.isOfficial,
                    "shortLabel": q.shortWindow.label, "shortValue": q.shortWindow.displayValue,
                    "shortReset": q.shortWindow.resetCountdown,
                    "longLabel": q.longWindow.label, "longValue": q.longWindow.displayValue,
                    "longReset": q.longWindow.resetCountdown, "statusNote": q.statusNote ?? ""
                ]
            }
            let response: [String: Any] = [
                "ok": true,
                "port": Int(listeningPort ?? port),
                "sessionsCount": state.sessions.count,
                "pendingApprovalsCount": state.pendingApprovals.count,
                "soundEnabled": state.soundEnabled,
                "soundTheme": state.soundTheme.rawValue,
                "companion": state.companion.rawValue,
                "softAgents": state.softAgents,
                "lastSound": SoundService.shared.lastPlayedDescription,
                "lastTransition": state.lastTransitionLog,
                "accessibilityTrusted": WindowJumpService.shared.isAccessibilityTrusted,
                "isExpanded": state.isExpanded,
                "selectedQuotaProvider": state.selectedQuotaProvider.rawValue,
                "carouselQuotaProviders": state.carouselQuotaProviders.map(\.rawValue),
                "carouselCurrentProvider": state.currentCarouselQuotaProvider.rawValue,
                "quotaCarouselIndex": state.quotaCarouselIndex,
                "quotas": quotas,
                "quota": [
                    "provider": state.quota.provider.rawValue,
                    "source": state.quota.sourceLabel,
                    "5h": state.quota.shortWindow.displayValue,
                    "7d": state.quota.longWindow.displayValue
                ],
                "sessions": sessionSummaries
            ]
            client.send(response)
        case ("POST", "/api/event"):
            handleGenericEvent(body: request.body, client: client)
        case ("POST", "/api/claude-hook"):
            handleClaudeHook(body: request.body, client: client)
        case ("POST", "/api/quota"):
            handleQuotaUpdate(body: request.body, client: client)
        default:
            client.send("404 Not Found", ["error": "Not found"])
        }
    }

    private struct Event: Decodable {
        struct Step: Decodable {
            let title: String
            let status: String?
        }

        struct Approval: Decodable {
            let id, title, detail, toolName, targetApp: String?
            let wait: Bool?
        }

        let sessionId, id, title, source, secondaryBadge, terminal: String?
        let prompt, promptPreview, action, currentAction, pendingHumanPrompt: String?
        let jumpTargetApp, jumpWindowHint: String?
        let state: String?
        let closed: Bool?
        let tasks: [Step]?
        let approval: Approval?
    }

    private func handleGenericEvent(body: Data, client: LocalHTTPConnection) {
        guard let event = try? JSONDecoder().decode(Event.self, from: body),
              event.id != nil || event.sessionId != nil || event.title != nil || event.state != nil ||
                  event.approval != nil || event.tasks != nil || event.action != nil || event.currentAction != nil else {
            client.send("400 Bad Request", ["error": "Expected an event with valid fields"])
            return
        }
        let sessionId = event.sessionId ?? event.id ?? "webhook-default"
        let secondaryBadge = event.secondaryBadge ?? event.terminal
        let jumpApp = event.jumpTargetApp ?? secondaryBadge ?? "iTerm2"
        let steps = event.tasks ?? []
        guard steps.count <= 500 else {
            client.send("400 Bad Request", ["error": "Too many tasks"])
            return
        }
        let reserved = ["claude-", "cc-local-", "codex-", "ag-", "dsh-", "iterm-tab-", "deepseek-harness-queue"]
        guard !sessionId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, sessionId.utf8.count <= 256,
              !reserved.contains(where: sessionId.hasPrefix) else {
            client.send("400 Bad Request", ["error": "Invalid or reserved session ID"])
            return
        }

        let closing = ["closed", "ended", "session_end", "sessionend", "terminated"]
            .contains(event.state?.lowercased() ?? "")
        let activity = event.state.flatMap(SessionActivityState.init(rawValue:))
        guard event.state == nil || closing || activity != nil else {
            client.send("400 Bad Request", ["error": "Unknown session state"])
            return
        }
        if closing || event.closed == true {
            guard event.approval == nil, event.id != nil || event.sessionId != nil,
                  event.id == nil || event.sessionId == nil || event.id == event.sessionId else {
                client.send("400 Bad Request", ["error": "Closing requires one explicit session ID and no approval"])
                return
            }
            state.removeWebhookSession(id: sessionId)
            client.send(["ok": true, "sessionId": sessionId, "closed": true])
            return
        }

        let tasks = steps.enumerated().map { index, item in
            TaskStep(id: "\(sessionId)-task-\(index)", title: item.title,
                     status: TaskStepStatus(rawStatus: item.status ?? "pending"))
        }

        let session = AgentSession(
            id: sessionId,
            title: event.title ?? "Webhook Session",
            source: event.source.flatMap(AgentSource.init(rawValue:)) ?? .webhook,
            secondaryBadge: secondaryBadge,
            promptPreview: event.prompt ?? event.promptPreview ?? "",
            currentAction: event.action ?? event.currentAction ?? "",
            pendingHumanPrompt: event.pendingHumanPrompt,
            tasks: tasks,
            state: activity ?? .running,
            startedAt: Date(),
            updatedAt: Date(),
            jumpTargetApp: jumpApp,
            jumpWindowHint: event.jumpWindowHint
        )

        if let request = event.approval {
            let approval = PendingApproval(
                id: request.id ?? UUID().uuidString,
                sessionId: sessionId,
                title: request.title ?? "待审批操作",
                detail: request.detail ?? "",
                toolName: request.toolName,
                targetApp: request.targetApp ?? jumpApp
            )
            enqueue(approval, session: session, client: client, wait: request.wait ?? false, claude: false)
        } else {
            state.upsertWebhookSession(session)
            client.send(["ok": true, "sessionId": sessionId])
        }
    }

    private func handleClaudeHook(body: Data, client: LocalHTTPConnection) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let eventName = json["hook_event_name"] as? String, !eventName.isEmpty,
              let rawID = json["session_id"] as? String, !rawID.isEmpty, rawID.utf8.count <= 256 else {
            client.send("400 Bad Request", ["error": "Expected hook_event_name and session_id"])
            return
        }
        let sessionId = "claude-" + rawID
        if eventName == "SessionEnd" {
            state.removeWebhookSession(id: sessionId)
            client.send(["ok": true, "closed": true])
            return
        }
        let cwd = json["cwd"] as? String ?? ""
        let folderName = cwd.isEmpty ? "Claude Code" : URL(fileURLWithPath: cwd).lastPathComponent
        let toolName = json["tool_name"] as? String ?? ""
        let callID = json["tool_use_id"] as? String
        let toolInput = json["tool_input"] as? [String: Any] ?? [:]

        var existing = state.webhookSession(id: sessionId) ?? AgentSession(
            id: sessionId,
            title: folderName,
            source: .claudeCode,
            secondaryBadge: nil,
            promptPreview: "",
            currentAction: "等待指令...",
            pendingHumanPrompt: nil,
            tasks: [],
            state: .running,
            startedAt: Date(),
            updatedAt: Date(),
            jumpTargetApp: "iTerm2",
            jumpWindowHint: folderName,
            nativeSessionId: rawID
        )

        existing.updatedAt = Date()

        switch eventName {
        case "UserPromptSubmit":
            existing.hookQuestions.removeAll()
            if let prompt = json["prompt"] as? String {
                let clean = prompt.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                existing.promptPreview = "你: \(clean)"
                if existing.title == folderName && !clean.isEmpty {
                    existing.title = "\(folderName) · \(String(clean.prefix(26)))"
                }
            }
            existing.pendingHumanPrompt = nil
            existing.currentAction = "正在分析请求..."
            existing.state = .running

        case "PreToolUse":
            existing.state = .running
            existing.pendingHumanPrompt = nil
            if toolName == "TodoWrite", let todos = toolInput["todos"] as? [[String: Any]] {
                existing.tasks = todos.enumerated().compactMap { idx, item in
                    let content = item["content"] as? String ?? item["title"] as? String ?? ""
                    guard !content.isEmpty else { return nil }
                    let st = item["status"] as? String ?? "pending"
                    return TaskStep(id: "\(sessionId)-todo-\(idx)", title: content, status: TaskStepStatus(rawStatus: st))
                }
                existing.currentAction = "更新任务进度 (\(existing.doneCount)/\(existing.tasks.count))"
            } else if toolName == "TaskCreate" {
                let subject = (toolInput["subject"] as? String) ?? (toolInput["description"] as? String) ?? ""
                if !subject.isEmpty {
                    existing.tasks.append(TaskStep(id: "\(sessionId)-task-\(existing.tasks.count)", title: subject, status: .pending))
                }
            } else if toolName == "TaskUpdate" {
                let stRaw = toolInput["status"] as? String
                if let tid = toolInput["taskId"] as? String, let idx = Int(tid), idx > 0, idx - 1 < existing.tasks.count, let stRaw {
                    existing.tasks[idx - 1].status = TaskStepStatus(rawStatus: stRaw)
                }
            } else if toolName == "AskUserQuestion" || toolName == "ExitPlanMode" {
                let question = (toolInput["questions"] as? [[String: Any]])?.first?["question"] as? String
                let prompt = toolName == "ExitPlanMode" ? "Claude Code 已完成方案规划，等待你确认执行" :
                    (question ?? "Claude Code 正在等你回答问题")
                let item = AgentSession.HookQuestion(tool: toolName, callID: callID, prompt: prompt)
                if let index = existing.hookQuestions.firstIndex(where: { $0.tool == toolName && $0.callID == callID }) {
                    existing.hookQuestions[index] = item
                } else if existing.hookQuestions.count < 32 {
                    existing.hookQuestions.append(item)
                } else {
                    client.send("429 Too Many Requests", ["error": "Question queue full"])
                    return
                }
            } else {
                let detail = summarizeToolInput(toolInput)
                existing.currentAction = detail.isEmpty ? "调用工具 \(toolName)" : "\(toolName): \(detail)"
            }

        case "PostToolUse", "PostToolUseFailure":
            existing.hookQuestions.removeAll { $0.tool == toolName && $0.callID == callID }
            existing.state = .running
            existing.pendingHumanPrompt = nil
            if !toolName.isEmpty {
                existing.currentAction = eventName == "PostToolUse" ? "已完成 \(toolName)" : "工具失败 \(toolName)"
            }

        case "PermissionRequest":
            guard !toolName.isEmpty, json["tool_input"] is [String: Any] else {
                client.send("400 Bad Request", ["error": "Missing permission details"])
                return
            }
            let detail: String
            if toolInput.count == 1, let command = toolInput["command"] as? String {
                detail = command
            } else {
                // A path alone is insufficient to decide whether to allow a file edit.
                let data = try? JSONSerialization.data(withJSONObject: toolInput,
                                                        options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                detail = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            }
            existing.state = .waitingApproval
            existing.currentAction = "等待审批：\(toolName)"
            let approval = PendingApproval(
                sessionId: sessionId,
                title: "审批请求 · \(folderName)",
                detail: detail.isEmpty ? "允许 Claude Code 执行 \(toolName)？" : detail,
                toolName: toolName,
                targetApp: nil
            )
            enqueue(approval, session: existing, client: client, wait: true, claude: true)
            return

        case "Stop":
            existing.state = .completed
            existing.currentAction = "本轮任务已完成"
        case "Interrupt":
            existing.state = .idle
            existing.currentAction = "会话已停止"
        case "StopFailure":
            existing.state = .error
            existing.currentAction = "本轮执行失败"
        case "TaskCompleted":
            // A task may finish while its parent turn is still running.
            existing.currentAction = "子任务已完成"
        default:
            if let msg = json["message"] as? String {
                existing.currentAction = msg
            }
        }
        state.upsertWebhookSession(existing)
        client.send(["ok": true])
    }

    private func enqueue(_ approval: PendingApproval, session: AgentSession, client: LocalHTTPConnection,
                         wait: Bool, claude: Bool) {
        guard !approval.id.isEmpty, approval.id.utf8.count <= 256 else {
            client.send("400 Bad Request", ["error": "Invalid approval ID"])
            return
        }
        guard !state.pendingApprovals.contains(where: { $0.id == approval.id }) else {
            client.send("409 Conflict", ["error": "Approval ID already pending"])
            return
        }
        guard state.pendingApprovals.count < 32 else {
            client.send("429 Too Many Requests", ["error": "Approval queue full"])
            return
        }

        var session = session
        session.state = .waitingApproval
        state.upsertWebhookSession(session, notify: false)
        guard wait else {
            state.enqueueApproval(approval)
            client.send(["ok": true, "sessionId": session.id, "approvalId": approval.id])
            return
        }
        let id = approval.id
        state.enqueueApproval(approval) { [weak client] decision in
            if claude {
                client?.send(["hookSpecificOutput": [
                    "hookEventName": "PermissionRequest",
                    "decision": ["behavior": decision.rawValue]
                ]])
            } else {
                client?.send(["ok": true, "approvalId": id, "decision": decision.rawValue])
            }
        }
        client.waitForApproval(timeout: approvalTimeout) { [weak state] in
            state?.resolveApproval(id: id, decision: .deny, silent: true)
        }
    }

    private struct PushedQuota: Decodable {
        let percent5h: Int
        let percent7d: Int
        let reset5h: String?
        let reset7d: String?
        let provider: AgentSource?
    }

    private func handleQuotaUpdate(body: Data, client: LocalHTTPConnection) {
        guard let input = try? JSONDecoder().decode(PushedQuota.self, from: body),
              (0...100).contains(input.percent5h), (0...100).contains(input.percent7d) else {
            client.send("400 Bad Request", ["error": "Expected percent5h and percent7d used (0...100)"])
            return
        }
        let provider = input.provider ?? .webhook
        func window(_ label: String, _ used: Int, _ reset: String?) -> QuotaWindow {
            QuotaWindow(label: label, percentUsed: used, percentRemaining: 100 - used,
                        displayValue: "\(100 - used)%", resetCountdown: reset ?? "")
        }
        state.updateQuota(QuotaSnapshot(
            shortWindow: window("5h", input.percent5h, input.reset5h),
            longWindow: window("7d", input.percent7d, input.reset7d),
            groups: [],
            provider: provider,
            sourceLabel: "\(provider.rawValue) 自定义额度",
            isOfficial: false,
            lastUpdated: Date()
        ))
        client.send(["ok": true])
    }

    private func summarizeToolInput(_ input: [String: Any]) -> String {
        if let cmd = input["command"] as? String { return cmd }
        if let path = input["file_path"] as? String { return path }
        if let path = input["path"] as? String { return path }
        if let pattern = input["pattern"] as? String { return pattern }
        if let url = input["url"] as? String { return url }
        return ""
    }
}
