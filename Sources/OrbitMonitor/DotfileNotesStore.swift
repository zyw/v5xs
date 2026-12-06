import AppKit
import Foundation
import MonitorCore
import SwiftUI

/// macOS Finder 风格的 7 色文件标签。
enum DotfileTagColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case gray

    var id: String { rawValue }

    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(srgbRed: 1.00, green: 0.23, blue: 0.19, alpha: 1)    // #FF3B30
        case .orange: return NSColor(srgbRed: 1.00, green: 0.58, blue: 0.00, alpha: 1) // #FF9500
        case .yellow: return NSColor(srgbRed: 1.00, green: 0.80, blue: 0.00, alpha: 1) // #FFCC00
        case .green: return NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1)  // #34C759
        case .blue: return NSColor(srgbRed: 0.00, green: 0.48, blue: 1.00, alpha: 1)   // #007AFF
        case .purple: return NSColor(srgbRed: 0.69, green: 0.32, blue: 0.87, alpha: 1) // #AF52DE
        case .gray: return NSColor(srgbRed: 0.56, green: 0.56, blue: 0.58, alpha: 1)   // #8E8E93
        }
    }

    /// 生成非模板的彩色圆点图标，确保 macOS 原生右键菜单（NSMenu）不会将其染成纯黑。
    func menuSwatchImage(selected: Bool) -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let color = nsColor
        let image = NSImage(size: size, flipped: false) { rect in
            let diameter: CGFloat = selected ? 12 : 10
            let circleRect = NSRect(
                x: (rect.width - diameter) / 2,
                y: (rect.height - diameter) / 2,
                width: diameter,
                height: diameter
            )
            let path = NSBezierPath(ovalIn: circleRect)
            color.setFill()
            path.fill()

            NSColor.black.withAlphaComponent(0.14).setStroke()
            path.lineWidth = 0.75
            path.stroke()

            if selected {
                let check = NSBezierPath()
                check.move(to: NSPoint(x: 4.3, y: 7.0))
                check.line(to: NSPoint(x: 6.2, y: 5.1))
                check.line(to: NSPoint(x: 9.8, y: 8.9))
                check.lineWidth = 1.6
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                NSColor.white.setStroke()
                check.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    var titleKey: StringKey {
        switch self {
        case .red: return .tagRed
        case .orange: return .tagOrange
        case .yellow: return .tagYellow
        case .green: return .tagGreen
        case .blue: return .tagBlue
        case .purple: return .tagPurple
        case .gray: return .tagGray
        }
    }
}

/// 手动备注的 CRUD 和 JSON 持久化。
///
/// 存储位置：`~/Library/Application Support/local.v5xs.app/dotfile-notes.json`
/// 格式：`{ "/Users/me/.npm": "node 缓存", ... }`
@MainActor
final class DotfileNotesStore {
    static let shared = DotfileNotesStore()

    private var notes: [String: String] = [:]
    private var loaded = false

    private init() {}

    // MARK: Public API

    /// 读取指定路径的备注。
    func note(for path: String) -> String? {
        ensureLoaded()
        return notes[path]
    }

    /// 保存备注（空字符串视为删除）。
    func setNote(_ note: String, for path: String) {
        ensureLoaded()
        if note.isEmpty {
            notes.removeValue(forKey: path)
        } else {
            notes[path] = note
        }
        save()
    }

    /// 批量加载所有备注（扫描时一次性读取）。
    func loadAll() -> [String: String] {
        ensureLoaded()
        return notes
    }

    // MARK: Persistence

    private func ensureLoaded() {
        guard !loaded else { return }
        loaded = true
        guard let url = Self.fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        notes = decoded
    }

    private func save() {
        guard let url = Self.fileURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(notes) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Per-user Application Support path.
    private static var fileURL: URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return support?
            .appendingPathComponent("local.v5xs.app", isDirectory: true)
            .appendingPathComponent("dotfile-notes.json")
    }
}

/// 自定义颜色标签的 CRUD 和 JSON 持久化。
///
/// 存储位置：`~/Library/Application Support/local.v5xs.app/dotfile-tags.json`
/// 值约定：颜色名称（`"red"` 等）表示手动指定；`"none"` 表示手动清除默认标签；未记录时使用按风险自动分配的默认标签。
@MainActor
final class DotfileTagsStore {
    static let shared = DotfileTagsStore()
    nonisolated static let clearedSentinel = "none"

    private var overrides: [String: String] = [:]
    private var loaded = false

    private init() {}

    func resolvedTag(for path: String, defaultColor: DotfileTagColor?) -> DotfileTagColor? {
        ensureLoaded()
        return Self.resolve(override: overrides[path], defaultColor: defaultColor)
    }

    func setTag(_ color: DotfileTagColor?, for path: String, defaultColor: DotfileTagColor?) {
        ensureLoaded()
        if color == defaultColor {
            overrides.removeValue(forKey: path)
        } else if let color {
            overrides[path] = color.rawValue
        } else {
            overrides[path] = Self.clearedSentinel
        }
        save()
    }

    func loadAllOverrides() -> [String: String] {
        ensureLoaded()
        return overrides
    }

    nonisolated static func resolve(override: String?, defaultColor: DotfileTagColor?) -> DotfileTagColor? {
        guard let override else { return defaultColor }
        if override == clearedSentinel { return nil }
        return DotfileTagColor(rawValue: override) ?? defaultColor
    }

    private func ensureLoaded() {
        guard !loaded else { return }
        loaded = true
        guard let url = Self.fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        overrides = decoded
    }

    private func save() {
        guard let url = Self.fileURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(overrides) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static var fileURL: URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return support?
            .appendingPathComponent("local.v5xs.app", isDirectory: true)
            .appendingPathComponent("dotfile-tags.json")
    }
}
