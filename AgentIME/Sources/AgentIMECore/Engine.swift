// [skill: agentime · core] L1/L2/L3 shared engine
import Foundation

public struct OptimizeResult: Sendable, Equatable {
    public let text: String
    public let level: String
    public let note: String
    /// Pinyin left after committing `text` (sentence mode). Empty = buffer cleared.
    public let remainder: String

    public init(text: String, level: String, note: String, remainder: String = "") {
        self.text = text
        self.level = level
        self.note = note
        self.remainder = remainder
    }
}

public protocol PhraseStoreing: Sendable {
    func matches(query: String, limit: Int) -> [(phrase: String, expansion: String, score: Double)]
    func recordUsage(phrase: String, expansion: String)
}

public protocol Correcting: Sendable {
    func correct(_ input: String) -> OptimizeResult?
}

public protocol Structuring: Sendable {
    func structure(_ input: String) async throws -> OptimizeResult
    func structure(_ input: String, options: OptimizeOptions) async throws -> OptimizeResult
}

public struct AgentIMEEngine: Sendable {
    private let corrector: any Correcting
    private let phrases: any PhraseStoreing
    private let structurer: any Structuring

    public init(corrector: any Correcting, phrases: any PhraseStoreing, structurer: any Structuring) {
        self.corrector = corrector
        self.phrases = phrases
        self.structurer = structurer
    }

    /// Build candidate list for current preedit: L3 hits + L1 correction + raw.
    public func candidates(for preedit: String, limit: Int = 8) -> [OptimizeResult] {
        let trimmed = preedit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var out: [OptimizeResult] = []
        var seen = Set<String>()

        func append(_ item: OptimizeResult) {
            guard !seen.contains(item.text) else { return }
            seen.insert(item.text)
            out.append(item)
        }

        for hit in phrases.matches(query: trimmed, limit: limit) {
            append(OptimizeResult(text: hit.expansion, level: "L3", note: "常用句 · \(hit.phrase)"))
        }

        if let fixed = corrector.correct(trimmed) {
            append(fixed)
        }

        append(OptimizeResult(text: trimmed, level: "raw", note: "原文上屏"))
        return Array(out.prefix(limit))
    }

    public func structure(_ input: String) async throws -> OptimizeResult {
        try await structurer.structure(input, options: CodeSettings.current)
    }

    public func structure(_ input: String, options: OptimizeOptions) async throws -> OptimizeResult {
        try await structurer.structure(input, options: options)
    }

    public func learn(phrase: String, expansion: String) {
        phrases.recordUsage(phrase: phrase, expansion: expansion)
    }
}
