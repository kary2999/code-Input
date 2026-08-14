import Cocoa
import InputMethodKit

/// Code IME — normal: 简拼/全拼 + English punct; `~` then second `~` / ⌃⇧S: prompt optimize.
/// Enter never runs L2 (scheme A).
@objc(AgentIMEInputController)
final class AgentIMEInputController: IMKInputController {
    private enum Mode {
        case normal
        case optimize
    }

    private var mode: Mode = .normal
    private var pinyin: String = ""
    private var optimizeDraft: String = ""
    private var currentCandidates: [OptimizeResult] = []
    private var selectedIndex: Int = 0
    private weak var currentClient: IMKTextInput?

    private var candidatePage: Int = 0
    private let pageSize = 9
    private var allCandidates: [OptimizeResult] = []

    private let pyEngine = PinyinEngine()
    private let engine = AgentIMERuntime.engine

    override func inputText(_ string: String!, client sender: Any!) -> Bool {
        guard let string, let client = sender as? IMKTextInput else { return false }
        currentClient = client

        if string == "~" {
            // 偏好关闭优化：~ 当普通字符
            if !CodeSettings.optimizeEnabled {
                if !pinyin.isEmpty {
                    _ = commitPinyinSelection(client: client, intoOptimize: false)
                }
                client.insertText("~", replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                return true
            }
            if mode == .normal {
                if !pinyin.isEmpty { _ = commitPinyinSelection(client: client, intoOptimize: false) }
                mode = .optimize
                // 若已选中文本，带入优化草稿（再按 ~ 或 ⌃⇧S 结构化）
                if let sel = selectedText(client: client) {
                    optimizeDraft = sel.text
                } else {
                    optimizeDraft = ""
                }
                pinyin = ""
                currentCandidates = []
                updateMarked(client: client)
                AgentIMERuntime.candidates.hide()
                return true
            } else {
                Task { await runOptimizerAndCommit(client: client) }
                return true
            }
        }

        if string == "\u{1b}" {
            cancelAll(client: client)
            return true
        }

        if string == "\u{8}" {
            return handleBackspace(client: client)
        }

        if string == "\n" || string == "\r" {
            return handleReturn(client: client)
        }

        if string == " " {
            return handleSpace(client: client)
        }

        // =/. /] 下一页；-/,[ 上一页（有候选即可）
        if !allCandidates.isEmpty {
            if string == "=" || string == "+" || string == "." || string == "]" {
                return pageCandidates(delta: 1, client: client, preferIndex: 0)
            }
            if string == "-" || string == "," || string == "[" {
                return pageCandidates(delta: -1, client: client, preferIndex: pageSize - 1)
            }
        }

        if let ch = string.first, ch >= "1", ch <= "9", !currentCandidates.isEmpty, !pinyin.isEmpty {
            let idx = Int(ch.asciiValue! - 49)
            if idx < currentCandidates.count {
                // 必须 return true，否则数字会打进编辑器
                _ = commitCandidate(at: idx, client: client)
                return true
            }
        }
        if let ch = string.first, ch >= "1", ch <= "9", mode == .optimize, pinyin.isEmpty,
           !optimizeDraft.isEmpty, !currentCandidates.isEmpty {
            let idx = Int(ch.asciiValue! - 49)
            if idx < currentCandidates.count {
                _ = commitCandidate(at: idx, client: client)
                return true
            }
        }

        if EnglishPunctuation.isPunctuation(string)
            || (string.count == 1 && string.unicodeScalars.first.map { CharacterSet.punctuationCharacters.contains($0) } == true) {
            if !pinyin.isEmpty {
                _ = commitPinyinSelection(client: client, intoOptimize: mode == .optimize)
            }
            let eng = EnglishPunctuation.normalize(string)
            if mode == .optimize {
                if pinyin.isEmpty {
                    optimizeDraft += eng
                    updateMarked(client: client)
                }
                return true
            }
            if pinyin.isEmpty {
                client.insertText(eng, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            }
            return true
        }

        if string.count == 1, let ch = string.first, ch.isLetter {
            if ch.isUppercase {
                if !pinyin.isEmpty {
                    _ = commitPinyinSelection(client: client, intoOptimize: mode == .optimize)
                }
                let s = String(ch)
                if mode == .optimize {
                    optimizeDraft += s
                    updateMarked(client: client)
                    return true
                }
                return false
            }
            pinyin.append(ch.lowercased())
            selectedIndex = 0
            refreshCandidates(client: client)
            return true
        }

        if !pinyin.isEmpty {
            _ = commitPinyinSelection(client: client, intoOptimize: mode == .optimize)
        }
        let eng = EnglishPunctuation.normalize(string)
        if mode == .optimize {
            if pinyin.isEmpty {
                optimizeDraft += eng
                updateMarked(client: client)
            }
            return true
        }
        if pinyin.isEmpty {
            client.insertText(eng, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        }
        return true
    }

    /// 必须声明 keyDown，否则 Cursor/Electron 里数字键、方向键到不了输入法（只能鼠标点）。
    /// 注意：一旦认领 keyDown，就不能再赌 super.handle → inputText（很多 App 会吞掉），字母必须在 handle 里自己转给 inputText。
    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.union(.flagsChanged).rawValue)
    }

    /// 候选选择（1–9 / ↑↓）本地处理；字母/空格/回车/退格/~ 显式走 inputText。
    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, event.type == .keyDown, let client = sender as? IMKTextInput else {
            return super.handle(event, client: sender)
        }
        currentClient = client

        // ⌘ 快捷键交给系统；⌃⇧S 走 didCommand
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            return false
        }

        // 有候选时：数字/方向键一律本地选词（不依赖候选窗自己消化）
        let panelVisible = AgentIMERuntime.candidates.isVisible()
        let canPick = !currentCandidates.isEmpty && (panelVisible || !pinyin.isEmpty || (mode == .optimize && !optimizeDraft.isEmpty))
        if canPick {
            let digitIndex: [UInt16: Int] = [
                18: 0, 19: 1, 20: 2, 21: 3, 23: 4,
                22: 5, 26: 6, 28: 7, 25: 8,
            ]
            if let idx = digitIndex[event.keyCode], idx < currentCandidates.count {
                CodeIMELog.keys("digit keyCode=\(event.keyCode) → commit \(idx)")
                _ = commitCandidate(at: idx, client: client)
                return true
            }
            let padIndex: [UInt16: Int] = [
                83: 0, 84: 1, 85: 2, 86: 3, 87: 4,
                88: 5, 89: 6, 91: 7, 92: 8,
            ]
            if let idx = padIndex[event.keyCode], idx < currentCandidates.count {
                CodeIMELog.keys("pad keyCode=\(event.keyCode) → commit \(idx)")
                _ = commitCandidate(at: idx, client: client)
                return true
            }
            // 字符 '1'…'9'（某些布局 keyCode 对不上时兜底）
            if let ch = event.charactersIgnoringModifiers?.first, ch >= "1", ch <= "9" {
                let idx = Int(ch.asciiValue! - 49)
                if idx < currentCandidates.count {
                    CodeIMELog.keys("char \(ch) → commit \(idx)")
                    _ = commitCandidate(at: idx, client: client)
                    return true
                }
            }
            if event.keyCode == 125 { // ↓
                _ = handleArrowDown(client: client)
                return true
            }
            if event.keyCode == 126 { // ↑
                _ = handleArrowUp(client: client)
                return true
            }
            if event.keyCode == 121 { // Page Down
                _ = pageCandidates(delta: 1, client: client, preferIndex: 0)
                return true
            }
            if event.keyCode == 116 { // Page Up
                _ = pageCandidates(delta: -1, client: client, preferIndex: pageSize - 1)
                return true
            }
            if let ch = event.charactersIgnoringModifiers?.first {
                if ch == "=" || ch == "+" || ch == "." || ch == "]" {
                    _ = pageCandidates(delta: 1, client: client, preferIndex: 0)
                    return true
                }
                if ch == "-" || ch == "," || ch == "[" {
                    _ = pageCandidates(delta: -1, client: client, preferIndex: pageSize - 1)
                    return true
                }
            }
        }

        // 字母等可打印键不要依赖 super.handle → inputText（Cursor/Electron 常丢）
        if let raw = event.charactersIgnoringModifiers ?? event.characters, raw.count == 1,
           let ch = raw.first, ch.isLetter, !flags.contains(.control), !flags.contains(.option) {
            return inputText(String(ch), client: client)
        }
        if let chars = event.characters, chars.count == 1 {
            switch chars {
            case " ", "\r", "\n", "\u{8}", "\u{7f}", "~", "=", "+", "-", ".", ",", "[", "]", "\u{1b}":
                return inputText(chars == "\u{7f}" ? "\u{8}" : chars, client: client)
            default:
                break
            }
            if let ch = chars.first, ch >= "1", ch <= "9" {
                return inputText(chars, client: client)
            }
            if EnglishPunctuation.isPunctuation(chars) {
                return inputText(chars, client: client)
            }
        }

        return super.handle(event, client: sender)
    }

    override func didCommand(by selector: Selector!, client sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else { return false }
        currentClient = client
        if selector == #selector(NSResponder.insertNewline(_:)) {
            return handleReturn(client: client)
        }
        if selector == #selector(NSResponder.deleteBackward(_:)) {
            return handleBackspace(client: client)
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            cancelAll(client: client)
            return true
        }
        if selector == #selector(NSResponder.moveDown(_:)) {
            return handleArrowDown(client: client)
        }
        if selector == #selector(NSResponder.moveUp(_:)) {
            return handleArrowUp(client: client)
        }
        let name = NSStringFromSelector(selector)
        if name == "scrollPageDown:" || name == "pageDown:" {
            return pageCandidates(delta: 1, client: client)
        }
        if name == "scrollPageUp:" || name == "pageUp:" {
            return pageCandidates(delta: -1, client: client)
        }
        if name.contains("structure") || name == "capitalizeWord:" {
            Task { await runOptimizerAndCommit(client: client) }
            return true
        }
        return false
    }

    private func handleArrowDown(client: IMKTextInput) -> Bool {
        guard !currentCandidates.isEmpty else { return false }
        if selectedIndex >= currentCandidates.count - 1 {
            let maxPage = max(0, (allCandidates.count - 1) / pageSize)
            if candidatePage < maxPage {
                return pageCandidates(delta: 1, client: client, preferIndex: 0)
            }
            // 末页末项 → 绕回首页首项，方便连续往下挑
            if maxPage > 0 {
                candidatePage = 0
                applyPage(preferIndex: 0)
                reloadCandidatePanel(client: client)
                return true
            }
            return true
        }
        selectedIndex += 1
        reloadCandidatePanel(client: client)
        return true
    }

    private func handleArrowUp(client: IMKTextInput) -> Bool {
        guard !currentCandidates.isEmpty else { return false }
        if selectedIndex <= 0 {
            let maxPage = max(0, (allCandidates.count - 1) / pageSize)
            if candidatePage > 0 {
                return pageCandidates(delta: -1, client: client, preferIndex: pageSize - 1)
            }
            if maxPage > 0 {
                candidatePage = maxPage
                applyPage(preferIndex: pageSize - 1)
                reloadCandidatePanel(client: client)
                return true
            }
            return true
        }
        selectedIndex -= 1
        reloadCandidatePanel(client: client)
        return true
    }

    private func reloadCandidatePanel(client: IMKTextInput) {
        updateMarked(client: client)
        refreshCandidateWindow()
    }

    /// 正确刷新候选窗（Swift 里 updateCandidates 已 rename 为 update）
    private func refreshCandidateWindow() {
        let panel = AgentIMERuntime.candidates!
        panel.update()
        panel.show(kIMKLocateCandidatesBelowHint)
        highlightSelectedCandidate()
    }

    private func highlightSelectedCandidate() {
        let panel = AgentIMERuntime.candidates!
        guard !currentCandidates.isEmpty else { return }
        let idx = min(max(0, selectedIndex), currentCandidates.count - 1)
        // 10.7+：用行号映射真正的 candidate identifier，不能把 0..<9 当 id
        let ident = panel.candidateIdentifier(atLineNumber: idx)
        if ident != NSNotFound {
            _ = panel.selectCandidate(withIdentifier: ident)
        }
    }

    @discardableResult
    private func pageCandidates(delta: Int, client: IMKTextInput, preferIndex: Int? = nil) -> Bool {
        guard !allCandidates.isEmpty else { return false }
        let maxPage = max(0, (allCandidates.count - 1) / pageSize)
        var next = candidatePage + delta
        if next > maxPage { next = 0 }
        if next < 0 { next = maxPage }
        candidatePage = next
        let idx: Int
        if let preferIndex {
            idx = preferIndex
        } else {
            idx = delta < 0 ? pageSize - 1 : 0
        }
        applyPage(preferIndex: idx)
        reloadCandidatePanel(client: client)
        return true
    }

    override func candidates(_ sender: Any!) -> [Any]! {
        let totalPages = max(1, (allCandidates.count + pageSize - 1) / pageSize)
        return currentCandidates.enumerated().map { idx, el in
            let body = el.remainder.isEmpty ? el.text : "\(el.text)｜\(el.remainder)"
            let mark = idx == selectedIndex ? "►" : " "
            let page = totalPages > 1 && idx == 0 ? " [\(candidatePage + 1)/\(totalPages)]" : ""
            return "\(mark)\(idx + 1).\(body)\(page)"
        }
    }

    override func candidateSelectionChanged(_ candidateString: NSAttributedString!) {
        guard let text = candidateString?.string else { return }
        if let idx = indexFromCandidateLabel(text) {
            selectedIndex = idx
        }
    }

    override func candidateSelected(_ candidateString: NSAttributedString!) {
        guard let client = currentClient, let text = candidateString?.string else { return }
        let idx = indexFromCandidateLabel(text) ?? selectedIndex
        _ = commitCandidate(at: idx, client: client)
    }

    /// 从 "►2.图标" / "2. 图｜biao" 解析序号，避免 contains("图") 误匹配到错误项
    private func indexFromCandidateLabel(_ text: String) -> Int? {
        let digits = text.unicodeScalars.map { Character($0) }.filter(\.isNumber)
        if let first = digits.first, let n = Int(String(first)), (1...9).contains(n) {
            let idx = n - 1
            if currentCandidates.indices.contains(idx) { return idx }
        }
        // fallback: longest text match
        var best: (Int, Int)? // index, len
        for (i, c) in currentCandidates.enumerated() {
            if text.contains(c.text), c.text.count >= (best?.1 ?? 0) {
                best = (i, c.text.count)
            }
        }
        return best?.0
    }

    /// 按索引直接上屏（数字键专用，不依赖 contains 匹配）
    @discardableResult
    private func commitCandidate(at index: Int, client: IMKTextInput) -> Bool {
        guard currentCandidates.indices.contains(index) else { return false }
        selectedIndex = index
        let hit = currentCandidates[index]
        if hit.level == "HINT" { return true }
        if hit.level == "L1" || hit.level == "raw" {
            commitPlain(client: client, text: hit.text)
            return true
        }
        // EN：上屏原串（与空格选「英文」一致）；PY：汉字/编程词
        guard hit.level == "PY" || hit.level == "EN" || PinyinEngine.isCommitable(hit.text) else { return false }
        guard PinyinEngine.isCommitable(hit.text) else { return false }
        let word = hit.text
        let rem = hit.level == "EN" ? "" : hit.remainder
        currentCandidates = []
        allCandidates = []
        selectedIndex = 0
        AgentIMERuntime.candidates.hide()
        insertCommit(client: client, text: word, intoOptimize: mode == .optimize)
        pinyin = rem
        if pinyin.isEmpty {
            if mode != .optimize {
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            } else {
                updateMarked(client: client)
            }
        } else {
            refreshCandidates(client: client)
        }
        return true
    }

    /// 数字键 / 点击候选 统一入口
    @discardableResult
    private func selectCurrentCandidate(client: IMKTextInput) -> Bool {
        commitCandidate(at: selectedIndex, client: client)
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu(title: "Code")
        // 用独立 selector：系统 showPreferences: 对第三方 IME 常为空操作
        let prefs = menu.addItem(withTitle: "偏好设置…", action: #selector(openCodePreferences(_:)), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(NSMenuItem.separator())
        let item = menu.addItem(withTitle: "进入提示词优化 (~)", action: #selector(enterOptimize(_:)), keyEquivalent: "")
        item.target = self
        let run = menu.addItem(
            withTitle: "优化提示词/语义：选中或~草稿 (⌃⇧S)",
            action: #selector(runOptimizeMenu(_:)),
            keyEquivalent: "s"
        )
        run.keyEquivalentModifierMask = [.control, .shift]
        run.target = self
        return menu
    }

    override func showPreferences(_ sender: Any!) {
        openCodePreferences(sender)
    }

    @objc func openCodePreferences(_ sender: Any?) {
        DispatchQueue.main.async {
            CodePreferencesWindowController.shared.show()
        }
    }

    @objc private func enterOptimize(_ sender: Any?) {
        guard CodeSettings.optimizeEnabled else { return }
        guard let client = currentClient else { return }
        mode = .optimize
        optimizeDraft = ""
        pinyin = ""
        updateMarked(client: client)
    }

    @objc private func runOptimizeMenu(_ sender: Any?) {
        guard CodeSettings.optimizeEnabled else { return }
        guard let client = currentClient else { return }
        Task { await runOptimizerAndCommit(client: client) }
    }

    // MARK: - handlers

    private func handleSpace(client: IMKTextInput) -> Bool {
        if !pinyin.isEmpty {
            // Whole buffer already decodes to Chinese → commit all (closer to 简体拼音)
            let prev = pyEngine.sentencePreview(for: pinyin)
            if prev.rest.isEmpty, !prev.solid.isEmpty, PinyinEngine.isCJK(prev.solid) {
                insertCommit(client: client, text: prev.solid, intoOptimize: mode == .optimize)
                pinyin = ""
                currentCandidates = []
                selectedIndex = 0
                AgentIMERuntime.candidates.hide()
                updateMarked(client: client)
                return true
            }
            _ = commitCandidate(at: selectedIndex, client: client)
            return true
        }
        if mode == .optimize {
            optimizeDraft += " "
            updateMarked(client: client)
            return true
        }
        return false
    }

    /// 与系统简体拼音一致：有编码时 Return 上屏原始拉丁，不选汉字。
    private func handleReturn(client: IMKTextInput) -> Bool {
        if !pinyin.isEmpty {
            let raw = pinyin
            pinyin = ""
            currentCandidates = []
            allCandidates = []
            selectedIndex = 0
            AgentIMERuntime.candidates.hide()
            insertCommit(client: client, text: raw, intoOptimize: mode == .optimize)
            if mode != .optimize {
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            } else {
                updateMarked(client: client)
            }
            return true
        }
        if mode == .optimize {
            // Commit draft as-is (no structure). Second ~ / ⌃⇧S does L2.
            let draft = optimizeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                commitPlain(client: client, text: draft)
                return true
            }
            mode = .normal
            updateMarked(client: client)
            return true
        }
        return false
    }

    private func handleBackspace(client: IMKTextInput) -> Bool {
        if !pinyin.isEmpty {
            pinyin.removeLast()
            refreshCandidates(client: client)
            return true
        }
        if mode == .optimize {
            if !optimizeDraft.isEmpty {
                optimizeDraft.removeLast()
                updateMarked(client: client)
                return true
            }
            mode = .normal
            updateMarked(client: client)
            return true
        }
        return false
    }

    private func refreshCandidates(client: IMKTextInput) {
        candidatePage = 0
        allCandidates = pyEngine.compose(for: pinyin, limit: 36)
        // 与系统「简体拼音」一致：始终可选手打拉丁；无中文时拉丁为首选（不再显示「无匹配」）
        if !pinyin.isEmpty {
            let raw = OptimizeResult(text: pinyin, level: "EN", note: "英文", remainder: "")
            if allCandidates.isEmpty {
                allCandidates = [raw]
            } else if !allCandidates.contains(where: { $0.text == pinyin && $0.remainder.isEmpty }) {
                allCandidates.append(raw)
            }
        }
        if mode == .optimize && pinyin.isEmpty && !optimizeDraft.isEmpty {
            var preview: [OptimizeResult] = []
            if CodeSettings.l1CorrectionEnabled, let l1 = LocalCorrector().correct(optimizeDraft) {
                preview.append(l1)
            }
            preview.append(OptimizeResult(text: optimizeDraft, level: "raw", note: "原文 · 再按~优化"))
            allCandidates = preview
        }
        applyPage()
        updateMarked(client: client)
        if currentCandidates.isEmpty {
            AgentIMERuntime.candidates.hide()
        } else {
            refreshCandidateWindow()
        }
    }

    private func applyPage(preferIndex: Int? = nil) {
        let start = candidatePage * pageSize
        guard start < allCandidates.count else {
            currentCandidates = []
            selectedIndex = 0
            return
        }
        let end = min(start + pageSize, allCandidates.count)
        currentCandidates = Array(allCandidates[start..<end])
        if let preferIndex {
            selectedIndex = min(max(0, preferIndex), currentCandidates.count - 1)
        } else {
            selectedIndex = 0
        }
    }

    private func updateMarked(client: IMKTextInput) {
        let text: String
        switch mode {
        case .normal:
            if pinyin.isEmpty {
                text = ""
            } else {
                let prev = pyEngine.sentencePreview(for: pinyin)
                // 预上屏汉字 + 未完成拼音，避免满屏英文
                if prev.solid.isEmpty {
                    text = pinyin
                } else if prev.rest.isEmpty {
                    text = prev.solid
                } else {
                    text = prev.solid + prev.rest
                }
            }
        case .optimize:
            let pyPart: String
            if pinyin.isEmpty {
                pyPart = ""
            } else {
                let prev = pyEngine.sentencePreview(for: pinyin)
                pyPart = prev.solid.isEmpty ? pinyin : (prev.rest.isEmpty ? prev.solid : prev.solid + prev.rest)
            }
            text = "~" + optimizeDraft + (pyPart.isEmpty ? "" : "|" + pyPart)
        }
        client.setMarkedText(
            NSAttributedString(string: text),
            selectionRange: NSRange(location: (text as NSString).length, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: NSNotFound)
        )
    }

    @discardableResult
    private func commitPinyinSelection(client: IMKTextInput, intoOptimize: Bool) -> Bool {
        let choice: OptimizeResult?
        if currentCandidates.indices.contains(selectedIndex), currentCandidates[selectedIndex].level == "PY" {
            choice = currentCandidates[selectedIndex]
        } else {
            choice = currentCandidates.first(where: { $0.level == "PY" })
        }
        guard let hit = choice, hit.level != "HINT", PinyinEngine.isCommitable(hit.text) else {
            return false
        }
        let word = hit.text
        let rem = hit.remainder
        currentCandidates = []
        selectedIndex = 0
        AgentIMERuntime.candidates.hide()
        insertCommit(client: client, text: word, intoOptimize: intoOptimize)
        pinyin = rem
        if pinyin.isEmpty {
            if !intoOptimize {
                client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            } else {
                updateMarked(client: client)
            }
        } else {
            refreshCandidates(client: client)
        }
        return true
    }

    private func insertCommit(client: IMKTextInput, text: String, intoOptimize: Bool) {
        let t = EnglishPunctuation.normalize(text)
        guard PinyinEngine.isCommitable(t) else { return }
        if CodeSettings.frequencyRankingEnabled {
            UserFreqStore.shared.record(word: t)
        }
        if intoOptimize {
            optimizeDraft += t
        } else {
            client.insertText(t, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        }
    }

    private func commitPlain(client: IMKTextInput, text: String) {
        client.insertText(EnglishPunctuation.normalize(text), replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        cancelAll(client: client)
    }

    private func cancelAll(client: IMKTextInput) {
        mode = .normal
        pinyin = ""
        optimizeDraft = ""
        currentCandidates = []
        selectedIndex = 0
        client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        AgentIMERuntime.candidates.hide()
    }

    private func runOptimizerAndCommit(client: IMKTextInput) async {
        if !pinyin.isEmpty {
            await MainActor.run {
                _ = self.commitPinyinSelection(client: client, intoOptimize: true)
            }
        }

        // 优先级：~草稿 → 选中文本 → 无则退出
        let (source, replaceRange): (String, NSRange?) = await MainActor.run {
            let draft = self.optimizeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                return (draft, nil)
            }
            if let sel = self.selectedText(client: client) {
                return (sel.text, sel.range)
            }
            return ("", nil)
        }
        guard !source.isEmpty else { return }
        guard CodeSettings.optimizeEnabled else { return }

        let opts = CodeSettings.current
        let corrected: String
        if opts.l1CorrectionEnabled {
            corrected = LocalCorrector().correct(source)?.text ?? source
        } else {
            corrected = source
        }
        do {
            let structured = try await engine.structure(corrected, options: opts)
            let output = EnglishPunctuation.normalize(structured.text)
            await MainActor.run {
                if let range = replaceRange {
                    client.insertText(output, replacementRange: range)
                } else {
                    client.insertText(output, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                }
                self.cancelAll(client: client)
            }
        } catch {
            await MainActor.run {
                let out = EnglishPunctuation.normalize(corrected)
                if let range = replaceRange {
                    client.insertText(out, replacementRange: range)
                } else {
                    client.insertText(out, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
                }
                self.cancelAll(client: client)
            }
        }
    }

    private func selectedText(client: IMKTextInput) -> (text: String, range: NSRange)? {
        let range = client.selectedRange()
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        guard let attr = client.attributedSubstring(from: range),
              let text = Optional(attr.string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (text, range)
    }
}
