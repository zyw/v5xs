import Foundation

/// A single bundle or residual item discovered for uninstallation.
public struct UninstallFile: Identifiable, Sendable, Codable, Equatable {
    public let url: URL
    public let label: String
    public let bytes: Int64
    public let defaultSelected: Bool

    public var id: URL { url }

    public init(url: URL, label: String, bytes: Int64, defaultSelected: Bool = true) {
        self.url = url
        self.label = label
        self.bytes = bytes
        self.defaultSelected = defaultSelected
    }

    private enum CodingKeys: String, CodingKey {
        case url, label, bytes, defaultSelected
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        url = try container.decode(URL.self, forKey: .url)
        label = try container.decode(String.self, forKey: .label)
        bytes = try container.decode(Int64.self, forKey: .bytes)
        defaultSelected = try container.decodeIfPresent(Bool.self, forKey: .defaultSelected) ?? true
    }
}

/// Identifying metadata for an installed application bundle.
public struct AppIdentity: Sendable, Codable, Equatable {
    public let url: URL
    public let displayName: String
    public let bundleStem: String
    public let bundleName: String?
    public let bundleDisplayName: String?
    public let bundleID: String?

    public init(
        url: URL,
        displayName: String,
        bundleStem: String,
        bundleName: String? = nil,
        bundleDisplayName: String? = nil,
        bundleID: String? = nil
    ) {
        self.url = url
        self.displayName = displayName
        self.bundleStem = bundleStem
        self.bundleName = bundleName
        self.bundleDisplayName = bundleDisplayName
        self.bundleID = bundleID
    }
}

/// Filesystem roots and context used by `AppRemnantScanner` so tests can inject isolated directories.
public struct AppRemnantEnvironment: Sendable {
    public let homeDirectory: URL
    public let temporaryCacheRoot: URL?
    public let temporaryRoot: URL?
    public let searchRoots: [URL]
    public let currentAppBundleID: String?

    public init(
        homeDirectory: URL,
        temporaryCacheRoot: URL?,
        temporaryRoot: URL?,
        searchRoots: [URL],
        currentAppBundleID: String?
    ) {
        self.homeDirectory = homeDirectory
        self.temporaryCacheRoot = temporaryCacheRoot
        self.temporaryRoot = temporaryRoot
        self.searchRoots = searchRoots
        self.currentAppBundleID = currentAppBundleID
    }

    public static var live: AppRemnantEnvironment {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let temp = fm.temporaryDirectory.standardizedFileURL
        let cacheCandidates = [
            temp.deletingLastPathComponent().appendingPathComponent("C", isDirectory: true),
            temp.appendingPathComponent("C", isDirectory: true)
        ]
        let cacheRoot = cacheCandidates.first { fm.fileExists(atPath: $0.path) }
        let tempRoot = fm.fileExists(atPath: temp.path) ? temp : nil
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/Library/Input Methods", isDirectory: true),
            home.appendingPathComponent("Library/Input Methods", isDirectory: true)
        ]
        return AppRemnantEnvironment(
            homeDirectory: home,
            temporaryCacheRoot: cacheRoot,
            temporaryRoot: tempRoot,
            searchRoots: roots,
            currentAppBundleID: Bundle.main.bundleIdentifier
        )
    }
}

/// Discovers and validates application remnant files across `~/Library`, `~/.*`, and XDG directories.
public enum AppRemnantScanner {
    private static let genericStopWords: Set<String> = [
        "app", "mac", "macos", "desktop", "client", "helper", "main", "launcher",
        "updater", "installer", "uninstaller", "agent", "daemon", "service", "viewer",
        "player", "editor", "browser", "tool", "tools", "utility", "utilities",
        "system", "apple", "default", "common", "shared", "data", "config", "cache",
        "logs", "bin", "lib", "tmp", "temp", "test", "demo", "beta", "alpha",
        "preview", "pro", "lite", "free", "plus", "studio", "home", "user", "local"
    ]

    /// High-risk dotfiles and directories in `~/` or XDG roots that must never be matched as app configs.
    private static let homeXdgDenylist: Set<String> = [
        "ssh", "gnupg", "gpg", "git", "gitconfig", "gitignore", "zshrc", "zsh",
        "bashrc", "bash", "profile", "bash_profile", "zprofile", "zshenv", "vimrc",
        "vim", "nvim", "emacs", "tmux", "config", "local", "cache", "trash",
        "ds_store", "cfusertextencoding", "npm", "nvm", "yarn", "pnpm", "bun",
        "deno", "node", "python", "pyenv", "pip", "conda", "rbenv", "ruby", "gem",
        "cargo", "rustup", "go", "gopath", "java", "gradle", "m2", "maven", "sbt",
        "ivy2", "kube", "minikube", "helm", "aws", "gcloud", "azure", "terraform",
        "vagrant", "ansible", "homebrew", "brew", "oh-my-zsh", "p10k", "asdf",
        "mise", "sdkman", "jenv", "fnm", "volta", "cocoapods", "android", "flutter",
        "pub-cache", "dart", "swift", "xcode", "apple", "icloud", "library",
        "desktop", "documents", "downloads", "movies", "music", "pictures",
        "public", "applications", "sites", "bin", "opt", "tmp", "var", "etc",
        "usr", "dev", "netrc", "curlrc", "wgetrc", "inputrc", "lesshst",
        "bash_history", "zsh_history", "python_history", "node_repl_history"
    ]

    public static func isBundleIdentifier(_ identifier: String) -> Bool {
        identifier.range(
            of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$"#,
            options: .regularExpression
        ) != nil
    }

    public static func candidateNames(for identity: AppIdentity) -> [String] {
        var rawCandidates: [String?] = [
            identity.bundleStem,
            identity.bundleName,
            identity.bundleDisplayName,
            identity.displayName
        ]
        if let id = identity.bundleID {
            let parts = id.split(separator: ".")
            if parts.count >= 3, let last = parts.last {
                rawCandidates.append(String(last))
            }
        }

        var result: [String] = []
        var seen = Set<String>()
        for candidate in rawCandidates {
            guard let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  isSafeCandidateName(trimmed, bundleID: identity.bundleID) else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    public static func vendorProductPairs(for identity: AppIdentity) -> [(vendor: String, product: String)] {
        var pairs: [(vendor: String, product: String)] = []
        var seen = Set<String>()
        for source in [identity.bundleStem, identity.displayName] {
            let parts = source
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            guard parts.count >= 2 else { continue }
            let vendor = parts[0]
            let product = parts.dropFirst().joined(separator: " ")
            guard isSafeCandidateName(vendor, bundleID: identity.bundleID),
                  isSafeCandidateName(product, bundleID: identity.bundleID) else { continue }
            let key = "\(vendor.lowercased())/\(product.lowercased())"
            if seen.insert(key).inserted {
                pairs.append((vendor, product))
            }
        }
        return pairs
    }

    public static func homeConfigSlugs(for identity: AppIdentity) -> [String] {
        var slugs: [String] = []
        var seen = Set<String>()
        for name in candidateNames(for: identity) {
            let lower = name.lowercased()
            let compact = lower.replacingOccurrences(of: " ", with: "")
            let hyphenated = lower.replacingOccurrences(of: " ", with: "-")
            for slug in [compact, hyphenated] where isSafeSlug(slug) {
                if seen.insert(slug).inserted {
                    slugs.append(slug)
                }
            }
        }
        return slugs
    }

    public static func xdgConfigNames(for identity: AppIdentity) -> [String] {
        var names: [String] = []
        var seen = Set<String>()
        for candidate in candidateNames(for: identity) {
            let lower = candidate.lowercased()
            let compact = lower.replacingOccurrences(of: " ", with: "")
            let hyphenated = lower.replacingOccurrences(of: " ", with: "-")
            for entry in [compact, hyphenated, candidate] where isSafeSlug(entry) {
                if seen.insert(entry).inserted {
                    names.append(entry)
                }
            }
        }
        return names
    }

    private static func isSafeCandidateName(_ name: String, bundleID: String?) -> Bool {
        guard name.count >= 3,
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains(".."),
              !name.hasPrefix(".") else { return false }
        if let bundleID, name.caseInsensitiveCompare(bundleID) == .orderedSame {
            return false
        }
        return !genericStopWords.contains(name.lowercased())
    }

    private static func isSafeSlug(_ slug: String) -> Bool {
        let lower = slug.lowercased()
        guard lower.count >= 3,
              !lower.contains("/"),
              !lower.contains("\\"),
              !lower.contains(".."),
              !lower.hasPrefix("."),
              !genericStopWords.contains(lower),
              !homeXdgDenylist.contains(lower) else { return false }
        return true
    }

    public static func relatedFiles(
        for identity: AppIdentity,
        environment: AppRemnantEnvironment = .live
    ) -> [UninstallFile] {
        let fm = FileManager.default
        let home = environment.homeDirectory
        let library = home.appendingPathComponent("Library", isDirectory: true)
        var files: [UninstallFile] = []
        var seen = Set<String>()

        func add(_ url: URL, _ label: String, defaultSelected: Bool = true) {
            let standardized = url.standardizedFileURL
            let dedupKey = standardized.path.lowercased()
            guard seen.insert(dedupKey).inserted,
                  let attributes = try? fm.attributesOfItem(atPath: standardized.path),
                  attributes[.type] as? FileAttributeType != .typeSymbolicLink else { return }
            let realLeaf = (try? standardized.resourceValues(forKeys: [.nameKey]).name) ?? standardized.lastPathComponent
            let resolvedURL = standardized.deletingLastPathComponent()
                .appendingPathComponent(realLeaf)
                .standardizedFileURL
            files.append(UninstallFile(
                url: resolvedURL,
                label: label,
                bytes: fileSize(of: resolvedURL),
                defaultSelected: defaultSelected
            ))
        }

        func addChildren(
            of folder: URL,
            label: String,
            defaultSelected: Bool = true,
            where matches: (String) -> Bool
        ) {
            guard let children = try? fm.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]
            ) else { return }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where matches(child.lastPathComponent) {
                add(child, label, defaultSelected: defaultSelected)
            }
        }

        if let identifier = identity.bundleID, isBundleIdentifier(identifier) {
            for (folder, label) in [
                ("Application Support", Strings.current(.uninstallAppSupport)),
                ("Caches", Strings.current(.uninstallCaches)),
                ("Containers", Strings.current(.uninstallContainers)),
                ("WebKit", "WebKit"),
                ("HTTPStorages", "HTTPStorages"),
                ("Application Scripts", Strings.current(.uninstallAppScripts)),
                ("Logs", Strings.current(.uninstallLogs))
            ] {
                let parent = library.appendingPathComponent(folder, isDirectory: true)
                add(parent.appendingPathComponent(identifier), label)
                addChildren(of: parent, label: label) {
                    $0.hasPrefix(identifier + ".")
                }
            }

            add(
                library.appendingPathComponent("Saved Application State")
                    .appendingPathComponent(identifier + ".savedState"),
                Strings.current(.uninstallSavedState)
            )

            let prefsDir = library.appendingPathComponent("Preferences", isDirectory: true)
            add(prefsDir.appendingPathComponent(identifier + ".plist"), Strings.current(.uninstallPreferences))
            addChildren(of: prefsDir, label: Strings.current(.uninstallPreferences)) {
                $0.hasPrefix(identifier + ".") && $0.hasSuffix(".plist")
            }
            addChildren(of: prefsDir.appendingPathComponent("ByHost"), label: Strings.current(.uninstallPreferences)) {
                $0.hasPrefix(identifier + ".")
            }

            add(
                library.appendingPathComponent("Cookies")
                    .appendingPathComponent(identifier + ".binarycookies"),
                "Cookies"
            )

            let launchAgentsDir = library.appendingPathComponent("LaunchAgents", isDirectory: true)
            add(launchAgentsDir.appendingPathComponent(identifier + ".plist"), Strings.current(.uninstallLoginItem))
            addChildren(of: launchAgentsDir, label: Strings.current(.uninstallLoginItem)) {
                $0.hasPrefix(identifier + ".") && $0.hasSuffix(".plist")
            }

            let recentDocuments = library
                .appendingPathComponent("Application Support/com.apple.sharedfilelist")
                .appendingPathComponent("com.apple.LSSharedFileList.ApplicationRecentDocuments")
            for suffix in ["sfl2", "sfl3", "sfl4"] {
                add(recentDocuments.appendingPathComponent(identifier + "." + suffix), Strings.current(.uninstallRecentDocs))
            }

            addChildren(
                of: library.appendingPathComponent("Group Containers", isDirectory: true),
                label: Strings.current(.uninstallGroupContainers),
                defaultSelected: false
            ) {
                matchesGroupContainer($0, identifier: identifier)
            }

            if let cacheRoot = environment.temporaryCacheRoot {
                addChildren(of: cacheRoot, label: Strings.current(.uninstallTempCache)) {
                    $0 == identifier || $0.hasPrefix(identifier + ".")
                }
            }
            if let tempRoot = environment.temporaryRoot {
                addChildren(of: tempRoot, label: Strings.current(.uninstallTempCache)) {
                    $0 == identifier || $0.hasPrefix(identifier + ".")
                }
            }
        }

        for name in candidateNames(for: identity) {
            add(
                library.appendingPathComponent("Application Support").appendingPathComponent(name),
                Strings.current(.uninstallAppSupportByName)
            )
            add(
                library.appendingPathComponent("Caches").appendingPathComponent(name),
                Strings.current(.uninstallCacheByName)
            )
            add(
                library.appendingPathComponent("Logs").appendingPathComponent(name),
                Strings.current(.uninstallLogsByName)
            )
            add(
                library.appendingPathComponent("Preferences").appendingPathComponent(name + ".plist"),
                Strings.current(.uninstallPreferencesByName)
            )
            add(
                library.appendingPathComponent("Saved Application State").appendingPathComponent(name + ".savedState"),
                Strings.current(.uninstallSavedState)
            )
        }

        for (vendor, product) in vendorProductPairs(for: identity) {
            add(
                library.appendingPathComponent("Application Support")
                    .appendingPathComponent(vendor)
                    .appendingPathComponent(product),
                Strings.current(.uninstallAppSupportByName)
            )
            add(
                library.appendingPathComponent("Caches")
                    .appendingPathComponent(vendor)
                    .appendingPathComponent(product),
                Strings.current(.uninstallCacheByName)
            )
            add(
                library.appendingPathComponent("Logs")
                    .appendingPathComponent(vendor)
                    .appendingPathComponent(product),
                Strings.current(.uninstallLogsByName)
            )
        }

        for slug in homeConfigSlugs(for: identity) {
            add(home.appendingPathComponent("." + slug), Strings.current(.uninstallHomeConfig))
        }

        for name in xdgConfigNames(for: identity) {
            add(
                home.appendingPathComponent(".config").appendingPathComponent(name),
                Strings.current(.uninstallXdgConfig)
            )
            add(
                home.appendingPathComponent(".cache").appendingPathComponent(name),
                Strings.current(.uninstallXdgCache)
            )
            add(
                home.appendingPathComponent(".local/share").appendingPathComponent(name),
                Strings.current(.uninstallXdgData)
            )
            add(
                home.appendingPathComponent(".local/state").appendingPathComponent(name),
                Strings.current(.uninstallXdgData)
            )
        }

        return files
    }

    public static func fileSize(of url: URL) -> Int64 {
        let fm = FileManager.default
        if let attributes = try? fm.attributesOfItem(atPath: url.path),
           attributes[.type] as? FileAttributeType == .typeRegular {
            return (attributes[.size] as? NSNumber)?.int64Value ?? 0
        }
        guard let enumerator = fm.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in enumerator {
            guard let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    public static func canTrash(
        _ file: URL,
        of identity: AppIdentity,
        listedFiles: [UninstallFile],
        environment: AppRemnantEnvironment = .live
    ) -> Bool {
        let standardized = file.standardizedFileURL
        guard listedFiles.contains(where: { $0.url.standardizedFileURL.path == standardized.path }),
              identity.bundleID == nil || identity.bundleID != environment.currentAppBundleID,
              identity.bundleID?.hasPrefix("com.apple.") != true,
              (try? standardized.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true else {
            return false
        }
        guard isInsideSearchRoot(identity.url, searchRoots: environment.searchRoots),
              Bundle(url: identity.url)?.bundleIdentifier == identity.bundleID else { return false }
        if standardized.path == identity.url.standardizedFileURL.path { return true }
        return removableRemnant(standardized, identity: identity, environment: environment)
    }

    /// A bundle must sit one to three levels below a search root, mirroring the
    /// discovery rule (for example "Applications/Chrome Apps.localized/X.app").
    public static func isInsideSearchRoot(_ bundle: URL, searchRoots: [URL]) -> Bool {
        let path = bundle.standardizedFileURL.path
        for root in searchRoots {
            let rootPath = root.standardizedFileURL.path
            guard path.hasPrefix(rootPath + "/") else { continue }
            let depth = path.dropFirst(rootPath.count + 1).split(separator: "/").count
            if (1...3).contains(depth) { return true }
        }
        return false
    }

    public static func removableRemnant(
        _ url: URL,
        identity: AppIdentity,
        environment: AppRemnantEnvironment = .live
    ) -> Bool {
        let home = environment.homeDirectory.standardizedFileURL
        let library = home.appendingPathComponent("Library", isDirectory: true).standardizedFileURL
        let parent = url.deletingLastPathComponent().standardizedFileURL
        let leaf = url.lastPathComponent
        let validID = identity.bundleID.flatMap { isBundleIdentifier($0) ? $0 : nil }
        let names = candidateNames(for: identity)
        let vendorPairs = vendorProductPairs(for: identity)
        let slugs = homeConfigSlugs(for: identity)
        let xdgNames = Set(xdgConfigNames(for: identity))

        func matchesBundlePrefix(_ id: String) -> Bool {
            leaf == id || leaf.hasPrefix(id + ".")
        }

        let bundlePrefixFolders = [
            "Application Support", "Caches", "Containers", "WebKit",
            "HTTPStorages", "Application Scripts", "Logs"
        ]
        for folder in bundlePrefixFolders where library.appendingPathComponent(folder).standardizedFileURL.path == parent.path {
            if let id = validID, matchesBundlePrefix(id) {
                return true
            }
            if ["Application Support", "Caches", "Logs"].contains(folder), names.contains(leaf) {
                return true
            }
            return false
        }

        if library.appendingPathComponent("Saved Application State").standardizedFileURL.path == parent.path {
            if let id = validID, leaf == id + ".savedState" { return true }
            return names.contains { leaf == $0 + ".savedState" }
        }

        if library.appendingPathComponent("Preferences").standardizedFileURL.path == parent.path {
            if let id = validID, leaf == id + ".plist" || (leaf.hasPrefix(id + ".") && leaf.hasSuffix(".plist")) {
                return true
            }
            return names.contains { leaf == $0 + ".plist" }
        }

        if library.appendingPathComponent("Preferences/ByHost").standardizedFileURL.path == parent.path {
            return validID.map { leaf.hasPrefix($0 + ".") } ?? false
        }

        if library.appendingPathComponent("Cookies").standardizedFileURL.path == parent.path {
            return validID.map { leaf == $0 + ".binarycookies" } ?? false
        }

        if library.appendingPathComponent("LaunchAgents").standardizedFileURL.path == parent.path {
            return validID.map { leaf == $0 + ".plist" || (leaf.hasPrefix($0 + ".") && leaf.hasSuffix(".plist")) } ?? false
        }

        if library.appendingPathComponent("Application Support/com.apple.sharedfilelist")
            .appendingPathComponent("com.apple.LSSharedFileList.ApplicationRecentDocuments")
            .standardizedFileURL.path == parent.path {
            return validID.map { leaf.hasPrefix($0 + ".") } ?? false
        }

        if library.appendingPathComponent("Group Containers").standardizedFileURL.path == parent.path {
            return validID.map { matchesGroupContainer(leaf, identifier: $0) } ?? false
        }

        for folder in ["Application Support", "Caches", "Logs"] {
            let grandParent = parent.deletingLastPathComponent().standardizedFileURL
            if library.appendingPathComponent(folder).standardizedFileURL.path == grandParent.path {
                let vendor = parent.lastPathComponent
                return vendorPairs.contains { $0.vendor == vendor && $0.product == leaf }
            }
        }

        if let cacheRoot = environment.temporaryCacheRoot?.standardizedFileURL, cacheRoot.path == parent.path {
            return validID.map(matchesBundlePrefix) ?? false
        }

        if let tempRoot = environment.temporaryRoot?.standardizedFileURL, tempRoot.path == parent.path {
            return validID.map(matchesBundlePrefix) ?? false
        }

        if home.path == parent.path {
            guard leaf.hasPrefix(".") else { return false }
            let slug = String(leaf.dropFirst())
            return slugs.contains(slug)
        }

        for xdgSubdir in [".config", ".cache", ".local/share", ".local/state"] {
            if home.appendingPathComponent(xdgSubdir).standardizedFileURL.path == parent.path {
                return xdgNames.contains(leaf)
            }
        }

        return false
    }

    private static func matchesGroupContainer(_ leaf: String, identifier: String) -> Bool {
        if leaf == "group." + identifier {
            return true
        }
        let escapedID = NSRegularExpression.escapedPattern(for: identifier)
        return leaf.range(
            of: "^[A-Z0-9]{10}\\.\(escapedID)$",
            options: .regularExpression
        ) != nil
    }
}

/// Snapshot of user selection and expansion state in the uninstaller list.
public struct UninstallSelectionState: Sendable, Equatable {
    public var selected: Set<URL>
    public var chosenFiles: Set<URL>
    public var expanded: Set<URL>

    public init(
        selected: Set<URL> = [],
        chosenFiles: Set<URL> = [],
        expanded: Set<URL> = []
    ) {
        self.selected = selected
        self.chosenFiles = chosenFiles
        self.expanded = expanded
    }
}

/// Reconciles uninstaller selection state across list refreshes without wiping user choices.
public enum UninstallSelectionReconciler {
    public static func reconcile(
        state: UninstallSelectionState,
        previousFilesByApp: [URL: [UninstallFile]],
        refreshedApps: [(url: URL, files: [UninstallFile])]
    ) -> UninstallSelectionState {
        guard !state.selected.isEmpty else {
            return UninstallSelectionState()
        }

        let selectedPaths = Set(state.selected.map { $0.standardizedFileURL.path })
        let chosenFilePaths = Set(state.chosenFiles.map { $0.standardizedFileURL.path })
        let expandedPaths = Set(state.expanded.map { $0.standardizedFileURL.path })

        var previousFilePathsByAppPath: [String: Set<String>] = [:]
        previousFilePathsByAppPath.reserveCapacity(previousFilesByApp.count)
        for (appURL, files) in previousFilesByApp {
            previousFilePathsByAppPath[appURL.standardizedFileURL.path] = Set(
                files.map { $0.url.standardizedFileURL.path }
            )
        }

        var newSelected = Set<URL>()
        var newChosenFiles = Set<URL>()
        var newExpanded = Set<URL>()

        for app in refreshedApps {
            let appPath = app.url.standardizedFileURL.path
            guard selectedPaths.contains(appPath) else { continue }

            let previousPaths = previousFilePathsByAppPath[appPath]
            var appChosenFiles: [URL] = []

            for file in app.files {
                let filePath = file.url.standardizedFileURL.path
                if chosenFilePaths.contains(filePath) {
                    appChosenFiles.append(file.url)
                } else if let previousPaths {
                    if !previousPaths.contains(filePath) && (file.defaultSelected || filePath == appPath) {
                        appChosenFiles.append(file.url)
                    }
                } else if file.defaultSelected || filePath == appPath {
                    appChosenFiles.append(file.url)
                }
            }

            guard !appChosenFiles.isEmpty else { continue }
            newSelected.insert(app.url)
            newChosenFiles.formUnion(appChosenFiles)
            if expandedPaths.contains(appPath) {
                newExpanded.insert(app.url)
            }
        }

        return UninstallSelectionState(
            selected: newSelected,
            chosenFiles: newChosenFiles,
            expanded: newExpanded
        )
    }
}
