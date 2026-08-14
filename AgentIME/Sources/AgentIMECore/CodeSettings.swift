import Foundation

/// 提示词优化模式（只影响 `~` / ⌃⇧S 调用方式）
public enum OptimizeMode: String, CaseIterable, Sendable {
    case better = "better"
    case specific = "specific"
    case cot = "cot"

    public var title: String {
        switch self {
        case .better: return "通用 Better"
        case .specific: return "更具体"
        case .cot: return "加逐步推理"
        }
    }
}

public struct OptimizeOptions: Sendable {
    public var optimizeEnabled: Bool
    public var l1CorrectionEnabled: Bool
    public var semanticOptimizeEnabled: Bool
    public var mode: OptimizeMode
    public var preferCloudAPI: Bool

    public static let `default` = OptimizeOptions(
        optimizeEnabled: true,
        l1CorrectionEnabled: true,
        semanticOptimizeEnabled: true,
        mode: .better,
        preferCloudAPI: true
    )

    public init(
        optimizeEnabled: Bool,
        l1CorrectionEnabled: Bool,
        semanticOptimizeEnabled: Bool,
        mode: OptimizeMode,
        preferCloudAPI: Bool
    ) {
        self.optimizeEnabled = optimizeEnabled
        self.l1CorrectionEnabled = l1CorrectionEnabled
        self.semanticOptimizeEnabled = semanticOptimizeEnabled
        self.mode = mode
        self.preferCloudAPI = preferCloudAPI
    }
}

/// 持久化设置（简体拼音风格开关；与打字逻辑隔离）
public enum CodeSettings {
    public static let suiteID = "com.agentime.inputmethod.Code"

    private static var store: UserDefaults {
        UserDefaults(suiteName: suiteID) ?? .standard
    }

    private enum Key {
        static let optimizeEnabled = "optimize_enabled"
        static let l1 = "l1_correction_enabled"
        static let semantic = "semantic_optimize_enabled"
        static let mode = "optimize_mode"
        static let cloud = "prefer_cloud_api"
        static let progLex = "programming_lexicon_enabled"
        static let freqRank = "frequency_ranking_enabled"
    }

    public static var optimizeEnabled: Bool {
        get { store.object(forKey: Key.optimizeEnabled) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.optimizeEnabled) }
    }

    public static var l1CorrectionEnabled: Bool {
        get { store.object(forKey: Key.l1) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.l1) }
    }

    public static var semanticOptimizeEnabled: Bool {
        get { store.object(forKey: Key.semantic) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.semantic) }
    }

    public static var optimizeMode: OptimizeMode {
        get {
            let raw = store.string(forKey: Key.mode) ?? OptimizeMode.better.rawValue
            return OptimizeMode(rawValue: raw) ?? .better
        }
        set { store.set(newValue.rawValue, forKey: Key.mode) }
    }

    public static var preferCloudAPI: Bool {
        get { store.object(forKey: Key.cloud) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.cloud) }
    }

    /// 编程词库（Redis / API / 提测等高权词 + 英文缩写）
    public static var programmingLexiconEnabled: Bool {
        get { store.object(forKey: Key.progLex) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.progLex) }
    }

    /// 按历史上屏频率调序
    public static var frequencyRankingEnabled: Bool {
        get { store.object(forKey: Key.freqRank) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.freqRank) }
    }

    public static var current: OptimizeOptions {
        OptimizeOptions(
            optimizeEnabled: optimizeEnabled,
            l1CorrectionEnabled: l1CorrectionEnabled,
            semanticOptimizeEnabled: semanticOptimizeEnabled,
            mode: optimizeMode,
            preferCloudAPI: preferCloudAPI
        )
    }
}
