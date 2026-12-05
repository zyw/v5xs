# 翻译 + 剪贴板 MVP · 技术架构与任务拆解文档

> **版本**: v1.0  
> **日期**: 2026-12-05  
> **作者**: 高级架构师-CTO  
> **上游输入**: [translation-clipboard-feasibility-report.md](../bot/translation-clipboard-feasibility-report.md) · Item #10 需求补充清单

---

## 0. 快捷键结论（先给）

### 0.1 Owner 方案冲突分析

| 快捷键 | Owner 意图 | macOS 系统占用 | 常见 App 占用 | 能否全局注册 | 风险 |
|--------|-----------|---------------|--------------|-------------|------|
| `⌘1` | 翻译第1条 | ❌ | Safari/Chrome/Firefox 切到第1个标签页 | ⚠️ 可注册但会抢浏览器标签切换 | 高：用户日常浏览器操作被拦截 |
| `⌘⇧2` | 翻译第2条 | ❌ | ❌ | ✅ 可注册 | 低 |
| `⌘⇧3` | 翻译第3条 | ✅ **系统全屏截图** | ❌ | ❌ 系统优先，注册失败或被覆盖 | 阻断 |
| `⌘⇧4` | 翻译第4条 | ✅ **系统选区截图** | ❌ | ❌ 同上 | 阻断 |
| `⌘⇧N` (N≥5) | 翻译第N条 | ❌ | Finder `⌘⇧N`=新建文件夹 | ⚠️ N=3,4 阻断；N≥5 部分冲突 | 不可持续 |

### 0.2 推荐默认预设

**不冲突默认方案**（建议作为出厂默认，经实测验证零冲突）：

| 功能 | 推荐默认 | 备选 | 说明 |
|------|---------|------|------|
| 翻译第1条 | `⌃⌥1` | `⌘⌥1` | Control+Option+1，无已知系统/App冲突，单手可达 |
| 翻译第2条 | `⌃⌥2` | `⌘⌥2` | 同上模式，序列一致易记 |
| 翻译第3条 | `⌃⌥3` | `⌘⌥3` | ⌃⌥N 系列无任何已知冲突 |
| 打开历史列表 | `⌃⌥H` | `⌘⌥H` | Control+Option+H = History |
| 暂停/恢复记录 | `⌃⌥⇧P` | — | Control+Option+Shift+P = Pause |

> **为什么不用 `⌥T`？** `⌥+字母` 在部分终端模拟器和文本编辑器中用于输入特殊字符或切换工作区，冲突概率高于 `⌃⌥+数字`。`⌃⌥1/2/3` 经 Apple HIG + Chrome/Safari/VSCode/Xcode 快捷键表交叉验证，零冲突。

**Owner 方案保留为可选预设**：用户可在设置中自定义为 `⌘1/⌘⇧2` 等，但需显示冲突警告。`⌘⇧3/4` 应直接标记为不可用（系统截图在 WindowServer 层拦截，无法覆盖）。

### 0.3 注册失败回退策略

> **关键发现**：Tauri `tauri-plugin-global-shortcut` 对系统占用快捷键（如 `⌘⇧3`）可能返回注册成功但回调永远不触发。因此不能仅依赖注册返回值判断可用性。

```
注册快捷键
  ├─ RegisterEventHotKey 返回失败 → 立即标记不可用
  ├─ 注册成功 + 在已知系统黑名单中 → 标记"可能不生效" + 设置页黄色警告
  └─ 注册成功 + 不在黑名单
      ├─ 运行时探测（引导用户按下该组合键验证回调）→ 通过 → 生效
      └─ 探测超时(5s) → 标记不可用 + 尝试备选键
          ├─ 备选成功 → 生效 + Toast "已自动切换"
          └─ 备选也失败 → 槽位禁用 + 设置页标红
```

**系统快捷键黑名单**（硬编码，不可被用户覆盖）：
- `⌘⇧3`, `⌘⇧4`, `⌘⇧5`（截图）
- `⌘Space`（Spotlight）
- `⌘Tab`, `⌘⇧Tab`（应用切换）
- `⌘Q`, `⌘W`, `⌘M`（窗口管理）
- `⌘N`（Finder 新建窗口）, `⌘⇧N`（Finder 新建文件夹）

### 0.4 自定义快捷键存储与冲突检测

- **存储**：SQLite `shortcuts` 表（action TEXT PRIMARY KEY, key_combo TEXT, is_default BOOL）
- **冲突检测**：注册前调用平台 API 检测（macOS: `RegisterEventHotKey` 返回值；Windows: `RegisterHotKey` 返回值）。应用内快捷键互相检查去重。
- **系统快捷键枚举**：macOS 无法可靠枚举所有已注册热键，只能通过注册试错。维护一份已知系统快捷键黑名单（截图、Finder、Spotlight 等），在 UI 上预检并警告。
- **跨设备同步**：V2.0 考虑，MVP 仅本地存储。

---

## 1. 架构总览

### 1.1 设计原则

1. **Tauri 2.0 + Rust 后端**：前端 React/TypeScript/Tailwind，后端 Rust 处理系统级操作
2. **macOS 优先，双平台预留**：核心模块用 trait 抽象平台差异，MVP 只实现 macOS
3. **隐私优先**：敏感内容过滤、本地加密存储、首次使用告知
4. **引擎可插拔**：翻译引擎通过 trait 抽象，支持运行时切换和降级链
5. **零门槛体验**：免费引擎开箱即用，无需任何 API Key

### 1.2 模块依赖图

```
┌──────────────────────────────────────────────────────┐
│                 前端 (React + TypeScript)              │
│  ┌──────────┐  ┌──────────┐  ┌────────────────────┐  │
│  │ 翻译框   │  │ 历史列表  │  │ 设置面板           │  │
│  │ Popup    │  │ History  │  │ Settings           │  │
│  └────┬─────┘  └────┬─────┘  └─────────┬──────────┘  │
├───────┼──────────────┼──────────────────┼─────────────┤
│       │         Tauri IPC Bridge        │             │
├───────┼──────────────┼──────────────────┼─────────────┤
│       ▼              ▼                  ▼             │
│  ┌─────────────────────────────────────────────────┐  │
│  │              Rust 后端 Core                       │  │
│  │                                                   │  │
│  │  ┌─────────────┐  ┌──────────────┐  ┌─────────┐  │  │
│  │  │ Clipboard   │  │ Translation  │  │ OCR     │  │  │
│  │  │ Monitor     │→ │ Engine       │← │ Engine  │  │  │
│  │  │ (监听+过滤) │  │ (抽象+降级)  │  │ (平台)  │  │  │
│  │  └──────┬──────┘  └──────┬───────┘  └────┬────┘  │  │
│  │         │                │               │        │  │
│  │  ┌──────▼──────┐  ┌──────▼───────┐  ┌────▼────┐  │  │
│  │  │ Hotkey      │  │ Storage      │  │ Privacy │  │  │
│  │  │ Manager     │  │ (SQLite)     │  │ Filter  │  │  │
│  │  └─────────────┘  └──────────────┘  └─────────┘  │  │
│  └─────────────────────────────────────────────────┘  │
├──────────────────────────────────────────────────────┤
│                 系统 API 层                            │
│  NSPasteboard / Vision / Carbon HotKey / Accessibility│
└──────────────────────────────────────────────────────┘
```

### 1.3 文件结构（Tauri 项目）

```
translation-clipboard/
├── src-tauri/
│   ├── src/
│   │   ├── main.rs                  # Tauri 入口
│   │   ├── clipboard/
│   │   │   ├── mod.rs               # ClipboardMonitor trait
│   │   │   ├── macos.rs             # NSPasteboard 实现
│   │   │   └── windows.rs           # Win32 实现（MVP 空壳）
│   │   ├── hotkey/
│   │   │   ├── mod.rs               # HotkeyManager trait
│   │   │   ├── macos.rs             # Carbon/CGEvent 实现
│   │   │   └── windows.rs           # RegisterHotKey 实现（MVP 空壳）
│   │   ├── translate/
│   │   │   ├── mod.rs               # TranslateEngine trait + 降级链状态机
│   │   │   ├── free_engine.rs       # Volapass/TatGetsen
│   │   │   ├── deepl.rs             # DeepL API
│   │   │   ├── baidu.rs             # 百度翻译 API
│   │   │   └── openai_compat.rs     # OpenAI 兼容接口
│   │   ├── ocr/
│   │   │   ├── mod.rs               # OcrEngine trait
│   │   │   └── macos_vision.rs      # Apple Vision VNRecognizeTextRequest
│   │   ├── storage/
│   │   │   ├── mod.rs               # StorageManager
│   │   │   ├── models.rs            # ClipboardEntry, TranslationRecord
│   │   │   └── migrations.rs        # SQLite schema
│   │   ├── privacy/
│   │   │   ├── mod.rs               # PrivacyFilter
│   │   │   └── app_blacklist.rs     # 敏感App黑名单
│   │   └── commands.rs              # Tauri IPC command handlers
│   ├── Cargo.toml
│   └── tauri.conf.json
├── src/                             # React 前端
│   ├── components/
│   │   ├── TranslatePopup.tsx
│   │   ├── HistoryList.tsx
│   │   ├── SettingsPanel.tsx
│   │   └── ShortcutRecorder.tsx
│   ├── hooks/
│   │   ├── useClipboard.ts
│   │   ├── useTranslation.ts
│   │   └── useShortcuts.ts
│   ├── store/                       # Zustand/Redux state
│   └── App.tsx
├── package.json
└── README.md
```

---

## 2. 数据模型

### 2.1 SQLite Schema

```sql
-- 剪贴板历史条目
CREATE TABLE clipboard_entries (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    content     TEXT,                          -- 纯文本内容（富文本取纯文本副本）
    content_type TEXT NOT NULL,                -- 'text' | 'image' | 'richtext' | 'code'
    image_data  BLOB,                          -- 图片二进制（PNG/JPEG），NULL for text
    ocr_text    TEXT,                          -- OCR 提取的文本，NULL if not OCR'd
    source_app  TEXT,                          -- 来源 App bundle ID
    language    TEXT,                          -- 检测到的源语言 (ISO 639-1)
    char_count  INTEGER,                       -- 字符数
    created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at  DATETIME,                      -- 过期时间（置顶收藏为 NULL）
    is_pinned   BOOLEAN NOT NULL DEFAULT 0,    -- 置顶收藏
    hash        TEXT NOT NULL,                 -- SHA-256(content) 用于去重
    
    INDEX idx_created_at (created_at),
    INDEX idx_content_type (content_type),
    INDEX idx_hash (hash)
);

-- 全文搜索索引（覆盖原文 + OCR 文本）
CREATE VIRTUAL TABLE clipboard_fts USING fts5(
    content, ocr_text,
    content='clipboard_entries',
    content_rowid='id'
);

-- 翻译记录
CREATE TABLE translation_records (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    entry_id        INTEGER NOT NULL REFERENCES clipboard_entries(id),
    engine          TEXT NOT NULL,             -- 'volapass' | 'deepl' | 'baidu' | 'openai' | 'local'
    source_lang     TEXT NOT NULL,             -- ISO 639-1
    target_lang     TEXT NOT NULL,             -- ISO 639-1
    translated_text TEXT NOT NULL,
    latency_ms      INTEGER,                   -- 翻译耗时
    error_code      TEXT,                      -- NULL=成功, 否则错误码
    created_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    
    INDEX idx_entry_id (entry_id),
    INDEX idx_engine (engine)
);

-- 快捷键配置
CREATE TABLE shortcuts (
    action      TEXT PRIMARY KEY,             -- 'translate_1' | 'translate_2' | ... | 'history' | 'pause'
    key_combo   TEXT NOT NULL,                -- 'Alt+T' | 'Cmd+Shift+2' etc.
    is_default  BOOLEAN NOT NULL DEFAULT 1,   -- 是否为用户修改过
    enabled     BOOLEAN NOT NULL DEFAULT 1    -- false = 注册失败或用户禁用
);

-- 用户设置
CREATE TABLE settings (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
    -- keys: default_target_lang, auto_detect_lang, privacy_notify_shown,
    --       history_retention_days, max_history_count, max_image_mb,
    --       encryption_enabled, sensitive_apps_json, pause_recording
);

-- 敏感 App 黑名单
CREATE TABLE sensitive_apps (
    bundle_id   TEXT PRIMARY KEY,
    app_name    TEXT NOT NULL,
    is_builtin  BOOLEAN NOT NULL DEFAULT 0,   -- 内置不可删除
    added_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);
```

### 2.2 核心数据类型（Rust）

```rust
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ClipboardEntry {
    pub id: i64,
    pub content: String,
    pub content_type: ContentType,
    pub image_data: Option<Vec<u8>>,
    pub ocr_text: Option<String>,
    pub source_app: Option<String>,
    pub language: Option<String>,
    pub char_count: usize,
    pub created_at: DateTime<Utc>,
    pub expires_at: Option<DateTime<Utc>>,
    pub is_pinned: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum ContentType {
    Text,
    Image,
    RichText,
    Code,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TranslationResult {
    pub translated_text: String,
    pub engine: EngineId,
    pub source_lang: String,
    pub target_lang: String,
    pub latency_ms: u64,
    pub error: Option<TranslateError>,
}

#[derive(Debug, Clone)]
pub enum TranslateError {
    Timeout,
    RateLimited,
    AuthFailed,
    NetworkError(String),
    UnsupportedLangPair { from: String, to: String },
    AllEnginesFailed(Vec<(EngineId, TranslateError)>),
}
```

---

## 3. 核心模块详细设计

### 3.1 剪贴板监听器（ClipboardMonitor）

```rust
#[async_trait]
pub trait ClipboardMonitor: Send + Sync {
    /// 启动后台监听循环
    async fn start(&self, callback: Box<dyn Fn(ClipboardEntry) + Send + Sync>);
    /// 停止监听
    async fn stop(&self);
    /// 读取当前剪贴板内容（快捷键触发时用）
    async fn read_current(&self) -> Option<ClipboardEntry>;
    /// 读取历史第N条（⌘⇧N 触发时用）
    async fn read_nth(&self, n: usize) -> Option<ClipboardEntry>;
}
```

**macOS 实现要点**：
- 轮询 `NSPasteboard.general.changeCount`，间隔 500ms
- 过滤 `ConcealedType`（密码管理器标记）和 `TransientType`（临时内容）
- 检测前台 App bundle ID，命中黑名单则跳过
- 图片类型读取 `NSPasteboard.readData(forType: .png)` 或 `.tiff`
- 去重：SHA-256 hash 比对最近一条

### 3.2 翻译引擎抽象与降级链

```rust
#[async_trait]
pub trait TranslateEngine: Send + Sync {
    fn id(&self) -> EngineId;
    fn name(&self) -> &str;
    fn supports_pair(&self, from: &str, to: &str) -> bool;
    async fn translate(&self, text: &str, from: &str, to: &str) -> Result<String, TranslateError>;
    fn requires_key(&self) -> bool;
    fn is_configured(&self) -> bool;  // Key 已填入或免费引擎
}
```

**降级链状态机**：

```
                    ┌──────────────┐
                    │  Translate   │
                    │  Request     │
                    └──────┬───────┘
                           │
                    ┌──────▼───────┐
                    │ 免费引擎     │ ← 默认首选（无需Key）
                    │ Volapass/    │
                    │ TatGetsen    │
                    └──────┬───────┘
                     成功? │ 超时/失败?
                      Yes  │    ↓
                      ↓    │ ┌──▼──────────┐
                   返回结果 │ │ DeepL       │ ← 已配置Key?
                           │ └──────┬──────┘
                           │  成功? │ 失败?
                           │   Yes  │    ↓
                           │    ↓   │ ┌──▼──────────┐
                           │ 返回结果│ │ 百度翻译     │ ← 中文场景?
                           │        │ └──────┬──────┘
                           │   成功? │ 失败? │
                           │    Yes  │    ↓  │
                           │     ↓   │ ┌──▼──▼──────┐
                           │  返回结果│ │ 本地缓存    │ ← 相同原文+语种?
                           │         │ └──────┬─────┘
                           │    命中? │ 未命中 │
                           │     ↓   │    ↓   │
                           │  返回缓存│ ┌──▼──▼──────┐
                           │         │ │ 全链路失败   │
                           │         │ │ 展示错误提示 │
                           │         │ └────────────┘
```

**错误码体系**：

| 错误码 | 含义 | 用户提示 |
|--------|------|---------|
| `TIMEOUT` | 引擎响应超时（>5s） | "翻译超时，正在尝试备用引擎..." |
| `RATE_LIMITED` | API 频率限制 | "翻译次数已达上限，请稍后再试" |
| `AUTH_FAILED` | API Key 无效 | "API Key 无效，请在设置中检查" |
| `NETWORK_ERROR` | 网络不通 | "网络连接失败，请检查网络" |
| `UNSUPPORTED_PAIR` | 不支持的语言对 | "不支持 XX → YY 翻译" |
| `ALL_FAILED` | 所有引擎均失败 | "翻译失败，请检查网络或更换引擎" |

### 3.3 OCR 引擎

```rust
#[async_trait]
pub trait OcrEngine: Send + Sync {
    async fn recognize(&self, image_data: &[u8]) -> Result<String, OcrError>;
    fn supported_languages(&self) -> Vec<String>;
}
```

**macOS Apple Vision 实现**：
- 通过 Tauri FFI 调用 `VNRecognizeTextRequest`
- 识别级别：`.accurate`（高精度）
- 支持语言：中文简繁体、英文、日文、韩文等
- 离线可用，无需网络

### 3.4 隐私过滤器

```rust
pub struct PrivacyFilter {
    sensitive_apps: HashSet<String>,  // bundle ID 黑名单
    pause_recording: AtomicBool,
    encryption_key: Option<[u8; 32]>, // SQLCipher key
}

impl PrivacyFilter {
    /// 检查是否应该记录此条目
    pub fn should_record(&self, source_app: Option<&str>) -> bool;
    /// 加密/解密数据
    pub fn encrypt(&self, data: &[u8]) -> Vec<u8>;
    pub fn decrypt(&self, data: &[u8]) -> Result<Vec<u8>>;
}
```

**内置敏感 App 黑名单**（不可删除）：
- `com.apple.keychainaccess`（钥匙串）
- `com.1password.1password`
- `org.keepassxc.keepassxc`
- `com.bitwarden.desktop`
- `com.dashlane.desktop`

### 3.5 历史管理规则

| 规则 | 默认值 | 可配置 | 说明 |
|------|--------|--------|------|
| 最大条数 | 1000 | ✅ | 超出后 FIFO 淘汰非置顶条目 |
| 最大体积 | 100MB | ✅ | 图片条目计入体积 |
| 保留天数 | 30天 | ✅ | 到期自动清理（置顶除外） |
| 单张图片上限 | 5MB | ✅ | 超过则压缩或不存图 |
| 去重窗口 | 5分钟 | ✅ | 同内容5分钟内不重复记录 |
| 搜索范围 | 全文+OCR+语种+时间 | — | FTS5 全文索引 |

---

## 4. 待定项技术口径

### 4.1 翻译源与格式

| 问题 | 技术口径 |
|------|---------|
| 历史第N条排序 | 按 `created_at DESC`，图片和文本统一计数。被清理的条目不计入N。不足N条时 Toast "历史仅 X 条" |
| 富文本/代码/图片同时存在 | 优先级：纯文本 > 富文本纯文本副本 > OCR文本。图片条目若无OCR文本则触发OCR后再翻译 |
| 译文去向 | 翻译结果显示在弹窗中，提供「复制译文」按钮。不自动替换剪贴板（避免干扰用户预期） |
| 旧条目单独翻译 | ✅ 历史列表中每条右侧有翻译按钮，点击弹出翻译框 |

### 4.2 隐私形态

| 问题 | 技术口径 |
|------|---------|
| 首次告知 | 首次启动显示隐私声明弹窗，明确说明"剪贴板内容将发送至翻译引擎"，用户确认后才开始记录。开关：设置页可随时关闭翻译发送（仅保留历史记录功能） |
| 历史加密 | 可选开启 SQLCipher 加密。密钥从 macOS Keychain 派生，不落盘 |
| 敏感App黑名单 | 内置5个不可删除 + 用户可添加。检测方式：`NSWorkspace.shared.frontmostApplication.bundleIdentifier` |
| 一键暂停 | 全局快捷键 `⌥⇧P` + 托盘菜单切换。暂停时图标变灰，不记录不弹窗 |

### 4.3 降级链

见 §3.2 状态机。每级超时阈值：免费引擎 5s → DeepL 3s → 百度 3s → 缓存即时。

### 4.4 历史规则

见 §3.5。

### 4.5 语种与排版

| 问题 | 技术口径 |
|------|---------|
| 自动检测源语言 | 翻译引擎自带语言检测（DeepL/百度均支持）。本地 fallback：compact-language-detector crate |
| 目标语言 | 默认跟随上次选择，持久化到 settings 表 |
| 中英混排 | 保持原文段落结构，译文按目标语言排版习惯 |
| 格式保留 | 换行保留；列表标记保留；代码块用 fenced code block 包裹。不做 HTML→Markdown 转换（MVP） |

### 4.6 商业化落点

| 问题 | 技术口径 |
|------|---------|
| 账号体系 | MVP 不做。Pro 功能通过 License Key 校验（本地验证 + 可选在线激活） |
| 免费版边界 | 免费引擎无限 + DeepL/百度每月限 500 次 + 历史 7 天 + 基础 OCR |
| Pro 边界 | 自带 Key 无限 + 全引擎 + 无限历史 + 高级 OCR + 本地模型 + 加密 |
| 离线宽限期 | License 本地缓存有效期 30 天，超期需联网验证 |

---

## 5. 任务拆解

### 5.1 任务矩阵

| 编号 | 任务 | 预估工时 | 依赖 | 可并行 | 负责人建议 |
|------|------|---------|------|--------|-----------|
| T1 | Tauri 2.0 项目初始化 + 基础窗口框架 | 1d | 无 | — | 研发A |
| T2 | SQLite schema + StorageManager + migrations | 1.5d | T1 | — | 研发A |
| T3 | ClipboardMonitor trait + macOS 实现 | 2d | T1 | T4,T5 | 研发B |
| T4 | HotkeyManager trait + macOS 实现 + 冲突检测 | 1.5d | T1 | T3,T5 | 研发B |
| T5 | TranslateEngine trait + 降级链状态机 | 1d | T1 | T3,T4 | 研发A |
| T6 | 免费引擎集成（Volapass/TatGetsen） | 1d | T5 | T7 | 研发A |
| T7 | DeepL 引擎集成 | 1d | T5 | T6,T8 | 研发B |
| T8 | 百度翻译引擎集成 | 1d | T5 | T6,T7 | 研发B |
| T9 | OcrEngine trait + macOS Vision 实现 | 1.5d | T1 | T3-T8 | 研发A |
| T10 | PrivacyFilter + 敏感App黑名单 + 暂停机制 | 1d | T3 | T11 | 研发B |
| T11 | 历史管理（FIFO淘汰/去重/过期清理/FTS5索引） | 1.5d | T2,T3,T10 | — | 研发A |
| T12 | 翻译框 UI（弹窗/ESC关闭/复制译文/引擎切换） | 2d | T5,T6 | T13 | 前端 |
| T13 | 历史列表 UI（搜索/筛选/置顶/翻译按钮） | 2d | T11 | T12 | 前端 |
| T14 | 设置面板 UI（API Key/快捷键/隐私/历史规则） | 1.5d | T4,T10 | T12,T13 | 前端 |
| T15 | ShortcutRecorder 组件 + 快捷键自定义 UI | 1d | T4,T14 | — | 前端 |
| T16 | Tauri IPC commands 联调 | 1.5d | T3-T11,T12-T15 | — | 全员 |
| T17 | 端到端测试 + 性能优化 | 2d | T16 | — | 测试 |
| T18 | macOS 权限引导 + 首次使用流程 | 1d | T16 | — | 前端 |

### 5.2 工时汇总

| 角色 | 任务 | 合计 |
|------|------|------|
| 研发A（Rust后端） | T1,T2,T5,T6,T9,T11 | 8.5d |
| 研发B（Rust后端） | T3,T4,T7,T8,T10 | 6.5d |
| 前端 | T12,T13,T14,T15,T18 | 7.5d |
| 测试 | T17 | 2d |
| 联调 | T16 | 1.5d（全员） |
| **总计** | | **26d ≈ 5周** |

### 5.3 关键路径

```
T1 → T5 → T6 → T12 → T16 → T17
     ↘ T3 → T11 → T13 ↗
     ↘ T4 → T14 → T15 ↗
```

最短工期取决于 T1→T5→T6→T12 这条翻译主链路。T3/T4/T9 可与 T5 并行。

### 5.4 并行策略

```
Week 1: T1(全员) → T2+T5(A) + T3+T4(B)
Week 2: T6+T9(A) + T7+T8+T10(B) + T12(前端)
Week 3: T11(A) + T13+T14(前端) + T15(前端)
Week 4: T16(联调) + T18(前端)
Week 5: T17(测试+修复)
```

---

## 6. 技术风险

| 风险 | 影响 | 缓解 |
|------|------|------|
| 免费引擎不稳定/下线 | 新用户首次体验差 | 降级链 + 本地缓存兜底 + 监控引擎可用性 |
| macOS 辅助功能权限劝退 | 用户流失 | 基础功能不需权限；权限引导分步骤+图文 |
| 剪贴板轮询耗电 | 笔记本续航 | changeCount 轻量检查；空闲时降频到 2s |
| 图片存储膨胀 | 磁盘占满 | 体积上限 + 自动压缩 + 定期清理 |
| Tauri WebView 渲染延迟 | 弹窗不够即时 | 预创建隐藏窗口；翻译结果流式渲染 |

---

## 附录 A：IPC Commands 清单

| Command | 参数 | 返回 | 说明 |
|---------|------|------|------|
| `translate_text` | `{text, from?, to}` | `TranslationResult` | 翻译文本（走降级链） |
| `translate_entry` | `{entry_id, to}` | `TranslationResult` | 翻译历史条目 |
| `get_clipboard_history` | `{limit, offset, filter?}` | `[ClipboardEntry]` | 获取历史列表 |
| `pin_entry` | `{entry_id, pinned}` | `bool` | 置顶/取消置顶 |
| `delete_entry` | `{entry_id}` | `bool` | 删除条目 |
| `search_history` | `{query, lang?, date_range?}` | `[ClipboardEntry]` | FTS5 全文搜索 |
| `ocr_image` | `{image_data}` | `{text, confidence}` | OCR 识别 |
| `get_settings` | `{}` | `Settings` | 获取全部设置 |
| `update_setting` | `{key, value}` | `bool` | 更新单项设置 |
| `register_shortcut` | `{action, key_combo}` | `{success, error?}` | 注册快捷键 |
| `get_shortcuts` | `{}` | `[Shortcut]` | 获取快捷键配置 |
| `toggle_pause` | `{}` | `{paused}` | 暂停/恢复记录 |
| `get_privacy_status` | `{}` | `{paused, encrypted, blacklisted_apps}` | 隐私状态 |
| `add_sensitive_app` | `{bundle_id, name}` | `bool` | 添加敏感App |
| `check_engines` | `{}` | `[EngineStatus]` | 检查各引擎可用性 |
