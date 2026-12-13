import Foundation

/// Fetches official Antigravity account quota using the documented `agy usage --json` CLI subcommand.
/// Polls on startup, every 90 seconds, and on debounced turn completion / manual refresh.
final class AgyQuotaService {
    private weak var state: AppState?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.notchpulse.agy-quota", qos: .utility)

    private var isFetching: Bool = false
    private var lastFetchAt: Date = .distantPast

    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    init(state: AppState) {
        self.state = state
    }

    func start() {
        refreshNow(force: true)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 90, repeating: 90)
        timer.setEventHandler { [weak self] in
            self?.refreshNow(force: false)
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func refreshNow(force: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            guard !self.isFetching else { return }
            if !force && Date().timeIntervalSince(self.lastFetchAt) < 25 {
                return
            }
            guard let agyPath = self.findAgyExecutable() else { return }

            self.isFetching = true
            defer {
                self.isFetching = false
                self.lastFetchAt = Date()
            }

            Task { @MainActor [weak self] in
                self?.state?.isRefreshingQuota = true
            }
            defer {
                Task { @MainActor [weak self] in
                    self?.state?.isRefreshingQuota = false
                }
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: agyPath)
            proc.arguments = ["usage", "--json"]
            // Ensure standard PATH so agy finds any helper shims cleanly
            var env = ProcessInfo.processInfo.environment
            let home = NSHomeDirectory()
            let extraPath = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            env["PATH"] = extraPath + ":" + (env["PATH"] ?? "")
            proc.environment = env

            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
            } catch {
                return
            }

            // Bounded wait (up to 20s) so slow network never wedges the worker queue
            let deadline = Date().addingTimeInterval(20)
            while proc.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.15)
            }
            if proc.isRunning {
                proc.terminate()
                return
            }

            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            guard let snapshot = self.parseUsageJSON(data) else { return }

            Task { @MainActor [weak self] in
                self?.state?.updateQuota(snapshot)
            }
        }
    }

    private func findAgyExecutable() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "\(home)/.gemini/antigravity/bin/agy"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func parseUsageJSON(_ data: Data) -> QuotaSnapshot? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let command = root["command"] as? [String: Any],
              let cmdData = command["data"] as? [String: Any],
              let rawGroups = cmdData["groups"] as? [[String: Any]] else {
            return nil
        }

        let now = Date()
        var parsedGroups: [QuotaGroupDetail] = []

        var primary5h: QuotaBucketDetail?
        var primaryWeekly: QuotaBucketDetail?

        for g in rawGroups {
            let groupName = g["name"] as? String ?? "Models"
            let rawBuckets = g["buckets"] as? [[String: Any]] ?? []
            var buckets: [QuotaBucketDetail] = []

            for b in rawBuckets {
                let id = b["id"] as? String ?? UUID().uuidString
                let name = b["name"] as? String ?? ""
                let window = (b["window"] as? String ?? "").lowercased()
                let frac = (b["remaining_fraction"] as? Double)
                    ?? Double(b["remaining_fraction"] as? Int ?? 1)
                let clampedFrac = max(0.0, min(1.0, frac))

                let resetStr = b["reset_time"] as? String
                let resetDate = resetStr.flatMap { parseDate($0) }
                let validReset = resetDate.flatMap { $0.timeIntervalSince1970 > 1_000_000 ? $0 : nil }
                let countdown = validReset.map { formatCountdown(until: $0, from: now) } ?? "满额"

                let detail = QuotaBucketDetail(
                    id: id,
                    name: name,
                    window: window,
                    remainingFraction: clampedFrac,
                    resetTime: validReset,
                    resetCountdown: countdown
                )
                buckets.append(detail)

                // Prioritize Gemini Models (or first group) for the compact top-left notch bar
                let isGemini = groupName.lowercased().contains("gemini") || id.lowercased().contains("gemini")
                if window == "5h" && (primary5h == nil || isGemini) {
                    primary5h = detail
                } else if window == "weekly" && (primaryWeekly == nil || isGemini) {
                    primaryWeekly = detail
                }
            }

            if !buckets.isEmpty {
                parsedGroups.append(QuotaGroupDetail(name: groupName, buckets: buckets))
            }
        }

        guard let b5 = primary5h ?? parsedGroups.first?.buckets.first,
              let bW = primaryWeekly ?? parsedGroups.first?.buckets.last else {
            return nil
        }

        return QuotaSnapshot(
            shortWindow: QuotaWindow(
                label: "5h",
                percentUsed: b5.usedPercent,
                percentRemaining: b5.remainingPercent,
                displayValue: "\(b5.remainingPercent)%",
                resetCountdown: b5.resetCountdown
            ),
            longWindow: QuotaWindow(
                label: "7d",
                percentUsed: bW.usedPercent,
                percentRemaining: bW.remainingPercent,
                displayValue: "\(bW.remainingPercent)%",
                resetCountdown: bW.resetCountdown
            ),
            groups: parsedGroups,
            provider: .antigravity,
            sourceLabel: "Antigravity 官方额度",
            isOfficial: true,
            lastUpdated: now
        )
    }

    private func parseDate(_ raw: String) -> Date? {
        isoFrac.date(from: raw) ?? isoBasic.date(from: raw)
    }

    private func formatCountdown(until target: Date, from now: Date) -> String {
        let diff = max(0, Int(target.timeIntervalSince(now)))
        if diff == 0 { return "即将重置" }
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
