import Foundation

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
