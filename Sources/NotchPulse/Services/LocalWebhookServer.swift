import Foundation
import Network

final class LocalWebhookServer {
    private weak var state: AppState?
    private let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.notchpulse.http-server", qos: .userInitiated)

    init(state: AppState, port: UInt16 = 17890) {
        self.state = state
        self.port = port
    }

    func start() {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
            let listener = try NWListener(using: params, on: nwPort)

            listener.stateUpdateHandler = { [weak self] newState in
                Task { @MainActor in
                    switch newState {
                    case .ready:
                        self?.state?.serverRunning = true
                    case .failed, .cancelled:
                        self?.state?.serverRunning = false
                    default:
                        break
                    }
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }

            listener.start(queue: queue)
            self.listener = listener
        } catch {
            Task { @MainActor [weak self] in
                self?.state?.serverRunning = false
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data { accumulated.append(data) }

            if let separator = Data("\r\n\r\n".utf8).range(in: accumulated) {
                let headerData = accumulated[..<separator.lowerBound]
                let bodyStart = separator.upperBound
                let headerString = String(data: headerData, encoding: .utf8) ?? ""
                let contentLength = self.parseContentLength(from: headerString)
                let currentBodyLength = accumulated.count - bodyStart

                if currentBodyLength >= contentLength || isComplete {
                    let bodyData = accumulated.subdata(in: bodyStart..<min(accumulated.count, bodyStart + max(0, contentLength)))
                    self.routeRequest(headerString: headerString, body: bodyData, connection: connection)
                    return
                }
            }

            if isComplete {
                connection.cancel()
            } else {
                self.receiveHTTPRequest(on: connection, buffer: accumulated)
            }
        }
    }

    private func parseContentLength(from headers: String) -> Int {
        for line in headers.split(separator: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(val) ?? 0
            }
        }
        return 0
    }

    private func routeRequest(headerString: String, body: Data, connection: NWConnection) {
        let firstLine = headerString.split(separator: "\r\n").first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendJSON(connection: connection, status: "400 Bad Request", payload: ["error": "Malformed request"])
            return
        }

        let method = String(parts[0]).uppercased()
        let path = String(parts[1]).split(separator: "?").first.map(String.init) ?? "/"

        switch (method, path) {
        case ("GET", "/api/status"), ("GET", "/health"):
            Task { @MainActor [weak self] in
                guard let state = self?.state else {
                    self?.sendJSON(connection: connection, status: "200 OK", payload: ["ok": true])
                    return
                }
                let sessionSummaries: [[String: Any]] = state.sessions.map { s in
                    [
                        "id": s.id,
                        "title": s.title,
                        "source": s.source.rawValue,
                        "state": s.state.rawValue,
                        "eventToken": s.eventToken ?? ""
                    ]
                }
                let response: [String: Any] = [
                    "ok": true,
                    "port": Int(state.serverPort),
                    "sessionsCount": state.sessions.count,
                    "pendingApprovalsCount": state.pendingApprovals.count,
                    "soundEnabled": state.soundEnabled,
                    "soundTheme": state.soundTheme.rawValue,
                    "lastSound": SoundService.shared.lastPlayedDescription,
                    "lastTransition": state.lastTransitionLog,
                    "quota": [
                        "source": state.quota.sourceLabel,
                        "5h": state.quota.shortWindow.displayValue,
                        "7d": state.quota.longWindow.displayValue
                    ],
                    "sessions": sessionSummaries
                ]
                self?.sendJSON(connection: connection, status: "200 OK", payload: response)
            }

        case ("POST", "/api/event"):
            handleGenericEvent(body: body, connection: connection)

        case ("POST", "/api/claude-hook"):
            handleClaudeHook(body: body, connection: connection)

        case ("POST", "/api/quota"):
            handleQuotaUpdate(body: body, connection: connection)

        default:
            sendJSON(connection: connection, status: "404 Not Found", payload: ["error": "Not found", "path": path])
        }
    }

    private func handleGenericEvent(body: Data, connection: NWConnection) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            sendJSON(connection: connection, status: "400 Bad Request", payload: ["error": "Invalid JSON"])
            return
        }

        let sessionId = json["sessionId"] as? String ?? json["id"] as? String ?? "webhook-default"
        let title = json["title"] as? String ?? "Webhook Session"
        let sourceRaw = json["source"] as? String ?? "Webhook"
        let source = AgentSource(rawValue: sourceRaw) ?? .webhook
        let secondaryBadge = json["secondaryBadge"] as? String ?? json["terminal"] as? String
        let promptPreview = json["prompt"] as? String ?? json["promptPreview"] as? String ?? ""
        let currentAction = json["action"] as? String ?? json["currentAction"] as? String ?? "Processing..."
        let stateRaw = json["state"] as? String ?? "running"
        let jumpApp = json["jumpTargetApp"] as? String ?? secondaryBadge ?? "iTerm2"
        let jumpHint = json["jumpWindowHint"] as? String

        let tasksArr = json["tasks"] as? [[String: Any]] ?? []
        let tasks: [TaskStep] = tasksArr.enumerated().compactMap { idx, item in
            guard let t = item["title"] as? String else { return nil }
            let st = item["status"] as? String ?? "pending"
            return TaskStep(id: "\(sessionId)-task-\(idx)", title: t, status: TaskStepStatus(rawStatus: st))
        }

        let activityState = SessionActivityState(rawValue: stateRaw) ?? .running

        let session = AgentSession(
            id: sessionId,
            title: title,
            source: source,
            secondaryBadge: secondaryBadge,
            promptPreview: promptPreview,
            currentAction: currentAction,
            pendingHumanPrompt: json["pendingHumanPrompt"] as? String,
            tasks: tasks,
            state: activityState,
            startedAt: Date(),
            updatedAt: Date(),
            jumpTargetApp: jumpApp,
            jumpWindowHint: jumpHint
        )

        // Optional approval request attached to the event
        let approvalDict = json["approval"] as? [String: Any]
        let waitForApproval = approvalDict?["wait"] as? Bool ?? false

        Task { @MainActor [weak self] in
            self?.state?.upsertWebhookSession(session)

            if let approvalDict {
                let approval = PendingApproval(
                    id: approvalDict["id"] as? String ?? UUID().uuidString,
                    sessionId: sessionId,
                    title: approvalDict["title"] as? String ?? "待审批操作",
                    detail: approvalDict["detail"] as? String ?? "",
                    toolName: approvalDict["toolName"] as? String,
                    targetApp: approvalDict["targetApp"] as? String ?? jumpApp
                )

                if waitForApproval {
                    self?.enqueueBlockingApproval(approval, connection: connection, isClaudeFormat: false)
                    return
                } else {
                    self?.state?.enqueueApproval(approval)
                }
            }

            self?.sendJSON(connection: connection, status: "200 OK", payload: ["ok": true, "sessionId": sessionId])
        }
    }

    private func handleClaudeHook(body: Data, connection: NWConnection) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            sendJSON(connection: connection, status: "400 Bad Request", payload: ["error": "Invalid Claude hook JSON"])
            return
        }

        let eventName = json["hook_event_name"] as? String ?? "Notification"
        let sessionId = "claude-" + (json["session_id"] as? String ?? "default")
        let cwd = json["cwd"] as? String ?? ""
        let folderName = cwd.isEmpty ? "Claude Code" : URL(fileURLWithPath: cwd).lastPathComponent
        let toolName = json["tool_name"] as? String ?? ""
        let toolInput = json["tool_input"] as? [String: Any] ?? [:]

        Task { @MainActor [weak self] in
            guard let self, let state = self.state else { return }

            var existing = state.sessions.first(where: { $0.id == sessionId }) ?? AgentSession(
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
                jumpWindowHint: folderName
            )

            existing.updatedAt = Date()

            switch eventName {
            case "UserPromptSubmit":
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
                if toolName == "TodoWrite", let todos = toolInput["todos"] as? [[String: Any]] {
                    existing.state = .running
                    existing.pendingHumanPrompt = nil
                    existing.tasks = todos.enumerated().compactMap { idx, item in
                        let content = item["content"] as? String ?? item["title"] as? String ?? ""
                        guard !content.isEmpty else { return nil }
                        let st = item["status"] as? String ?? "pending"
                        return TaskStep(id: "\(sessionId)-todo-\(idx)", title: content, status: TaskStepStatus(rawStatus: st))
                    }
                    existing.currentAction = "更新任务进度 (\(existing.doneCount)/\(existing.tasks.count))"
                } else if toolName == "TaskCreate" {
                    existing.state = .running
                    let subject = (toolInput["subject"] as? String) ?? (toolInput["description"] as? String) ?? ""
                    if !subject.isEmpty {
                        existing.tasks.append(TaskStep(id: "\(sessionId)-task-\(existing.tasks.count)", title: subject, status: .pending))
                    }
                } else if toolName == "TaskUpdate" {
                    existing.state = .running
                    let stRaw = toolInput["status"] as? String
                    if let tid = toolInput["taskId"] as? String, let idx = Int(tid), idx > 0, idx - 1 < existing.tasks.count, let stRaw {
                        existing.tasks[idx - 1].status = TaskStepStatus(rawStatus: stRaw)
                    }
                } else if toolName == "AskUserQuestion" {
                    let q = ((toolInput["questions"] as? [[String: Any]])?.first?["question"] as? String)
                        ?? "Claude Code 正在等你回答问题"
                    existing.state = .waitingApproval
                    existing.pendingHumanPrompt = q
                    existing.currentAction = "等待回答：\(q)"
                } else if toolName == "ExitPlanMode" {
                    let q = "Claude Code 已完成方案规划，等待你确认执行"
                    existing.state = .waitingApproval
                    existing.pendingHumanPrompt = q
                    existing.currentAction = q
                } else {
                    existing.state = .running
                    existing.pendingHumanPrompt = nil
                    let detail = self.summarizeToolInput(toolName: toolName, input: toolInput)
                    existing.currentAction = detail.isEmpty ? "调用工具 \(toolName)" : "\(toolName): \(detail)"
                }

            case "PostToolUse":
                existing.state = .running
                existing.pendingHumanPrompt = nil
                if !toolName.isEmpty {
                    existing.currentAction = "已完成 \(toolName)"
                }

            case "PermissionRequest":
                let detail = self.summarizeToolInput(toolName: toolName, input: toolInput)
                existing.state = .waitingApproval
                existing.currentAction = "等待审批：\(toolName)"
                state.upsertWebhookSession(existing)

                let approval = PendingApproval(
                    sessionId: sessionId,
                    title: "审批请求 · \(folderName)",
                    detail: detail.isEmpty ? "允许 Claude Code 执行 \(toolName)？" : detail,
                    toolName: toolName.isEmpty ? "Tool" : toolName,
                    targetApp: "iTerm2"
                )
                self.enqueueBlockingApproval(approval, connection: connection, isClaudeFormat: true)
                return

            case "Stop", "TaskCompleted":
                existing.state = .completed
                existing.currentAction = "本轮任务已完成"

            default:
                if let msg = json["message"] as? String {
                    existing.currentAction = msg
                }
            }

            state.upsertWebhookSession(existing)
            self.sendJSON(connection: connection, status: "200 OK", payload: ["ok": true])
        }
    }

    @MainActor
    private func enqueueBlockingApproval(
        _ approval: PendingApproval,
        connection: NWConnection,
        isClaudeFormat: Bool
    ) {
        var resolved = false

        let finish: (ApprovalDecision) -> Void = { [weak self] decision in
            guard !resolved else { return }
            resolved = true
            if isClaudeFormat {
                let payload: [String: Any] = [
                    "hookSpecificOutput": [
                        "hookEventName": "PermissionRequest",
                        "decision": [
                            "behavior": decision == .allow ? "allow" : "deny"
                        ]
                    ]
                ]
                self?.sendJSON(connection: connection, status: "200 OK", payload: payload)
            } else {
                self?.sendJSON(connection: connection, status: "200 OK", payload: [
                    "ok": true,
                    "approvalId": approval.id,
                    "decision": decision.rawValue
                ])
            }
        }

        state?.enqueueApproval(approval, onResolve: finish)

        // Safety timeout so hook scripts never hang forever (120 seconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            guard !resolved else { return }
            self?.state?.resolveApproval(id: approval.id, decision: .deny)
        }
    }

    private func handleQuotaUpdate(body: Data, connection: NWConnection) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            sendJSON(connection: connection, status: "400 Bad Request", payload: ["error": "Invalid JSON"])
            return
        }

        let p5 = json["percent5h"] as? Int ?? 0
        let r5 = json["reset5h"] as? String ?? "5h00m"
        let p7 = json["percent7d"] as? Int ?? 0
        let r7 = json["reset7d"] as? String ?? "7d00h"

        let providerRaw = json["provider"] as? String ?? "Antigravity"
        let provider = AgentSource(rawValue: providerRaw) ?? .antigravity
        let clamped5 = max(0, min(100, p5))
        let clamped7 = max(0, min(100, p7))
        let snapshot = QuotaSnapshot(
            shortWindow: QuotaWindow(label: "5h", percentUsed: clamped5, percentRemaining: 100 - clamped5, displayValue: "\(100 - clamped5)%", resetCountdown: r5),
            longWindow: QuotaWindow(label: "7d", percentUsed: clamped7, percentRemaining: 100 - clamped7, displayValue: "\(100 - clamped7)%", resetCountdown: r7),
            groups: [],
            provider: provider,
            sourceLabel: "\(provider.rawValue) 官方额度",
            isOfficial: true,
            lastUpdated: Date()
        )

        Task { @MainActor [weak self] in
            self?.state?.updateQuota(snapshot)
            self?.sendJSON(connection: connection, status: "200 OK", payload: ["ok": true])
        }
    }

    private func summarizeToolInput(toolName: String, input: [String: Any]) -> String {
        if let cmd = input["command"] as? String { return cmd }
        if let path = input["file_path"] as? String { return URL(fileURLWithPath: path).lastPathComponent }
        if let path = input["path"] as? String { return path }
        if let pattern = input["pattern"] as? String { return pattern }
        if let url = input["url"] as? String { return url }
        return ""
    }

    private func sendJSON(connection: NWConnection, status: String, payload: [String: Any]) {
        let jsonData = (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data("{}".utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(jsonData.count)\r\nConnection: close\r\n\r\n"
        var responseData = Data(header.utf8)
        responseData.append(jsonData)

        connection.send(content: responseData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

private extension Data {
    func range(in haystack: Data) -> Range<Data.Index>? {
        haystack.range(of: self)
    }
}
