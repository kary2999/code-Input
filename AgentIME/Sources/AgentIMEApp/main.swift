import Cocoa
import InputMethodKit

enum AgentIMERuntime {
    static var server: IMKServer!
    static var candidates: IMKCandidates!
    static let engine = AgentIMEFactory.makeDefaultEngine()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let conn = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String
            ?? "com.agentime.inputmethod.Code_Connection"
        let bid = Bundle.main.bundleIdentifier ?? "com.agentime.inputmethod.Code"
        AgentIMERuntime.server = IMKServer(name: conn, bundleIdentifier: bid)
        AgentIMERuntime.candidates = IMKCandidates(
            server: AgentIMERuntime.server,
            panelType: kIMKSingleColumnScrollingCandidatePanel
        )
        // 关键：候选窗默认先吃按键；数字键被吞掉却不回调 → 只能鼠标选。
        // 先交给 InputController.handle，由我们处理 1–9 / ↑↓。
        AgentIMERuntime.candidates.setAttributes([
            IMKCandidatesOpacityAttributeName: NSNumber(value: 0.96),
            IMKCandidatesSendServerKeyEventFirst: NSNumber(value: true),
        ])
        // 仍设置 selectionKeys 仅作面板边注显示；真正选词在 InputController.handle
        AgentIMERuntime.candidates.setSelectionKeys([
            18, 19, 20, 21, 23, 22, 26, 28, 25,
        ].map { NSNumber(value: $0) })
        CodeCompat.logStartup()
        NSLog("Code IME ready: \(bid) (keys→controller first)")
    }
}

autoreleasepool {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
