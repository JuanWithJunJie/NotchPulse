import Foundation

/// Only usage samples are cached. Rolling cutoffs are evaluated each refresh, even if logs are idle.
actor LocalQuotaReader {
    private struct Sample {
        let date: Date
        let count: Int
    }

    private struct ClaudeFile {
        let modified: Date
        let size: Int
        let samples: [String: Sample]
    }
    private var claudeFiles: [URL: ClaudeFile] = [:]

    private func recentFiles(_ directory: URL, ext: String, since: Date) -> [(URL, Date, Int)] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                     includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { file in
            guard file.pathExtension == ext, let metadata = try? file.resourceValues(forKeys: keys),
                  metadata.isRegularFile == true, let date = metadata.contentModificationDate,
                  date >= since, let size = metadata.fileSize else { return nil }
            return (file, date, size)
        }
    }

    func codex(home: URL, now: Date) -> QuotaSnapshot? {
        let directory = home.appendingPathComponent(".codex/sessions")
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles]) else { return nil }
        var latest: [(URL, Date)] = []
        let cutoff = now.addingTimeInterval(-14 * 86_400)
        for case let file as URL in files {
            if Task.isCancelled { return nil }
            guard file.pathExtension == "jsonl", let metadata = try? file.resourceValues(forKeys: keys),
                  metadata.isRegularFile == true, let modified = metadata.contentModificationDate,
                  modified >= cutoff else { continue }
            latest.append((file, modified))
            latest.sort { $0.1 > $1.1 }
            if latest.count > 5 { latest.removeLast() }
        }
        var best: QuotaSnapshot?
        for (file, modified) in latest {
            guard !Task.isCancelled, let window = TranscriptWindow(file: file) else { continue }
            for line in window.recent.reversed() {
                guard let object = QuotaParser.object(line), object["type"] as? String == "event_msg",
                      let payload = object["payload"] as? QuotaParser.Object,
                      payload["type"] as? String == "token_count",
                      let limits = payload["rate_limits"] as? QuotaParser.Object else { continue }
                let date = QuotaParser.date(object["timestamp"]) ?? modified
                guard date >= cutoff, date <= now.addingTimeInterval(5), date > (best?.lastUpdated ?? .distantPast),
                      var snapshot = QuotaParser.codexLimits(limits, now: now) else { continue }
                snapshot.lastUpdated = date
                best = snapshot
                break
            }
        }
        return best
    }

    func claude(home: URL, now: Date) -> QuotaSnapshot? {
        let directory = home.appendingPathComponent(".claude/projects")
        let projects = (try? FileManager.default.contentsOfDirectory(at: directory,
                        includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let cutoff = now.addingTimeInterval(-7 * 86_400)
        var fresh: [URL: ClaudeFile] = [:]
        var usage: [String: Sample] = [:]
        for project in projects {
            guard (try? project.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            for (file, modified, size) in recentFiles(project, ext: "jsonl", since: cutoff) {
                if Task.isCancelled { return nil }
                let cached = claudeFiles[file]
                if let cached, cached.modified == modified, cached.size == size {
                    fresh[file] = cached
                } else if let samples = readClaude(file, cutoff: cutoff, modified: modified) {
                    fresh[file] = ClaudeFile(modified: modified, size: size, samples: samples)
                }
                if let samples = fresh[file]?.samples {
                    usage.merge(samples) { $0.date > $1.date ? $0 : $1 }
                }
            }
        }
        claudeFiles = fresh
        return snapshot(.claudeCode, samples: Array(usage.values), now: now)
    }

    /// Decode complete records in chunks. Don't retain a whole transcript or its prompt text.
    private func readClaude(_ file: URL, cutoff: Date, modified: Date) -> [String: Sample]? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var samples: [String: Sample] = [:]
        var line = Data()
        var skip = false
        var row = 0
        func record() {
            row += 1
            guard !skip, let object = QuotaParser.object(line), object["type"] as? String == "assistant",
                  let message = object["message"] as? QuotaParser.Object,
                  let fields = message["usage"] as? QuotaParser.Object,
                  let count = tokens(fields, keys: ["input_tokens", "output_tokens",
                                                      "cache_creation_input_tokens", "cache_read_input_tokens"]) else { return }
            let date = QuotaParser.date(object["timestamp"]) ?? modified
            guard date >= cutoff else { return }
            let id = message["id"] as? String
            let key = id.flatMap { !$0.isEmpty && $0.utf8.count <= 256 ? $0 : nil } ?? "\(file.path):\(row)"
            samples[key] = Sample(date: date, count: count)
        }
        do {
            while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                if Task.isCancelled { return nil }
                var start = chunk.startIndex
                while start < chunk.endIndex {
                    let end = chunk[start...].firstIndex(of: 10) ?? chunk.endIndex
                    if line.count + end - start > 2 * 1024 * 1024 { skip = true }
                    if !skip { line.append(chunk[start..<end]) }
                    if end < chunk.endIndex {
                        record()
                        line.removeAll(keepingCapacity: true)
                        skip = false
                    }
                    start = end + 1
                }
            }
            if !line.isEmpty { record() }
        } catch { return nil }
        return samples
    }

    func deepSeek(home: URL, now: Date) -> QuotaSnapshot? {
        let directory = home.appendingPathComponent(".dsh/storages/session_projcache/sessions")
        let cutoff = now.addingTimeInterval(-7 * 86_400)
        var usage: [Sample] = []
        for (file, _, _) in recentFiles(directory, ext: "json", since: cutoff) {
            if Task.isCancelled { return nil }
            guard let data = QuotaClient.smallFile(file, limit: 8 * 1024 * 1024),
                  let record = QuotaParser.object(data)?["record"] as? QuotaParser.Object,
                  let rows = record["rows"] as? QuotaParser.Object else { continue }
            func value(_ key: String) -> QuotaParser.Object? {
                (rows[key] as? QuotaParser.Object)?["val"] as? QuotaParser.Object
            }
            guard let ms = QuotaParser.number(value("timeContext")?["lastMessageTime"]),
                  let totals = value("tokenUsage")?["totals"] as? QuotaParser.Object,
                  let count = tokens(totals, keys: ["uncachedInputTokens", "outputTokens",
                                                    "cacheReadTokens", "cacheWriteTokens"]) else { continue }
            usage.append(Sample(date: Date(timeIntervalSince1970: ms / 1000), count: count))
        }
        return snapshot(.deepseekHarness, samples: usage, now: now)
    }

    private func tokens(_ fields: QuotaParser.Object, keys: [String]) -> Int? {
        var total = 0
        var found = false
        for key in keys where fields[key] != nil {
            guard let value = QuotaParser.number(fields[key]), let count = Int(exactly: value),
                  (0...1_000_000_000_000).contains(count) else { return nil }
            total += count
            found = true
        }
        return found ? total : nil
    }

    private func snapshot(_ provider: AgentSource, samples: [Sample], now: Date) -> QuotaSnapshot? {
        var short = 0, week = 0
        var found = false
        for sample in samples {
            let age = now.timeIntervalSince(sample.date)
            guard age >= 0, age < 7 * 86_400 else { continue }
            guard sample.count <= Int.max - week else { return nil }
            week += sample.count
            if age < 5 * 3600 { short += sample.count }
            found = true
        }
        guard found else { return nil }
        func format(_ value: Int) -> String {
            if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
            if value >= 1000 { return String(format: "%.1fK", Double(value) / 1000) }
            return String(value)
        }
        let label = provider == .claudeCode ? "本地用量" : "活跃会话估算"
        let windows = [("5h", short), ("7d", week)].map { name, count in
            QuotaWindow(label: name, percentUsed: nil, percentRemaining: nil, displayValue: format(count), resetCountdown: "")
        }
        let items = windows.map { window in
            QuotaBucketDetail(id: "tokens_\(window.label)", name: "近 \(window.label) Token", window: "tokens_\(window.label)",
                              remainingFraction: 1, resetTime: nil, resetCountdown: "",
                              customDisplayValue: window.displayValue, subtitle: label)
        }
        return QuotaSnapshot(shortWindow: windows[0], longWindow: windows[1],
                             groups: [.init(name: "\(provider.rawValue) \(label)", buckets: items)],
                             provider: provider, sourceLabel: "\(provider.rawValue) Token", isOfficial: false,
                             lastUpdated: now, planBadge: label)
    }
}
