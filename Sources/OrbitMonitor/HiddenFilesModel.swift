import Foundation
import AppKit
import MonitorCore

@MainActor
final class HiddenFilesModel: ObservableObject {
    @Published var items: [HiddenFileItem] = [] {
        didSet { recomputeFilteredItems() }
    }
    @Published var isScanning = false
    @Published var totalSize: Int64 = 0
    @Published var homeDirectorySize: Int64 = 0
    @Published var previousTotalSize: Int64?
    @Published var scannedAt: Date?
    @Published var searchText = "" {
        didSet {
            guard oldValue != searchText else { return }
            recomputeFilteredItems()
        }
    }
    @Published var sortOrder: HiddenFilesSort = .size {
        didSet {
            guard oldValue != sortOrder else { return }
            recomputeFilteredItems()
        }
    }
    @Published var filter: HiddenFilesFilter = .all {
        didSet {
            guard oldValue != filter else { return }
            recomputeFilteredItems()
        }
    }
    @Published var tagFilter: DotfileTagColor? = nil {
        didSet {
            guard oldValue != tagFilter else { return }
            recomputeFilteredItems()
        }
    }
    @Published var expandedDirectories = Set<String>()
    @Published var guideDismissed = false
    @Published var toastMessage: ToastState?
    @Published var errorMessage: String?

    /// 缓存过滤排序结果，避免单次 SwiftUI 渲染中多次重复遍历与排序。
    private(set) var filteredItems: [HiddenFileItem] = []
    private(set) var filteredTotalSize: Int64 = 0
    private(set) var filteredCriticalCount: Int = 0

    private let scanner: HiddenFilesScanner
    private let notesStore = DotfileNotesStore.shared
    private let tagsStore = DotfileTagsStore.shared
    private var lastDeletedItems: [(item: HiddenFileItem, parentID: String?, trashedURL: URL)] = []
    private var deletingIDs = Set<String>()
    private var undoTask: Task<Void, Never>?
    @Published private(set) var batchCleanItems: [HiddenFileItem] = []

    private static let sortKey = "hiddenFilesSortOrder"
    private static let filterKey = "hiddenFilesFilter"
    private static let depthKey = HiddenFilesScanner.scanDepthKey
    private static let guideKey = "hiddenFilesGuideDismissed_v2"

    init() {
        scanner = HiddenFilesScanner(
            notes: DotfileNotesStore.shared.loadAll(),
            tagOverrides: DotfileTagsStore.shared.loadAllOverrides()
        )
        if let raw = UserDefaults.standard.string(forKey: Self.sortKey),
           let sort = HiddenFilesSort(rawValue: raw) { sortOrder = sort }
        if let raw = UserDefaults.standard.string(forKey: Self.filterKey),
           let savedFilter = HiddenFilesFilter(rawValue: raw) { filter = savedFilter }
        guideDismissed = UserDefaults.standard.bool(forKey: Self.guideKey)
    }

    private func recomputeFilteredItems() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = items.filter { item in
            if !query.isEmpty {
                let matches = item.name.localizedCaseInsensitiveContains(query)
                    || (item.userNote?.localizedCaseInsensitiveContains(query) ?? false)
                    || item.note.localizedCaseInsensitiveContains(query)
                if !matches { return false }
            }
            switch filter {
            case .all: break
            case .config:
                if ![.shellConfig, .devTools, .ideEditor].contains(item.category) { return false }
            case .cache:
                if ![.packageCache, .containerVM, .xdgDirs].contains(item.category) { return false }
            case .critical:
                if item.riskLevel != .dangerous && item.riskLevel != .caution { return false }
            }
            if let tagFilter, item.tagColor != tagFilter { return false }
            return true
        }

        let categoryOrder = DotfileCategory.allCases
        result.sort { lhs, rhs in
            switch sortOrder {
            case .size: return lhs.size > rhs.size
            case .name: return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .date: return (lhs.modifiedDate ?? .distantPast) > (rhs.modifiedDate ?? .distantPast)
            case .category:
                let lhsIndex = categoryOrder.firstIndex(of: lhs.category) ?? 0
                let rhsIndex = categoryOrder.firstIndex(of: rhs.category) ?? 0
                return lhsIndex == rhsIndex ? lhs.size > rhs.size : lhsIndex < rhsIndex
            }
        }

        filteredItems = result
        var sizeSum: Int64 = 0
        var criticalCount = 0
        for item in result {
            sizeSum += item.size
            if item.riskLevel == .dangerous || item.riskLevel == .caution {
                criticalCount += 1
            }
        }
        filteredTotalSize = sizeSum
        filteredCriticalCount = criticalCount
    }

    var diskPercentage: Double {
        guard homeDirectorySize > 0 else { return 0 }
        return Double(totalSize) / Double(homeDirectorySize) * 100
    }

    var sizeDelta: Int64? {
        guard let previous = previousTotalSize else { return nil }
        return totalSize - previous
    }

    var criticalFilesCount: Int {
        items.filter { $0.riskLevel == .dangerous || $0.riskLevel == .caution }.count
    }

    var tagCounts: [DotfileTagColor: Int] {
        var counts: [DotfileTagColor: Int] = [:]
        for item in items {
            if let color = item.tagColor {
                counts[color, default: 0] += 1
            }
        }
        return counts
    }

    var scanDepth: Int {
        max(1, min(3, UserDefaults.standard.integer(forKey: Self.depthKey)))
    }

    /// 首次进入或切回 Tab 时加载（优先复用有效缓存）。
    func load() {
        runScan(forceRefresh: false)
    }

    /// 手动刷新：绕过缓存重新扫描。
    func refresh(force: Bool = true) {
        runScan(forceRefresh: force)
    }

    private func runScan(forceRefresh: Bool) {
        guard !isScanning else { return }
        isScanning = true
        Task {
            await scanner.updateMetadata(notes: notesStore.loadAll(), tagOverrides: tagsStore.loadAllOverrides())
            let result = await scanner.scan(
                depth: scanDepth,
                forceRefresh: forceRefresh,
                onDiscovered: { [weak self] discovered in
                    await MainActor.run {
                        self?.items = discovered
                        self?.totalSize = discovered.reduce(0) { $0 + $1.size }
                    }
                },
                progress: { [weak self] item in
                    await MainActor.run { self?.update(item: item) }
                }
            )
            items = result.items
            totalSize = result.totalSize
            homeDirectorySize = result.homeDirectorySize
            previousTotalSize = result.previousTotalSize
            scannedAt = result.scannedAt
            isScanning = false
        }
    }

    func update(item: HiddenFileItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
            totalSize = items.reduce(0) { $0 + $1.size }
        }
    }

    func updateChild(of directory: HiddenFileItem, child: HiddenFileItem) {
        guard let directoryIndex = items.firstIndex(where: { $0.id == directory.id }) else { return }
        items[directoryIndex].hasPermission = child.hasPermission
        items[directoryIndex].sizeLoading = false
        items[directoryIndex].children = child.children ?? []
    }

    func loadChildren(for directory: HiddenFileItem) {
        guard directory.isDirectory,
              let index = items.firstIndex(where: { $0.id == directory.id }),
              items[index].children == nil else { return }
        items[index].sizeLoading = true
        Task {
            if let updated = await scanner.loadChildren(for: directory) {
                updateChild(of: directory, child: updated)
            } else if let idx = items.firstIndex(where: { $0.id == directory.id }) {
                items[idx].sizeLoading = false
            }
        }
    }

    func toggleExpand(directory: HiddenFileItem) {
        guard directory.isDirectory else { return }
        if expandedDirectories.contains(directory.id) {
            expandedDirectories.remove(directory.id)
        } else {
            expandedDirectories.insert(directory.id)
            loadChildren(for: directory)
        }
    }

    func toggleExpand(directoryID: String) {
        if expandedDirectories.contains(directoryID) {
            expandedDirectories.remove(directoryID)
        } else {
            expandedDirectories.insert(directoryID)
        }
    }

    func delete(item: HiddenFileItem, parentID: String? = nil) {
        guard !item.isProtected, !deletingIDs.contains(item.id) else { return }
        deletingIDs.insert(item.id)
        Task { [weak self] in
            guard let self else { return }
            defer { self.deletingIDs.remove(item.id) }
            do {
                let trashedURL = try await self.recycleItem(at: item.path)
                TelemetryService.recordFeatureUse()
                Task { await self.scanner.invalidateCache() }
                self.lastDeletedItems = [(item, parentID, trashedURL)]
                if let parentID,
                   let parentIndex = self.items.firstIndex(where: { $0.id == parentID }) {
                    self.items[parentIndex].children?.removeAll { $0.id == item.id }
                    self.items[parentIndex].size = max(0, self.items[parentIndex].size - item.size)
                } else {
                    self.items.removeAll { $0.id == item.id }
                }
                self.totalSize = max(0, self.totalSize - item.size)
                self.toastMessage = ToastState(message: Strings.current(.toastDeleted)) { [weak self] in self?.undoDelete() }
                self.undoTask?.cancel()
                self.undoTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.lastDeletedItems = []
                    self?.toastMessage = nil
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func undoDelete() {
        var restoredAny = false
        for record in lastDeletedItems {
            guard let restored = restore(item: record.item, from: record.trashedURL) else { continue }
            restoredAny = true
            if let parentID = record.parentID,
               let parentIndex = items.firstIndex(where: { $0.id == parentID }) {
                var children = items[parentIndex].children ?? []
                children.append(restored)
                children.sort { $0.size > $1.size }
                items[parentIndex].children = children
                items[parentIndex].size += restored.size
            } else {
                items.append(restored)
            }
            totalSize += restored.size
        }
        if restoredAny {
            Task { await scanner.invalidateCache() }
        }
        lastDeletedItems = []
        undoTask?.cancel()
        undoTask = nil
        toastMessage = nil
    }

    func prepareBatchClean() {
        let candidates = items.filter { $0.isSafeToClean && !$0.isProtected && $0.riskLevel == .safe }
        if candidates.isEmpty {
            showSimpleToast(Strings.current(.noSafeCachesToClean))
            return
        }
        batchCleanItems = candidates
    }

    private func showSimpleToast(_ message: String) {
        toastMessage = ToastState(message: message, undoAction: nil)
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    func cancelBatchClean() {
        batchCleanItems = []
    }

    func confirmBatchClean() {
        let safeItems = batchCleanItems.filter { !deletingIDs.contains($0.id) }
        guard !safeItems.isEmpty else { return }
        batchCleanItems = []
        for item in safeItems { deletingIDs.insert(item.id) }
        Task { [weak self] in
            guard let self else { return }
            defer {
                for item in safeItems { self.deletingIDs.remove(item.id) }
            }
            var failures = 0
            var cleanedRecords: [(item: HiddenFileItem, parentID: String?, trashedURL: URL)] = []
            for item in safeItems {
                do {
                    let trashedURL = try await self.recycleItem(at: item.path)
                    cleanedRecords.append((item, nil, trashedURL))
                } catch {
                    failures += 1
                }
            }
            if !cleanedRecords.isEmpty {
                TelemetryService.recordFeatureUse()
                Task { await self.scanner.invalidateCache() }
            }
            let cleanedIDs = Set(cleanedRecords.map(\.item.id))
            let cleanedBytes = cleanedRecords.reduce(0) { $0 + $1.item.size }
            self.items.removeAll { cleanedIDs.contains($0.id) }
            self.totalSize = max(0, self.totalSize - cleanedBytes)
            self.lastDeletedItems = cleanedRecords
            let cleaned = cleanedRecords.count
            if cleaned > 0 {
                self.toastMessage = ToastState(
                    message: Strings.current(.toastCleaned, cleaned, ByteCountFormatter.string(fromByteCount: cleanedBytes, countStyle: .file)),
                    undoAction: { [weak self] in self?.undoDelete() }
                )
            }
            if failures > 0 {
                self.errorMessage = Strings.current(.batchCleanFailed, failures)
            }
            self.undoTask?.cancel()
            self.undoTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                self?.lastDeletedItems = []
                self?.toastMessage = nil
            }
        }
    }

    /// 优先通过 Finder（`NSWorkspace.shared.recycle`）将隐藏项移到废纸篓，确保刷新 Dock 废纸篓状态与音效；
    /// 若不可用则回退到 `FileManager.trashItem`。移入后去掉开头的 `.` 并清除隐藏属性，避免在废纸篓中仍不可见。
    private func recycleItem(at url: URL) async throws -> URL {
        do {
            let trashedURL = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                NSWorkspace.shared.recycle([url]) { newURLs, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    if let dest = newURLs[url] ?? newURLs.values.first {
                        continuation.resume(returning: dest)
                    } else {
                        continuation.resume(throwing: CocoaError(.fileNoSuchFile))
                    }
                }
            }
            return Self.makeVisibleInTrash(trashedURL)
        } catch {
            let fallbackURL = try await Task.detached(priority: .userInitiated) { () -> URL in
                var resultingURL: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
                guard let dest = resultingURL as URL? else {
                    throw error
                }
                return Self.makeVisibleInTrash(dest)
            }.value
            return fallbackURL
        }
    }

    /// 将废纸篓中的点文件重命名为 `(.原名)` 并清除隐藏标记，使其在 Finder 废纸篓窗口中直接可见。
    nonisolated static func makeVisibleInTrash(_ trashedURL: URL) -> URL {
        let fm = FileManager.default
        let name = trashedURL.lastPathComponent
        var finalURL = trashedURL

        if name.hasPrefix(".") {
            let parent = trashedURL.deletingLastPathComponent()
            let baseName = "(\(name))"
            var candidate = parent.appendingPathComponent(baseName)
            var suffix = 2
            while (try? fm.attributesOfItem(atPath: candidate.path)) != nil {
                candidate = parent.appendingPathComponent("\(baseName) \(suffix)")
                suffix += 1
            }
            if (try? fm.moveItem(at: trashedURL, to: candidate)) != nil {
                finalURL = candidate
            }
        }

        var values = URLResourceValues()
        values.isHidden = false
        try? finalURL.setResourceValues(values)
        return finalURL
    }

    private func restore(item: HiddenFileItem, from trashedURL: URL) -> HiddenFileItem? {
        let fm = FileManager.default
        guard (try? fm.attributesOfItem(atPath: trashedURL.path)) != nil else { return nil }
        do {
            try fm.createDirectory(at: item.path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: trashedURL, to: item.path)
            return item
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func updateNote(for item: HiddenFileItem, note: String) {
        notesStore.setNote(note, for: item.path.path)
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].userNote = note.isEmpty ? nil : note
        }
    }

    func updateTagColor(for item: HiddenFileItem, color: DotfileTagColor?) {
        tagsStore.setTag(color, for: item.path.path, defaultColor: item.defaultTagColor)
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].tagColor = color
        }
    }

    func revealInFinder(item: HiddenFileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.path])
    }

    func openInTerminal(item: HiddenFileItem) {
        let directory = item.isDirectory ? item.path : item.path.deletingLastPathComponent()
        TerminalLauncher.open(directory: directory)
    }

    func openWithDefaultEditor(item: HiddenFileItem) {
        EditorLauncher.open(url: item.path)
    }

    func displayPath(for item: HiddenFileItem) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fullPath = item.path.path
        if fullPath.hasPrefix(home) {
            return "~" + fullPath.dropFirst(home.count)
        }
        return fullPath
    }

    func copyFileName(item: HiddenFileItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.name, forType: .string)
    }

    func copyPath(item: HiddenFileItem, absolute: Bool) {
        let text = absolute ? item.path.path : displayPath(for: item)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }



    func dismissGuide() {
        guideDismissed = true
        UserDefaults.standard.set(true, forKey: Self.guideKey)
    }

    func persistDisplayState() {
        UserDefaults.standard.set(sortOrder.rawValue, forKey: Self.sortKey)
        UserDefaults.standard.set(filter.rawValue, forKey: Self.filterKey)
    }
}
