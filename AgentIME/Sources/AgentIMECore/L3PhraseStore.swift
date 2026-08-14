import Foundation

/// L3: local frequent-phrase fuzzy expand. Stored under Application Support.
public final class LocalPhraseStore: PhraseStoreing, @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var items: [Item]

    public struct Item: Codable, Sendable {
        var phrase: String
        var expansion: String
        var count: Int
        var updatedAt: TimeInterval
    }

    public init(fileURL: URL? = nil) {
        let url = fileURL ?? LocalPhraseStore.defaultURL()
        self.fileURL = url
        self.items = LocalPhraseStore.load(from: url)
        if items.isEmpty {
            items = LocalPhraseStore.seed()
            persist()
        }
    }

    public static func defaultURL() -> URL {
        let fm = FileManager.default
        if let root = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let dir = root.appendingPathComponent("AgentIME", isDirectory: true)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                return dir.appendingPathComponent("phrases.json")
            } catch {
                // fall through
            }
        }
        // Fallback: beside executable / tmp (sandbox or permission issues)
        let fallback = fm.temporaryDirectory.appendingPathComponent("AgentIME", isDirectory: true)
        try? fm.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback.appendingPathComponent("phrases.json")
    }

    public func matches(query: String, limit: Int) -> [(phrase: String, expansion: String, score: Double)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        lock.lock()
        defer { lock.unlock() }

        var scored: [(Item, Double)] = []
        for item in items {
            let p = item.phrase.lowercased()
            let e = item.expansion.lowercased()
            var score = 0.0
            if p == q || e == q { score = 100 + Double(item.count) }
            else if p.hasPrefix(q) || e.hasPrefix(q) { score = 80 + Double(item.count) }
            else if p.contains(q) || e.contains(q) { score = 50 + Double(item.count) }
            else if fuzzyContains(haystack: p, needle: q) || fuzzyContains(haystack: e, needle: q) {
                score = 30 + Double(item.count)
            }
            if score > 0 { scored.append((item, score)) }
        }
        scored.sort { $0.1 > $1.1 }
        return scored.prefix(limit).map { ($0.0.phrase, $0.0.expansion, $0.1) }
    }

    public func recordUsage(phrase: String, expansion: String) {
        lock.lock()
        defer { lock.unlock() }
        if let idx = items.firstIndex(where: { $0.phrase == phrase && $0.expansion == expansion }) {
            items[idx].count += 1
            items[idx].updatedAt = Date().timeIntervalSince1970
        } else {
            items.append(Item(phrase: phrase, expansion: expansion, count: 1, updatedAt: Date().timeIntervalSince1970))
        }
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // Local store failure must not crash IME
            fputs("AgentIME phrase persist failed: \(error)\n", stderr)
        }
    }

    private static func load(from url: URL) -> [Item] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    private static func seed() -> [Item] {
        let now = Date().timeIntervalSince1970
        return [
            Item(phrase: "提测", expansion: "请根据当前分支改动生成提测报告（QA版+开发版），列出接口/SQL/脚本影响与自测结果", count: 5, updatedAt: now),
            Item(phrase: "tice", expansion: "请根据当前分支改动生成提测报告（QA版+开发版），列出接口/SQL/脚本影响与自测结果", count: 5, updatedAt: now),
            Item(phrase: "幂等", expansion: "排查订单创建 Redis 幂等锁是否失效：先只读定位根因，再给出最小修复方案与验收步骤", count: 4, updatedAt: now),
            Item(phrase: "mideng", expansion: "排查订单创建 Redis 幂等锁是否失效：先只读定位根因，再给出最小修复方案与验收步骤", count: 4, updatedAt: now),
            Item(phrase: "看日志", expansion: "只读排查：根据 trace_id 串联相关服务日志，给出根因假设与下一步验证命令，不改代码", count: 3, updatedAt: now),
            Item(phrase: "kanrizhi", expansion: "只读排查：根据 trace_id 串联相关服务日志，给出根因假设与下一步验证命令，不改代码", count: 3, updatedAt: now),
            Item(phrase: "加字段", expansion: "给指定表增加字段：写 goose migration（禁外键），更新 GORM model 与 repo，补单测", count: 3, updatedAt: now),
            Item(phrase: "报错", expansion: "请把业务错误改为 xerror.New(errno.Xxx)，禁止 errors.New 裸字符串；说明错误码含义", count: 2, updatedAt: now),
        ]
    }

    private func fuzzyContains(haystack: String, needle: String) -> Bool {
        guard !needle.isEmpty else { return true }
        var i = haystack.startIndex
        for ch in needle {
            guard let found = haystack[i...].firstIndex(of: ch) else { return false }
            i = haystack.index(after: found)
        }
        return true
    }
}
