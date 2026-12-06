import AppKit
import Foundation
import UniformTypeIdentifiers

/// 可选编辑器应用条目（用于设置页下拉选择器）。
struct EditorAppOption: Identifiable, Hashable {
    /// 持久化标识：优先使用 Bundle ID，无 Bundle ID 时退回到 `.app` 路径。
    let id: String
    let name: String
    let appURL: URL
}

/// 负责发现本机已安装的常见编辑器应用，并用用户配置的编辑器打开文件或目录。
@MainActor
enum EditorLauncher {
    nonisolated static let defaultsKey = "preferredEditorApp"
    /// 空字符串表示沿用 macOS 系统默认打开方式。
    nonisolated static let systemDefaultID = ""

    private static let knownEditors: [(bundleID: String, fallbackName: String)] = [
        ("com.microsoft.VSCode", "Visual Studio Code"),
        ("com.microsoft.VSCodeInsiders", "Visual Studio Code - Insiders"),
        ("com.todesktop.230313mzl4w4u92", "Cursor"),
        ("com.exafunction.windsurf", "Windsurf"),
        ("dev.zed.Zed", "Zed"),
        ("com.google.antigravity", "Antigravity"),
        ("com.trae.app", "Trae"),
        ("com.bytedance.trae", "Trae"),
        ("com.sublimetext.4", "Sublime Text"),
        ("com.sublimetext.3", "Sublime Text 3"),
        ("com.coteditor.CotEditor", "CotEditor"),
        ("com.barebones.bbedit", "BBEdit"),
        ("abnerworks.Typora", "Typora"),
        ("com.apple.dt.Xcode", "Xcode"),
        ("com.apple.TextEdit", "TextEdit"),
        ("com.jetbrains.intellij", "IntelliJ IDEA"),
        ("com.jetbrains.intellij.ce", "IntelliJ IDEA CE"),
        ("com.jetbrains.WebStorm", "WebStorm"),
        ("com.jetbrains.pycharm", "PyCharm"),
        ("com.jetbrains.goland", "GoLand"),
        ("com.panic.Nova", "Nova"),
        ("com.macromates.TextMate", "TextMate"),
        ("com.neovide.neovide", "Neovide"),
        ("org.vim.MacVim", "MacVim"),
    ]

    static var preferredIdentifier: String {
        let stored = UserDefaults.standard.string(forKey: defaultsKey) ?? ""
        return stored.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func setPreferredIdentifier(_ identifier: String) {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed, forKey: defaultsKey)
    }

    /// 返回本机已安装的常见编辑器列表，并确保当前已选的自定义应用也包含在内。
    static func availableEditors(includingSelected selectedID: String) -> [EditorAppOption] {
        var options: [EditorAppOption] = []
        var seen = Set<String>()

        for entry in knownEditors {
            guard let url = resolveAppURL(for: entry.bundleID) else { continue }
            if seen.insert(entry.bundleID).inserted {
                options.append(EditorAppOption(
                    id: entry.bundleID,
                    name: displayName(for: url, fallback: entry.fallbackName),
                    appURL: url
                ))
            }
        }

        if !selectedID.isEmpty, !seen.contains(selectedID), let url = resolveAppURL(for: selectedID) {
            options.append(EditorAppOption(
                id: selectedID,
                name: displayName(for: url, fallback: url.deletingPathExtension().lastPathComponent),
                appURL: url
            ))
        }

        return options
    }

    /// 弹出系统文件选择框，允许用户选择任意 `.app` 作为默认编辑器。
    static func pickCustomEditorApp() -> String? {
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

    /// 用用户配置的默认编辑器打开指定文件或目录；未配置或应用不存在时回退到系统默认方式。
    static func open(url: URL) {
        let preferred = preferredIdentifier
        guard !preferred.isEmpty, let appURL = resolveAppURL(for: preferred) else {
            NSWorkspace.shared.open(url)
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { _, error in
            if error != nil {
                Task { @MainActor in
                    NSWorkspace.shared.open(url)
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
        if identifier == "com.apple.TextEdit" {
            let fallback = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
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
}
