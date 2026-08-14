import Foundation

/// 用户选词频率：高频词在候选里加权置顶（开发常用词）。
public final class UserFreqStore: @unchecked Sendable {
    public static let shared = UserFreqStore()

    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    private let url: URL

    private init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodeIME", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("user_freq.json")
        load()
    }

    public func bonus(for word: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let n = counts[word] ?? 0
        guard n > 0 else { return 0 }
        // 每次选用 + 很大权重，保证压过普通词频
        return min(n, 500) * 200_000
    }

    public func record(word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return }
        lock.lock()
        counts[w, default: 0] += 1
        let snap = counts
        lock.unlock()
        save(snap)
    }

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Int] else { return }
        counts = obj
    }

    private func save(_ snap: [String: Int]) {
        guard let data = try? JSONSerialization.data(withJSONObject: snap) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
