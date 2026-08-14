import Foundation

/// Offline pinyin / 简拼 → Chinese.
public final class PinyinEngine: @unchecked Sendable {
    public struct Entry: Sendable {
        public let key: String      // full pinyin without spaces, e.g. nihao
        public let jianpin: String  // initials, e.g. nh
        public let word: String
        public let weight: Int
    }

    private let byFull: [Entry]     // sorted by key
    private let byJian: [Entry]     // sorted by jianpin
    private let exact: [String: [Entry]] // key → entries
    private let lock = NSLock()

        private static let syllables: Set<String> = {
            let raw = "a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu ca cai can cang cao ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo e ei en eng er fa fan fang fei fen feng fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun ka kai kan kang kao ke ken keng kong kou ku kua kuai kuan kuang kui kun kuo la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu long lou lu luan lue lun luo lv ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nue nuo nv o ou pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo ta tai tan tang tao te teng ti tian tiao tie ting tong tou tu tuan tui tun tuo wa wai wan wang wei wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo"
            return Set(raw.split(separator: " ").map(String.init))
        }()

    public init(lexiconURL: URL? = nil) {
        var loaded: [Entry] = []
        if let url = lexiconURL ?? PinyinEngine.locateLexicon(),
           let main = PinyinEngine.loadAny(from: url) {
            loaded = main
            let msg = "CodeIME pinyin lexicon: \(main.count) from \(url.path)"
            NSLog("%@", msg)
            Self.appendDebugLog(msg)
        } else {
            loaded = PinyinEngine.builtinSeed()
            let msg = "CodeIME pinyin FALLBACK seed (\(loaded.count)) — words.lex missing"
            NSLog("%@", msg)
            Self.appendDebugLog(msg)
        }
        if let custom = PinyinEngine.locateCustom(), let extra = PinyinEngine.loadAny(from: custom) {
            loaded.append(contentsOf: extra)
            NSLog("CodeIME pinyin custom: \(extra.count)")
        }
        self.byFull = loaded.sorted { $0.key < $1.key }
        self.byJian = loaded.sorted {
            if $0.jianpin == $1.jianpin { return $0.weight > $1.weight }
            return $0.jianpin < $1.jianpin
        }
        var map: [String: [Entry]] = [:]
        map.reserveCapacity(loaded.count)
        for e in loaded {
            map[e.key, default: []].append(e)
        }
        for k in map.keys {
            map[k]?.sort { $0.weight > $1.weight }
        }
        self.exact = map
    }

    /// Preedit like 简体拼音: solid Chinese + unfinished pinyin rest.
    public func sentencePreview(for raw: String, maxWords: Int = 12) -> (solid: String, rest: String) {
        let q0 = raw.lowercased().filter { $0.isLetter }
        guard !q0.isEmpty else { return ("", "") }
        lock.lock()
        defer { lock.unlock() }
        var q = q0
        var solid = ""
        for _ in 0..<maxWords {
            let hits = composeUnlocked(for: q, limit: 5)
            guard let best = hits.first else { break }
            let consumed = q.count - best.remainder.count
            guard consumed > 0, !best.text.isEmpty, Self.isCJK(best.text) else { break }
            solid += best.text
            q = best.remainder
            if q.isEmpty { break }
            // Incomplete tail that only matches as "whole word with empty rem" already consumed above.
        }
        return (solid, q)
    }

    /// Sentence-friendly candidates: first word + pinyin remainder (never returns raw latin as text).
    public func compose(for raw: String, limit: Int = 9) -> [OptimizeResult] {
        let q = raw.lowercased().filter { $0.isLetter }
        guard !q.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        return composeUnlocked(for: q, limit: limit)
    }

    private func composeUnlocked(for q: String, limit: Int) -> [OptimizeResult] {
        var scored: [(OptimizeResult, Int)] = []
        let cleanSyl = Self.isCleanSyllableSegmentation(q)
        let progOn = CodeSettings.programmingLexiconEnabled
        let freqOn = CodeSettings.frequencyRankingEnabled
        var hasExactFullKey = false

        // 0) 整键精确命中（sm/api/redis 等缩写必须压过「整句」拆音节）
        if let entries = exact[q] {
            hasExactFullKey = true
            for e in entries.prefix(6) where allowEntry(e, programmingOn: progOn) {
                let bonus = 50_000_000 + e.weight + freqBonus(e.word, enabled: freqOn)
                let kind = Self.isCJK(e.word) ? "精确" : "缩写"
                scored.append((
                    OptimizeResult(text: e.word, level: "PY", note: kind, remainder: ""),
                    bonus
                ))
            }
        }

        // A) Left-greedy words on syllable boundaries
        let syls = Self.segmentSyllables(q)
        if !syls.isEmpty {
            let maxEnd = min(syls.count, 8)
            for end in stride(from: maxEnd, through: 1, by: -1) {
                let key = syls[0..<end].joined()
                guard key.count >= 1, let entries = exact[key] else { continue }
                if end == 1 && syls.count > 1 && key.count <= 1 { continue }
                let rem = syls[end..<syls.count].joined()
                for e in entries.prefix(2) where allowEntry(e, programmingOn: progOn) {
                    let bonus = key.count * 1_000_000 + end * 50_000 + e.weight
                        + (rem.isEmpty ? 1000 : 0) + freqBonus(e.word, enabled: freqOn)
                    let note = rem.isEmpty ? "全拼" : "余 \(rem)"
                    scored.append((
                        OptimizeResult(text: e.word, level: "PY", note: note, remainder: rem),
                        bonus
                    ))
                }
            }
        }

        // B) Incomplete single-word: lexicon key hasPrefix query
        if q.count <= 24 {
            for i in prefixRange(in: byFull, key: \.key, prefix: q) {
                let e = byFull[i]
                guard allowEntry(e, programmingOn: progOn) else { continue }
                let bonus = score(entry: e, query: q) + freqBonus(e.word, enabled: freqOn)
                let kind = e.key == q ? "全拼" : "全拼 \(e.key)"
                scored.append((
                    OptimizeResult(text: e.word, level: "PY", note: kind, remainder: ""),
                    bonus
                ))
            }
        }

        // C) 简拼：2–3 字母始终开（sm/wm/zj）；更长仅在非完整音节串时开
        let allowJian = q.count >= 2 && q.count <= 6 && (!cleanSyl || q.count <= 3)
        if allowJian {
            for i in prefixRange(in: byJian, key: \.jianpin, prefix: q) {
                let e = byJian[i]
                guard allowEntry(e, programmingOn: progOn) else { continue }
                let kind = e.jianpin == q ? "简拼" : "简拼 \(e.jianpin)"
                let base = score(entry: e, query: q)
                let jianBoost = e.jianpin == q ? base : base / 2
                scored.append((
                    OptimizeResult(text: e.word, level: "PY", note: kind, remainder: ""),
                    jianBoost + freqBonus(e.word, enabled: freqOn)
                ))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.text < rhs.0.text
        }

        var seen = Set<String>()
        var out: [OptimizeResult] = []
        for (r, _) in scored where Self.isCommitable(r.text) {
            let id = r.text + "\0" + r.remainder
            guard seen.insert(id).inserted else { continue }
            out.append(r)
            if out.count >= max(limit, 18) { break }
        }

        // 整句置顶：有精确整键（尤其英文缩写）时不要抢走首位
        if !hasExactFullKey, let phrase = greedyPhrase(q), phrase.count >= 2 {
            out.insert(OptimizeResult(text: phrase, level: "PY", note: "整句", remainder: ""), at: 0)
            var dedup = Set<String>()
            out = out.filter { dedup.insert($0.text + "\0" + $0.remainder).inserted }
        }
        if out.count > limit { out = Array(out.prefix(limit)) }
        return out
    }

    private func allowEntry(_ e: Entry, programmingOn: Bool) -> Bool {
        if Self.isCJK(e.word) { return true }
        return programmingOn
    }

    private func freqBonus(_ word: String, enabled: Bool) -> Int {
        guard enabled else { return 0 }
        return UserFreqStore.shared.bonus(for: word)
    }

    /// Decode entire buffer to Chinese when every syllable chunk matches a word.
    private func greedyPhrase(_ q: String) -> String? {
        var rest = q
        var solid = ""
        for _ in 0..<16 {
            guard !rest.isEmpty else { break }
            let syls = Self.segmentSyllables(rest)
            guard !syls.isEmpty, syls.allSatisfy({ Self.syllables.contains($0) }) || syls.joined() == rest else {
                // allow incomplete last syllable via lexicon prefix
                break
            }
            var best: (String, Int)?
            let maxEnd = min(syls.count, 8)
            for end in stride(from: maxEnd, through: 1, by: -1) {
                let key = syls[0..<end].joined()
                guard let entries = exact[key] else { continue }
                if let e = entries.first(where: { Self.isCJK($0.word) }) {
                    best = (e.word, key.count)
                    break
                }
            }
            guard let b = best else { break }
            solid += b.0
            rest = String(rest.dropFirst(b.1))
        }
        // incomplete tail: if rest is prefix of some word, append that word for preview-only phrase when mostly done
        if !rest.isEmpty {
            for i in prefixRange(in: byFull, key: \.key, prefix: rest) {
                let e = byFull[i]
                if !Self.isCJK(e.word) { continue }
                if e.key.hasPrefix(rest) {
                    solid += e.word
                    rest = ""
                }
                break
            }
        }
        guard rest.isEmpty, solid.count >= 2 else { return nil }
        return solid
    }

    public func candidates(for raw: String, limit: Int = 9) -> [OptimizeResult] {
        compose(for: raw, limit: limit)
    }

    public static func isCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    /// 可上屏：汉字，或编程词库里的拉丁缩写（Redis / API / trace_id）
    public static func isCommitable(_ s: String) -> Bool {
        if isCJK(s) { return true }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains(where: \.isLetter) else { return false }
        return trimmed.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" || $0 == "." || $0 == " "
        }
    }

    /// True when q fully splits into real pinyin syllables (no leftover single junk letters).
    public static func isCleanSyllableSegmentation(_ q: String) -> Bool {
        let syls = segmentSyllables(q)
        guard !syls.isEmpty, syls.joined() == q else { return false }
        return syls.allSatisfy { syllables.contains($0) }
    }

    private func score(entry: Entry, query: String) -> Int {
        if entry.key == query { return 1_000_000 + entry.weight }
        if entry.jianpin == query { return 900_000 + entry.weight }
        if entry.key.hasPrefix(query) { return 800_000 + entry.weight }
        if entry.jianpin.hasPrefix(query) { return 700_000 + entry.weight }
        return entry.weight
    }

    private func prefixRange(in arr: [Entry], key: KeyPath<Entry, String>, prefix: String) -> Range<Int> {
        var lo = 0, hi = arr.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if arr[mid][keyPath: key] < prefix { lo = mid + 1 } else { hi = mid }
        }
        let start = lo
        var end = start
        while end < arr.count && arr[end][keyPath: key].hasPrefix(prefix) {
            end += 1
            if end - start > 500 { break }
        }
        return start..<end
    }

    public static func jianpin(forFullPinyin key: String) -> String {
        let syls = segmentSyllables(key)
        if !syls.isEmpty { return syls.map { String($0.prefix(1)) }.joined() }
        // fallback: first letter only
        return key.isEmpty ? "" : String(key.prefix(1))
    }

    /// Greedy longest-match syllable segmentation.
    public static func segmentSyllables(_ key: String) -> [String] {
        var i = key.startIndex
        var out: [String] = []
        while i < key.endIndex {
            var matched: String?
            var j = key.index(i, offsetBy: min(6, key.distance(from: i, to: key.endIndex)), limitedBy: key.endIndex) ?? key.endIndex
            while j > i {
                let sub = String(key[i..<j])
                if syllables.contains(sub) {
                    matched = sub
                    break
                }
                j = key.index(before: j)
            }
            guard let m = matched else {
                // skip one char to avoid infinite loop
                out.append(String(key[i]))
                i = key.index(after: i)
                continue
            }
            out.append(m)
            i = key.index(i, offsetBy: m.count)
        }
        return out
    }

    public static func locateLexicon() -> URL? {
        locateResource(relative: "pinyin/words.lex")
            ?? locateResource(relative: "pinyin/words.tsv")
    }
    public static func locateCustom() -> URL? { locateResource(relative: "pinyin/custom.tsv") }

    private static func appendDebugLog(_ line: String) {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("CodeIME.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let row = "\(stamp) \(line)\n"
        if let data = row.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path) {
                if let h = try? FileHandle(forWritingTo: url) {
                    defer { try? h.close() }
                    _ = try? h.seekToEnd()
                    try? h.write(contentsOf: data)
                }
            } else {
                try? data.write(to: url)
            }
        }
    }

    private static func locateResource(relative: String) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let b = Bundle.main.resourceURL {
            candidates.append(b.appendingPathComponent(relative))
        }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/\(relative)"))
        // IMK 有时 Bundle.main 不是 Code.app：按可执行文件反查 Contents/Resources
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        candidates.append(exe.deletingLastPathComponent().appendingPathComponent("../Resources/\(relative)"))
        candidates.append(exe.deletingLastPathComponent().appendingPathComponent("Resources/\(relative)"))
        candidates.append(exe.deletingLastPathComponent().appendingPathComponent("../share/\(relative)"))
        candidates.append(exe.deletingLastPathComponent().appendingPathComponent("share/\(relative)"))
        // 已安装系统副本（最后兜底，避免落到 10 条 seed）
        candidates.append(URL(fileURLWithPath: "/Library/Input Methods/Code.app/Contents/Resources/\(relative)"))
        candidates.append(URL(fileURLWithPath: NSString(string: "~/Library/Input Methods/Code.app/Contents/Resources/\(relative)").expandingTildeInPath))
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/\(relative)"))
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("AgentIME/Resources/\(relative)"))
        for url in candidates {
            let u = url.standardizedFileURL
            if fm.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    private static func loadAny(from url: URL) -> [Entry]? {
        if url.pathExtension == "lex" {
            guard let blob = try? Data(contentsOf: url),
                  let plain = try? LexiconCodec.unpack(blob),
                  let text = String(data: plain, encoding: .utf8) else { return nil }
            return parseTSV(text)
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return parseTSV(text)
    }

    private static func parseTSV(_ data: String) -> [Entry] {
        var list: [Entry] = []
        list.reserveCapacity(100_000)
        for line in data.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("#") { continue }
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 2 else { continue }
            let key = String(parts[0]).lowercased().filter { $0.isLetter || $0 == "_" }
            let word = String(parts[1])
            let weight = parts.count >= 3 ? Int(parts[2]) ?? 1 : 1
            guard !key.isEmpty, !word.isEmpty else { continue }
            list.append(Entry(key: key, jianpin: jianpin(forFullPinyin: key), word: word, weight: weight))
        }
        return list
    }

    private static func builtinSeed() -> [Entry] {
        let seed: [(String, String, Int)] = [
            ("ni", "你", 100), ("wo", "我", 100), ("nihao", "你好", 80),
            ("zhongwen", "中文", 80), ("zhongguo", "中国", 80),
            ("shuru", "输入", 70), ("shurufa", "输入法", 70), ("ceshi", "测试", 70),
            ("tice", "提测", 60), ("mideng", "幂等", 60),
        ]
        return seed.map { Entry(key: $0.0, jianpin: jianpin(forFullPinyin: $0.0), word: $0.1, weight: $0.2) }
    }
}

/// Force English punctuation only.
public enum EnglishPunctuation {
    private static let map: [Character: Character] = [
        "，": ",", "。": ".", "！": "!", "？": "?", "；": ";", "：": ":",
        "“": "\"", "”": "\"", "‘": "'", "’": "'",
        "（": "(", "）": ")", "【": "[", "】": "]", "「": "[", "」": "]",
        "『": "[", "』": "]", "《": "<", "》": ">", "、": ",", "—": "-",
        "…": ".", "￥": "$", "·": ".",
    ]

    public static func normalize(_ s: String) -> String {
        String(s.map { map[$0] ?? $0 })
    }

    public static func isPunctuation(_ s: String) -> Bool {
        guard s.count == 1, let c = s.first else { return false }
        if c.isPunctuation || c.isWhitespace { return true }
        return map[c] != nil
    }
}
