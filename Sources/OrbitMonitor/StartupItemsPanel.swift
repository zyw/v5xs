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
            TelemetryService.recordFeatureUse()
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
            StartupStatCard(
                symbol: "bolt.circle.fill",
                title: loc.t(.startupItems),
                value: "\(model.items.count)",
                unit: loc.t(.startupTotal),
                accent: p.ink,
                iconTint: p.blue,
                selected: filter == .all
            ) {
                withAnimation(.easeOut(duration: 0.14)) { filter = .all }
            }
            StartupStatCard(
                symbol: "checkmark.circle.fill",
                title: loc.t(.enabled),
                value: "\(enabledCount)",
                unit: loc.t(.startupEnabledAtBoot),
                accent: p.accent,
                iconTint: p.accent,
                selected: filter == .enabled
            ) {
                withAnimation(.easeOut(duration: 0.14)) {
                    filter = (filter == .enabled) ? .all : .enabled
                }
            }
            StartupStatCard(
                symbol: "lock.shield.fill",
                title: loc.t(.startupNeedsPermission),
                value: "\(systemCount)",
                unit: loc.t(.startupSystemAgentDaemon),
                accent: p.amber,
                iconTint: p.amber,
                selected: filter == .needsPermission
            ) {
                withAnimation(.easeOut(duration: 0.14)) {
                    filter = (filter == .needsPermission) ? .all : .needsPermission
                }
            }
            Spacer(minLength: 12)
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

    private var list: some View {
        ThinScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(displayedGroups, id: \.0) { group in
                    groupSection(source: group.0, title: group.1, items: group.2)
                }
                if displayedGroups.isEmpty && !model.loading {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(p.faint.opacity(0.6))
                        Text(loc.t(.noMatchingStartupItems))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(p.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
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
        let style = sourceStyle(source)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: style.symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(style.tint)
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(p.ink.opacity(0.82))
                }
                if source == .loginItem {
                    StartupSystemSettingsButton(title: loc.t(.openSystemLoginItems)) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Spacer()
                Text(loc.t(.itemsCount, items.count))
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(p.muted)
                    .padding(.horizontal, 8).padding(.vertical, 2.5)
                    .background(p.pillBg, in: Capsule())
                    .overlay(Capsule().stroke(p.line, lineWidth: 1))
            }
            .padding(.horizontal, 4)

            ForEach(items) { item in
                StartupItemRow(
                    item: item,
                    canToggle: model.canToggle(item),
                    sourceLabel: sourceLabel(item.source),
                    sourceStyle: style,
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

    private func sourceStyle(_ source: StartupItem.Source) -> StartupSourceStyle {
        switch source {
        case .loginItem:
            return StartupSourceStyle(symbol: "person.crop.circle.fill", tint: p.blue, needsPrivilege: false)
        case .userAgent:
            return StartupSourceStyle(symbol: "gearshape.2.fill", tint: p.accent, needsPrivilege: false)
        case .systemAgent:
            return StartupSourceStyle(symbol: "desktopcomputer", tint: p.amber, needsPrivilege: true)
        case .daemon:
            return StartupSourceStyle(symbol: "lock.shield.fill", tint: p.amber, needsPrivilege: true)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(loc.t(.startupFooterNote))
                .font(.system(size: 11.5))
                .foregroundStyle(p.faint)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                Text(loc.t(.startupToggleWarning))
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(p.amber)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [p.footerTop, p.footerBottom], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(p.line).frame(height: 1) }
    }
}

private struct StartupSourceStyle {
    let symbol: String
    let tint: Color
    let needsPrivilege: Bool
}

private struct StartupStatCard: View {
    let symbol: String
    let title: String
    let value: String
    let unit: String
    let accent: Color
    let iconTint: Color
    let selected: Bool
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        let bg: AnyShapeStyle = selected
            ? AnyShapeStyle(LinearGradient(colors: [p.selectedStart, p.selectedEnd], startPoint: .topLeading, endPoint: .bottomTrailing))
            : AnyShapeStyle(hovering ? p.cardElevated : p.card)
        let border = selected ? p.selectedBorder : (hovering ? p.line.opacity(1.3) : p.line)

        return Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(iconTint)
                        .frame(width: 20, height: 20)
                        .background(iconTint.opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(selected ? p.ink.opacity(0.85) : p.muted)
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                    Text(unit)
                        .font(.system(size: 11))
                        .foregroundStyle(p.faint)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 132, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(bg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(border, lineWidth: selected ? 1.25 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

private struct StartupSystemSettingsButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 8.5, weight: .bold))
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(p.accent)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(p.accent.opacity(hovering ? 0.18 : 0.10), in: Capsule())
            .overlay(Capsule().stroke(p.accent.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

private struct StartupItemRow: View {
    let item: StartupItem
    let canToggle: Bool
    let sourceLabel: String
    let sourceStyle: StartupSourceStyle
    let onToggle: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    @State private var hovering = false
    @State private var showingDetail = false
    @State private var copiedField: String?

    private var p: ThemePalette { theme.palette }

    var body: some View {
        HStack(spacing: 12) {
            iconView
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(p.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                if sourceStyle.needsPrivilege {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                Text(sourceLabel)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(sourceStyle.tint)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(sourceStyle.tint.opacity(0.11), in: Capsule())

            Toggle("", isOn: Binding(
                get: { item.enabled },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
            .toggleStyle(SwitchToggleStyle(tint: p.accent))
            .controlSize(.small)
            .disabled(!canToggle)
            .opacity(canToggle ? 1 : 0.4)
            .help(canToggle ? loc.t(.clickToToggle) : loc.t(.startupThirdPartyHint))

            HStack(spacing: 4) {
                StartupRowIconButton(
                    symbol: "info.circle",
                    tint: p.accent,
                    restColor: showingDetail ? p.accent : p.muted,
                    helpText: loc.t(.startupDetailTitle)
                ) {
                    showingDetail.toggle()
                }
                .popover(isPresented: $showingDetail, arrowEdge: .trailing) {
                    detailPopover
                }

                StartupRowIconButton(
                    symbol: "folder",
                    tint: p.accent,
                    restColor: revealURL == nil ? p.faint.opacity(0.4) : p.muted,
                    disabled: revealURL == nil,
                    helpText: loc.t(.revealInFinder)
                ) {
                    revealInFinder()
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(hovering ? p.cardElevated : p.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(hovering ? p.line.opacity(1.25) : p.line, lineWidth: 1)
        )
        .opacity(item.enabled ? 1 : 0.72)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
        .contextMenu {
            Button(loc.t(.startupDetailTitle)) { showingDetail = true }
            if !item.path.isEmpty {
                Button(loc.t(.copyPath)) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.path, forType: .string)
                }
            }
            if revealURL != nil {
                Button(loc.t(.revealInFinder)) { revealInFinder() }
            }
            if canToggle {
                Divider()
                Button(loc.t(.clickToToggle)) { onToggle() }
            }
        }
    }

    private var iconView: some View {
        Group {
            if let url = item.appURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.10), radius: 4, y: 1.5)
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(sourceStyle.tint.opacity(0.14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(sourceStyle.tint.opacity(0.24), lineWidth: 1)
                    )
                    .overlay {
                        Text(String(item.name.prefix(1)).uppercased())
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(sourceStyle.tint)
                    }
                    .frame(width: 36, height: 36)
            }
        }
    }

    private var detailPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                iconView
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(p.ink)
                        .lineLimit(1)
                    Text(sourceLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(sourceStyle.tint)
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)

            Divider().overlay(p.line)

            VStack(alignment: .leading, spacing: 10) {
                detailField(id: "path", label: loc.t(.startupPathLabel), value: item.path)
                if !item.executablePath.isEmpty {
                    detailField(id: "exec", label: loc.t(.startupExecLabel), value: item.executablePath)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            if let url = revealURL {
                Divider().overlay(p.line)
                HStack {
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder")
                                .font(.system(size: 11, weight: .semibold))
                            Text(loc.t(.revealInFinder))
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(p.accentOnFill)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(
                            LinearGradient(colors: [p.accent, p.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(p.footerTop.opacity(0.65))
            }
        }
        .frame(width: 360)
        .background(p.card)
    }

    private func detailField(id: String, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(p.muted)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                    copiedField = id
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        if copiedField == id { copiedField = nil }
                    }
                } label: {
                    Image(systemName: copiedField == id ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(p.accent)
                        .frame(width: 22, height: 22)
                        .background(p.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(loc.t(.copyPath))
            }
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(p.ink)
                .textSelection(.enabled)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(p.inputBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(p.line, lineWidth: 1))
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

private struct StartupRowIconButton: View {
    let symbol: String
    let tint: Color
    let restColor: Color
    var disabled = false
    let helpText: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(hovering && !disabled ? tint : restColor)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(hovering && !disabled ? tint.opacity(0.14) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
    }
}

