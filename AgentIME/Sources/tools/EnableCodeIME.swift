import Foundation
import Carbon

/// Register + enable Code IME (zh-Hans) after install.
@main
struct EnableCodeIME {
    static func main() {
        let appPath = (CommandLine.arguments.dropFirst().first)
            ?? NSString(string: "~/Library/Input Methods/Code.app").expandingTildeInPath
        let url = URL(fileURLWithPath: appPath)

        guard FileManager.default.fileExists(atPath: url.path) else {
            fputs("找不到 Code.app: \(url.path)\n", stderr)
            exit(1)
        }

        let reg = TISRegisterInputSource(url as CFURL)
        print("TISRegisterInputSource(\(url.path)) -> \(reg)")

        // Parent first, then mode (Apple docs).
        let orderedIDs = [
            "com.agentime.inputmethod.Code",
            "com.agentime.inputmethod.Code.Hans",
        ]

        var found: [(String, TISInputSource)] = []
        let all = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] ?? []
        for src in all {
            guard let id = stringProp(src, kTISPropertyInputSourceID) else { continue }
            if orderedIDs.contains(id) {
                found.append((id, src))
                print(
                    "FOUND: \(id) type=\(stringProp(src, kTISPropertyInputSourceType) ?? "?") " +
                    "enabled=\(boolProp(src, kTISPropertyInputSourceIsEnabled) ?? false) " +
                    "enableCapable=\(boolProp(src, kTISPropertyInputSourceIsEnableCapable) ?? false) " +
                    "selectCapable=\(boolProp(src, kTISPropertyInputSourceIsSelectCapable) ?? false) " +
                    "langs=\(stringProp(src, kTISPropertyInputSourceLanguages) ?? "?")"
                )
            }
        }

        if found.isEmpty {
            print("未在系统输入源中发现 Code。")
            print("请确认已安装到 ~/Library/Input Methods/Code.app，然后注销重登。")
            print("添加时：左侧点「简体中文」（不是 English / 其他）。")
            exit(2)
        }

        // Stable order: parent then mode
        for id in orderedIDs {
            guard let src = found.first(where: { $0.0 == id })?.1 else { continue }
            let err = TISEnableInputSource(src)
            let enabled = boolProp(src, kTISPropertyInputSourceIsEnabled) ?? false
            print("ENABLE \(id) status=\(err) nowEnabled=\(enabled)")
            if err == noErr && !enabled {
                print("  WARN: TISEnable 返回成功但 enabled 仍为 false（常见于未公证 adhoc / 需注销后从系统设置添加）")
            }
        }

        // Re-read after enable
        if let mode = find(id: "com.agentime.inputmethod.Code.Hans") {
            let parentOK = boolProp(find(id: "com.agentime.inputmethod.Code")!, kTISPropertyInputSourceIsEnabled) ?? false
            let modeOK = boolProp(mode, kTISPropertyInputSourceIsEnabled) ?? false
            if parentOK && modeOK {
                let sel = TISSelectInputSource(mode)
                print("SELECT mode status=\(sel)")
                print("OK — 菜单栏应能切到 Code (C)")
                exit(0)
            }
        }

        print("PARTIAL — 系统尚未真正启用父输入法。")
        print("请执行：")
        print("  1) 注销并重新登录（必须）")
        print("  2) 系统设置 → 键盘 → 输入法 → + → 左侧「简体中文」→ Code")
        print("  3) 若仍没有：系统设置 → 隐私与安全性 → 看是否有被拦截的 Code，点「仍要打开」")
        print("  4) 再跑一次: \(CommandLine.arguments[0])")
        exit(3)
    }

    static func find(id: String) -> TISInputSource? {
        let all = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] ?? []
        for src in all {
            if stringProp(src, kTISPropertyInputSourceID) == id { return src }
        }
        return nil
    }

    static func stringProp(_ src: TISInputSource, _ key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(src, key) else { return nil }
        let obj = Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue()
        if let s = obj as? String { return s }
        return String(describing: obj)
    }

    static func boolProp(_ src: TISInputSource, _ key: CFString) -> Bool? {
        guard let ptr = TISGetInputSourceProperty(src, key) else { return nil }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(ptr).takeUnretainedValue())
    }
}
