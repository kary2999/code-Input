import Foundation

public struct StructureConfig: Sendable {
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public var timeoutSeconds: TimeInterval

    public init(
        baseURL: String = ProcessInfo.processInfo.environment["AGENTIME_BASE_URL"] ?? "https://api.openai.com/v1",
        apiKey: String = ProcessInfo.processInfo.environment["AGENTIME_API_KEY"] ?? "",
        model: String = ProcessInfo.processInfo.environment["AGENTIME_MODEL"] ?? "gpt-4o-mini",
        timeoutSeconds: TimeInterval = 30
    ) {
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.apiKey = apiKey
        self.model = model
        self.timeoutSeconds = timeoutSeconds
    }
}

/// L2: Prompt Optimizer——通用/更具体/逐步推理；选项只影响优化调用。
public struct LLMStructurer: Structuring, Sendable {
    private let config: StructureConfig
    private let session: URLSession

    public init(config: StructureConfig = StructureConfig()) {
        self.config = config
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = config.timeoutSeconds
        cfg.timeoutIntervalForResource = config.timeoutSeconds
        self.session = URLSession(configuration: cfg)
    }

    public func structure(_ input: String) async throws -> OptimizeResult {
        try await structure(input, options: CodeSettings.current)
    }

    public func structure(_ input: String, options: OptimizeOptions) async throws -> OptimizeResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw StructureError.emptyInput
        }

        let useCloud = options.preferCloudAPI && !config.apiKey.isEmpty
        if !useCloud {
            return OptimizeResult(
                text: Self.localPromptOptimize(trimmed, options: options),
                level: "L2-local",
                note: "本地 · \(options.mode.title)"
            )
        }

        let url = URL(string: config.baseURL.hasSuffix("/v1")
            ? "\(config.baseURL)/chat/completions"
            : "\(config.baseURL)/v1/chat/completions")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")

        let system = Self.systemPrompt(mode: options.mode, semantic: options.semanticOptimizeEnabled)
        let body: [String: Any] = [
            "model": config.model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": trimmed],
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw StructureError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw StructureError.http(http.statusCode, msg)
        }

        let text = try Self.parseContent(data)
        return OptimizeResult(
            text: text,
            level: "L2",
            note: "\(options.mode.title) · \(config.model)"
        )
    }

    public static func systemPrompt(mode: OptimizeMode, semantic: Bool) -> String {
        var parts: [String] = [
            "你是 Prompt Optimizer（通用提示词优化器）。用户给你的是草稿提示词或口语需求。",
            "只输出终版提示词正文，不要前言后语，不要「请完成：」「要求：先只读排查…」固定套话。",
            "保留用户核心意图；不答问题本身、不执行任务；缺信息用「待确认：…」，禁止编造路径/凭证。",
        ]
        if semantic {
            parts.append("语义优化：消除口语含糊，理顺对象与因果，改成可执行表述。")
        } else {
            parts.append("不做大幅语义改写，主要整理结构与表述清晰度。")
        }
        switch mode {
        case .better:
            parts.append("模式 Better：提升清晰度与可执行性，补必要约束与期望输出。")
        case .specific:
            parts.append("模式 更具体：补充具体对象、步骤边界、验收标准；含糊处改成可检查表述。")
        case .cot:
            parts.append("模式 加逐步推理：在提示词中要求对方分步思考（分析→方案→验收），但仍只输出提示词本身。")
        }
        return parts.joined(separator: "\n")
    }

    public static func localPromptOptimize(_ input: String, options: OptimizeOptions = .default) -> String {
        let body = options.semanticOptimizeEnabled ? semanticPolish(input) : input.trimmingCharacters(in: .whitespacesAndNewlines)
        switch options.mode {
        case .better:
            return """
            \(body)

            ——
            目标：把上述需求写成可执行、可验证的说明（保留原意，去掉口语含糊）。
            约束：信息不足时列出「待确认」项，不要编造细节；未明确要求改代码时默认先分析再动手。
            期望输出：清晰步骤或结论；涉及改动时说明改了什么与如何验收。
            """
        case .specific:
            return """
            \(body)

            ——
            目标：用具体对象与可检查结果重述上述需求。
            约束：列出范围边界与不做事项；缺信息写「待确认」；禁止猜测协议/路径/凭证。
            期望输出：分条说明「现状 / 期望 / 验收方式」。
            """
        case .cot:
            return """
            \(body)

            ——
            请按步骤处理本需求：
            1) 理解与澄清（缺信息先列待确认）
            2) 给出方案（可执行）
            3) 说明如何验收
            约束：保留原意；不要编造未提供的细节。
            """
        }
    }

    public static func semanticPolish(_ input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [(String, String)] = [
            ("怎么办那", "怎么办呢"),
            ("怎么半", "怎么办"),
            ("帮我看下", "请分析并说明"),
            ("帮我看看", "请分析并说明"),
            ("看一下", "分析一下"),
            ("搞一下", "请处理"),
            ("弄一下", "请处理"),
            ("优化一下", "优化并说明改动与验收方式"),
            ("处理一下", "请处理并给出结果"),
            ("修一下", "请修复并说明根因与验收"),
            ("改一下", "请修改并说明改动点"),
            ("没有效果", "未达到预期效果"),
            ("不行了", "当前不可用"),
            ("打不出汉字", "无法输入汉字"),
            ("选词问题", "候选词无法用键盘选择"),
            ("错别字语法纠错", "错别字与语法纠错"),
        ]
        for (k, v) in pairs where text.contains(k) {
            text = text.replacingOccurrences(of: k, with: v)
        }
        if text.hasSuffix("那") && text.count > 2 {
            let idx = text.index(before: text.endIndex)
            if text[idx] == "那" {
                text = String(text[..<idx]) + "呢"
            }
        }
        return text
    }

    private static func parseContent(_ data: Data) throws -> String {
        guard
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = obj["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any],
            let content = message["content"] as? String
        else {
            throw StructureError.decode
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum StructureError: Error, LocalizedError {
    case emptyInput
    case badResponse
    case http(Int, String)
    case decode

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "输入为空"
        case .badResponse: return "无效响应"
        case .http(let code, let body): return "HTTP \(code): \(body)"
        case .decode: return "无法解析模型输出"
        }
    }
}
