import AppKit

/// 独立浮动偏好窗（LSUIElement 下系统设置里看不到第三方开关，必须自建窗口）。
@objc(CodePreferencesWindowController)
final class CodePreferencesWindowController: NSWindowController {
    static let shared = CodePreferencesWindowController()

    private var optimizeCheck: NSButton!
    private var l1Check: NSButton!
    private var semanticCheck: NSButton!
    private var cloudCheck: NSButton!
    private var progLexCheck: NSButton!
    private var freqCheck: NSButton!
    private var modePopup: NSPopUpButton!

    private init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 460),
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Code 偏好设置"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.center()
        super.init(window: panel)
        panel.contentView = buildContent()
        reloadFromSettings()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        reloadFromSettings()
        guard let win = window else { return }
        // accessory IME 进程默认不激活；必须强制前置，否则用户感觉「开关没展示」
        win.level = .floating
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.center()
        win.orderFrontRegardless()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.unhide(nil)
    }

    private func buildContent() -> NSView {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 460))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let how = NSTextField(wrappingLabelWithString: "打开方式：菜单栏输入法图标 → Code →「偏好设置…」。第三方输入法无法把开关嵌进「系统设置」。")
        how.font = .systemFont(ofSize: 11)
        how.textColor = .secondaryLabelColor
        stack.addArrangedSubview(how)

        let title = NSTextField(labelWithString: "提示词优化")
        title.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(title)

        optimizeCheck = makeCheck("启用 ~ 优化", action: #selector(toggleOptimize(_:)))
        let optHint = NSTextField(wrappingLabelWithString: "关闭后按 ~ 作为普通字符上屏，不进入优化。")
        optHint.font = .systemFont(ofSize: 11)
        optHint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(optimizeCheck)
        stack.addArrangedSubview(indent(optHint))

        l1Check = makeCheck("错别字纠错 (L1)", action: #selector(toggleL1(_:)))
        stack.addArrangedSubview(l1Check)

        semanticCheck = makeCheck("语义优化", action: #selector(toggleSemantic(_:)))
        stack.addArrangedSubview(semanticCheck)

        cloudCheck = makeCheck("优先云端 API（需 AGENTIME_API_KEY）", action: #selector(toggleCloud(_:)))
        stack.addArrangedSubview(cloudCheck)

        let modeRow = NSStackView()
        modeRow.orientation = .horizontal
        modeRow.spacing = 8
        let modeLabel = NSTextField(labelWithString: "优化模式：")
        modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for m in OptimizeMode.allCases {
            modePopup.addItem(withTitle: m.title)
            modePopup.lastItem?.representedObject = m.rawValue
        }
        modePopup.target = self
        modePopup.action = #selector(modeChanged(_:))
        modeRow.addArrangedSubview(modeLabel)
        modeRow.addArrangedSubview(modePopup)
        stack.addArrangedSubview(modeRow)

        stack.addArrangedSubview(separatorLine())

        let lexTitle = NSTextField(labelWithString: "词库与选词")
        lexTitle.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(lexTitle)

        progLexCheck = makeCheck("启用编程词库（Redis / API / 提测等高频开发词）", action: #selector(toggleProgLex(_:)))
        stack.addArrangedSubview(progLexCheck)

        freqCheck = makeCheck("按使用频率调序（常选的词优先出现）", action: #selector(toggleFreq(_:)))
        stack.addArrangedSubview(freqCheck)

        let keep = NSTextField(wrappingLabelWithString: "选词：空格上屏汉字；回车上屏英文原串（与系统简体拼音一致）。↑↓ 移动；=/. /] 下一页，-/,[ 上一页；数字键上屏。无中文匹配时首选显示英文字母本身。")
        keep.font = .systemFont(ofSize: 11)
        keep.textColor = .secondaryLabelColor
        stack.addArrangedSubview(keep)

        let done = NSButton(title: "完成", target: self, action: #selector(closePrefs(_:)))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        stack.addArrangedSubview(done)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
        ])
        return root
    }

    private func separatorLine() -> NSBox {
        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            sep.heightAnchor.constraint(equalToConstant: 1),
            sep.widthAnchor.constraint(equalToConstant: 420),
        ])
        return sep
    }

    private func makeCheck(_ title: String, action: Selector) -> NSButton {
        NSButton(checkboxWithTitle: title, target: self, action: action)
    }

    private func indent(_ v: NSView) -> NSView {
        let wrap = NSStackView()
        wrap.orientation = .horizontal
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.widthAnchor.constraint(equalToConstant: 18).isActive = true
        wrap.addArrangedSubview(spacer)
        wrap.addArrangedSubview(v)
        return wrap
    }

    private func reloadFromSettings() {
        optimizeCheck.state = CodeSettings.optimizeEnabled ? .on : .off
        l1Check.state = CodeSettings.l1CorrectionEnabled ? .on : .off
        semanticCheck.state = CodeSettings.semanticOptimizeEnabled ? .on : .off
        cloudCheck.state = CodeSettings.preferCloudAPI ? .on : .off
        progLexCheck.state = CodeSettings.programmingLexiconEnabled ? .on : .off
        freqCheck.state = CodeSettings.frequencyRankingEnabled ? .on : .off
        if let idx = OptimizeMode.allCases.firstIndex(of: CodeSettings.optimizeMode) {
            modePopup.selectItem(at: idx)
        }
        let on = CodeSettings.optimizeEnabled
        l1Check.isEnabled = on
        semanticCheck.isEnabled = on
        cloudCheck.isEnabled = on
        modePopup.isEnabled = on
    }

    @objc private func toggleOptimize(_ sender: NSButton) {
        CodeSettings.optimizeEnabled = sender.state == .on
        reloadFromSettings()
    }

    @objc private func toggleL1(_ sender: NSButton) {
        CodeSettings.l1CorrectionEnabled = sender.state == .on
    }

    @objc private func toggleSemantic(_ sender: NSButton) {
        CodeSettings.semanticOptimizeEnabled = sender.state == .on
    }

    @objc private func toggleCloud(_ sender: NSButton) {
        CodeSettings.preferCloudAPI = sender.state == .on
    }

    @objc private func toggleProgLex(_ sender: NSButton) {
        CodeSettings.programmingLexiconEnabled = sender.state == .on
    }

    @objc private func toggleFreq(_ sender: NSButton) {
        CodeSettings.frequencyRankingEnabled = sender.state == .on
    }

    @objc private func modeChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let mode = OptimizeMode(rawValue: raw) {
            CodeSettings.optimizeMode = mode
        }
    }

    @objc private func closePrefs(_ sender: Any?) {
        window?.close()
    }
}
