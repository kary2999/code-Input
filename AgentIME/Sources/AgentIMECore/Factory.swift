import Foundation

public enum AgentIMEFactory {
    public static func makeDefaultEngine() -> AgentIMEEngine {
        AgentIMEEngine(
            corrector: LocalCorrector(),
            phrases: LocalPhraseStore(),
            structurer: LLMStructurer()
        )
    }
}
