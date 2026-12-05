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
    private var lastDeletedItems: [HiddenFileItem] = []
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

    func delete(item: HiddenFileItem) {
        guard !item.isProtected else { return }
        do {
            try FileManager.default.trashItem(at: item.path, resultingItemURL: nil)
            Task { await scanner.invalidateCache() }
            lastDeletedItems = [item]
            items.removeAll { $0.id == item.id }
            totalSize -= item.size
            toastMessage = ToastState(message: Strings.current(.toastDeleted)) { [weak self] in self?.undoDelete() }
            undoTask?.cancel()
            undoTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                self?.lastDeletedItems = []
                self?.toastMessage = nil
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func undoDelete() {
        let restoredItems = lastDeletedItems.compactMap { restore(item: $0) }
        items.append(contentsOf: restoredItems)
        totalSize += restoredItems.reduce(0) { $0 + $1.size }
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
        let safeItems = batchCleanItems
        guard !safeItems.isEmpty else { return }
        batchCleanItems = []
        var failures = 0
        var cleanedItems: [HiddenFileItem] = []
        for item in safeItems {
            do {
                try FileManager.default.trashItem(at: item.path, resultingItemURL: nil)
                cleanedItems.append(item)
                Task { await scanner.invalidateCache() }
            }
            catch { failures += 1 }
        }
        let cleanedIDs = Set(cleanedItems.map(\.id))
        items.removeAll { cleanedIDs.contains($0.id) }
        totalSize -= cleanedItems.reduce(0) { $0 + $1.size }
        lastDeletedItems = cleanedItems
        let cleaned = safeItems.count - failures
        if cleaned > 0 {
            toastMessage = ToastState(
                message: Strings.current(.toastCleaned, cleaned, ByteCountFormatter.string(fromByteCount: cleanedItems.reduce(0) { $0 + $1.size }, countStyle: .file)),
                undoAction: { [weak self] in self?.undoDelete() }
            )
        }
        if failures > 0 {
            errorMessage = Strings.current(.batchCleanFailed, failures)
        }
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func restore(item: HiddenFileItem) -> HiddenFileItem? {
        guard let trashURL = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first else { return nil }
        do {
            let possibleNames = [item.name, " \(item.name)", item.path.lastPathComponent]
            let restoredName = possibleNames.first {
                FileManager.default.fileExists(atPath: trashURL.appendingPathComponent($0).path)
            }
            guard let restoredName else { return nil }
            try FileManager.default.createDirectory(at: item.path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(
                at: trashURL.appendingPathComponent(restoredName),
                to: item.path
            )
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
        let directory = item.isDirectory ? item.path.path : item.path.deletingLastPathComponent().path
        let shellEscaped = directory.replacingOccurrences(of: "'", with: "'\\''")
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

    func openWithDefaultEditor(item: HiddenFileItem) {
        guard !item.isDirectory else { return }
        NSWorkspace.shared.open(item.path)
    }

    func copyPath(item: HiddenFileItem, absolute: Bool) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let text = absolute ? item.path.path : "~" + item.path.path.dropFirst(home.count)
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
