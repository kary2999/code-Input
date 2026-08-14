import Foundation
import AppKit

/// Runtime OS compatibility helpers for Code IME.
enum CodeCompat {
    static let minimumMajor = 13
    static let supportedMajorRange = 13...26 // documented support window; re-verify each major

    static var osMajor: Int {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }

    static var osVersionString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    static var isSupportedOS: Bool {
        osMajor >= minimumMajor
    }

    /// Prefer fewer / shorter-lived candidate panels on newer macOS (window memory pressure).
    static var preferAggressiveCandidateHide: Bool {
        osMajor >= 15
    }

    static func logStartup() {
        let arch: String
        #if arch(arm64)
        arch = "arm64"
        #elseif arch(x86_64)
        arch = "x86_64"
        #else
        arch = "unknown"
        #endif
        NSLog("Code IME compat: macOS \(osVersionString) arch=\(arch) min=\(minimumMajor) sandbox=off(local)")
        if !isSupportedOS {
            NSLog("Code IME WARNING: macOS \(osVersionString) below minimum \(minimumMajor)")
        }
        if osMajor > supportedMajorRange.upperBound {
            NSLog("Code IME WARNING: macOS \(osVersionString) newer than tested range \(supportedMajorRange); report regressions")
        }
    }
}

enum CodeIMELog {
    static func keys(_ msg: String) {
        let line = "keys: \(msg)"
        NSLog("CodeIME %@", line)
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("CodeIME.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let row = "\(stamp) \(line)\n"
        guard let data = row.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: url.path),
           let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}
