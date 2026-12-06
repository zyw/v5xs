import AppKit
import Foundation
import UniformTypeIdentifiers

/// 可选终端应用条目（用于设置页下拉选择器）。
struct TerminalAppOption: Identifiable, Hashable {
    /// 持久化标识：优先使用 Bundle ID，无 Bundle ID 时退回到 `.app` 路径。
    let id: String
    let name: String
    let appURL: URL
}

/// 负责发现本机已安装的终端应用，并在指定目录中打开用户配置的终端。
@MainActor
enum TerminalLauncher {
    nonisolated static let defaultsKey = "preferredTerminalApp"
    nonisolated static let defaultBundleID = "com.apple.Terminal"

    private static let knownTerminals: [(bundleID: String, fallbackName: String)] = [
        ("com.apple.Terminal", "Terminal"),
        ("com.googlecode.iterm2", "iTerm"),
        ("dev.warp.Warp-Stable", "Warp"),
        ("dev.warp.Warp-Preview", "Warp Preview"),
        ("com.mitchellh.ghostty", "Ghostty"),
        ("com.github.wez.wezterm", "WezTerm"),
        ("org.alacritty", "Alacritty"),
        ("net.kovidgoyal.kitty", "kitty"),
        ("co.zeit.hyper", "Hyper"),
        ("org.tabby", "Tabby"),
        ("com.raphaelamorim.rio", "Rio"),
        ("dev.commandline.waveterm", "Wave"),
        ("com.cmuxterm.app", "cmux"),
    ]

    static var preferredIdentifier: String {
        let stored = UserDefaults.standard.string(forKey: defaultsKey) ?? ""
        return stored.isEmpty ? defaultBundleID : stored
    }

    static func setPreferredIdentifier(_ identifier: String) {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed.isEmpty ? defaultBundleID : trimmed, forKey: defaultsKey)
    }

    /// 返回本机已安装的常见终端列表，并确保当前已选的自定义应用也包含在内。
    static func availableTerminals(includingSelected selectedID: String) -> [TerminalAppOption] {
        var options: [TerminalAppOption] = []
        var seen = Set<String>()

        for entry in knownTerminals {
            guard let url = resolveAppURL(for: entry.bundleID) else { continue }
            if seen.insert(entry.bundleID).inserted {
                options.append(TerminalAppOption(
                    id: entry.bundleID,
                    name: displayName(for: url, fallback: entry.fallbackName),
                    appURL: url
                ))
            }
        }

        if !selectedID.isEmpty, !seen.contains(selectedID), let url = resolveAppURL(for: selectedID) {
            options.append(TerminalAppOption(
                id: selectedID,
                name: displayName(for: url, fallback: url.deletingPathExtension().lastPathComponent),
                appURL: url
            ))
        }

        return options
    }

    /// 弹出系统文件选择框，允许用户选择任意 `.app` 作为终端。
    static func pickCustomTerminalApp() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if let bundleID = Bundle(url: url)?.bundleIdentifier, !bundleID.isEmpty {
            return bundleID
        }
        return url.path
    }

    /// 用用户配置的终端应用打开指定目录；配置的应用不存在时回退到系统终端。
    static func open(directory: URL) {
        let preferred = preferredIdentifier
        let appURL = resolveAppURL(for: preferred) ?? resolveAppURL(for: defaultBundleID)
        guard let appURL else {
            openWithAppleScriptFallback(directory: directory)
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([directory], withApplicationAt: appURL, configuration: config) { _, error in
            if error != nil, preferred == defaultBundleID {
                Task { @MainActor in
                    openWithAppleScriptFallback(directory: directory)
                }
            }
        }
    }

    private static func resolveAppURL(for identifier: String) -> URL? {
        if identifier.hasPrefix("/") {
            let url = URL(fileURLWithPath: identifier)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
            return url
        }
        if identifier == defaultBundleID {
            let fallback = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            if FileManager.default.fileExists(atPath: fallback.path) {
                return fallback
            }
        }
        return nil
    }

    private static func displayName(for appURL: URL, fallback: String) -> String {
        let name = FileManager.default.displayName(atPath: appURL.path)
        if name.hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name.isEmpty ? fallback : name
    }

    private static func openWithAppleScriptFallback(directory: URL) {
        let shellEscaped = directory.path.replacingOccurrences(of: "'", with: "'\\''")
        let appleScriptEscaped = shellEscaped
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "cd '\(appleScriptEscaped)'"
        end tell
        """
        NSAppleScript(source: script)?.executeAndReturnError(nil)
    }
}
