import AppKit
import CoreServices
import MonitorCore
import ServiceManagement
import SwiftUI

// MARK: - 启动项模型

/// 一个开机自启项：登录项、LaunchAgent 或 LaunchDaemon。
struct StartupItem: Identifiable, Sendable {
    enum Source: Sendable {
        case loginItem      // 传统登录项 / SMAppService
        case userAgent      // ~/Library/LaunchAgents
        case systemAgent    // /Library/LaunchAgents
        case daemon         // /Library/LaunchDaemons
    }

    let id: String          // 唯一标识（路径或 SMAppService 标识）
    let name: String        // 展示名
    let detail: String      // 描述（宿主 App / Executable）
    let path: String        // 完整路径（登录项为 "登录项"）
    let bundleIdentifier: String?
    let source: Source
    let enabled: Bool
    let executablePath: String

    var appURL: URL? {
        guard let appPath = bundleAppPath else { return nil }
        return URL(fileURLWithPath: appPath)
    }

    /// 从 ProgramArguments 的第一个可执行路径推导宿主 App
    private var bundleAppPath: String? {
        let execPath = executablePath
        // /Applications/X.app/Contents/MacOS/x  ->  /Applications/X.app
        let parts = execPath.split(separator: "/").map(String.init)
        if let appIdx = parts.firstIndex(where: { $0.hasSuffix(".app") }),
           appIdx >= 1 {
            return "/" + parts[0...appIdx].joined(separator: "/")
        }
        // 已知 bundle identifier 的 app
        if let bundleID = bundleIdentifier,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return appURL.path
        }
        return nil
    }
}

/// 扫描本机启动项：登录项 + LaunchAgents + LaunchDaemons。
enum StartupScanner {
    static func scan() -> [StartupItem] {
        var items: [StartupItem] = []
        items += scanLoginItems()
        items += scanPlistDirectory("~/Library/LaunchAgents", source: .userAgent)
        items += scanPlistDirectory("/Library/LaunchAgents", source: .systemAgent)
        items += scanPlistDirectory("/Library/LaunchDaemons", source: .daemon)
        return items
    }

    private static let agentDirs: [(String, StartupItem.Source)] = [
        ("~/Library/LaunchAgents", .userAgent),
        ("/Library/LaunchAgents", .systemAgent),
        ("/Library/LaunchDaemons", .daemon)
    ]

    private static let disabledFolderName = "LaunchAgents-Disabled"

    private static func scanPlistDirectory(_ dir: String, source: StartupItem.Source) -> [StartupItem] {
        let basePath = NSString(string: dir).expandingTildeInPath
        let disabledPath = (basePath as NSString).appendingPathComponent(disabledFolderName)
        return readPlistDirectory(basePath, source: source, enabled: true)
            + readPlistDirectory(disabledPath, source: source, enabled: false)
    }

    private static func readPlistDirectory(_ path: String, source: StartupItem.Source, enabled: Bool) -> [StartupItem] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: path) else { return [] }
        return entries.compactMap { entry in
            let plistPath = (path as NSString).appendingPathComponent(entry)
            guard (entry as NSString).pathExtension.lowercased() == "plist" else { return nil }
            guard let plist = readPlist(plistPath) else { return nil }
            let label = plist["Label"] as? String ?? (entry as NSString).deletingPathExtension
            let programArgs = plist["ProgramArguments"] as? [String] ?? []
            let exec = programArgs.first ?? ""
            let bundleID = (plist["AssociatedBundleIdentifiers"] as? [String])?.first
                ?? (plist["Label"] as? String)
            return StartupItem(
                id: plistPath,
                name: label,
                detail: exec,
                path: plistPath,
                bundleIdentifier: bundleID,
                source: source,
                enabled: enabled,
                executablePath: exec
            )
        }
    }

    private static func readPlist(_ path: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        // 优先 XML，回到老式 binary/NSDictionary
        let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        return plist ?? nil
    }

    private static func scanLoginItems() -> [StartupItem] {
        // 传统登录项通过 System Events（osascript）读取；失败时静默跳过，
        // 仍会列出 LaunchAgents / LaunchDaemons 的启动项。
        var items: [StartupItem] = []
        let script = "tell application \"System Events\" to get the name of every login item"
        guard let out = runOSAScript(script), !out.isEmpty else { return items }
        let names = out.split(separator: ",").map(String.init).map { $0.trimmingCharacters(in: .whitespaces) }
        for name in names where !name.isEmpty {
            let appURL = resolveAppURL(named: name)
            items.append(StartupItem(
                id: "login-\(name)",
                name: name,
                detail: appURL?.lastPathComponent ?? Strings.current(.startupLoginItemAuto),
                path: Strings.current(.startupLoginItemGeneric),
                bundleIdentifier: nil,
                source: .loginItem,
                enabled: true,
                executablePath: appURL?.path ?? ""
            ))
        }
        return items
    }

    /// 用启动服务查找给定显示名对应的应用；找不到时返回 nil。
    private static func resolveAppURL(named name: String) -> URL? {
        let fm = FileManager.default
        for root in ["/Applications", NSHomeDirectory() + "/Applications"] {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let appName = (entry as NSString).deletingPathExtension
                if appName.localizedCaseInsensitiveCompare(name) == .orderedSame {
                    return URL(fileURLWithPath: (root as NSString).appendingPathComponent(entry))
                }
            }
        }
        return NSWorkspace.shared.runningApplications
            .first { $0.bundleURL?.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveCompare(name) == .orderedSame }?.bundleURL
    }

    private static func runOSAScript(_ script: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = nil
        do { try p.run(); p.waitUntilExit() }
        catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    /// 设置启动项的启用状态。
    /// - 用户代理 / 系统代理 / 守护进程：通过移动 plist 到 Disabled 目录（系统级需要权限）。
    /// - 登录项：仅当该登录项属于当前 App（v5xs）时用 SMAppService 切换。
    static func setEnabled(_ item: StartupItem, enabled: Bool) -> Bool {
        switch item.source {
        case .userAgent, .systemAgent, .daemon:
            return togglePlist(itemPath: item.path, enabled: enabled)
        case .loginItem:
            // 只允许切换当前应用自身的登录项；第三方登录项建议在系统设置处理
            if item.name == "v5xs" {
                do {
                    if enabled {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    return true
                } catch {
                    return false
                }
            }
            return false
        }
    }

    private static func togglePlist(itemPath: String, enabled: Bool) -> Bool {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: itemPath)
        let parent = url.deletingLastPathComponent()
        let baseDir = parent.lastPathComponent == disabledFolderName
            ? parent.deletingLastPathComponent()
            : parent
        let disabledDir = baseDir.appendingPathComponent(disabledFolderName, isDirectory: true)
        // 目标是移动到 Disabled 目录（禁用）或移回来（启用）
        do {
            if !enabled {
                if parent == disabledDir { return true }
                if !fm.fileExists(atPath: disabledDir.path) {
                    try fm.createDirectory(at: disabledDir, withIntermediateDirectories: true)
                }
                let dest = disabledDir.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.moveItem(at: url, to: dest)
            } else {
                let dest = baseDir.appendingPathComponent(url.lastPathComponent)
                let src = parent == disabledDir
                    ? url
                    : disabledDir.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: src.path) {
                    if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                    try fm.moveItem(at: src, to: dest)
                }
            }
            return true
        } catch {
            return false
        }
    }
}


// MARK: - 启动项缓存（与卸载页逻辑一致：读缓存，无缓存才自动扫描）

/// 启动项缓存条目：与 StartupItem 对应的可编码数据。
private struct StartupEntry: Codable {
    var id: String
    var name: String
    var detail: String
    var path: String
    var bundleIdentifier: String?
    var source: String
    var enabled: Bool
    var executablePath: String

    init(_ item: StartupItem) {
        id = item.id; name = item.name; detail = item.detail; path = item.path
        bundleIdentifier = item.bundleIdentifier
        switch item.source {
        case .loginItem: source = "loginItem"
        case .userAgent: source = "userAgent"
        case .systemAgent: source = "systemAgent"
        case .daemon: source = "daemon"
        }
        enabled = item.enabled; executablePath = item.executablePath
    }

    var startupItem: StartupItem {
        let src: StartupItem.Source
        switch source {
        case "userAgent": src = .userAgent
        case "systemAgent": src = .systemAgent
        case "daemon": src = .daemon
        default: src = .loginItem
        }
        return StartupItem(id: id, name: name, detail: detail, path: path,
                           bundleIdentifier: bundleIdentifier, source: src,
                           enabled: enabled, executablePath: executablePath)
    }
}

private struct StartupCacheEntry: Codable {
    var savedAt: Date
    var items: [StartupEntry]
}

private enum StartupCache {
    private static let fileName = "startup-items.json"

    private static var fileURL: URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return support?
            .appendingPathComponent("local.v5xs.app", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static func load() -> [StartupItem]? {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(StartupCacheEntry.self, from: data) else { return nil }
        guard Date().timeIntervalSince(entry.savedAt) <= AppListCacheSetting.seconds else { return nil }
        return entry.items.map { $0.startupItem }
    }

    static func save(_ items: [StartupItem]) {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let entry = StartupCacheEntry(savedAt: Date(), items: items.map(StartupEntry.init))
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: url, options: [.atomic])
        }
    }
}

enum StartupFilter: String, CaseIterable, Sendable {
    case all, enabled, needsPermission
}

@MainActor
final class StartupModel: ObservableObject {
    @Published var items: [StartupItem] = []
    @Published var loading = false
    @Published var error: String?

    /// 加载启动项：与卸载页一致——优先读缓存，只有无缓存时才自动重新扫描。
    func load() {
        guard !loading else { return }
        if let cached = StartupCache.load(), !cached.isEmpty {
            items = cached
            return
        }
        scanAndCache()
    }

    /// 手动刷新：总是重新扫描并更新缓存。
    func refresh() {
        guard !loading else { return }
        scanAndCache()
    }

    private func scanAndCache() {
        loading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { StartupScanner.scan() }.value
            StartupCache.save(result)
            items = result
            loading = false
        }
    }

    /// 该条目是否支持在此修改。
    func canToggle(_ item: StartupItem) -> Bool {
        switch item.source {
        case .userAgent, .systemAgent, .daemon: return true
        case .loginItem: return item.name == "v5xs"
        }
    }

    func toggle(_ item: StartupItem) {
        let newEnabled = !item.enabled
        let ok = StartupScanner.setEnabled(item, enabled: newEnabled)
        if ok {
            refresh()
        } else {
            error = canToggle(item)
                ? Strings.current(.startupCannotToggle, item.name)
                : Strings.current(.startupThirdPartyHint)
        }
    }

    /// 按来源分组
    func grouped() -> [(StartupItem.Source, String, [StartupItem])] {
        let order: [StartupItem.Source] = [.loginItem, .userAgent, .systemAgent, .daemon]
        let labels: [StartupItem.Source: String] = [
            .loginItem: Strings.current(.startupKindLoginItem),
            .userAgent: Strings.current(.startupKindUserAgent),
            .systemAgent: Strings.current(.startupKindSystemAgent),
            .daemon: Strings.current(.startupKindDaemon)
        ]
        var result: [(StartupItem.Source, String, [StartupItem])] = []
        for src in order {
            let group = items.filter { $0.source == src }
            if !group.isEmpty {
                result.append((src, labels[src] ?? "", group))
            }
        }
        return result
    }
}


// MARK: - 启动项面板（来源分组式）

/// 启动项界面：按来源分组（用户登录项 / 用户代理 / 系统代理 / 守护进程）。
struct StartupItemsPanel: View {
    @ObservedObject var model: StartupModel
    @Binding var query: String
    @Binding var filter: StartupFilter
    var searchFocused: FocusState<Bool>.Binding
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc

    private var p: ThemePalette { theme.palette }

    var body: some View {
        VStack(spacing: 0) {
            dashboard
            Divider().overlay(p.line)
            list
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.background)
        .foregroundStyle(p.ink)
        .onAppear { if model.items.isEmpty { model.load() } }
        .alert(loc.t(.operationFailed), isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button(loc.t(.ok)) { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var dashboard: some View {
        HStack(spacing: 10) {
            statCard(title: loc.t(.startupItems), value: "\(model.items.count)",
                     unit: loc.t(.startupTotal), color: .neutral, target: .all)
            statCard(title: loc.t(.enabled), value: "\(enabledCount)",
                     unit: loc.t(.startupEnabledAtBoot), color: .accent, target: .enabled)
            statCard(title: loc.t(.startupNeedsPermission), value: "\(systemCount)",
                     unit: loc.t(.startupSystemAgentDaemon), color: .amber, target: .needsPermission)
            Spacer()
            ThemedSearchField(
                placeholder: loc.t(.searchStartupPlaceholder),
                text: $query,
                focused: searchFocused,
                width: 240
            )
            ThemedRefreshButton(
                loading: model.loading,
                hasItems: !model.items.isEmpty,
                helpLoading: loc.t(.scanInProgress),
                helpIdle: loc.t(.rescanStartupItems)
            ) {
                model.refresh()
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
    }

    private var enabledCount: Int { model.items.filter { $0.enabled }.count }
    private var systemCount: Int {
        model.items.filter { $0.source == .systemAgent || $0.source == .daemon }.count
    }

    private func statCard(title: String, value: String, unit: String, color: StatColor, target: StartupFilter) -> some View {
        let fg: Color
        switch color {
        case .accent: fg = p.accent
        case .amber: fg = p.amber
        case .neutral: fg = p.ink
        }
        let isActive = filter == target && (target != .all || filter == .all)
        let showSelectedBorder = filter == target && target != .all
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                if target == .all {
                    filter = .all
                } else {
                    filter = (filter == target) ? .all : target
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 11)).foregroundStyle(p.faint)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(fg)
                    Text(unit).font(.system(size: 11)).foregroundStyle(p.muted)
                }
            }
            .frame(minWidth: 120, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(showSelectedBorder ? p.selectedStart : p.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(showSelectedBorder ? p.accent : (isActive ? p.line : p.line.opacity(0.7)),
                            lineWidth: showSelectedBorder ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private enum StatColor { case neutral, accent, amber }

    private var list: some View {
        ThinScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(displayedGroups, id: \.0) { group in
                    groupSection(source: group.0, title: group.1, items: group.2)
                }
                if displayedGroups.isEmpty && !model.loading {
                    Text(loc.t(.noMatchingStartupItems))
                        .foregroundStyle(p.muted)
                        .frame(maxWidth: .infinity)
                        .padding(40)
                }
            }
            .padding(18)
        }
    }

    private var displayedGroups: [(StartupItem.Source, String, [StartupItem])] {
        let groups = model.grouped()
        return groups.compactMap { source, title, items in
            let byFilter = items.filter { item in
                switch filter {
                case .all: return true
                case .enabled: return item.enabled
                case .needsPermission: return item.source == .systemAgent || item.source == .daemon
                }
            }
            let byQuery = query.isEmpty ? byFilter : byFilter.filter {
                $0.name.localizedCaseInsensitiveContains(query) ||
                $0.detail.localizedCaseInsensitiveContains(query)
            }
            return byQuery.isEmpty ? nil : (source, title, byQuery)
        }
    }

    private func groupSection(source: StartupItem.Source, title: String, items: [StartupItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(title.uppercased()).font(.system(size: 11, weight: .bold)).foregroundStyle(p.muted).tracking(0.5)
                if source == .loginItem {
                    Button {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(loc.t(.openSystemLoginItems))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(p.accent)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text(loc.t(.itemsCount, items.count)).font(.system(size: 10)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, 4)
            ForEach(items) { item in
                StartupItemRow(
                    item: item,
                    canToggle: model.canToggle(item),
                    sourceLabel: sourceLabel(item.source),
                    onToggle: { model.toggle(item) }
                )
            }
        }
    }

    private func sourceLabel(_ source: StartupItem.Source) -> String {
        switch source {
        case .loginItem: return loc.t(.startupKindLoginItem)
        case .userAgent: return loc.t(.startupKindUserAgent)
        case .systemAgent: return loc.t(.startupKindSystemAgent)
        case .daemon: return loc.t(.startupKindDaemon)
        }
    }

    private var footer: some View {
        HStack {
            Text(loc.t(.startupFooterNote))
                .font(.system(size: 11.5)).foregroundStyle(p.faint)
            Spacer()
            Text(loc.t(.startupToggleWarning)).font(.system(size: 11)).foregroundStyle(p.amber)
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [p.footerTop, p.footerBottom], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: 1) }
    }
}

private struct StartupItemRow: View {
    let item: StartupItem
    let canToggle: Bool
    let sourceLabel: String
    let onToggle: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    @State private var hovering = false
    @State private var showingDetail = false

    private var p: ThemePalette { theme.palette }

    var body: some View {
        HStack(spacing: 12) {
            iconView
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink)
                Text(item.detail).font(.system(size: 11)).foregroundStyle(p.faint).lineLimit(1)
            }
            Spacer()
            Text(sourceLabel).font(.system(size: 10.5)).foregroundStyle(p.faint)
            Toggle("", isOn: Binding(
                get: { item.enabled },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
            .toggleStyle(SwitchToggleStyle(tint: p.accent))
            .disabled(!canToggle)
            .opacity(canToggle ? 1 : 0.4)
            .help(canToggle ? loc.t(.clickToToggle) : loc.t(.startupThirdPartyHint))

            Button {
                showingDetail.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(showingDetail ? p.accent : p.faint)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(loc.t(.startupDetailTitle))
            .popover(isPresented: $showingDetail, arrowEdge: .trailing) {
                detailPopover
            }

            Button {
                revealInFinder()
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 12))
                    .foregroundStyle(p.faint)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(revealURL == nil)
            .opacity(revealURL == nil ? 0.35 : 1)
            .help(loc.t(.revealInFinder))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(hovering ? p.cardElevated : p.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(hovering ? p.line.opacity(1.2) : p.line, lineWidth: 1))
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }

    private var iconView: some View {
        Group {
            if let url = item.appURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 36, height: 36)
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [p.accentSecondary, p.accent.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 36, height: 36)
                    .overlay(Text(String(item.name.prefix(1))).font(.system(size: 15, weight: .bold)).foregroundStyle(p.accentOnFill))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var detailPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(loc.t(.startupDetailTitle))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(p.ink)
            detailField(label: loc.t(.startupPathLabel), value: item.path)
            if !item.executablePath.isEmpty {
                detailField(label: loc.t(.startupExecLabel), value: item.executablePath)
            }
            if let url = revealURL {
                HStack {
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Label(loc.t(.revealInFinder), systemImage: "folder")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(p.card)
    }

    private func detailField(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(p.muted)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.accent)
                }
                .buttonStyle(.plain)
                .help(loc.t(.copyPath))
            }
            Text(value)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(p.ink)
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }

    private var revealURL: URL? {
        if item.source == .loginItem { return item.appURL }
        guard !item.path.isEmpty else { return nil }
        return URL(fileURLWithPath: item.path)
    }

    private func revealInFinder() {
        guard let url = revealURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

