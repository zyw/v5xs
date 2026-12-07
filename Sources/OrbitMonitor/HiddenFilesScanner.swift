import Darwin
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
                    let item = await Self.calculateSize(url: url, displayDepth: boundedDepth, notes: notes, tagOverrides: tagOverrides)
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
        displayDepth: Int,
        notes: [String: String],
        tagOverrides: [String: String]
    ) async -> HiddenFileItem {
        await Task.detached(priority: .userInitiated) {
            var item = makeItem(url: url, depth: displayDepth, notes: notes, tagOverrides: tagOverrides)
            if item.isDirectory {
                item.size = directorySize(url: url)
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
                item.size = directorySize(url: childURL)
                item.sizeLoading = false
            }
            return item
        }
        .sorted { $0.size > $1.size }
    }

    private struct InodeKey: Hashable, Sendable {
        let dev: dev_t
        let ino: ino_t
    }

    /// 全局辅助工作线程上限，避免外层多目录并发时线程过度竞争，
    /// 同时允许超大目录（如 .gemini）在其他小目录完成后自动利用全部核心。
    private static let parallelWorkerLimit = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount))
    private static let parallelWorkerSemaphore = DispatchSemaphore(value: parallelWorkerLimit)

    private final class ParallelFTSScanState: @unchecked Sendable {
        let subdirs: [String]
        let rootDev: dev_t
        private let lock = NSLock()
        private var nextIndex = 0
        private var totalBytes: Int64
        private var seenInodes: Set<InodeKey>

        init(subdirs: [String], rootDev: dev_t, baseBytes: Int64, seenInodes: Set<InodeKey>) {
            self.subdirs = subdirs
            self.rootDev = rootDev
            self.totalBytes = baseBytes
            self.seenInodes = seenInodes
        }

        func nextSubdir() -> String? {
            lock.lock()
            defer { lock.unlock() }
            guard nextIndex < subdirs.count else { return nil }
            let path = subdirs[nextIndex]
            nextIndex += 1
            return path
        }

        func merge(bytes: Int64, hardlinks: [(InodeKey, Int64)]) {
            lock.lock()
            defer { lock.unlock() }
            totalBytes += bytes
            for (key, size) in hardlinks where seenInodes.insert(key).inserted {
                totalBytes += size
            }
        }

        func result() -> Int64 {
            lock.lock()
            defer { lock.unlock() }
            return totalBytes
        }
    }

    /// 使用并发 POSIX fts 完整统计目录的磁盘占用字节数（不限深度、不跟随符号链接、不跨卷、硬链接去重）。
    /// 对包含较多子目录的大目录自动浅层拆分并分发至共享多核线程池，大幅缩短超大目录扫描耗时。
    static func directorySize(url: URL) -> Int64 {
        let rootPath = url.path
        var rootStat = stat()
        guard lstat(rootPath, &rootStat) == 0 else { return 0 }
        let rootDev = rootStat.st_dev
        if (rootStat.st_mode & S_IFMT) != S_IFDIR {
            return Int64(rootStat.st_blocks) * 512
        }

        var baseBytes: Int64 = Int64(rootStat.st_blocks) * 512
        var seenInodes = Set<InodeKey>()
        var subdirs: [String] = []
        expandShallow(
            dirPath: rootPath,
            rootDev: rootDev,
            remainingDepth: 3,
            targetParallelism: parallelWorkerLimit * 2,
            baseBytes: &baseBytes,
            seenInodes: &seenInodes,
            subdirs: &subdirs
        )

        if subdirs.isEmpty {
            return baseBytes
        }

        // 子目录很少时直接单线程扫描，省去调度开销
        if subdirs.count == 1 {
            let (bytes, hardlinks) = ftsSubtreeSize(path: subdirs[0], rootDev: rootDev)
            var total = baseBytes + bytes
            for (key, size) in hardlinks where seenInodes.insert(key).inserted {
                total += size
            }
            return total
        }

        let state = ParallelFTSScanState(
            subdirs: subdirs,
            rootDev: rootDev,
            baseBytes: baseBytes,
            seenInodes: seenInodes
        )
        let helperCount = min(parallelWorkerLimit, subdirs.count - 1)
        let group = DispatchGroup()

        for _ in 0..<helperCount {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { group.leave() }
                parallelWorkerSemaphore.wait()
                defer { parallelWorkerSemaphore.signal() }
                drainSubdirs(state: state)
            }
        }

        // 当前线程同步参与消费，确保绝无死锁且无需等待信号量即可推进
        drainSubdirs(state: state)
        group.wait()
        return state.result()
    }

    private static func drainSubdirs(state: ParallelFTSScanState) {
        var localBytes: Int64 = 0
        var localHardlinks: [(InodeKey, Int64)] = []
        while let path = state.nextSubdir() {
            let (bytes, hardlinks) = ftsSubtreeSize(path: path, rootDev: state.rootDev)
            localBytes += bytes
            if !hardlinks.isEmpty {
                localHardlinks.append(contentsOf: hardlinks)
            }
        }
        if localBytes != 0 || !localHardlinks.isEmpty {
            state.merge(bytes: localBytes, hardlinks: localHardlinks)
        }
    }

    private static func expandShallow(
        dirPath: String,
        rootDev: dev_t,
        remainingDepth: Int,
        targetParallelism: Int,
        baseBytes: inout Int64,
        seenInodes: inout Set<InodeKey>,
        subdirs: inout [String]
    ) {
        guard let dir = opendir(dirPath) else { return }
        defer { closedir(dir) }

        var childDirs: [String] = []
        while let ent = readdir(dir) {
            let name = withUnsafePointer(to: ent.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN)) {
                    String(cString: $0)
                }
            }
            if name == "." || name == ".." { continue }
            let childPath = dirPath + "/" + name
            var st = stat()
            guard lstat(childPath, &st) == 0, st.st_dev == rootDev else { continue }

            if (st.st_mode & S_IFMT) == S_IFDIR {
                baseBytes += Int64(st.st_blocks) * 512
                childDirs.append(childPath)
            } else {
                let bytes = Int64(st.st_blocks) * 512
                if bytes > 0 {
                    if st.st_nlink > 1 {
                        let key = InodeKey(dev: st.st_dev, ino: st.st_ino)
                        if seenInodes.insert(key).inserted {
                            baseBytes += bytes
                        }
                    } else {
                        baseBytes += bytes
                    }
                }
            }
        }

        if remainingDepth > 1 && childDirs.count < targetParallelism {
            for childDir in childDirs {
                expandShallow(
                    dirPath: childDir,
                    rootDev: rootDev,
                    remainingDepth: remainingDepth - 1,
                    targetParallelism: targetParallelism,
                    baseBytes: &baseBytes,
                    seenInodes: &seenInodes,
                    subdirs: &subdirs
                )
            }
        } else {
            subdirs.append(contentsOf: childDirs)
        }
    }

    private static func ftsSubtreeSize(path: String, rootDev: dev_t) -> (bytes: Int64, hardlinks: [(InodeKey, Int64)]) {
        guard let cPath = strdup(path) else { return (0, []) }
        defer { free(cPath) }

        var paths: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
        let options = FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV
        guard let fts = paths.withUnsafeMutableBufferPointer({ buf in
            fts_open(buf.baseAddress, options, nil)
        }) else {
            return (0, [])
        }
        defer { fts_close(fts) }

        var total: Int64 = 0
        var hardlinks: [(InodeKey, Int64)] = []
        var localSeen = Set<InodeKey>()

        while let entry = fts_read(fts) {
            let info = Int32(entry.pointee.fts_info)
            switch info {
            case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT, FTS_D:
                guard let statPtr = entry.pointee.fts_statp else { continue }
                let st = statPtr.pointee
                if st.st_dev != rootDev { continue }
                let bytes = Int64(st.st_blocks) * 512
                if bytes == 0 { continue }
                if info != FTS_D && st.st_nlink > 1 {
                    let key = InodeKey(dev: st.st_dev, ino: st.st_ino)
                    if localSeen.insert(key).inserted {
                        hardlinks.append((key, bytes))
                    }
                } else {
                    total += bytes
                }
            default:
                continue
            }
        }
        return (total, hardlinks)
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
        static let currentSchemaVersion = 3
        let schemaVersion: Int?
        let depth: Int
        let result: HiddenFilesScanResult
    }
}
