import Foundation

enum AgentIMECLI {
    static func run() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            printUsage()
            exit(1)
        }

        let engine = AgentIMEFactory.makeDefaultEngine()

        switch cmd {
        case "pinyin":
            let text = args.dropFirst().joined(separator: " ")
            guard !text.isEmpty else { fputs("usage: agentime pinyin <py>\n", stderr); exit(2) }
            let py = PinyinEngine()
            for (i, c) in py.compose(for: text, limit: 10).enumerated() {
                let rem = c.remainder.isEmpty ? "" : "  →余 \(c.remainder)"
                print("\(i + 1). \(c.text)\(rem)  [\(c.note)]")
            }
        case "demo":
            await runDemo(engine: engine)
            print("— 拼音 —")
            let py = PinyinEngine()
            for sample in ["nihao", "zhongwen", "shurufa", "ceshi", "tice", "zenmebanli"] {
                let hits = py.compose(for: sample, limit: 3).map { h in
                    h.remainder.isEmpty ? h.text : "\(h.text)+\(h.remainder)"
                }.joined(separator: ", ")
                print("  \(sample) → \(hits)")
            }
        case "candidates":
            let text = args.dropFirst().joined(separator: " ")
            guard !text.isEmpty else { fputs("usage: agentime candidates <text>\n", stderr); exit(2) }
            for (i, c) in engine.candidates(for: text).enumerated() {
                print("\(i + 1). [\(c.level)] \(c.text)  — \(c.note)")
            }
        case "structure":
            let text = args.dropFirst().joined(separator: " ")
            guard !text.isEmpty else { fputs("usage: agentime structure <text>\n", stderr); exit(2) }
            do {
                let r = try await engine.structure(text)
                print("[\(r.level)] \(r.note)\n")
                print(r.text)
            } catch {
                fputs("structure failed: \(error)\n", stderr)
                exit(3)
            }
        case "learn":
            guard args.count >= 3 else { fputs("usage: agentime learn <phrase> <expansion>\n", stderr); exit(2) }
            let phrase = args[1]
            let expansion = args.dropFirst(2).joined(separator: " ")
            engine.learn(phrase: phrase, expansion: expansion)
            print("learned: \(phrase) → \(expansion)")
        default:
            printUsage()
            exit(1)
        }
    }

    static func runDemo(engine: AgentIMEEngine) async {
        print("=== AgentIME demo (L1 / L3 / L2) ===\n")

        print("— L1 纠错 —")
        for sample in ["teh quick", "登陆账号", "recieve paramter"] {
            let cands = engine.candidates(for: sample)
            print("input: \(sample)")
            for c in cands where c.level == "L1" || c.level == "raw" {
                print("  [\(c.level)] \(c.text)")
            }
            print("")
        }

        print("— L3 常用句 —")
        for sample in ["提测", "幂等", "看日"] {
            print("input: \(sample)")
            for c in engine.candidates(for: sample) where c.level == "L3" {
                print("  [\(c.level)] \(c.text)")
            }
            print("")
        }

        print("— L2 提示词/语义优化 —")
        let oral = "那个 redis 锁有问题帮我看看改一下"
        do {
            let r = try await engine.structure(oral)
            print("input: \(oral)")
            print("[\(r.level)] \(r.note)\n\(r.text)\n")
        } catch {
            print("L2 error: \(error)")
        }

        print("OK — core path works. Install IME: ./scripts/install-ime.sh")
    }

    static func printUsage() {
        print("""
        agentime — AgentIME CLI

        Commands:
          demo                         Run L1/L2/L3 + pinyin demo
          pinyin <py>                  Pinyin → Chinese candidates
          candidates <text>            Show L1/L3 candidates
          structure <text>             L2 prompt/semantic optimize (AGENTIME_API_KEY or local)
          learn <phrase> <expansion>   Add L3 phrase

        Env:
          AGENTIME_API_KEY   OpenAI-compatible key (optional; empty → local L2 template)
          AGENTIME_BASE_URL  default https://api.openai.com/v1
          AGENTIME_MODEL     default gpt-4o-mini
        """)
    }
}

dispatchMainWrapper()

func dispatchMainWrapper() {
    let sem = DispatchSemaphore(value: 0)
    Task {
        await AgentIMECLI.run()
        sem.signal()
    }
    sem.wait()
}
