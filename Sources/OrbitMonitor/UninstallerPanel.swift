import AppKit
import CoreServices
import MonitorCore
import SwiftUI

private struct InstalledApp: Identifiable, Sendable, Codable {
    let url: URL
    let name: String
    let bundleStem: String
    let bundleName: String?
    let bundleDisplayName: String?
    let bundleID: String?
    let version: String
    let bytes: Int64
    let lastUsed: Date?
    let installed: Date?
    var files: [UninstallFile]
    var id: URL { url }

    var identity: AppIdentity {
        AppIdentity(
            url: url,
            displayName: name,
            bundleStem: bundleStem,
            bundleName: bundleName,
            bundleDisplayName: bundleDisplayName,
            bundleID: bundleID
        )
    }
}

private struct AppListCache: Codable {
    static let currentSchemaVersion = 2
    var schemaVersion: Int = currentSchemaVersion
    var savedAt: Date
    var apps: [InstalledApp]
}

/// Duration (days) to keep the installed-app cache before re-scanning.
/// Writes immediately; the uninstaller and settings panel both read this value.
enum AppListCacheSetting {
    static let key = "appListCacheDays"
    static let defaultValue: Double = 30

    static var days: Double {
        let stored = UserDefaults.standard.double(forKey: key)
        return stored > 0 ? stored : defaultValue
    }

    static var seconds: TimeInterval { days * 86_400 }

    static func set(_ value: Double) {
        UserDefaults.standard.set(max(1, min(value, 365)), forKey: key)
    }
}

/// Persists the installed-app inventory so re-opening the uninstaller does not
/// re-scan the whole disk every time. The cache duration is read from settings.
fileprivate enum AppInventoryCache {
    fileprivate static let fileName = "installed-apps.json"

    fileprivate static func load(maxAgeSeconds: TimeInterval) -> [InstalledApp]? {
        guard maxAgeSeconds > 0, let url = fileURL,
              let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(AppListCache.self, from: data),
              entry.schemaVersion == AppListCache.currentSchemaVersion else { return nil }
        guard Date().timeIntervalSince(entry.savedAt) <= maxAgeSeconds else { return nil }
        return entry.apps
    }

    fileprivate static func save(_ apps: [InstalledApp]) {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let entry = AppListCache(
            schemaVersion: AppListCache.currentSchemaVersion,
            savedAt: Date(),
            apps: apps
        )
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    fileprivate static func clear() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Per-user Application Support path so the cache survives app updates.
    private static var fileURL: URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return support?
            .appendingPathComponent("local.v5xs.app", isDirectory: true)
            .appendingPathComponent(fileName)
    }
}

private enum AppInventory {
    static let roots = AppRemnantEnvironment.live.searchRoots

    static func scan() -> [InstalledApp] {
        let fm = FileManager.default
        let environment = AppRemnantEnvironment.live
        var found: [InstalledApp] = []
        var seenPaths = Set<String>()
        for root in roots {
            for url in appBundles(in: root) {
                guard seenPaths.insert(url.standardizedFileURL.path).inserted else { continue }
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .creationDateKey]),
                      values.isDirectory == true, values.isSymbolicLink != true,
                      let bundle = Bundle(url: url) else { continue }
                let identifier = bundle.bundleIdentifier
                guard identifier != Bundle.main.bundleIdentifier,
                      identifier?.hasPrefix("com.apple.") != true else { continue }
                let name = fm.displayName(atPath: url.path)
                let bundleStem = url.deletingPathExtension().lastPathComponent
                let bundleName = bundle.infoDictionary?["CFBundleName"] as? String
                let bundleDisplayName = bundle.infoDictionary?["CFBundleDisplayName"] as? String
                let identity = AppIdentity(
                    url: url,
                    displayName: name,
                    bundleStem: bundleStem,
                    bundleName: bundleName,
                    bundleDisplayName: bundleDisplayName,
                    bundleID: identifier
                )
                let files = AppRemnantScanner.relatedFiles(for: identity, environment: environment)
                let metadata = MDItemCreate(kCFAllocatorDefault, url.path as CFString)
                let used = metadata.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
                let appBytes = AppRemnantScanner.fileSize(of: url)
                found.append(InstalledApp(
                    url: url,
                    name: name,
                    bundleStem: bundleStem,
                    bundleName: bundleName,
                    bundleDisplayName: bundleDisplayName,
                    bundleID: identifier,
                    version: bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—",
                    bytes: appBytes,
                    lastUsed: used,
                    installed: values.creationDate,
                    files: [UninstallFile(url: url, label: Strings.current(.uninstallAppBody), bytes: appBytes)] + files
                ))
            }
        }
        let identifierCounts = Dictionary(grouping: found.compactMap(\.bundleID), by: { $0 })
            .mapValues(\.count)
        return found.map { app in
            guard let identifier = app.bundleID, identifierCounts[identifier, default: 0] > 1 else { return app }
            return InstalledApp(
                url: app.url,
                name: app.name,
                bundleStem: app.bundleStem,
                bundleName: app.bundleName,
                bundleDisplayName: app.bundleDisplayName,
                bundleID: app.bundleID,
                version: app.version,
                bytes: app.bytes,
                lastUsed: app.lastUsed,
                installed: app.installed,
                files: Array(app.files.prefix(1))
            )
        }
    }

    /// Lists app bundles up to three levels below a search root, mirroring how
    /// Finder surfaces apps inside folders such as "Chrome Apps.localized".
    /// Hidden folders (updater staging) are skipped, hidden app bundles are kept,
    /// and bundles nested inside another bundle are not descended into.
    private static func appBundles(in root: URL) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []
        func walk(_ directory: URL, depth: Int) {
            guard depth < 3,
                  let entries = try? fm.contentsOfDirectory(
                      at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                      options: []
                  ) else { return }
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                if entry.pathExtension.lowercased() == "app" {
                    results.append(entry)
                    continue
                }
                guard !entry.lastPathComponent.hasPrefix("."),
                      let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true, values.isSymbolicLink != true else { continue }
                walk(entry, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return results
    }

    static func isRunningInstance(_ running: NSRunningApplication, of app: InstalledApp) -> Bool {
        guard !running.isTerminated else { return false }
        let appURL = app.url.standardizedFileURL
        if let bundleURL = running.bundleURL?.standardizedFileURL {
            if bundleURL == appURL || bundleURL.path.hasPrefix(appURL.path + "/") {
                return true
            }
        }
        if let bundleID = app.bundleID, running.bundleIdentifier == bundleID {
            return true
        }
        return false
    }

    static func canTrash(_ file: URL, of app: InstalledApp) -> Bool {
        AppRemnantScanner.canTrash(file, of: app.identity, listedFiles: app.files)
    }

    static func bootoutLaunchAgentIfNeeded(at url: URL) {
        let launchAgentsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .standardizedFileURL
        let standardized = url.standardizedFileURL
        guard standardized.deletingLastPathComponent() == launchAgentsDir,
              standardized.pathExtension.lowercased() == "plist" else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())", standardized.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}

private enum AppSort: String, CaseIterable {
    case name, size, used, installed

    /// 列标题跟随界面语言。
    var title: String {
        switch self {
        case .name: return Strings.current(.colName)
        case .size: return Strings.current(.colSize)
        case .used: return Strings.current(.colLastUsed)
        case .installed: return Strings.current(.colInstalled)
        }
    }
}

@MainActor
private final class UninstallerModel: ObservableObject {
    @Published var apps: [InstalledApp] = []
    @Published var selected: Set<URL> = []
    @Published var chosenFiles: Set<URL> = []
    @Published var expanded: Set<URL> = []
    @Published var loading = false
    @Published var trashing = false
    @Published var error: String?
    private var freshlyScanned: Set<URL> = []

    /// Load apps for display. Prefers a fresh cache; only falls back to a full
    /// scan when the cache is missing or stale.
    func load() {
        guard !loading else { return }
        if let cached = AppInventoryCache.load(maxAgeSeconds: AppListCacheSetting.seconds) {
            replace(with: cached, markFresh: false)
            return
        }
        scanAndCache()
    }

    /// Manual refresh: always re-scan and replace the cache with fresh data.
    func refresh() {
        guard !loading else { return }
        scanAndCache()
    }

    private func scanAndCache() {
        loading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { AppInventory.scan() }.value
            AppInventoryCache.save(result)
            replace(with: result, markFresh: true)
        }
    }

    private func replace(with apps: [InstalledApp], markFresh: Bool) {
        let previousFilesByApp = Dictionary(
            self.apps.map { ($0.url, $0.files) },
            uniquingKeysWith: { first, _ in first }
        )
        let reconciled = UninstallSelectionReconciler.reconcile(
            state: UninstallSelectionState(
                selected: selected,
                chosenFiles: chosenFiles,
                expanded: expanded
            ),
            previousFilesByApp: previousFilesByApp,
            refreshedApps: apps.map { ($0.url, $0.files) }
        )
        self.apps = apps
        selected = reconciled.selected
        chosenFiles = reconciled.chosenFiles
        expanded = reconciled.expanded
        freshlyScanned = markFresh ? Set(apps.map(\.url)) : []
        loading = false
    }

    func toggle(_ app: InstalledApp) {
        if selected.remove(app.url) != nil {
            for file in app.files { chosenFiles.remove(file.url) }
            expanded.remove(app.url)
        } else {
            selected.insert(app.url)
            for file in app.files where file.defaultSelected || file.url == app.url {
                chosenFiles.insert(file.url)
            }
        }
    }

    func toggleFile(_ file: UninstallFile, of app: InstalledApp) {
        if chosenFiles.remove(file.url) == nil {
            chosenFiles.insert(file.url)
            selected.insert(app.url)
        } else if !app.files.contains(where: { chosenFiles.contains($0.url) }) {
            selected.remove(app.url)
            expanded.remove(app.url)
        }
    }

    func toggleExpanded(_ app: InstalledApp) {
        if !expanded.insert(app.url).inserted {
            expanded.remove(app.url)
            return
        }
        guard !freshlyScanned.contains(app.url) else { return }
        let hasDuplicateBundleID = app.bundleID.map { id in
            apps.filter { $0.bundleID == id }.count > 1
        } ?? false
        freshlyScanned.insert(app.url)
        guard !hasDuplicateBundleID else { return }

        let identity = app.identity
        let appURL = app.url
        Task {
            let refreshedFiles = await Task.detached(priority: .userInitiated) {
                let appBytes = AppRemnantScanner.fileSize(of: appURL)
                let body = UninstallFile(url: appURL, label: Strings.current(.uninstallAppBody), bytes: appBytes)
                let remnants = AppRemnantScanner.relatedFiles(for: identity, environment: .live)
                return [body] + remnants
            }.value
            guard let index = self.apps.firstIndex(where: { $0.url == appURL }) else { return }
            let previousURLs = Set(self.apps[index].files.map(\.url))
            self.apps[index].files = refreshedFiles
            if self.selected.contains(appURL) {
                let newURLs = Set(refreshedFiles.map(\.url))
                for removed in previousURLs.subtracting(newURLs) {
                    self.chosenFiles.remove(removed)
                }
                for file in refreshedFiles where !previousURLs.contains(file.url) && file.defaultSelected {
                    self.chosenFiles.insert(file.url)
                }
            }
        }
    }

    func trashSelected() async {
        guard !trashing else { return }
        let targets = apps.filter { selected.contains($0.url) }
        guard !targets.isEmpty else { return }
        let groupedTargets: [(app: InstalledApp, files: [UninstallFile])] = targets.compactMap { app in
            let chosen = app.files.filter { chosenFiles.contains($0.url) }
            // Keep the bundle in place until its associated files pass ownership checks.
            let ordered = chosen.filter { $0.url != app.url } + chosen.filter { $0.url == app.url }
            return ordered.isEmpty ? nil : (app, ordered)
        }
        let allFiles = groupedTargets.flatMap { pair in pair.files.map { (pair.app, $0) } }
        guard !allFiles.isEmpty else { return }

        let runningInstances = NSWorkspace.shared.runningApplications.filter { running in
            targets.contains { AppInventory.isRunningInstance(running, of: $0) }
        }

        let alert = NSAlert()
        alert.messageText = Strings.current(.confirmMoveAppsTitle, targets.count)
        alert.informativeText = Strings.current(
            .confirmMoveAppsMessage,
            allFiles.count,
            ByteCountFormatter.string(fromByteCount: allFiles.reduce(0) { $0 + $1.1.bytes }, countStyle: .file)
        )
        let paths = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 150))
        paths.string = allFiles.map { "\($0.1.label) · \($0.1.url.path)" }.joined(separator: "\n")
        paths.isEditable = false
        paths.isSelectable = true
        paths.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        let list = NSScrollView(frame: paths.frame)
        list.hasVerticalScroller = true
        list.scrollerStyle = .overlay
        list.autohidesScrollers = true
        list.documentView = paths
        alert.accessoryView = list
        alert.alertStyle = .warning
        alert.addButton(withTitle: runningInstances.isEmpty ? Strings.current(.moveToTrash) : Strings.current(.quitAndMoveToTrash))
        alert.addButton(withTitle: Strings.current(.cancel))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        TelemetryService.recordFeatureUse()

        trashing = true
        defer { trashing = false }

        if !runningInstances.isEmpty {
            for instance in runningInstances {
                instance.terminate()
            }
            let deadline = Date().addingTimeInterval(3.0)
            while Date() < deadline && !runningInstances.allSatisfy(\.isTerminated) {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }

        var failures: [String] = []
        var workBatch: [(identity: AppIdentity, listedFiles: [UninstallFile], toTrash: [UninstallFile])] = []
        let currentRunning = NSWorkspace.shared.runningApplications
        for (app, filesToTrash) in groupedTargets {
            if currentRunning.contains(where: { AppInventory.isRunningInstance($0, of: app) }) {
                failures.append(Strings.current(.cancelQuitAppFirst, app.name))
                continue
            }
            workBatch.append((app.identity, app.files, filesToTrash))
        }

        let trashFailures = await Task.detached(priority: .userInitiated) { () -> [String] in
            let fm = FileManager.default
            let environment = AppRemnantEnvironment.live
            var errors: [String] = []
            for item in workBatch {
                for file in item.toTrash {
                    if !fm.fileExists(atPath: file.url.path) {
                        continue
                    }
                    guard AppRemnantScanner.canTrash(
                        file.url,
                        of: item.identity,
                        listedFiles: item.listedFiles,
                        environment: environment
                    ) else {
                        errors.append(Strings.current(.ownershipUnconfirmed, file.url.lastPathComponent))
                        continue
                    }
                    AppInventory.bootoutLaunchAgentIfNeeded(at: file.url)
                    do {
                        try fm.trashItem(at: file.url, resultingItemURL: nil)
                    } catch {
                        errors.append("\(file.url.lastPathComponent)：\(error.localizedDescription)")
                    }
                }
            }
            return errors
        }.value

        failures.append(contentsOf: trashFailures)
        error = failures.isEmpty ? nil : failures.joined(separator: "\n")
        refresh()
    }
}


enum UninstallerTab: String, CaseIterable {
    case uninstall
    case startup
    case hiddenFiles

    var title: String {
        switch self {
        case .uninstall: return Strings.current(.uninstall)
        case .startup: return Strings.current(.startupItemsTab)
        case .hiddenFiles: return Strings.current(.hiddenFilesTab)
        }
    }

    var headerTitle: String {
        switch self {
        case .uninstall, .startup: return title
        case .hiddenFiles: return Strings.current(.hiddenFilesHeaderTitle)
        }
    }
}

extension Notification.Name {
    static let switchUninstallerTab = Notification.Name("switchUninstallerTab")
    static let focusHiddenFilesSearch = Notification.Name("focusHiddenFilesSearch")
    static let refreshHiddenFiles = Notification.Name("refreshHiddenFiles")
}

struct UninstallerPanel: View {
    var onTitleChange: ((String) -> Void)? = nil
    var initialTab: UninstallerTab = .uninstall
    var isActive = false

    @StateObject private var model = UninstallerModel()
    @StateObject private var startupModel = StartupModel()
    @State private var query = ""
    @State private var startupQuery = ""
    @State private var startupFilter: StartupFilter = .all
    @State private var sort: AppSort = .used
    @State private var ascending = true
    @State private var activeTab: UninstallerTab = .uninstall
    @FocusState private var searchFocused: Bool
    @FocusState private var startupSearchFocused: Bool
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc

    private var p: ThemePalette { theme.palette }

    private var displayed: [InstalledApp] {
        model.apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            .sorted { lhs, rhs in
                if sort == .used || sort == .installed {
                    let left = sort == .used ? lhs.lastUsed : lhs.installed
                    let right = sort == .used ? rhs.lastUsed : rhs.installed
                    if left == nil && right != nil { return false }
                    if left != nil && right == nil { return true }
                }
                let comparison: ComparisonResult
                switch sort {
                case .name: comparison = lhs.name.localizedStandardCompare(rhs.name)
                case .size: comparison = compare(lhs.bytes, rhs.bytes)
                case .used: comparison = compare(lhs.lastUsed, rhs.lastUsed)
                case .installed: comparison = compare(lhs.installed, rhs.installed)
                }
                if comparison == .orderedSame { return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending }
                return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
            }
    }

    private func compare<T: Comparable>(_ lhs: T?, _ rhs: T?) -> ComparisonResult {
        switch (lhs, rhs) {
        case let (a?, b?): return a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
        case (_?, nil): return .orderedDescending
        case (nil, _?): return .orderedAscending
        default: return .orderedSame
        }
    }

    private func compare(_ lhs: Int64, _ rhs: Int64) -> ComparisonResult {
        lhs < rhs ? .orderedAscending : (lhs > rhs ? .orderedDescending : .orderedSame)
    }

    private var selectedChosenFiles: [UninstallFile] {
        model.apps
            .filter { model.selected.contains($0.url) }
            .flatMap(\.files)
            .filter { model.chosenFiles.contains($0.url) }
    }

    private var chosenBytes: Int64 {
        selectedChosenFiles.reduce(0) { $0 + $1.bytes }
    }

    private var canTrash: Bool {
        !model.selected.isEmpty && !selectedChosenFiles.isEmpty && !model.trashing
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Rectangle().fill(p.line).frame(height: 1)
            ZStack {
                uninstallContent
                    .opacity(activeTab == .uninstall ? 1 : 0)
                    .allowsHitTesting(activeTab == .uninstall)
                StartupItemsPanel(
                    model: startupModel,
                    query: $startupQuery,
                    filter: $startupFilter,
                    searchFocused: $startupSearchFocused
                )
                .opacity(activeTab == .startup ? 1 : 0)
                .allowsHitTesting(activeTab == .startup)
                HiddenFilesPanel(isActive: activeTab == .hiddenFiles && isActive)
                    .opacity(activeTab == .hiddenFiles ? 1 : 0)
                    .allowsHitTesting(activeTab == .hiddenFiles)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 760, minHeight: 560)
        .background(p.background)
        .foregroundStyle(p.ink)
        .background { keyboardShortcuts }
        .onAppear {
            activeTab = initialTab
            syncWindowTitle()
        }
        .onChange(of: activeTab) { _, _ in syncWindowTitle() }
        .onReceive(NotificationCenter.default.publisher(for: .switchUninstallerTab)) { notification in
            if let tab = notification.userInfo?["tab"] as? UninstallerTab {
                activeTab = tab
            }
        }
    }

    private func syncWindowTitle() {
        switch activeTab {
        case .uninstall:
            onTitleChange?(loc.t(.uninstallerWindowTitle))
        case .startup:
            onTitleChange?("v5xs · \(loc.t(.startupItemsTab))")
        case .hiddenFiles:
            onTitleChange?("v5xs · \(loc.t(.hiddenFilesHeaderTitle))")
        }
    }

    private var keyboardShortcuts: some View {
        Group {
            Button("") {
                switch activeTab {
                case .uninstall: searchFocused = true
                case .startup: startupSearchFocused = true
                case .hiddenFiles: NotificationCenter.default.post(name: .focusHiddenFilesSearch, object: nil)
                }
            }
            .keyboardShortcut("f", modifiers: .command)
            Button("") {
                switch activeTab {
                case .uninstall: model.refresh()
                case .startup: startupModel.refresh()
                case .hiddenFiles: NotificationCenter.default.post(name: .refreshHiddenFiles, object: nil)
                }
            }
            .keyboardShortcut("r", modifiers: .command)
            Button("") {
                NSApp.keyWindow?.performClose(nil)
            }
            .keyboardShortcut("w", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
    }

    /// 统一标题栏：logo + 当前页标题 + 分段 tab（卸载 / 启动项），始终可见。
    private var tabBar: some View {
        ZStack {
            HStack(alignment: .center, spacing: 8) {
                if let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
                   let image = NSImage(named: name) {
                    Image(nsImage: image).resizable().frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                }
                Text("v5xs").font(.system(size: 13, weight: .bold)).foregroundStyle(p.ink)
                Text(activeTab.headerTitle)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(p.accent)
                Spacer()
            }
            .padding(.leading, 84)
            HStack(spacing: 2) {
                ForEach(UninstallerTab.allCases, id: \.self) { tab in
                    // 不用 Button(.plain)：在 macOS 上它的命中区只会缩到文字；
                    // 改用 Text + contentShape + onTapGesture，让整块圆角 pill 都可点。
                    Text(tab.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(activeTab == tab ? p.pillActiveFg : p.muted)
                        .padding(.horizontal, 16).padding(.vertical, 5)
                        .background(activeTab == tab ? p.pillActiveBg : .clear, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                        .onTapGesture { activeTab = tab }
                        .animation(.easeOut(duration: 0.12), value: activeTab)
                }
            }
            .padding(2.5).background(p.pillBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
        }
        .padding(.trailing, 20)
        .frame(height: 40)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [p.headerTop, p.headerBottom], startPoint: .top, endPoint: .bottom))
    }

    /// 卸载 tab 的完整内容
    private var uninstallContent: some View {
        VStack(spacing: 0) {
            metricBar
            countLine
            Divider().overlay(p.line)
            list
            Divider().overlay(p.line)
            footer
        }
        .onAppear { if model.apps.isEmpty { model.load() } }
        .alert(loc.t(.someFilesFailed), isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button(loc.t(.ok)) { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    // MARK: - 释放仪表 + 搜索刷新
    private var metricBar: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(loc.t(.willFree)).font(.system(size: 11)).foregroundStyle(p.faint)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(gaugeText).font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [p.accent, p.accentSecondary], startPoint: .leading, endPoint: .trailing))
                    Text(gaugeUnit).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.muted)
                }
            }
            Text(gaugeBadge)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(p.accentOnFill)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(p.accent, in: Capsule())
                .padding(.top, 20)
            Spacer()
            ThemedSearchField(
                placeholder: loc.t(.searchAppsPlaceholder),
                text: $query,
                focused: $searchFocused,
                width: 280
            )
            ThemedRefreshButton(
                loading: model.loading,
                hasItems: !model.apps.isEmpty,
                helpLoading: loc.t(.scanInProgress),
                helpIdle: loc.t(.rescanHint)
            ) {
                model.refresh()
            }
        }
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 8)
    }

    private var gaugeUnit: String {
        chosenBytes >= 1_073_741_824 ? "GB" : "MB"
    }

    private var gaugeText: String {
        let bytes = Double(chosenBytes)
        return String(format: "%.1f", bytes >= 1_073_741_824 ? bytes / 1_073_741_824 : bytes / 1_048_576)
    }

    private var gaugeBadge: String {
        if !canTrash { return loc.t(.nothingSelected) }
        return loc.t(.selectedAppsSummary, model.selected.count, formatBytes(chosenBytes))
    }

    // MARK: - 统计行 + 排序
    private var countLine: some View {
        HStack(spacing: 14) {
            Text(loc.t(.installedSummary,
                       model.apps.count,
                       formatBytes(model.apps.reduce(0) { $0 + $1.bytes })))
                .font(.system(size: 12)).foregroundStyle(p.muted)
            Spacer()
            Text(loc.t(.relatedFilesCount, model.apps.flatMap(\.files).count))
                .font(.system(size: 12)).foregroundStyle(p.muted)
            Rectangle().fill(p.line).frame(width: 1, height: 16)
            sortButtons
        }
        .padding(.horizontal, 26).padding(.vertical, 8)
    }

    /// 排序按钮组：名称 / 占用体积 / 最近使用 / 安装时间。
    private var sortButtons: some View {
        HStack(spacing: 2) {
            ForEach(AppSort.allCases, id: \.self) { option in
                Button {
                    if sort == option { ascending.toggle() } else { sort = option; ascending = option != .size }
                } label: {
                    VStack(spacing: 1) {
                        Text(option.title + (sort == option ? (ascending ? " ↑" : " ↓") : ""))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(sort == option ? p.accent : p.faint)
                        Rectangle().fill(sort == option ? p.accent : .clear).frame(width: 16, height: 2)
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 7).padding(.vertical, 2)
            }
        }
    }

    // MARK: - 列表
    private var list: some View {
        let runningApps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        return ThinScrollView {
            LazyVStack(spacing: 8) {
                ForEach(displayed) { app in
                    UninstallAppRow(
                        app: app,
                        isRunning: runningApps.contains { AppInventory.isRunningInstance($0, of: app) },
                        model: model
                    )
                }
                if displayed.isEmpty && !model.loading {
                    Text(loc.t(.noAppsFound)).foregroundStyle(p.muted).padding(40)
                }
            }
            .padding(18)
        }
    }

    // MARK: - 底部
    private var footer: some View {
        HStack {
            if !canTrash {
                Text(loc.t(.noAppSelectedHint))
                    .font(.system(size: 12.5)).foregroundStyle(p.faint)
            } else {
                Text("\(model.selected.count)").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(p.ink)
                Text(loc.t(.appsCount)).font(.system(size: 12)).foregroundStyle(p.faint)
                Text(loc.t(.estimatedFree, formatBytes(chosenBytes))).font(.system(size: 13)).foregroundStyle(p.faint)
            }
            Spacer()
            if !model.selected.isEmpty {
                Button(loc.t(.deselectAll)) {
                    model.selected.removeAll(); model.chosenFiles.removeAll(); model.expanded.removeAll()
                }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(p.accent)
            }
            Button {
                Task { await model.trashSelected() }
            } label: {
                Text(!canTrash
                     ? loc.t(.moveToTrash)
                     : loc.t(.moveToTrashWithCount, model.selected.count))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(p.accentOnFill)
                    .padding(.horizontal, 26).padding(.vertical, 12)
                    .background(p.accent, in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain).disabled(!canTrash)
            .opacity(canTrash ? 1 : 0.35)
            .shadow(color: p.accent.opacity(0.18), radius: 12, y: 4)
        }
        .padding(.horizontal, 26).padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [p.footerTop, p.footerBottom], startPoint: .top, endPoint: .bottom))
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct UninstallAppRow: View {
    let app: InstalledApp
    let isRunning: Bool
    @ObservedObject var model: UninstallerModel

    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    @State private var hovering = false

    private var p: ThemePalette { theme.palette }
    private var isSelected: Bool { model.selected.contains(app.url) }
    private var isExpanded: Bool { model.expanded.contains(app.url) }

    var body: some View {
        let bg: AnyShapeStyle = isSelected
            ? AnyShapeStyle(LinearGradient(colors: [p.selectedStart, p.selectedEnd], startPoint: .leading, endPoint: .trailing))
            : AnyShapeStyle(hovering ? p.cardElevated : p.card)
        let border = isSelected ? p.selectedBorder : (hovering ? p.line.opacity(1.2) : p.line)

        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                appIcon
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(p.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if isRunning {
                            Text(loc.t(.runningBadge))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(p.amber)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(p.amber.opacity(0.14), in: Capsule())
                        }
                    }
                    Text("v\(app.version) · \(loc.t(.relatedFilesBrief, max(app.files.count - 1, 0)))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(formatBytes(app.bytes))
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(p.ink.opacity(0.92))
                    Text(loc.t(.colSize))
                        .font(.system(size: 10))
                        .foregroundStyle(p.faint)
                }
                .frame(width: 84, alignment: .trailing)
                statusCap.frame(width: 82, alignment: .center)
                selectCheckmark
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .contentShape(Rectangle())
            .onTapGesture {
                model.toggle(app)
            }
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
            }

            if isSelected {
                foldBar
                if isExpanded { fileList }
            }
        }
        .background(bg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
    }

    private var appIcon: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
            .resizable().frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .shadow(color: .black.opacity(theme.isDark ? 0.3 : 0.12), radius: 5, y: 2)
    }

    private func lastUseText(_ date: Date?) -> String {
        guard let date else { return loc.t(.lastUsedUnknown) }
        return relative(date)
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        switch loc.language {
        case .zhHans: formatter.locale = Locale(identifier: "zh_Hans")
        case .zhHant: formatter.locale = Locale(identifier: "zh_Hant")
        case .en: formatter.locale = Locale(identifier: "en")
        }
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var statusCap: some View {
        let active = app.lastUsed.map { Date().timeIntervalSince($0) < 7 * 86_400 } ?? false
        let text = active ? loc.t(.activeNow) : lastUseText(app.lastUsed)
        return Text(text)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(active ? p.accent : p.muted)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((active ? p.accent : p.muted).opacity(active ? 0.14 : 0.12), in: Capsule())
    }

    private var selectCheckmark: some View {
        Image(systemName: isSelected ? "checkmark" : "")
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(p.accentOnFill)
            .frame(width: 20, height: 20)
            .background(isSelected ? p.accent : p.inputBg, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSelected ? p.accent : p.faint, lineWidth: 1.5))
            .help(isSelected ? loc.t(.deselectApp) : loc.t(.selectApp))
    }

    private var foldBar: some View {
        let chosen = app.files.filter { model.chosenFiles.contains($0.url) }.reduce(0) { $0 + $1.bytes }
        return HStack {
            Text(loc.t(.selectedEstimate, formatBytes(chosen)))
                .font(.system(size: 12)).foregroundStyle(p.ink.opacity(0.85))
            Spacer()
            Button(isExpanded ? loc.t(.collapseFiles) : loc.t(.expandFiles)) {
                model.toggleExpanded(app)
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(p.inputBg, in: RoundedRectangle(cornerRadius: 9))
        .padding(.leading, 66).padding(.trailing, 12).padding(.bottom, 8)
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(loc.t(.filesToProcess, app.name)).font(.system(size: 12.5, weight: .bold)).foregroundStyle(p.ink)
                Spacer()
                Text(loc.t(.reviewEachFile)).font(.system(size: 11)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
            ForEach(app.files) { file in fileRow(file) }
            Text(loc.t(.onlyExactMatch))
                .font(.system(size: 11)).foregroundStyle(p.faint)
                .padding(.leading, 34).padding(.bottom, 8)
        }
        .padding(.bottom, 10)
    }

    private func fileRow(_ file: UninstallFile) -> some View {
        let on = model.chosenFiles.contains(file.url)
        return HStack(spacing: 10) {
            Button {
                model.toggleFile(file, of: app)
            } label: {
                Image(systemName: on ? "checkmark" : "")
                    .font(.system(size: 10, weight: .heavy)).foregroundStyle(p.accentOnFill)
                    .frame(width: 16, height: 16)
                    .background(on ? p.accent : p.inputBg, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(on ? p.accent : p.faint, lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            Text(file.label).font(.system(size: 12)).foregroundStyle(p.ink.opacity(0.88)).frame(width: 124, alignment: .leading)
            Text(shortPath(file.url))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(p.muted)
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer()
            Text(formatBytes(file.bytes))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(p.ink.opacity(0.88))
            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(file.url.path, forType: .string) } label: {
                Image(systemName: "doc.on.doc").font(.system(size: 11))
            }.buttonStyle(.plain).foregroundStyle(p.faint).help(loc.t(.copyPath))
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                Image(systemName: "folder").font(.system(size: 11))
            }.buttonStyle(.plain).foregroundStyle(p.faint).help(loc.t(.revealInFinder))
        }
        .padding(.horizontal, 26).padding(.vertical, 3)
    }

    private func shortPath(_ url: URL) -> String {
        url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
