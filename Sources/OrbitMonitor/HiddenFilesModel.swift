import Foundation
import AppKit
import MonitorCore

@MainActor
final class HiddenFilesModel: ObservableObject {
    @Published var items: [HiddenFileItem] = []
    @Published var isScanning = false
    @Published var totalSize: Int64 = 0
    @Published var homeDirectorySize: Int64 = 0
    @Published var previousTotalSize: Int64?
    @Published var scannedAt: Date?
    @Published var searchText = ""
    @Published var sortOrder: HiddenFilesSort = .size
    @Published var filter: HiddenFilesFilter = .all
    @Published var expandedDirectories = Set<String>()
    @Published var guideDismissed = false
    @Published var toastMessage: ToastState?
    @Published var errorMessage: String?

    private let scanner: HiddenFilesScanner
    private let notesStore = DotfileNotesStore.shared
    private var lastDeletedItems: [HiddenFileItem] = []
    private var undoTask: Task<Void, Never>?
    private var searchDebounceTask: Task<Void, Never>?
    private var effectiveSearchText = ""
    @Published private(set) var batchCleanItems: [HiddenFileItem] = []

    private static let sortKey = "hiddenFilesSortOrder"
    private static let filterKey = "hiddenFilesFilter"
    private static let depthKey = HiddenFilesScanner.scanDepthKey
    private static let guideKey = "hiddenFilesGuideDismissed"

    init() {
        scanner = HiddenFilesScanner(notes: DotfileNotesStore.shared.loadAll())
        if let raw = UserDefaults.standard.string(forKey: Self.sortKey),
           let sort = HiddenFilesSort(rawValue: raw) { sortOrder = sort }
        if let raw = UserDefaults.standard.string(forKey: Self.filterKey),
           let savedFilter = HiddenFilesFilter(rawValue: raw) { filter = savedFilter }
        guideDismissed = UserDefaults.standard.bool(forKey: Self.guideKey)
    }

    var filteredItems: [HiddenFileItem] {
        var result = items
        if !effectiveSearchText.isEmpty {
            let query = effectiveSearchText.lowercased()
            result = result.filter { item in
                item.name.lowercased().contains(query)
                    || (item.userNote ?? "").lowercased().contains(query)
                    || item.note.lowercased().contains(query)
            }
        }
        switch filter {
        case .all: break
        case .config: result = result.filter { [.shellConfig, .devTools, .ideEditor].contains($0.category) }
        case .cache: result = result.filter { [.packageCache, .containerVM, .xdgDirs].contains($0.category) }
        case .critical: result = result.filter { $0.riskLevel == .dangerous || $0.riskLevel == .caution }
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
        return result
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
        // Only count truly critical files: dangerous (high risk) and protected (cannot delete)
        items.filter { $0.riskLevel == .dangerous || $0.riskLevel == .protected }.count
    }

    var scanDepth: Int {
        max(1, min(3, UserDefaults.standard.integer(forKey: Self.depthKey)))
    }

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        Task {
            await scanner.updateNotes(notesStore.loadAll())
            let result = await scanner.scan(depth: scanDepth) { [weak self] item in
                Task { @MainActor in self?.update(item: item) }
            }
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
        Task {
            if let updated = await scanner.loadChildren(for: directory) {
                updateChild(of: directory, child: updated)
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
        batchCleanItems = items.filter { $0.isSafeToClean && !$0.isProtected && $0.riskLevel == .safe }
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

    func revealInFinder(item: HiddenFileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.path])
    }

    func openInTerminal(item: HiddenFileItem) {
        let directory = item.isDirectory ? item.path.path : item.path.deletingLastPathComponent().path
        let script = """
        tell application "Terminal"
            activate
            do script "cd '\(directory)'"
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

    func onSearchTextChanged() {
        searchDebounceTask?.cancel()
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            self?.effectiveSearchText = self?.searchText ?? ""
        }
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
