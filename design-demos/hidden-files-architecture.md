# Home 目录隐藏文件管理 · 技术架构与功能开发文档

> **版本**: v1.0  
> **日期**: 2026-12-05  
> **所属项目**: OrbitMonitor (v5xs)  
> **作者**: 高级架构师-CTO  
> **上游输入**: [hidden-files-prd.md](./hidden-files-prd.md) · [hidden-files.html](./hidden-files.html)

---

## 1. 架构总览

### 1.1 设计原则

1. **遵循现有架构模式**：新增模块与 `UninstallerPanel` / `StartupItemsPanel` 保持一致的 SwiftUI + AppKit 混合架构，Model 用 `@ObservableObject`，View 用 SwiftUI，窗口管理走 `AppDelegate`。
2. **关注点分离**：扫描引擎、知识库、UI 视图三者独立，可单独测试。
3. **增量渲染**：目录大小异步计算，通过 `@Published` 逐行更新，避免 UI 阻塞。
4. **安全优先**：删除一律走废纸篓，分级警告在 ViewModel 层决策，View 只负责展示。
5. **本地化一致性**：复用现有 `Strings` / `Localization` / `AppLanguage` 体系，不引入 `.strings` 文件。

### 1.2 模块依赖图

```
┌─────────────────────────────────────────────────────┐
│                  AppDelegate                         │
│  (托盘菜单新增「隐藏文件管理...」入口)                   │
│  openUninstaller(tab: .hiddenFiles)                  │
└──────────────────┬──────────────────────────────────┘
                   │
┌──────────────────▼──────────────────────────────────┐
│              UninstallerPanel                        │
│  UninstallerTab.hiddenFiles ← 新增枚举值              │
│  ZStack 中新增 HiddenFilesPanel                      │
│  syncWindowTitle() 新增 case                         │
└──────────────────┬──────────────────────────────────┘
                   │
┌──────────────────▼──────────────────────────────────┐
│             HiddenFilesPanel (View)                  │
│  Hero区 · 列表 · Footer · 弹窗 · Toast               │
│  @StateObject model = HiddenFilesModel               │
└──────┬──────────────────┬───────────────────┬───────┘
       │                  │                   │
┌──────▼──────┐  ┌────────▼────────┐  ┌──────▼──────┐
│HiddenFiles  │  │DotfileKnowledge │  │ DotfileNotes│
│Scanner      │  │Base             │  │ Store       │
│(后台扫描+    │  │(分类+备注+风险   │  │(手动备注     │
│ 大小计算)    │  │ 等级+安全白名单) │  │ JSON持久化) │
└─────────────┘  └─────────────────┘  └─────────────┘
```

### 1.3 新增/修改文件清单

| 文件 | 操作 | 所属 Target | 职责 |
|------|------|------------|------|
| `HiddenFilesPanel.swift` | **新增** | OrbitMonitor | 主视图：Hero、列表、Footer、弹窗、Toast、引导条、悬停预览 |
| `HiddenFilesModel.swift` | **新增** | OrbitMonitor | ViewModel：扫描调度、过滤排序、删除/撤销、批量清理、状态持久化 |
| `HiddenFilesScanner.swift` | **新增** | OrbitMonitor | 扫描引擎：文件系统遍历、目录大小递归计算、权限处理、缓存读写 |
| `DotfileKnowledgeBase.swift` | **新增** | MonitorCore | 静态知识库：9大分类匹配、三语自动备注、风险等级映射、安全清理白名单、系统保护名单 |
| `DotfileNotesStore.swift` | **新增** | OrbitMonitor | 手动备注 CRUD + JSON 持久化到 `~/Library/Application Support/local.v5xs.app/dotfile-notes.json` |
| `UninstallerPanel.swift` | **修改** | OrbitMonitor | `UninstallerTab` 新增 `.hiddenFiles`；ZStack 新增面板；`syncWindowTitle()` 新增分支 |
| `AppDelegate.swift` | **修改** | OrbitMonitor | 托盘菜单新增「隐藏文件管理...」；`openUninstaller()` 支持指定初始 Tab |
| `Strings.swift` | **修改** | MonitorCore | 新增 ~30 个本地化 key（三套语言） |

---

## 2. 数据模型

### 2.1 HiddenFileItem

```swift
/// 表示一个隐藏文件或目录。Sendable 以便从后台扫描线程安全传递到主线程。
struct HiddenFileItem: Identifiable, Sendable {
    let id: String              // 完整路径字符串，作为唯一标识
    let name: String            // 文件名（含 . 前缀），如 ".zshrc"
    let path: URL               // 完整 file:// URL
    let isDirectory: Bool
    var size: Int64             // 字节；目录为递归累加值
    let modifiedDate: Date?
    let category: DotfileCategory
    let riskLevel: DeleteRiskLevel
    let autoNoteKey: String     // 用于从 DotfileKnowledgeBase 取当前语言文案的 key
    var userNote: String?       // 手动备注，nil 表示未设置
    let isProtected: Bool       // 系统保护文件，禁止删除
    let hasPermission: Bool     // false 表示无读取权限
    let isSafeToClean: Bool     // 是否在安全清理白名单中
    var sizeLoading: Bool       // 目录大小是否仍在异步计算中
    var children: [HiddenFileItem]?  // 展开时懒加载的一级子目录
}
```

### 2.2 DotfileCategory

```swift
enum DotfileCategory: String, CaseIterable, Sendable, Codable {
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
    var icon: String { ... }
    /// 图标颜色映射到 ThemePalette 的具体色值
    func color(in palette: ThemePalette) -> Color { ... }
    /// 本地化分类名称 key → Strings
    var nameKey: Strings.Key { ... }
}
```

### 2.3 DeleteRiskLevel

```swift
enum DeleteRiskLevel: String, Sendable, Codable {
    case safe         // 🟢 安全
    case caution      // 🟡 谨慎
    case dangerous    // 🔴 高危
    case protected    // 🚫 禁止

    /// 弹窗样式配置
    var modalStyle: DeleteModalStyle { ... }
}

struct DeleteModalStyle {
    let titleKey: Strings.Key
    let icon: String
    let borderColor: Color      // .clear for safe/caution; .danger for dangerous
    let confirmButtonTitleKey: Strings.Key
    let confirmButtonColor: Color
    let warningMessageKeys: [Strings.Key]  // 后果描述列表
    let footerHintKey: Strings.Key
}
```

### 2.4 排序与过滤

```swift
enum HiddenFilesSort: String, CaseIterable, Codable {
    case size       // 占用体积（默认降序）
    case name       // 名称字母序
    case date       // 最近修改
    case category   // 按类别分组，组内按大小降序
}

enum HiddenFilesFilter: String, CaseIterable, Codable {
    case all        // 全部
    case config     // 配置文件 = shellConfig + devTools + ideEditor
    case cache      // 缓存数据 = packageCache + containerVM + xdgDirs
    case critical   // ⚠️ 关键 = riskLevel == .dangerous || .caution
}
```

---

## 3. 核心模块详细设计

### 3.1 DotfileKnowledgeBase（MonitorCore）

**职责**：纯函数式静态知识库，无副作用，可独立单元测试。

```swift
enum DotfileKnowledgeBase {
    /// 分类匹配：精确文件名 > 前缀匹配 > 路径模式 > .other
    static func categorize(name: String, path: URL) -> DotfileCategory

    /// 风险等级判定
    static func riskLevel(for name: String, category: DotfileCategory) -> DeleteRiskLevel

    /// 是否为系统保护文件（不可删除）
    static func isProtected(_ name: String) -> Bool

    /// 是否在安全清理白名单中
    static func isSafeToClean(name: String, category: DotfileCategory) -> Bool

    /// 获取当前语言的自动备注文案
    static func note(for name: String, language: AppLanguage) -> String

    /// 获取分类名称的本地化文案
    static func categoryName(for category: DotfileCategory, language: AppLanguage) -> String

    /// 获取删除警告后果描述的本地化文案列表
    static func deleteWarnings(for name: String, language: AppLanguage) -> [String]
}
```

**内部数据结构**：

```swift
// 每个知识条目包含三语文案
private struct KnowledgeEntry {
    let category: DotfileCategory
    let riskLevel: DeleteRiskLevel
    let safeToClean: Bool
    let notes: [AppLanguage: String]        // 三语自动备注
    let warnings: [AppLanguage: [String]]?  // 三语删除警告（仅 caution/dangerous 有）
}

// 匹配规则表
private static let exactMatches: [String: KnowledgeEntry] = [
    ".zshrc": KnowledgeEntry(category: .shellConfig, riskLevel: .caution, ...),
    ".ssh":   KnowledgeEntry(category: .securityKeys, riskLevel: .dangerous, ...),
    ".DS_Store": KnowledgeEntry(category: .other, riskLevel: .safe, safeToClean: true, ...),
    // ... 至少覆盖 50 种常见 dotfile
]

private static let prefixMatches: [(prefix: String, entry: KnowledgeEntry)] = [...]
private static let protectedNames: Set<String> = [".Trash", ".CFUserTextEncoding", ".vol"]
```

**扩展性**：新增 dotfile 只需在 `exactMatches` 或 `prefixMatches` 中添加条目，同时提供三语文案。缺少某种语言时 fallback 到英文。

### 3.2 HiddenFilesScanner（OrbitMonitor）

**职责**：后台文件系统扫描，与 UI 完全解耦。

```swift
actor HiddenFilesScanner {
    /// 扫描 ~/ 下以 . 开头的文件和目录
    /// - Parameters:
    ///   - depth: 扫描深度 1-3
    ///   - progress: 每完成一个目录的大小计算后回调（用于增量更新 UI）
    /// - Returns: 完整的 HiddenFileItem 数组
    func scan(
        depth: Int,
        progress: @Sendable @escaping (HiddenFileItem) -> Void
    ) async -> ScanResult

    struct ScanResult: Sendable {
        let items: [HiddenFileItem]
        let totalSize: Int64           // 所有隐藏文件总大小
        let homeDirectorySize: Int64   // ~/ 总占用（用于磁盘占比）
        let previousTotalSize: Int64?  // 上次缓存的总大小（用于变化对比）
        let scannedAt: Date
    }
}
```

**扫描流程**：

```
1. 读取缓存 JSON（TTL = AppListCacheSetting.seconds）
   ├─ 命中且未过期 → 直接返回缓存结果
   └─ 未命中或已过期 ↓

2. FileManager.contentsOfDirectory(at: ~/) 
   过滤 isHidden == true && name != "." && name != ".." && name != ".vol"

3. 对每个条目：
   a. DotfileKnowledgeBase.categorize() → 分类
   b. DotfileKnowledgeBase.riskLevel() → 风险等级
   c. DotfileKnowledgeBase.isProtected() → 系统保护标记
   d. DotfileKnowledgeBase.isSafeToClean() → 安全清理标记
   e. DotfileNotesStore.loadNote(for:) → 手动备注
   f. 文件 → 直接取 fileSize
      目录 → sizeLoading=true 先返回，放入大小计算队列

4. 大小计算队列（concurrent TaskGroup，限制并发数 = 4）：
   对每个目录递归统计（上限 depth 层），每完成一个调用 progress 回调
   
5. 获取 ~/ 总占用（URLResourceKey.volumeTotalCapacityKey 或递归）

6. 写入缓存 JSON → 返回 ScanResult
```

**缓存文件格式**：

```json
{
  "schemaVersion": 1,
  "savedAt": "2026-12-05T14:30:00Z",
  "totalSize": 12240000000,
  "homeDirectorySize": 91200000000,
  "items": [ ... ]  // HiddenFileItem 数组（Codable）
}
```

存储位置：`~/Library/Application Support/local.v5xs.app/hidden-files-cache.json`

**性能目标**：SSD 环境下 depth=1 扫描 < 1s，depth=3 < 3s。

### 3.3 DotfileNotesStore（OrbitMonitor）

**职责**：手动备注的 CRUD 和 JSON 持久化。

```swift
@MainActor
final class DotfileNotesStore {
    static let shared = DotfileNotesStore()

    /// 读取指定路径的备注
    func note(for path: String) -> String?

    /// 保存备注（空字符串视为删除）
    func setNote(_ note: String, for path: String)

    /// 批量加载所有备注（扫描时一次性读取）
    func loadAll() -> [String: String]
}
```

存储位置：`~/Library/Application Support/local.v5xs.app/dotfile-notes.json`  
格式：`{ "/Users/me/.npm": "node 缓存", ... }`

### 3.4 HiddenFilesModel（OrbitMonitor）

**职责**：ViewModel，协调 Scanner、KnowledgeBase、NotesStore，驱动 UI。

```swift
@MainActor
final class HiddenFilesModel: ObservableObject {
    // ── Published State ──
    @Published var items: [HiddenFileItem] = []
    @Published var isScanning: Bool = false
    @Published var totalSize: Int64 = 0
    @Published var homeDirectorySize: Int64 = 0
    @Published var previousTotalSize: Int64? = nil
    @Published var scannedAt: Date? = nil
    @Published var searchText: String = ""
    @Published var sortOrder: HiddenFilesSort = .size
    @Published var filter: HiddenFilesFilter = .all
    @Published var expandedDirectories: Set<String> = []
    @Published var guideDismissed: Bool = false
    @Published var toastMessage: ToastState? = nil

    // ── Computed ──
    var filteredItems: [HiddenFileItem] { ... }  // 搜索 + 过滤 + 排序
    var itemCount: Int { filteredItems.count }
    var criticalCount: Int { ... }
    var diskPercentage: Double { ... }
    var sizeDelta: Int64? { ... }  // 较上次变化量

    // ── Actions ──
    func refresh()
    func delete(item: HiddenFileItem)
    func undoDelete()
    func batchCleanSafeCaches()
    func toggleExpand(directory: HiddenFileItem)
    func updateNote(for item: HiddenFileItem, note: String)
    func revealInFinder(item: HiddenFileItem)
    func openInTerminal(item: HiddenFileItem)
    func openWithDefaultEditor(item: HiddenFileItem)
    func copyPath(item: HiddenFileItem, absolute: Bool)

    // ── Persistence ──
    private func loadPersistedState()   // UserDefaults 读取排序/过滤/引导状态
    private func savePersistedState()   // UserDefaults 写入
}
```

**删除与撤销机制**：

```swift
// 删除流程
func delete(item: HiddenFileItem) {
    // 1. NSWorkspace.shared.recycle([item.path])
    // 2. 从 items 中移除
    // 3. 记录 lastDeletedItem + 删除时间
    // 4. 显示 Toast("已移到废纸篓", undoAction: undoDelete)
    // 5. 启动 5s Task，到期后清除 lastDeletedItem
}

// 撤销流程
func undoDelete() {
    // 1. 从废纸篓找回文件（NSWorkspace 废纸篓 URL 匹配文件名）
    // 2. 重新加入 items
    // 3. 清除 Toast
    // 4. Hero/Footer 数字自动刷新（因为 items 变了）
}
```

**批量清理流程**：

```swift
func batchCleanSafeCaches() {
    // 1. 筛选：isSafeToClean && !isProtected && riskLevel == .safe
    // 2. 弹出预览确认弹窗（列出文件 + 预计释放空间）
    // 3. 用户确认后批量 recycle
    // 4. Toast 显示清理结果 + 撤销按钮（一次性恢复所有）
}
```

### 3.5 HiddenFilesPanel（View）

**结构拆分**（单文件内用 extension 分区，保持与 UninstallerPanel 一致的风格）：

```swift
struct HiddenFilesPanel: View {
    @StateObject private var model = HiddenFilesModel()
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc

    var body: some View {
        VStack(spacing: 0) {
            heroSection
            infoBar          // 统计 + 过滤胶囊
            sortBar          // 排序按钮组
            if !model.guideDismissed { guideBanner }
            contentView      // 列表 or 骨架屏 or 空状态
            footerBar
        }
        .overlay(alignment: .bottom) { toastOverlay }
        .confirmationDialog(...)  // 删除确认弹窗
        .sheet(...)               // 批量清理预览弹窗
        .popover(...)             // 备注编辑弹窗
    }
}

// MARK: - Hero Section
extension HiddenFilesPanel { ... }

// MARK: - List Content
extension HiddenFilesPanel { ... }

// MARK: - Row View
extension HiddenFilesPanel { ... }

// MARK: - Delete Confirmation Dialog
extension HiddenFilesPanel { ... }

// MARK: - Context Menu
extension HiddenFilesPanel { ... }

// MARK: - Hover Preview
extension HiddenFilesPanel { ... }

// MARK: - Guide Banner
extension HiddenFilesPanel { ... }

// MARK: - Toast & Undo
extension HiddenFilesPanel { ... }
```

**关键交互实现要点**：

| 交互 | 实现方式 |
|------|---------|
| 悬停预览 0.8s | `onHover` + `Task.sleep(for: .milliseconds(800))` + cancelled on exit |
| 目录展开 | `expandedDirectories: Set<String>` 控制，点击切换 |
| 大小计算进度 | Scanner.progress 回调 → `@Published items[x].sizeLoading = false` |
| 删除动画 | `withAnimation(.easeInOut(duration: 0.3))` + matchedGeometryEffect |
| 搜索 debounce | `.onChange(of: searchText)` + `Task.sleep(for: .milliseconds(200))` |
| 右键菜单 | `.contextMenu { ... }` 原生 SwiftUI |
| 排序/过滤持久化 | `.onAppear` 读 UserDefaults，`.onChange` 写 UserDefaults |
| 时间胶囊颜色 | 辅助函数 `timeAgoStyle(date:) → (Color, String?)` |

---

## 4. 现有代码改动详情

### 4.1 UninstallerPanel.swift

```diff
 enum UninstallerTab: String, CaseIterable {
     case uninstall
     case startup
+    case hiddenFiles

     var title: String {
         switch self {
         case .uninstall: return Strings.current(.uninstall)
         case .startup: return Strings.current(.startupItemsTab)
+        case .hiddenFiles: return Strings.current(.hiddenFilesTab)
         }
     }
 }
```

body 中 ZStack 新增：

```diff
 ZStack {
     uninstallContent
         .opacity(activeTab == .uninstall ? 1 : 0)
         .allowsHitTesting(activeTab == .uninstall)
     StartupItemsPanel(...)
         .opacity(activeTab == .startup ? 1 : 0)
         .allowsHitTesting(activeTab == .startup)
+    HiddenFilesPanel()
+        .opacity(activeTab == .hiddenFiles ? 1 : 0)
+        .allowsHitTesting(activeTab == .hiddenFiles)
 }
```

syncWindowTitle 新增：

```diff
 private func syncWindowTitle() {
     switch activeTab {
     case .uninstall:
         onTitleChange?(loc.t(.uninstallerWindowTitle))
     case .startup:
         onTitleChange?("v5xs · \(loc.t(.startupItemsTab))")
+    case .hiddenFiles:
+        onTitleChange?("v5xs · \(loc.t(.hiddenFilesTab))")
     }
 }
```

### 4.2 AppDelegate.swift

托盘菜单新增：

```diff
 let appManager = NSMenuItem(
     title: localization.t(.menuAppManager),
     action: #selector(openUninstaller),
     keyEquivalent: ""
 )
+let hiddenFilesManager = NSMenuItem(
+    title: localization.t(.menuHiddenFiles),
+    action: #selector(openHiddenFilesManager),
+    keyEquivalent: ""
+)
 menu.addItem(appManager)
+menu.addItem(hiddenFilesManager)
```

新增方法：

```swift
@objc private func openHiddenFilesManager() {
    openUninstaller(initialTab: .hiddenFiles)
}
```

修改 `openUninstaller` 支持指定 Tab：

```diff
-@objc private func openUninstaller() {
+@objc private func openUninstaller() { openUninstaller(initialTab: nil) }
+
+private func openUninstaller(initialTab: UninstallerTab? = nil) {
     if uninstallerWindow == nil {
         // ... 创建窗口（不变）
     }
     uninstallerWindow?.makeKeyAndOrderFront(nil)
     NSApp.activate(ignoringOtherApps: true)
+    if let tab = initialTab {
+        // 通过 NotificationCenter 或直接绑定通知 UninstallerPanel 切换 Tab
+        NotificationCenter.default.post(
+            name: .switchUninstallerTab,
+            object: nil,
+            userInfo: ["tab": tab]
+        )
+    }
 }
```

> **注意**：由于 `UninstallerPanel` 使用 `@State private var activeTab`，外部无法直接设置。推荐方案是在 `UninstallerPanel` 中监听 `.switchUninstallerTab` 通知，收到后更新 `activeTab`。这比改成 Binding 更轻量，不影响现有逻辑。

### 4.3 Strings.swift

新增 Key（示例，完整列表见附录）：

```swift
// 新增 case
case hiddenFilesTab, menuHiddenFiles, hiddenFilesHeroLabel
case hiddenFilesCleanButton, hiddenFilesGuideText
case deleteConfirmSafe, deleteConfirmCaution, deleteConfirmDangerous
case deleteConsequenceSSH, deleteConsequenceGPG, ...
case categoryShellConfig, categoryDevTools, categoryIDEEditor, ...
case filterAll, filterConfig, filterCache, filterCritical
case sortSize, sortName, sortDate, sortCategory
case hoverPreviewPath, toastDeleted, toastUndo, toastCleaned
case settingsScanDepth, scanDepthDescription
case calculatingSize, noPermission, possiblyAbandoned
case sizeDeltaDecreased, sizeDeltaIncreased, sizeDeltaUnchanged
```

每种 key 在三套语言字典中各有一条文案。

---

## 5. 任务拆分与分配

### 5.1 模块任务矩阵

| 编号 | 任务 | 负责人 | 依赖 | 预估工时 | 验收标准 |
|------|------|--------|------|---------|---------|
| T1 | DotfileKnowledgeBase 实现 + 单元测试 | 小张 | 无 | 1.5d | ≥50 种 dotfile 覆盖，三语文案完整，分类/风险/保护/安全清理全部正确 |
| T2 | HiddenFilesScanner 实现 + 缓存机制 | 小王 | T1 | 2d | depth 1/2/3 均可扫描，缓存 TTL 生效，增量 progress 回调正常，SSD <3s |
| T3 | DotfileNotesStore 实现 | 小张 | 无 | 0.5d | CRUD 正确，JSON 持久化到正确路径，重启后保留 |
| T4 | HiddenFilesModel 实现 | 小张 | T1 T2 T3 | 2d | 过滤/排序/搜索/debounce 正确，删除+撤销+批量清理流程完整 |
| T5 | HiddenFilesPanel — Hero + 列表 + Footer | 小王 | T4 | 2d | 布局与原型一致，四套主题正常，排序/过滤胶囊交互正确 |
| T6 | HiddenFilesPanel — 删除弹窗 + 右键菜单 + Toast | 小王 | T5 | 1.5d | 三级弹窗样式正确，右键菜单全项可用，Toast 5s 撤销有效 |
| T7 | HiddenFilesPanel — 悬停预览 + 引导条 + 目录展开 | 小王 | T5 | 1d | 0.8s 延迟准确，引导条关闭后不再显示，展开/折叠流畅 |
| T8 | UninstallerPanel + AppDelegate 集成 | 小张 | T5 | 0.5d | Tab 切换正常，托盘菜单直达，窗口标题动态变化 |
| T9 | Strings.swift 本地化文案 | 小张 | 无 | 1d | 三套语言完整，切换语言即时刷新 |
| T10 | 设置页扫描深度选项 | 小王 | T9 | 0.5d | Stepper/分段控件可用，UserDefaults 持久化，修改后下次扫描生效 |
| T11 | 集成测试 + 需求对齐度验证 | 小金 | T1-T10 | 2d | PRD §6 验收标准全部通过 |
| T12 | 性能测试 + 无障碍测试 | 小金 | T11 | 1d | SSD depth=1 <3s，VoiceOver 全流程可操作 |

### 5.2 建议执行顺序

```
Week 1:
  Day 1-2:  T1 (小张) + T9 (小张并行) + T2 (小王)
  Day 3:    T3 (小张) + T2 收尾 (小王)
  Day 4-5:  T4 (小张) + T5 (小王)

Week 2:
  Day 1-2:  T5 收尾 (小王) + T6 (小王) + T8 (小张)
  Day 3:    T7 (小王) + T10 (小王)
  Day 4-5:  T11 (小金) + Bug Fix

Week 3:
  Day 1:    T12 (小金) + Bug Fix
  Day 2:    回归 + 交付
```

### 5.3 给团队成员的具体说明

#### 给小张的任务

你负责以下模块：

1. **T1 — DotfileKnowledgeBase**（MonitorCore target）
   - 新建 `Sources/MonitorCore/DotfileKnowledgeBase.swift`
   - 实现分类匹配、风险等级、系统保护、安全清理白名单、三语自动备注
   - 至少覆盖 PRD §2.3 表格中的所有文件名 + 额外补充到 ≥50 种
   - 编写单元测试 `Tests/MonitorCoreTests/DotfileKnowledgeBaseTests.swift`
   - 参考现有 `AppLanguage.swift` 的枚举定义

2. **T3 — DotfileNotesStore**
   - 新建 `Sources/OrbitMonitor/DotfileNotesStore.swift`
   - 参考 `UninstallerPanel.swift:92-98` 的 Application Support 路径写法
   - JSON 格式 `{ "path": "note" }`

3. **T4 — HiddenFilesModel**
   - 新建 `Sources/OrbitMonitor/HiddenFilesModel.swift`
   - 依赖 T1/T2/T3 的产出
   - 重点关注删除+撤销的时序安全（5s 窗口、废纸篓恢复）

4. **T8 — 集成**
   - 修改 `UninstallerPanel.swift` 和 `AppDelegate.swift`（见 §4.1/§4.2）
   - Tab 切换通知机制

5. **T9 — Strings 本地化**
   - 修改 `Sources/MonitorCore/Strings.swift`
   - 三套语言文案，参考现有 key 命名风格

#### 给小王的任务

你负责以下模块：

1. **T2 — HiddenFilesScanner**
   - 新建 `Sources/OrbitMonitor/HiddenFilesScanner.swift`
   - 使用 `actor` 隔离并发
   - 目录大小异步计算 + progress 回调
   - 缓存 TTL 复用 `AppListCacheSetting.seconds`
   - 排除 `.vol`、`.`、`..`

2. **T5/T6/T7 — HiddenFilesPanel**
   - 新建 `Sources/OrbitMonitor/HiddenFilesPanel.swift`
   - 严格对照原型 HTML 的布局和交互
   - 复用 `ThemedSearchField`、`ThemedRefreshButton`、`ThemePalette` 色值
   - 悬停预览用 `onHover` + `Task.sleep`
   - 删除弹窗根据 `DeleteRiskLevel` 切换样式

3. **T10 — 设置页扫描深度**
   - 在现有 Settings Panel 的监控 section 新增选项
   - 复用现有的设置项组件风格

#### 给小金的任务

你负责以下测试：

1. **T11 — 需求对齐度 + 功能测试**
   - 逐条对照 PRD §6 验收标准
   - 重点验证：分级警告弹窗三级样式、系统保护文件禁用、撤销 5s 窗口、批量清理安全性
   - 四套主题 × 三种语言 = 12 种组合抽检

2. **T12 — 性能 + 无障碍**
   - SSD 环境 depth=1/2/3 分别计时
   - VoiceOver 全流程：Tab 切换 → 列表导航 → 操作按钮 → 弹窗 → Toast
   - 大量隐藏文件（>200 项）下的滚动流畅度

---

## 6. 技术风险与缓解

| 风险 | 影响 | 缓解措施 |
|------|------|---------|
| 废纸篓恢复不可靠（同名文件冲突） | 撤销失败 | 撤销时记录原始路径，恢复时若同名存在则加时间戳后缀；超过 5s 不承诺恢复 |
| 大目录递归计算阻塞 | UI 卡顿 | actor + TaskGroup 限并发 4；depth 限制；progress 回调增量更新 |
| 扫描期间文件被外部修改 | 数据不一致 | 扫描结果带 timestamp，操作前 re-check 文件存在性 |
| 三语文案遗漏 | fallback 英文可能让用户困惑 | 单元测试断言每个 key 三语都有值；CI 检查 |
| Tab 切换通知丢失（窗口未创建时） | 托盘菜单直达失效 | openUninstaller 先创建窗口再发通知；或用 @Binding 替代通知 |

---

## 7. 附录：新增 Strings Key 完整列表

| Key | 简中 | 繁中 | English |
|-----|------|------|---------|
| `.hiddenFilesTab` | 隐藏文件 | 隱藏檔案 | Hidden Files |
| `.menuHiddenFiles` | 隐藏文件管理... | 隱藏檔案管理... | Hidden Files... |
| `.hiddenFilesHeroLabel` | Home 目录隐藏文件 | Home 目錄隱藏檔案 | Home Directory Hidden Files |
| `.hiddenFilesCleanButton` | 🧹 清理安全缓存 | 🧹 清理安全快取 | 🧹 Clean Safe Caches |
| `.hiddenFilesGuideText` | 这里列出了 Home 目录下所有隐藏文件。点击 ✏️ 添加备注，🗑 可安全删除缓存文件，右键查看更多操作。 | 這裡列出了 Home 目錄下所有隱藏檔案。點擊 ✏️ 新增備註，🗑 可安全刪除快取檔案，右鍵查看更多操作。 | All hidden files in your Home directory are listed here. Click ✏️ to add notes, 🗑 to safely remove caches, right-click for more. |
| `.deleteConfirmSafe` | 确认移到废纸篓？ | 確認移到垃圾桶？ | Move to Trash? |
| `.deleteConfirmCaution` | ⚠️ 谨慎操作：删除 %@ | ⚠️ 謹慎操作：刪除 %@ | ⚠️ Caution: Delete %@ |
| `.deleteConfirmDangerous` | ⛔ 高危操作：删除 %@ | ⛔ 高危操作：刪除 %@ | ⛔ Danger: Delete %@ |
| `.confirmMoveToTrash` | 移到废纸篓 | 移到垃圾桶 | Move to Trash |
| `.confirmDangerousMove` | 我了解风险，移到废纸篓 | 我了解風險，移到垃圾桶 | I understand the risks, move to Trash |
| `.toastDeleted` | 已移到废纸篓 | 已移到垃圾桶 | Moved to Trash |
| `.toastUndo` | 撤销 | 復原 | Undo |
| `.toastCleaned` | 已清理 %d 个缓存文件，释放 %@ | 已清理 %d 個快取檔案，釋放 %@ | Cleaned %d cache files, freed %@ |
| `.calculatingSize` | 计算中... | 計算中... | Calculating... |
| `.noPermission` | 无权限读取 | 無權限讀取 | No permission |
| `.possiblyAbandoned` | 可能已废弃 | 可能已廢棄 | Possibly abandoned |
| `.filterAll` | 全部 | 全部 | All |
| `.filterConfig` | 配置文件 | 設定檔 | Config |
| `.filterCache` | 缓存数据 | 快取資料 | Cache |
| `.filterCritical` | ⚠️ 关键 | ⚠️ 關鍵 | ⚠️ Critical |
| `.sortSize` | 占用体积 | 佔用體積 | Size |
| `.sortName` | 名称 | 名稱 | Name |
| `.sortDate` | 最近使用 | 最近使用 | Recent |
| `.sortCategory` | 类别 | 類別 | Category |
| `.settingsScanDepth` | 隐藏文件扫描深度 | 隱藏檔案掃描深度 | Hidden Files Scan Depth |
| `.scanDepthDescription` | 深度越大信息越全，但扫描时间越长 | 深度越大資訊越全，但掃描時間越長 | Greater depth shows more detail but takes longer |
| `.sizeDeltaDecreased` | 较上次 -%@ | 較上次 -%@ | -%@ vs last scan |
| `.sizeDeltaIncreased` | 较上次 +%@ | 較上次 +%@ | +%@ vs last scan |
| `.sizeDeltaUnchanged` | 与上次持平 | 與上次持平 | Unchanged |
| `.categoryShellConfig` | Shell 配置 | Shell 設定 | Shell Config |
| `.categoryDevTools` | 开发工具 | 開發工具 | Dev Tools |
| `.categoryIDEEditor` | IDE / 编辑器 | IDE / 編輯器 | IDE / Editor |
| `.categoryPackageCache` | 包管理缓存 | 套件管理快取 | Package Cache |
| `.categoryContainerVM` | 容器 / 虚拟化 | 容器 / 虛擬化 | Container / VM |
| `.categorySecurityKeys` | 安全 / 密钥 | 安全 / 金鑰 | Security / Keys |
| `.categoryCloudSync` | 云服务 / 同步 | 雲端服務 / 同步 | Cloud / Sync |
| `.categoryXDGDirs` | XDG 标准目录 | XDG 標準目錄 | XDG Directories |
| `.categoryOther` | 其他 | 其他 | Other |

> 以上为 UI 框架类 key。DotfileKnowledgeBase 内部的自动备注和删除警告文案由知识库自身维护三语字典，不走 Strings，以保持知识库的自包含性。
