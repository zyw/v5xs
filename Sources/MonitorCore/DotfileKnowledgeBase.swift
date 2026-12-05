import Foundation

// MARK: - DotfileCategory

/// 隐藏文件的九大分类。
public enum DotfileCategory: String, CaseIterable, Sendable, Codable {
    case shellConfig      // 🔧 Shell 配置
    case devTools         // 🛠 开发工具
    case ideEditor        // 💻 IDE / 编辑器
    case packageCache     // 📦 包管理缓存
    case containerVM      // 🐳 容器 / 虚拟化
    case securityKeys     // 🔑 安全 / 密钥
    case cloudSync        // ☁️ 云服务 / 同步
    case xdgDirs          // 🗂 XDG 标准目录
    case other            // 📝 其他

    /// 列表图标符号
    public var icon: String {
        switch self {
        case .shellConfig:   return "🔧"
        case .devTools:      return "🛠"
        case .ideEditor:     return "💻"
        case .packageCache:  return "📦"
        case .containerVM:   return "🐳"
        case .securityKeys:  return "🔑"
        case .cloudSync:     return "☁️"
        case .xdgDirs:       return "🗂"
        case .other:         return "📝"
        }
    }

    /// 本地化分类名称 key → Strings
    public var nameKey: StringKey {
        switch self {
        case .shellConfig:   return .categoryShellConfig
        case .devTools:      return .categoryDevTools
        case .ideEditor:     return .categoryIDEEditor
        case .packageCache:  return .categoryPackageCache
        case .containerVM:   return .categoryContainerVM
        case .securityKeys:  return .categorySecurityKeys
        case .cloudSync:     return .categoryCloudSync
        case .xdgDirs:       return .categoryXDGDirs
        case .other:         return .categoryOther
        }
    }
}

// MARK: - DeleteRiskLevel

/// 删除风险等级。
public enum DeleteRiskLevel: String, Sendable, Codable {
    case safe         // 🟢 安全
    case caution      // 🟡 谨慎
    case dangerous    // 🔴 高危
    case protected    // 🚫 禁止
}

// MARK: - HiddenFilesSort & HiddenFilesFilter

/// 排序方式。
public enum HiddenFilesSort: String, CaseIterable, Sendable, Codable {
    case size       // 占用体积（默认降序）
    case name       // 名称字母序
    case date       // 最近修改
    case category   // 按类别分组，组内按大小降序
}

/// 过滤方式。
public enum HiddenFilesFilter: String, CaseIterable, Sendable, Codable {
    case all        // 全部
    case config     // 配置文件 = shellConfig + devTools + ideEditor
    case cache      // 缓存数据 = packageCache + containerVM + xdgDirs
    case critical   // ⚠️ 关键 = riskLevel == .dangerous || .caution
}

// MARK: - DotfileKnowledgeBase

/// 纯函数式静态知识库：分类匹配、风险等级、系统保护、安全清理白名单、三语自动备注。
/// 无副作用，可独立单元测试。
public enum DotfileKnowledgeBase {

    // MARK: Public API

    /// 分类匹配：精确文件名 > 前缀匹配 > 路径模式 > .other
    public static func categorize(name: String, path: URL) -> DotfileCategory {
        let lower = name.lowercased()
        if let entry = exactMatches[lower] { return entry.category }
        for (prefix, entry) in prefixMatches where lower.hasPrefix(prefix) { return entry.category }
        // 路径模式匹配
        let pathStr = path.path
        if pathStr.contains("/.config/") || pathStr.contains("/.local/") { return .xdgDirs }
        if pathStr.contains("/.cache/") { return .packageCache }
        return .other
    }

    /// 风险等级判定。
    public static func riskLevel(for name: String, category: DotfileCategory) -> DeleteRiskLevel {
        let lower = name.lowercased()
        if protectedNames.contains(lower) { return .protected }
        if let entry = exactMatches[lower] { return entry.riskLevel }
        for (prefix, entry) in prefixMatches where lower.hasPrefix(prefix) { return entry.riskLevel }
        // 默认按分类推断
        switch category {
        case .securityKeys: return .dangerous
        case .shellConfig:  return .caution
        case .packageCache, .xdgDirs: return .safe
        default: return .caution
        }
    }

    /// 是否为系统保护文件（不可删除）。
    public static func isProtected(_ name: String) -> Bool {
        protectedNames.contains(name.lowercased())
    }

    /// 是否在安全清理白名单中。
    public static func isSafeToClean(name: String, category: DotfileCategory) -> Bool {
        let lower = name.lowercased()
        if protectedNames.contains(lower) { return false }
        if let entry = exactMatches[lower] { return entry.safeToClean }
        for (prefix, entry) in prefixMatches where lower.hasPrefix(prefix) { return entry.safeToClean }
        return false
    }

    /// 获取当前语言的自动备注文案。
    public static func note(for name: String, language: AppLanguage) -> String {
        let lower = name.lowercased()
        if let entry = exactMatches[lower] {
            return entry.notes[language] ?? entry.notes[.en] ?? ""
        }
        for (prefix, entry) in prefixMatches where lower.hasPrefix(prefix) {
            return entry.notes[language] ?? entry.notes[.en] ?? ""
        }
        return ""
    }

    /// 获取分类名称的本地化文案。
    public static func categoryName(for category: DotfileCategory, language: AppLanguage) -> String {
        Strings.text(category.nameKey, language)
    }

    /// 获取删除警告后果描述的本地化文案列表。
    public static func deleteWarnings(for name: String, language: AppLanguage) -> [String] {
        let lower = name.lowercased()
        if let entry = exactMatches[lower], let warnings = entry.warnings {
            return warnings[language] ?? warnings[.en] ?? []
        }
        for (prefix, entry) in prefixMatches where lower.hasPrefix(prefix) {
            if let warnings = entry.warnings {
                return warnings[language] ?? warnings[.en] ?? []
            }
        }
        return []
    }

    // MARK: Internal Data

    struct KnowledgeEntry {
        let category: DotfileCategory
        let riskLevel: DeleteRiskLevel
        let safeToClean: Bool
        let notes: [AppLanguage: String]
        let warnings: [AppLanguage: [String]]?

        init(
            category: DotfileCategory,
            riskLevel: DeleteRiskLevel = .safe,
            safeToClean: Bool = false,
            notes: [AppLanguage: String],
            warnings: [AppLanguage: [String]]? = nil
        ) {
            self.category = category
            self.riskLevel = riskLevel
            self.safeToClean = safeToClean
            self.notes = notes
            self.warnings = warnings
        }
    }

    /// 系统保护文件名单。
    private static let protectedNames: Set<String> = [
        ".trash", ".cfusertextencoding", ".vol"
    ]

    /// 精确文件名匹配表（≥50 种 dotfile）。internal 以便 @testable import 访问。
    static let exactMatches: [String: KnowledgeEntry] = [
        // ── Shell 配置 ──────────────────────────────────────
        ".zshrc": KnowledgeEntry(
            category: .shellConfig, riskLevel: .caution,
            notes: [
                .zhHans: "Zsh shell 配置文件，定义别名、环境变量和插件",
                .zhHant: "Zsh shell 設定檔，定義別名、環境變數和外掛",
                .en: "Zsh shell config — aliases, env vars and plugins"
            ],
            warnings: [
                .zhHans: ["终端打开后将回到默认状态，所有自定义别名、PATH、插件失效", "starship / oh-my-zsh / fzf 等工具的配置将丢失", "建议先备份再删除"],
                .zhHant: ["終端開啟後將回到預設狀態，所有自訂別名、PATH、外掛失效", "starship / oh-my-zsh / fzf 等工具的設定將遺失", "建議先備份再刪除"],
                .en: ["Terminal will revert to defaults; all custom aliases, PATH and plugins will be lost", "starship / oh-my-zsh / fzf configs will be lost", "Back up before deleting"]
            ]
        ),
        ".bash_profile": KnowledgeEntry(
            category: .shellConfig, riskLevel: .caution,
            notes: [
                .zhHans: "Bash 登录 shell 配置文件，设置环境变量和启动程序",
                .zhHant: "Bash 登入 shell 設定檔，設定環境變數和啟動程式",
                .en: "Bash login shell config — env vars and startup programs"
            ],
            warnings: [
                .zhHans: ["Bash 终端环境将回到默认状态", "自定义 PATH 和别名将丢失", "建议先备份再删除"],
                .zhHant: ["Bash 終端環境將回到預設狀態", "自訂 PATH 和別名將遺失", "建議先備份再刪除"],
                .en: ["Bash terminal will revert to defaults", "Custom PATH and aliases will be lost", "Back up before deleting"]
            ]
        ),
        ".bashrc": KnowledgeEntry(
            category: .shellConfig, riskLevel: .caution,
            notes: [
                .zhHans: "Bash 非登录 shell 配置文件，定义别名和函数",
                .zhHant: "Bash 非登入 shell 設定檔，定義別名和函式",
                .en: "Bash non-login shell config — aliases and functions"
            ],
            warnings: [
                .zhHans: ["Bash 交互式 shell 的别名和函数将丢失", "建议先备份再删除"],
                .zhHant: ["Bash 互動式 shell 的別名和函式將遺失", "建議先備份再刪除"],
                .en: ["Bash interactive shell aliases and functions will be lost", "Back up before deleting"]
            ]
        ),
        ".profile": KnowledgeEntry(
            category: .shellConfig, riskLevel: .caution,
            notes: [
                .zhHans: "通用 shell 配置文件，多种 shell 兼容",
                .zhHant: "通用 shell 設定檔，多種 shell 相容",
                .en: "Generic shell profile, compatible with multiple shells"
            ],
            warnings: [
                .zhHans: ["通用的环境变量和启动配置将丢失", "可能影响多个 shell 的行为", "建议先备份再删除"],
                .zhHant: ["通用的環境變數和啟動設定將遺失", "可能影響多個 shell 的行為", "建議先備份再刪除"],
                .en: ["Generic env vars and startup config will be lost", "May affect behavior of multiple shells", "Back up before deleting"]
            ]
        ),
        ".zprofile": KnowledgeEntry(
            category: .shellConfig, riskLevel: .caution,
            notes: [
                .zhHans: "Zsh 登录 shell 配置文件，在 .zshrc 之前加载",
                .zhHant: "Zsh 登入 shell 設定檔，在 .zshrc 之前載入",
                .en: "Zsh login shell config, loaded before .zshrc"
            ],
            warnings: [
                .zhHans: ["Zsh 登录时的环境变量配置将丢失", "建议先备份再删除"],
                .zhHant: ["Zsh 登入時的環境變數設定將遺失", "建議先備份再刪除"],
                .en: ["Zsh login env var config will be lost", "Back up before deleting"]
            ]
        ),
        ".zshenv": KnowledgeEntry(
            category: .shellConfig, riskLevel: .caution,
            notes: [
                .zhHans: "Zsh 全局环境配置，所有 Zsh 会话都会加载",
                .zhHant: "Zsh 全域環境設定，所有 Zsh 工作階段都會載入",
                .en: "Zsh global env config, loaded by every Zsh session"
            ]
        ),
        ".aliases": KnowledgeEntry(
            category: .shellConfig, riskLevel: .safe,
            notes: [
                .zhHans: "自定义命令别名文件",
                .zhHant: "自訂命令別名檔案",
                .en: "Custom command aliases file"
            ]
        ),
        ".bash_history": KnowledgeEntry(
            category: .shellConfig, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Bash 命令历史记录，可安全清理",
                .zhHant: "Bash 命令歷史記錄，可安全清理",
                .en: "Bash command history, safe to clean"
            ]
        ),
        ".zsh_history": KnowledgeEntry(
            category: .shellConfig, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Zsh 命令历史记录，可安全清理",
                .zhHant: "Zsh 命令歷史記錄，可安全清理",
                .en: "Zsh command history, safe to clean"
            ]
        ),
        ".inputrc": KnowledgeEntry(
            category: .shellConfig, riskLevel: .safe,
            notes: [
                .zhHans: "Readline 库配置文件，控制命令行编辑行为",
                .zhHant: "Readline 函式庫設定檔，控制命令列編輯行為",
                .en: "Readline library config for command-line editing"
            ]
        ),

        // ── 开发工具 ────────────────────────────────────────
        ".gitconfig": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Git 全局配置（用户名、邮箱、别名等）",
                .zhHant: "Git 全域設定（使用者名稱、信箱、別名等）",
                .en: "Git global config (username, email, aliases)"
            ],
            warnings: [
                .zhHans: ["Git 用户身份信息将丢失，提交记录中的作者信息不受影响", "需要重新配置 user.name 和 user.email", "建议先备份再删除"],
                .zhHant: ["Git 使用者身份資訊將遺失，提交記錄中的作者資訊不受影響", "需要重新設定 user.name 和 user.email", "建議先備份再刪除"],
                .en: ["Git user identity will be lost; existing commit authors are unaffected", "You will need to reconfigure user.name and user.email", "Back up before deleting"]
            ]
        ),
        ".gitignore_global": KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Git 全局忽略规则文件",
                .zhHant: "Git 全域忽略規則檔案",
                .en: "Git global ignore rules"
            ]
        ),
        ".npmrc": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "npm 配置文件，包含 registry 和认证信息",
                .zhHant: "npm 設定檔，包含 registry 和認證資訊",
                .en: "npm config with registry and auth settings"
            ]
        ),
        ".yarnrc": KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Yarn 包管理器配置文件",
                .zhHant: "Yarn 套件管理器設定檔",
                .en: "Yarn package manager config"
            ]
        ),
        ".pyenv": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Python 多版本管理器及其安装的 Python 版本",
                .zhHant: "Python 多版本管理器及其安裝的版本",
                .en: "Python version manager and installed versions"
            ],
            warnings: [
                .zhHans: ["已安装的所有 Python 版本将被删除", "虚拟环境和 pip 包将丢失", "需重新安装 pyenv 和所需 Python 版本"],
                .zhHant: ["已安裝的所有 Python 版本將被刪除", "虛擬環境和 pip 套件將遺失", "需重新安裝 pyenv 和所需 Python 版本"],
                .en: ["All installed Python versions will be removed", "Virtual environments and pip packages will be lost", "Reinstall pyenv and required Python versions"]
            ]
        ),
        ".rbenv": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Ruby 多版本管理器及其安装的 Ruby 版本",
                .zhHant: "Ruby 多版本管理器及其安裝的版本",
                .en: "Ruby version manager and installed versions"
            ]
        ),
        ".nvm": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Node.js 版本管理器及其安装的 Node 版本",
                .zhHant: "Node.js 版本管理器及其安裝的版本",
                .en: "Node.js version manager and installed versions"
            ]
        ),
        ".cargo": KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Rust Cargo 包管理器数据和已安装的 crate",
                .zhHant: "Rust Cargo 套件管理器資料和已安裝的 crate",
                .en: "Rust Cargo package data and installed crates"
            ]
        ),
        ".rustup": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Rust 工具链管理器，包含编译器和标准库",
                .zhHant: "Rust 工具鏈管理器，包含編譯器和標準函式庫",
                .en: "Rust toolchain manager with compiler and stdlib"
            ]
        ),
        ".go": KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Go 语言 GOPATH，存放第三方包和编译产物",
                .zhHant: "Go 語言 GOPATH，存放第三方套件和編譯產物",
                .en: "Go GOPATH for third-party packages and build artifacts"
            ]
        ),
        ".gradle": KnowledgeEntry(
            category: .devTools, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Gradle 构建工具缓存和依赖，可安全清理",
                .zhHant: "Gradle 建構工具快取和依賴，可安全清理",
                .en: "Gradle build cache and dependencies, safe to clean"
            ]
        ),
        ".m2": KnowledgeEntry(
            category: .devTools, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Maven 本地仓库缓存，可安全清理",
                .zhHant: "Maven 本機儲存庫快取，可安全清理",
                .en: "Maven local repository cache, safe to clean"
            ]
        ),
        ".cocoapods": KnowledgeEntry(
            category: .devTools, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "CocoaPods 缓存和 Specs 仓库，可安全清理",
                .zhHant: "CocoaPods 快取和 Specs 儲存庫，可安全清理",
                .en: "CocoaPods cache and specs repo, safe to clean"
            ]
        ),
        ".conda": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Conda 包管理器和环境数据",
                .zhHant: "Conda 套件管理器和環境資料",
                .en: "Conda package manager and environment data"
            ]
        ),
        ".composer": KnowledgeEntry(
            category: .devTools, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "PHP Composer 缓存，可安全清理",
                .zhHant: "PHP Composer 快取，可安全清理",
                .en: "PHP Composer cache, safe to clean"
            ]
        ),
        ".dart": KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Dart SDK 和 pub 缓存",
                .zhHant: "Dart SDK 和 pub 快取",
                .en: "Dart SDK and pub cache"
            ]
        ),
        ".flutter": KnowledgeEntry(
            category: .devTools, riskLevel: .caution,
            notes: [
                .zhHans: "Flutter SDK 及引擎缓存",
                .zhHant: "Flutter SDK 及引擎快取",
                .en: "Flutter SDK and engine cache"
            ]
        ),

        // ── IDE / 编辑器 ────────────────────────────────────
        ".vscode": KnowledgeEntry(
            category: .ideEditor, riskLevel: .safe,
            notes: [
                .zhHans: "VS Code 扩展和用户配置",
                .zhHant: "VS Code 擴充功能和使用者設定",
                .en: "VS Code extensions and user settings"
            ]
        ),
        ".idea": KnowledgeEntry(
            category: .ideEditor, riskLevel: .safe,
            notes: [
                .zhHans: "JetBrains IDE 项目配置和索引",
                .zhHant: "JetBrains IDE 專案設定和索引",
                .en: "JetBrains IDE project config and indexes"
            ]
        ),
        ".vim": KnowledgeEntry(
            category: .ideEditor, riskLevel: .caution,
            notes: [
                .zhHans: "Vim 编辑器的插件和运行时文件",
                .zhHant: "Vim 編輯器的外掛和執行時檔案",
                .en: "Vim editor plugins and runtime files"
            ]
        ),
        ".vimrc": KnowledgeEntry(
            category: .ideEditor, riskLevel: .caution,
            notes: [
                .zhHans: "Vim 编辑器配置文件",
                .zhHant: "Vim 編輯器設定檔",
                .en: "Vim editor configuration file"
            ]
        ),
        ".emacs.d": KnowledgeEntry(
            category: .ideEditor, riskLevel: .caution,
            notes: [
                .zhHans: "Emacs 编辑器配置和包数据",
                .zhHant: "Emacs 編輯器設定和套件資料",
                .en: "Emacs editor config and package data"
            ]
        ),
        ".atom": KnowledgeEntry(
            category: .ideEditor, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Atom 编辑器数据（已停止维护），可安全清理",
                .zhHant: "Atom 編輯器資料（已停止維護），可安全清理",
                .en: "Atom editor data (discontinued), safe to clean"
            ]
        ),
        ".nvim": KnowledgeEntry(
            category: .ideEditor, riskLevel: .caution,
            notes: [
                .zhHans: "Neovim 编辑器配置、插件和数据",
                .zhHant: "Neovim 編輯器設定、外掛和資料",
                .en: "Neovim editor config, plugins and data"
            ]
        ),
        ".sublime-text-3": KnowledgeEntry(
            category: .ideEditor, riskLevel: .safe,
            notes: [
                .zhHans: "Sublime Text 3 编辑器的包和设置",
                .zhHant: "Sublime Text 3 編輯器的套件和設定",
                .en: "Sublime Text 3 packages and settings"
            ]
        ),
        ".sublime-text-4": KnowledgeEntry(
            category: .ideEditor, riskLevel: .safe,
            notes: [
                .zhHans: "Sublime Text 4 编辑器的包和设置",
                .zhHant: "Sublime Text 4 編輯器的套件和設定",
                .en: "Sublime Text 4 packages and settings"
            ]
        ),

        // ── 包管理缓存 ──────────────────────────────────────
        ".npm": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Node.js 包管理器缓存，可安全清理",
                .zhHant: "Node.js 套件管理器快取，可安全清理",
                .en: "Node.js package manager cache, safe to clean"
            ]
        ),
        ".yarn": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Yarn 包管理器全局缓存，可安全清理",
                .zhHant: "Yarn 套件管理器全域快取，可安全清理",
                .en: "Yarn global cache, safe to clean"
            ]
        ),
        ".pnpm-store": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "pnpm 全局存储，可安全清理",
                .zhHant: "pnpm 全域儲存，可安全清理",
                .en: "pnpm global store, safe to clean"
            ]
        ),
        ".gem": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Ruby Gems 缓存，可安全清理",
                .zhHant: "Ruby Gems 快取，可安全清理",
                .en: "Ruby Gems cache, safe to clean"
            ]
        ),
        ".bundle": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Bundler gem 包数据，可安全清理",
                .zhHant: "Bundler gem 套件資料，可安全清理",
                .en: "Bundler gem data, safe to clean"
            ]
        ),
        ".pub-cache": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Dart/Flutter pub 包缓存，可安全清理",
                .zhHant: "Dart/Flutter pub 套件快取，可安全清理",
                .en: "Dart/Flutter pub package cache, safe to clean"
            ]
        ),
        ".nuget": KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "NuGet (.NET) 包缓存，可安全清理",
                .zhHant: "NuGet (.NET) 套件快取，可安全清理",
                .en: "NuGet (.NET) package cache, safe to clean"
            ]
        ),

        // ── 容器 / 虚拟化 ───────────────────────────────────
        ".docker": KnowledgeEntry(
            category: .containerVM, riskLevel: .caution,
            notes: [
                .zhHans: "Docker 容器镜像与配置数据",
                .zhHant: "Docker 容器映像與設定資料",
                .en: "Docker container images and config data"
            ],
            warnings: [
                .zhHans: ["所有 Docker 镜像、容器和卷数据将被删除", "正在运行的容器将停止", "需重新拉取镜像"],
                .zhHant: ["所有 Docker 映像、容器和卷資料將被刪除", "正在執行的容器將停止", "需重新拉取映像"],
                .en: ["All Docker images, containers and volumes will be removed", "Running containers will stop", "Images must be pulled again"]
            ]
        ),
        ".orbstack": KnowledgeEntry(
            category: .containerVM, riskLevel: .caution,
            notes: [
                .zhHans: "OrbStack Linux 虚拟机和容器数据",
                .zhHant: "OrbStack Linux 虛擬機器和容器資料",
                .en: "OrbStack Linux VM and container data"
            ]
        ),
        ".lima": KnowledgeEntry(
            category: .containerVM, riskLevel: .caution,
            notes: [
                .zhHans: "Lima Linux 虚拟机实例和数据",
                .zhHant: "Lima Linux 虛擬機器執行個體和資料",
                .en: "Lima Linux VM instances and data"
            ]
        ),
        ".colima": KnowledgeEntry(
            category: .containerVM, riskLevel: .safe,
            notes: [
                .zhHans: "Colima 容器运行时配置",
                .zhHant: "Colima 容器執行時設定",
                .en: "Colima container runtime config"
            ]
        ),
        ".multipass": KnowledgeEntry(
            category: .containerVM, riskLevel: .caution,
            notes: [
                .zhHans: "Multipass Ubuntu 虚拟机实例",
                .zhHant: "Multipass Ubuntu 虛擬機器執行個體",
                .en: "Multipass Ubuntu VM instances"
            ]
        ),

        // ── 安全 / 密钥 ────────────────────────────────────
        ".ssh": KnowledgeEntry(
            category: .securityKeys, riskLevel: .dangerous,
            notes: [
                .zhHans: "SSH 密钥与配置目录，包含私钥，请勿删除",
                .zhHant: "SSH 金鑰與設定目錄，包含私鑰，請勿刪除",
                .en: "SSH keys and config — contains private keys, do not delete"
            ],
            warnings: [
                .zhHans: ["所有通过 SSH 连接的远程服务器将无法访问", "Git push/pull 全部失败", "私钥无法恢复"],
                .zhHant: ["所有透過 SSH 連線的遠端伺服器將無法存取", "Git push/pull 全部失敗", "私鑰無法復原"],
                .en: ["All SSH-connected remote servers will become inaccessible", "Git push/pull will all fail", "Private keys cannot be recovered"]
            ]
        ),
        ".gnupg": KnowledgeEntry(
            category: .securityKeys, riskLevel: .dangerous,
            notes: [
                .zhHans: "GPG 密钥环和加密配置，包含私钥",
                .zhHant: "GPG 金鑰環和加密設定，包含私鑰",
                .en: "GPG keyring and encryption config — contains private keys"
            ],
            warnings: [
                .zhHans: ["无法解密之前加密的文件", "GPG 签名验证失效", "私钥永久丢失"],
                .zhHant: ["無法解密之前加密的檔案", "GPG 簽章驗證失效", "私鑰永久遺失"],
                .en: ["Previously encrypted files cannot be decrypted", "GPG signature verification will fail", "Private keys are permanently lost"]
            ]
        ),
        ".aws": KnowledgeEntry(
            category: .securityKeys, riskLevel: .dangerous,
            notes: [
                .zhHans: "AWS CLI 凭证和配置文件",
                .zhHant: "AWS CLI 憑證和設定檔",
                .en: "AWS CLI credentials and config"
            ],
            warnings: [
                .zhHans: ["AWS CLI 无法执行任何操作", "依赖凭证的脚本全部失败", "需重新配置 AWS 凭证"],
                .zhHant: ["AWS CLI 無法執行任何操作", "依賴憑證的腳本全部失敗", "需重新設定 AWS 憑證"],
                .en: ["AWS CLI cannot perform any operations", "Scripts relying on credentials will all fail", "AWS credentials must be reconfigured"]
            ]
        ),
        ".kube": KnowledgeEntry(
            category: .securityKeys, riskLevel: .dangerous,
            notes: [
                .zhHans: "Kubernetes kubectl 配置和集群凭证",
                .zhHant: "Kubernetes kubectl 設定和叢集憑證",
                .en: "Kubernetes kubectl config and cluster credentials"
            ],
            warnings: [
                .zhHans: ["kubectl 无法连接任何集群", "需重新配置 kubeconfig", "部署和运维操作中断"],
                .zhHant: ["kubectl 無法連線任何叢集", "需重新設定 kubeconfig", "部署和運維操作中斷"],
                .en: ["kubectl cannot connect to any cluster", "kubeconfig must be reconfigured", "Deployment and ops will be disrupted"]
            ]
        ),
        ".pgpass": KnowledgeEntry(
            category: .securityKeys, riskLevel: .dangerous,
            notes: [
                .zhHans: "PostgreSQL 密码文件，包含数据库密码",
                .zhHant: "PostgreSQL 密碼檔案，包含資料庫密碼",
                .en: "PostgreSQL password file with database passwords"
            ]
        ),

        // ── 云服务 / 同步 ───────────────────────────────────
        ".dropbox": KnowledgeEntry(
            category: .cloudSync, riskLevel: .caution,
            notes: [
                .zhHans: "Dropbox 同步客户端数据和缓存",
                .zhHant: "Dropbox 同步用戶端資料和快取",
                .en: "Dropbox sync client data and cache"
            ]
        ),
        ".icloud": KnowledgeEntry(
            category: .cloudSync, riskLevel: .caution,
            notes: [
                .zhHans: "iCloud Drive 本地缓存数据",
                .zhHant: "iCloud Drive 本機快取資料",
                .en: "iCloud Drive local cache"
            ]
        ),
        ".syncthing": KnowledgeEntry(
            category: .cloudSync, riskLevel: .caution,
            notes: [
                .zhHans: "Syncthing 文件同步配置和索引",
                .zhHant: "Syncthing 檔案同步設定和索引",
                .en: "Syncthing file sync config and index"
            ]
        ),
        ".rclone": KnowledgeEntry(
            category: .cloudSync, riskLevel: .caution,
            notes: [
                .zhHans: "rclone 云存储配置和缓存",
                .zhHant: "rclone 雲端儲存設定和快取",
                .en: "rclone cloud storage config and cache"
            ]
        ),

        // ── XDG 标准目录 ────────────────────────────────────
        ".config": KnowledgeEntry(
            category: .xdgDirs, riskLevel: .caution,
            notes: [
                .zhHans: "XDG 应用配置目录，存放各应用的配置文件",
                .zhHant: "XDG 應用程式設定目錄，存放各應用的設定檔",
                .en: "XDG app config directory for various application settings"
            ],
            warnings: [
                .zhHans: ["大量应用的配置将丢失", "部分应用可能需要重新配置", "建议仅清理已知安全的子目录"],
                .zhHant: ["大量應用的設定將遺失", "部分應用可能需要重新設定", "建議僅清理已知安全的子目錄"],
                .en: ["Many app configurations will be lost", "Some apps may need reconfiguration", "Only clean known-safe subdirectories"]
            ]
        ),
        ".local": KnowledgeEntry(
            category: .xdgDirs, riskLevel: .caution,
            notes: [
                .zhHans: "XDG 本地数据目录，包含应用数据和已安装的工具",
                .zhHant: "XDG 本機資料目錄，包含應用資料和已安裝的工具",
                .en: "XDG local data directory with app data and installed tools"
            ]
        ),
        ".cache": KnowledgeEntry(
            category: .xdgDirs, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "XDG 应用缓存目录，通常可安全清理",
                .zhHant: "XDG 應用程式快取目錄，通常可安全清理",
                .en: "XDG application cache directory, usually safe to clean"
            ]
        ),
        ".share": KnowledgeEntry(
            category: .xdgDirs, riskLevel: .caution,
            notes: [
                .zhHans: "XDG 共享数据目录，存放应用共享资源",
                .zhHant: "XDG 共用資料目錄，存放應用共用資源",
                .en: "XDG shared data directory for app resources"
            ]
        ),
        ".state": KnowledgeEntry(
            category: .xdgDirs, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "XDG 状态目录，存放应用运行时状态",
                .zhHant: "XDG 狀態目錄，存放應用執行時狀態",
                .en: "XDG state directory for app runtime state"
            ]
        ),

        // ── 其他 ────────────────────────────────────────────
        ".ds_store": KnowledgeEntry(
            category: .other, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Finder 目录元数据，可安全删除",
                .zhHant: "Finder 目錄中繼資料，可安全刪除",
                .en: "Finder directory metadata, safe to delete"
            ]
        ),
        ".trash": KnowledgeEntry(
            category: .other, riskLevel: .protected,
            notes: [
                .zhHans: "废纸篓（系统目录）",
                .zhHant: "垃圾桶（系統目錄）",
                .en: "Trash (system directory)"
            ]
        ),
        ".cfusertextencoding": KnowledgeEntry(
            category: .other, riskLevel: .protected,
            notes: [
                .zhHans: "macOS 系统文本编码设置，删除可能导致编码异常",
                .zhHant: "macOS 系統文字編碼設定，刪除可能導致編碼異常",
                .en: "macOS text encoding settings; deletion may cause encoding issues"
            ]
        ),
        ".vol": KnowledgeEntry(
            category: .other, riskLevel: .protected,
            notes: [
                .zhHans: "虚拟挂载点，系统管理",
                .zhHant: "虛擬掛載點，系統管理",
                .en: "Virtual mount point, managed by system"
            ]
        ),
        ".cups": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "CUPS 打印系统用户配置",
                .zhHant: "CUPS 列印系統使用者設定",
                .en: "CUPS printing system user config"
            ]
        ),
        ".fontconfig": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "字体配置缓存",
                .zhHant: "字型設定快取",
                .en: "Font configuration cache"
            ]
        ),
        ".sqlite_history": KnowledgeEntry(
            category: .other, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "SQLite 命令行历史记录，可安全清理",
                .zhHant: "SQLite 命令列歷史記錄，可安全清理",
                .en: "SQLite CLI history, safe to clean"
            ]
        ),
        ".python_history": KnowledgeEntry(
            category: .other, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Python REPL 历史记录，可安全清理",
                .zhHant: "Python REPL 歷史記錄，可安全清理",
                .en: "Python REPL history, safe to clean"
            ]
        ),
        ".node_repl_history": KnowledgeEntry(
            category: .other, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Node.js REPL 历史记录，可安全清理",
                .zhHant: "Node.js REPL 歷史記錄，可安全清理",
                .en: "Node.js REPL history, safe to clean"
            ]
        ),
        ".lesshst": KnowledgeEntry(
            category: .other, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "less 命令历史记录，可安全清理",
                .zhHant: "less 命令歷史記錄，可安全清理",
                .en: "less command history, safe to clean"
            ]
        ),
        ".wget-hsts": KnowledgeEntry(
            category: .other, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "wget HSTS 缓存，可安全清理",
                .zhHant: "wget HSTS 快取，可安全清理",
                .en: "wget HSTS cache, safe to clean"
            ]
        ),
        ".curlrc": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "curl 命令行工具配置文件",
                .zhHant: "curl 命令列工具設定檔",
                .en: "curl command-line tool config"
            ]
        ),
        ".tmux.conf": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "tmux 终端复用器配置文件",
                .zhHant: "tmux 終端複用器設定檔",
                .en: "tmux terminal multiplexer config"
            ]
        ),
        ".screenrc": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "GNU Screen 配置文件",
                .zhHant: "GNU Screen 設定檔",
                .en: "GNU Screen config"
            ]
        ),
        ".hushlogin": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "抑制登录时的系统消息显示",
                .zhHant: "抑制登入時的系統訊息顯示",
                .en: "Suppresses login system messages"
            ]
        ),
        ".macos": KnowledgeEntry(
            category: .other, riskLevel: .safe,
            notes: [
                .zhHans: "macOS 系统偏好设置脚本",
                .zhHant: "macOS 系統偏好設定腳本",
                .en: "macOS system preferences script"
            ]
        ),
    ]

    /// 前缀匹配规则表。
    private static let prefixMatches: [(prefix: String, entry: KnowledgeEntry)] = [
        (".sublime-text-", KnowledgeEntry(
            category: .ideEditor, riskLevel: .safe,
            notes: [
                .zhHans: "Sublime Text 编辑器数据包",
                .zhHant: "Sublime Text 編輯器資料套件",
                .en: "Sublime Text editor data"
            ]
        )),
        (".cache/", KnowledgeEntry(
            category: .packageCache, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "应用缓存子目录，通常可安全清理",
                .zhHant: "應用快取子目錄，通常可安全清理",
                .en: "App cache subdirectory, usually safe to clean"
            ]
        )),
        (".kube/", KnowledgeEntry(
            category: .securityKeys, riskLevel: .dangerous,
            notes: [
                .zhHans: "Kubernetes 相关配置文件",
                .zhHant: "Kubernetes 相關設定檔",
                .en: "Kubernetes related config"
            ]
        )),
        (".terraform", KnowledgeEntry(
            category: .devTools, riskLevel: .safe, safeToClean: true,
            notes: [
                .zhHans: "Terraform 插件缓存，可安全清理",
                .zhHant: "Terraform 外掛快取，可安全清理",
                .en: "Terraform plugin cache, safe to clean"
            ]
        )),
        (".ansible", KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Ansible 自动化配置和缓存",
                .zhHant: "Ansible 自動化設定和快取",
                .en: "Ansible automation config and cache"
            ]
        )),
        (".heroku", KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Heroku CLI 配置和缓存",
                .zhHant: "Heroku CLI 設定和快取",
                .en: "Heroku CLI config and cache"
            ]
        )),
        (".vercel", KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Vercel CLI 配置和缓存",
                .zhHant: "Vercel CLI 設定和快取",
                .en: "Vercel CLI config and cache"
            ]
        )),
        (".netlify", KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "Netlify CLI 配置和缓存",
                .zhHant: "Netlify CLI 設定和快取",
                .en: "Netlify CLI config and cache"
            ]
        )),
        (".oh-my-zsh", KnowledgeEntry(
            category: .shellConfig, riskLevel: .safe,
            notes: [
                .zhHans: "Oh My Zsh 框架数据和主题",
                .zhHant: "Oh My Zsh 框架資料和主題",
                .en: "Oh My Zsh framework data and themes"
            ]
        )),
        (".starship", KnowledgeEntry(
            category: .shellConfig, riskLevel: .safe,
            notes: [
                .zhHans: "Starship 跨 shell 提示符配置",
                .zhHant: "Starship 跨 shell 提示字元設定",
                .en: "Starship cross-shell prompt config"
            ]
        )),
        (".fzf", KnowledgeEntry(
            category: .devTools, riskLevel: .safe,
            notes: [
                .zhHans: "fzf 模糊查找器历史和配置",
                .zhHant: "fzf 模糊搜尋器歷史和設定",
                .en: "fzf fuzzy finder history and config"
            ]
        )),
    ]
}
