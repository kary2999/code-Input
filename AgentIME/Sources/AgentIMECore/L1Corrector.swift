import Foundation

/// L1: local typo / common misspelling correction. No network.
public struct LocalCorrector: Correcting, Sendable {
    private let map: [String: String]

    public init(extra: [String: String] = [:]) {
        var base: [String: String] = [
            // English common
            "teh": "the",
            "recieve": "receive",
            "seperate": "separate",
            "occured": "occurred",
            "definately": "definitely",
            "accomodate": "accommodate",
            "enviroment": "environment",
            "dependancy": "dependency",
            "paramter": "parameter",
            "fucntion": "function",
            "reutrn": "return",
            // Chinese / pinyin-ish / work slang typos
            "提测单": "提测单",
            "幂等锁失效": "幂等锁失效",
            "redis锁": "Redis 锁",
            "Redis锁": "Redis 锁",
            "goroutine泄露": "goroutine 泄漏",
            "goroutine泄漏": "goroutine 泄漏",
            "选则": "选择",
            "帐号": "账号",
            "登陆": "登录",
            "必须的": "必需的",
            "做一下优化看看": "优化并验证效果",
            "帮我看下": "请排查",
            "搞一下": "请处理",
            "在看下": "再看下",
            "按装": "安装",
            "编绎": "编译",
            "部属": "部署",
            "复盖": "覆盖",
            "权鉴": "鉴权",
            "鉴权权": "鉴权",
            "幂等性锁": "幂等锁",
            "提测报告": "提测报告",
            "回滚回滚": "回滚",
            "数据库据": "数据库",
            "字段段": "字段",
            "报错错": "报错",
            "请请": "请",
            "的的": "的",
            "怎么办那": "怎么办呢",
            "怎么半": "怎么办",
            "没有效果": "未达到预期效果",
            "优化一下看看": "优化并验证效果",
        ]
        for (k, v) in extra { base[k] = v }
        self.map = base
    }

    public func correct(_ input: String) -> OptimizeResult? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = map[trimmed], exact != trimmed {
            return OptimizeResult(text: exact, level: "L1", note: "纠错")
        }

        // Substring replacements (Chinese phrases / multi-byte keys), longest key first
        var text = trimmed
        let keys = map.keys.sorted { $0.count > $1.count }
        var changed = false
        for key in keys where key.count >= 2 {
            if text.contains(key), let value = map[key], value != key {
                text = text.replacingOccurrences(of: key, with: value)
                changed = true
            }
        }

        // Word-level English corrections
        let parts = text.split(separator: " ", omittingEmptySubsequences: false)
        let fixed: [String] = parts.map { token in
            let raw = String(token)
            let key = raw.lowercased()
            if let v = map[key] {
                changed = true
                return v
            }
            if let v = map[raw] {
                changed = true
                return v
            }
            return raw
        }
        text = fixed.joined(separator: " ")
        guard changed, text != trimmed else { return nil }
        return OptimizeResult(text: text, level: "L1", note: "纠错")
    }
}
