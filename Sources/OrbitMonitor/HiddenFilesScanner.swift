import Foundation
import MonitorCore

struct HiddenFileItem: Identifiable, Codable, Sendable {
    let id: String
    let name: String
    let path: URL
    let isDirectory: Bool
    var size: Int64
    let modifiedDate: Date?
    let category: DotfileCategory
    let riskLevel: DeleteRiskLevel
    let autoNoteKey: String
    var userNote: String?
    var tagColor: DotfileTagColor?
    let isProtected: Bool
    var hasPermission: Bool
    let isSafeToClean: Bool
    var sizeLoading: Bool
    var children: [HiddenFileItem]?

    /// 动态获取当前语言的自动备注，语言切换后即时刷新。
    var note: String {
        DotfileKnowledgeBase.note(for: autoNoteKey, language: Localization.currentLanguage)
    }

    /// 根据风险等级与安全清理属性自动推导默认标签色。
    var defaultTagColor: DotfileTagColor? {
        Self.defaultTagColor(riskLevel: riskLevel, isSafeToClean: isSafeToClean)
    }

    static func defaultTagColor(riskLevel: DeleteRiskLevel, isSafeToClean: Bool) -> DotfileTagColor? {
        switch riskLevel {
        case .dangerous, .protected: return .red
        case .caution: return .orange
        case .safe: return isSafeToClean ? .green : nil
        }
    }
}

struct HiddenFilesScanResult: Codable, Sendable {
    let items: [HiddenFileItem]
    let totalSize: Int64
    let homeDirectorySize: Int64
    let previousTotalSize: Int64?
    let scannedAt: Date
}

actor HiddenFilesScanner {
    static let scanDepthKey = "hiddenFilesScanDepth"
    private static let fileURL: URL? = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
    ).first?.appendingPathComponent("local.v5xs.app", isDirectory: true)
        .appendingPathComponent("hidden-files-cache.json")

    private var notes: [String: String]
    private var tagOverrides: [String: String]

    init(notes: [String: String] = [:], tagOverrides: [String: String] = [:]) {
        self.notes = notes
        self.tagOverrides = tagOverrides
    }

    func updateMetadata(notes: [String: String], tagOverrides: [String: String]) {
        self.notes = notes
        self.tagOverrides = tagOverrides
    }

    func invalidateCache() {
        guard let cacheURL = Self.fileURL else { return }
        try? FileManager.default.removeItem(at: cacheURL)
    }

    func scan(
        depth: Int,
        forceRefresh: Bool = false,
        onDiscovered: @Sendable @escaping ([HiddenFileItem]) async -> Void = { _ in },
        progress: @Sendable @escaping (HiddenFileItem) async -> Void
    ) async -> HiddenFilesScanResult {
        let boundedDepth = max(1, min(depth, 3))
        if !forceRefresh, let cached = loadCache(maxAgeSeconds: AppListCacheSetting.seconds, depth: boundedDepth) {
            let currentNotes = self.notes
            let currentOverrides = self.tagOverrides
            return HiddenFilesScanResult(
                items: cached.items.map { item in
                    var copy = item
                    copy.userNote = currentNotes[item.path.path]
                    copy.tagColor = DotfileTagsStore.resolve(
                        override: currentOverrides[item.path.path],
                        defaultColor: item.defaultTagColor
                    )
                    return copy
                },
                totalSize: cached.totalSize,
                homeDirectorySize: cached.homeDirectorySize,
                previousTotalSize: cached.previousTotalSize,
                scannedAt: cached.scannedAt
            )
        }

        let previousTotalSize = loadAnyCache()?.totalSize
        let home = FileManager.default.homeDirectoryForCurrentUser
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: home,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey],
            options: []
        )) ?? []

        let topLevel = urls.filter { url in
            let name = url.lastPathComponent
            guard name.hasPrefix("."), name != ".", name != "..", name != ".vol" else { return false }
            return (try? url.resourceValues(forKeys: [.isHiddenKey]))?.isHidden == true
        }

        let notes = self.notes
        let tagOverrides = self.tagOverrides
        let initialItems = topLevel.map { Self.makeItem(url: $0, depth: boundedDepth, notes: notes, tagOverrides: tagOverrides) }
        await onDiscovered(initialItems)

        let indexedItems = initialItems.enumerated().map { ($0.offset, $0.element) }
        let sizedItems = await withTaskGroup(
            of: (Int, HiddenFileItem).self,
            returning: [(Int, HiddenFileItem)].self
        ) { group in
            var iterator = indexedItems.makeIterator()
            var completedItems: [(Int, HiddenFileItem)] = []

            for _ in 0..<min(4, topLevel.count) {
                guard let (index, _) = iterator.next() else { break }
                let url = topLevel[index]
                group.addTask {
                    let item = await Self.calculateSize(url: url, maxDepth: 3, displayDepth: boundedDepth, notes: notes, tagOverrides: tagOverrides)
                    return (index, item)
                }
            }

            while let (index, item) = await group.next() {
                completedItems.append((index, item))
                await progress(item)
                if let (nextIndex, _) = iterator.next() {
                    let url = topLevel[nextIndex]
                    group.addTask {
                        let nextItem = await Self.calculateSize(
                            url: url,
                            maxDepth: 3,
                            displayDepth: boundedDepth,
                            notes: notes,
                            tagOverrides: tagOverrides
                        )
                        return (nextIndex, nextItem)
                    }
                }
            }
            return completedItems
        }

        var results = initialItems
        for (index, item) in sizedItems {
            results[index] = item
        }
        let sortedResults = results.sorted { $0.size > $1.size }
        let totalSize = sortedResults.reduce(0) { $0 + $1.size }
        let result = HiddenFilesScanResult(
            items: sortedResults,
            totalSize: totalSize,
            homeDirectorySize: Self.volumeUsedCapacity(at: home),
            previousTotalSize: previousTotalSize,
            scannedAt: Date()
        )
        saveCache(result, depth: boundedDepth)
        return result
    }

    func loadChildren(for directory: HiddenFileItem) async -> HiddenFileItem? {
        guard directory.isDirectory else { return nil }
        let notes = self.notes
        let tagOverrides = self.tagOverrides
        let path = directory.path
        return await Task.detached(priority: .userInitiated) {
            var item = directory
            if !Self.hasReadPermission(path) {
                item.hasPermission = false
                item.children = []
                item.sizeLoading = false
                return item
            }
            item.hasPermission = true
            item.children = Self.childItems(url: path, depth: 1, notes: notes, tagOverrides: tagOverrides)
            item.sizeLoading = false
            return item
        }.value
    }

    private static func makeItem(url: URL, depth: Int, notes: [String: String], tagOverrides: [String: String]) -> HiddenFileItem {
        let name = url.lastPathComponent
        let category = DotfileKnowledgeBase.categorize(name: name, path: url)
        let riskLevel = DotfileKnowledgeBase.riskLevel(for: name, category: category)
        let isSafeToClean = DotfileKnowledgeBase.isSafeToClean(name: name, category: category)
        let defaultTag = HiddenFileItem.defaultTagColor(riskLevel: riskLevel, isSafeToClean: isSafeToClean)
        let values = try? url.resourceValues(
            forKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .isReadableKey]
        )
        let isDirectory = values?.isDirectory == true
        let size: Int64 = isDirectory ? 0 : Int64(values?.fileSize ?? 0)
        return HiddenFileItem(
            id: url.path,
            name: name,
            path: url,
            isDirectory: isDirectory,
            size: size,
            modifiedDate: values?.contentModificationDate,
            category: category,
            riskLevel: riskLevel,
            autoNoteKey: name,
            userNote: notes[url.path],
            tagColor: DotfileTagsStore.resolve(override: tagOverrides[url.path], defaultColor: defaultTag),
            isProtected: DotfileKnowledgeBase.isProtected(name),
            hasPermission: values?.isReadable ?? false,
            isSafeToClean: isSafeToClean,
            sizeLoading: isDirectory,
            children: nil
        )
    }

    private static func calculateSize(
        url: URL,
        maxDepth: Int,
        displayDepth: Int,
        notes: [String: String],
        tagOverrides: [String: String]
    ) async -> HiddenFileItem {
        await Task.detached(priority: .userInitiated) {
            var item = makeItem(url: url, depth: displayDepth, notes: notes, tagOverrides: tagOverrides)
            if item.isDirectory {
                item.size = directorySize(url: url, maxDepth: maxDepth)
                item.sizeLoading = false
            }
            return item
        }.value
    }

    private static func childItems(
        url: URL,
        depth: Int,
        notes: [String: String],
        tagOverrides: [String: String]
    ) -> [HiddenFileItem]? {
        guard depth > 0 else { return nil }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .isReadableKey],
            options: []
        )) ?? []
        return urls.map { childURL in
            var item = makeItem(url: childURL, depth: depth, notes: notes, tagOverrides: tagOverrides)
            if item.isDirectory {
                item.size = directorySize(url: childURL, maxDepth: 3)
                item.sizeLoading = false
            }
            return item
        }
        .sorted { $0.size > $1.size }
    }

    private static func directorySize(url: URL, maxDepth: Int) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey],
            options: [.skipsPackageDescendants]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard depth(of: fileURL, relativeTo: url) <= maxDepth else {
                enumerator.skipDescendants()
                continue
            }
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey])
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }
        return total
    }

    private static func depth(of url: URL, relativeTo base: URL) -> Int {
        let basePath = base.path + "/"
        guard url.path.hasPrefix(basePath) else { return 0 }
        let relativePath = url.path.dropFirst(basePath.count)
        guard !relativePath.isEmpty else { return 0 }
        return relativePath.components(separatedBy: "/").count
    }

    private static func hasReadPermission(_ path: URL) -> Bool {
        FileManager.default.isReadableFile(atPath: path.path)
    }

    private static func volumeUsedCapacity(at directory: URL) -> Int64 {
        let values = try? directory.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ])
        guard let totalCapacity = values?.volumeTotalCapacity,
              let availableCapacity = values?.volumeAvailableCapacityForImportantUsage else {
            return 0
        }
        return max(0, Int64(totalCapacity) - availableCapacity)
    }

    private func loadCache(maxAgeSeconds: TimeInterval, depth: Int) -> HiddenFilesScanResult? {
        guard let cacheURL = Self.fileURL, let data = try? Data(contentsOf: cacheURL),
              let entry = try? JSONDecoder().decode(CachedResult.self, from: data),
              entry.schemaVersion == CachedResult.currentSchemaVersion,
              entry.depth == depth,
              Date().timeIntervalSince(entry.result.scannedAt) <= maxAgeSeconds else { return nil }
        return entry.result
    }

    private func loadAnyCache() -> HiddenFilesScanResult? {
        guard let cacheURL = Self.fileURL, let data = try? Data(contentsOf: cacheURL),
              let entry = try? JSONDecoder().decode(CachedResult.self, from: data) else { return nil }
        return entry.result
    }

    private func saveCache(_ result: HiddenFilesScanResult, depth: Int) {
        guard let cacheURL = Self.fileURL else { return }
        try? FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        guard let data = try? JSONEncoder().encode(
            CachedResult(schemaVersion: CachedResult.currentSchemaVersion, depth: depth, result: result)
        ) else { return }
        try? data.write(to: cacheURL, options: [.atomic])
    }

    private struct CachedResult: Codable {
        static let currentSchemaVersion = 2
        let schemaVersion: Int?
        let depth: Int
        let result: HiddenFilesScanResult
    }
}
