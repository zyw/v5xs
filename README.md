<p align="center"><strong>简体中文</strong> | <a href="README_EN.md">English</a></p>

# v5xs

在 macOS 菜单栏养一只「跑得越快越忙」的小动物，随时查看 CPU、GPU、内存、磁盘、网络、温度与音量隐私的实时状态；顺带深度清理不再需要的应用和开机自启项。

v5xs 是一款用 **SwiftUI + AppKit** 编写的原生 macOS 菜单栏系统监控工具。菜单栏只保留一只动物剪影：系统越忙它跑得越快，低负载时依然连贯。左键打开悬浮监控面板，右键即可更换形象、切换主题或进入设置。

<p align="center">
  <img src="promo/v5xs-shipinhao-cover-landscape.png" width="100%" alt="v5xs v0.3.2 宣传总览图" />
</p>

<p align="center">
  🎬 <strong>宣传视频</strong>：
  <a href="promo/v5xs-shipinhao-24s-clean-workflow-landscape-groove.mp4">24s 横屏宣传片（视频号）</a> ·
  <a href="promo/v5xs-douyin-24s-dark-cinema-portrait-synthwave.mp4">24s 暗色竖屏（抖音）</a> ·
  <a href="promo/v5xs-xiaohongshu-24s-pastel-island-portrait-upbeat.mp4">24s 浅色竖屏（小红书）</a> ·
  <a href="promo/v5xs-promo-60s.mp4">60s 完整功能介绍</a>
</p>

## ✨ 特性

- **21 种动态菜单栏动物**：CPU 越忙跑得越快；内置 21 种形象（猫、兔、短跑手、闪电、龙、熊猫、老虎、猎豹、狼、鹿、松鼠、袋鼠、燕子、游泳、狗、马、恐龙、青蛙、鸡、鸭、鱼）。暂停动画时显示 Logo 图标，动画定时器按需启停。
- **实时系统监控**：CPU 占用与核心拓扑、GPU 活跃度与温度（`GPU xx°C · 芯片名`）、对齐「活动监视器」的内存统计与压力状态（压力正常 / 偏高 / 紧张 + 压缩内存）、磁盘空间健康扣分与读写速率、网络上传/下载曲线、热状态。
- **媒体与隐私融合卡**：直接调节默认输出设备音量与一键静音，支持快捷跳转系统「声音」设置；基于 CoreAudio 进程对象 API，与「摄像头」「麦克风」并列显示「声音输出」占用状态及当前播放音频的应用名称。
- **外设电量**：准确区分 Mac 本机「充电中 / 电源已连接 / 使用电池」状态，并与已连接蓝牙鼠标 / 键盘电量同屏环形展示。
- **高占用进程 Top 10**：按内存 / CPU 排序展示前 10 项高占用进程；内置系统核心进程防误杀守卫；「终止」优先向 GUI 应用发送标准退出事件，「强制退出」需二次确认并采用两阶段宽限退出。
- **Home 隐藏文件管理**：扫描 Home 目录下全部隐藏文件与目录，内置 50+ 常见 dotfile 知识库，按「安全 / 谨慎 / 高危 / 禁止」四级风险标注；支持七色标签与备注、按类别 / 标签 / 关键词筛选，删除统一走废纸篓并可一键撤销，白名单缓存文件可一键安全清理；支持嵌套子项的悬停操作与右键菜单（在终端中打开、用编辑器打开、复制名称 / 路径），删除与撤销支持嵌套子项并同步父级体积。
- **软件深度卸载**：点按面板顶部「应用管理」进入独立窗口，按名称 / 占用体积 / 最近使用 / 安装时间排序，跨 `~/Library`、下划线 Bundle ID、`Vendor/Product`、`~/.*`、XDG 目录及 `/var/folders/.../T/` 扫描残余，`Group Containers` 默认按需勾选，内置高风险目录黑名单并在移除代理前自动执行 `launchctl bootout`；刷新后保留已勾选应用与文件勾选状态。
- **启动项管理**：按来源分组列出登录项、LaunchAgent 与 LaunchDaemon，一键启用 / 禁用，附项目总数与启用状态统计卡。
- **四套主题外观**：内置**深林绿（深色）**、**午夜蓝（深色）**、**晨雾白（浅色）**、**暖纸白（浅色）**四套主题，统一监控面板、卸载窗口、启动项与设置页配色，搭配全局 `4pt` 无轨道悬停超细滚动条。
- **应用列表缓存**：扫描结果缓存到本地，缓存时长可在设置中调整（默认 30 天）。
- **自动更新**：后台线程执行下载、校验、替换并重启；也可只提醒、由你决定何时安装。支持在设置页直接阅读排版后的 Markdown 更新说明，清单带 Ed25519 签名。
- **可调刷新频率**：0.5 / 1 / 2 / 5 秒四档，改动立即生效；亮屏期间常驻采集轻量核心指标（CPU / GPU / 内存 / 磁盘 / 网络 / 温度 / 电量），进程、隐私、外设等重型采集仅在面板可见时运行，休眠后自动清理曲线断层。
- **三语界面**：简体中文、繁體中文、English，可在设置中即时切换。

## 📸 界面预览

| 🖥️ 监控面板（深林绿） | 📁 Home 隐藏文件（深林绿） | 🗑️ 软件卸载（深林绿） | ⚙️ 启动项（深林绿） | ⚙️ 设置与主题 |
| --- | --- | --- | --- | --- |
| <img src="images/monitor2.png" width="180" alt="监控面板" /> | <img src="images/home3.png" width="220" alt="Home 隐藏文件" /> | <img src="images/uninstall1.png" width="220" alt="软件卸载" /> | <img src="images/start-item4.png" width="220" alt="启动项" /> | <img src="images/setting1.png" width="200" alt="设置与主题" /> |
| 实时监控、音量与隐私融合卡、Top 10 进程 | 50+ 隐藏文件知识库、四级风险标注与标签备注 | 跨目录残余扫描与逐项核对清理 | 按来源分组管理登录项与后台代理 | 21 种动物、四套主题、监测与多语言设置 |

### 🎨 四套主题外观

| 深林绿（深色） | 午夜蓝（深色） | 晨雾白（浅色） | 暖纸白（浅色） |
| --- | --- | --- | --- |
| <img src="images/monitor2.png" width="210" alt="深林绿主题监控面板" /> | <img src="images/monitor3.png" width="210" alt="午夜蓝主题监控面板" /> | <img src="images/monitor4.png" width="210" alt="晨雾白主题监控面板" /> | <img src="images/monitor1.png" width="210" alt="暖纸白主题监控面板" /> |

<details>
<summary>📂 展开查看更多主题截图（Home 隐藏文件 / 软件卸载 / 启动项）与宣传物料</summary>

#### Home 隐藏文件（四套主题）

| 深林绿（深色） | 午夜蓝（深色） | 晨雾白（浅色） | 暖纸白（浅色） |
| --- | --- | --- | --- |
| <img src="images/home3.png" width="210" alt="Home 隐藏文件 深林绿" /> | <img src="images/home4.png" width="210" alt="Home 隐藏文件 午夜蓝" /> | <img src="images/home.png" width="210" alt="Home 隐藏文件 晨雾白" /> | <img src="images/home2.png" width="210" alt="Home 隐藏文件 暖纸白" /> |

#### 软件卸载（四套主题）

| 深林绿（深色） | 午夜蓝（深色） | 晨雾白（浅色） | 暖纸白（浅色） |
| --- | --- | --- | --- |
| <img src="images/uninstall1.png" width="210" alt="软件卸载 深林绿" /> | <img src="images/uninstall2.png" width="210" alt="软件卸载 午夜蓝" /> | <img src="images/uninstall3.png" width="210" alt="软件卸载 晨雾白" /> | <img src="images/uninstall4.png" width="210" alt="软件卸载 暖纸白" /> |

#### 启动项管理（四套主题）

| 深林绿（深色） | 午夜蓝（深色） | 晨雾白（浅色） | 暖纸白（浅色） |
| --- | --- | --- | --- |
| <img src="images/start-item4.png" width="210" alt="启动项 深林绿" /> | <img src="images/start-item3.png" width="210" alt="启动项 午夜蓝" /> | <img src="images/start-item2.png" width="210" alt="启动项 晨雾白" /> | <img src="images/start-item1.png" width="210" alt="启动项 暖纸白" /> |

#### 宣传海报与视频

| 视频号横版封面（Clean Workflow） | 抖音横版封面（Dark Cinema） | 小红书横版封面（Pastel Island） |
| --- | --- | --- |
| <img src="promo/v5xs-shipinhao-cover-landscape.png" width="280" alt="v5xs 视频号横版封面" /> | <img src="promo/v5xs-douyin-cover-landscape.png" width="280" alt="v5xs 抖音横版封面" /> | <img src="promo/v5xs-xiaohongshu-cover-landscape.png" width="280" alt="v5xs 小红书横版封面" /> |

| 视频号竖版封面（3:4） | 抖音竖版封面（3:4） | 小红书竖版封面（3:4） |
| --- | --- | --- |
| <img src="promo/v5xs-shipinhao-cover-portrait.png" width="220" alt="v5xs 视频号竖版封面" /> | <img src="promo/v5xs-douyin-cover-portrait.png" width="220" alt="v5xs 抖音竖版封面" /> | <img src="promo/v5xs-xiaohongshu-cover-portrait.png" width="220" alt="v5xs 小红书竖版封面" /> |

- 🎬 [24s 横屏宣传片（视频号 · Clean Workflow）](promo/v5xs-shipinhao-24s-clean-workflow-landscape-groove.mp4)
- 🎬 [24s 暗色竖屏宣传片（抖音 · Dark Cinema）](promo/v5xs-douyin-24s-dark-cinema-portrait-synthwave.mp4)
- 🎬 [24s 浅色竖屏宣传片（小红书 · Pastel Island）](promo/v5xs-xiaohongshu-24s-pastel-island-portrait-upbeat.mp4)
- 🎬 [60s 完整功能介绍](promo/v5xs-promo-60s.mp4)

</details>

> 更多早期设计稿与可点击原型见 [docs/uninstall-design.md](docs/uninstall-design.md) 与 [docs/uninstall-prototype.html](docs/uninstall-prototype.html)（原型使用演示数据，不会移动文件）。

## 🚀 安装

### 直接运行（推荐）

从 [Releases](../../releases) 下载最新版 DMG（如 `v5xs-0.3.2-macOS-26.4-arm64.dmg`），将 v5xs 拖入“应用程序”文件夹即可。

> 首次打开可能被 Gatekeeper 拦截（当前为 ad-hoc 签名），在「系统设置 → 隐私与安全性」中允许即可。
> 已安装 `0.1.x`、`0.2.x`、`0.3.0`、`0.3.1` 或 `0.3.2` 后，后续版本可以通过应用内自动更新升级。

### 从源码构建

需要 **macOS 14+**、**Swift 6** 与对应版本的 macOS SDK。推荐使用完整版 Xcode：

```bash
swift test
swift build
./scripts/build-app.sh
open dist/v5xs.app
```

若当前机器 Command Line Tools 的编译器与 SwiftPM 库版本不匹配，可直接使用脚本（无需安装完整 Xcode）：

```bash
bash scripts/test-local.sh   # 运行测试
bash scripts/build-app.sh    # 构建 .app
open dist/v5xs.app
```

构建界面安装包（带 Applications 拖拽入口的 DMG）：

```bash
bash scripts/build-dmg.sh
```

> DMG 脚本使用 `uv` 获取 `dmgbuild`。如需指定 SDK，设置 `MACOS_SDK=/path/to/MacOSX.sdk`。

打包静态官网：

```bash
bash scripts/build-website.sh
```

产物为可直接部署的 `website/dist/`（含中英文两页与全部图片/视频资源）与压缩包 `dist/v5xs-website-<version>.zip`；脚本会自检页面引用的资源是否都存在。

## 🖱️ 使用

- **左键点击菜单栏动物**：打开 / 关闭监控面板。
- **右键点击菜单栏动物**：切换动物形象、切换四套主题外观、暂停动画、设置登录启动、检查更新、进入设置或退出。
- **点按面板顶部「应用管理」按钮（评分卡片右侧）**：打开应用管理窗口，顶部可切换 **卸载 / 启动项 / ~ 隐藏项** 三个标签页。
- **媒体与隐私卡片**：拖动滑块调节默认输出音量，点击喇叭图标一键静音，点击右侧齿轮跳转系统「声音」设置（悬停可查看当前输出设备名称）；下方同步展示摄像头、麦克风与声音输出占用应用。
- **右键菜单 → 检查更新…**：打开设置并跳到「更新」分区，同时立即检查一次；发现新版本时菜单项会直接显示版本号。
- **右键菜单 → 设置…**：打开设置窗口（总是停在「通用」页）。设置页左侧导航分为 通用 / 监测 / 更新 / 语言 / 关于。

## 🧭 数据与限制

- CPU 使用率、内存、磁盘、网络、本机电量与进程均来自实时系统数据。
- CPU 核数与性能 / 能效核拓扑来自 `ProcessInfo` / `sysctl`；GPU 核数与活跃度来自 System Profiler / `IOAccelerator`。
- CPU / GPU 温度通过已验证的 `Mac14,2` SMC 键读取，并在温度卡底部展示 `GPU xx°C · 芯片名`；其他机型或读取失败时显示 “—” 并继续展示系统热状态。
- 内存占用采用 `(internal - purgeable) + wired + compressor` 口径对齐系统「活动监视器」，并展示内存压力等级与压缩内存大小。
- 顶部状态评分由热状态、CPU 使用率、内存占用与磁盘已用比例（> 85% 时扣分）**估算**，不代表硬件诊断结果；电池状态准确区分「充电中」「电源已连接」与「使用电池」。
- 声音输出占用通过 CoreAudio 进程对象 API 实时检测当前播放音频的进程，并与摄像头 / 麦克风状态并列展示。
- 软件卸载：最近使用来自 Spotlight（不可读时显示“未知”），大小为扫描估算；关联文件会匹配当前用户 `~/Library`、下划线 Bundle ID、`Vendor/Product` 嵌套目录、`~/.*`、XDG（`~/.config`、`~/.cache`、`~/.local`）及 `/var/folders/.../T/`，自动过滤符号链接与 `~/.ssh` / `~/.git` / `~/.zshrc` 等高风险路径，`Group Containers` 与归属不明的共享文件默认不自动勾选；移除 `~/Library/LaunchAgents/*.plist` 前先执行 `launchctl bootout`，确认后移入系统废纸篓。应用列表带缓存（默认 30 天，可在设置中调整）。
- 启动项：登录项、LaunchAgent / LaunchDaemon 按来源分组展示。用户级代理可直接开关；系统级代理与守护进程需管理员权限；第三方登录项建议在“系统设置 → 通用 → 登录项”中管理。
- 高占用进程 Top 10 通过 `libproc` / `sysctl` 读取完整路径与启动时间确认身份，对非 GUI 进程同样可用；内置系统核心进程守卫（阻止误杀 `kernel_task`、`launchd`、`WindowServer`、`Dock`、`Finder`、自身及跨用户进程）。「终止」对 GUI 应用优先发送标准退出事件且不自动升级强杀；「强制退出」在二次确认后先给予 `0.8s` `SIGTERM` 宽限期，再二次校验路径与启动时间防 PID 复用误杀。**沙盒分发不能使用这些跨应用终止操作**。

## 🔄 自动更新

v5xs 可以自己下载新版、校验、替换并重启，也可以只提醒、由你决定何时安装。
**用户侧说明见 [docs/auto-update-guide.md](docs/auto-update-guide.md)。**

1. 启动后若距上次检查超过 24 小时，会在后台静默检查一次；也可在右键菜单或设置页手动触发。
2. 客户端用 `URLSession` 拉取 `Info.plist` 中 `V5XSUpdateFeedURL` 指向的 `update.json`——即每个正式版作为 **GitHub Releases 附件**发布的固定名清单（`releases/latest/download/update.json` 始终指向最新版；可用环境变量 `V5XS_UPDATE_FEED` 覆盖，便于本地联调）。
3. 清单包含版本号、构建号、最低系统版本、Markdown 发行说明、各架构安装包的 URL / 大小 / SHA-256，以及 **Ed25519 签名**。
4. 比对 `CFBundleVersion`（相等时再比语义版本号）；有新版时先验签，通过才允许安装。
5. 点「下载更新」后在后台线程执行：下载 → SHA-256 校验 → 挂载 DMG → 校验 BundleID → 复制到同卷暂存区；自动重启关闭时在版本旁点「更新并重启」，开启时则直接退出 App → 独立脚本原子替换（失败自动回滚）→ 重新启动。

更新页有三个递进开关：自动检查（默认开）、自动下载（默认关）、自动重启安装（默认关）。

发布侧用 `scripts/make-update-manifest.sh`（默认按发布 tag 生成不可变的 DMG 下载地址，并自动签名）生成清单，可配合 [.github/workflows/publish-update-feed.yml](.github/workflows/publish-update-feed.yml) 把 `update.json` 自动上传为 Release 附件。发版前需在仓库配置签名 secret，见 [docs/update-signing.md](docs/update-signing.md)；发布流程见 [docs/update-publish.md](docs/update-publish.md)；各方案对比与选型理由见 [docs/update-research.md](docs/update-research.md)。

<p align="center">
  <img src="website/assets/update-settings.png" width="420" alt="设置页的更新分区" />
</p>

**安全模型**：当前为 ad-hoc 签名，无法做真正的代码签名验证。自动更新的信任根是**内嵌在 App 里的 Ed25519 公钥**——清单必须带对应私钥签出的签名才会被接受。这样做的原因：清单里的 SHA-256 与清单本身来自同一个 HTTPS 响应，若清单源被劫持，两者可一起替换，单纯校验和毫无意义。

安装前的硬性检查（任何一项不过都不安装）：清单签名 → 包大小与 SHA-256 → 包内 BundleID → 磁盘空间 → 是否从只读位置运行 → 是否有多实例。

**已知边界**：自动更新不提供降级；`/Applications` 不可写时提示手动安装，不会静默失败。

## ✅ 测试环境

| 项目 | 版本 / 型号 |
| --- | --- |
| 操作系统 | macOS 26.4 (build 25E246) |
| 芯片 | Apple M2 (arm64) |
| 机型 | MacBook Air (Mac14,2) |
| 编译器 | Swift 6 / macOS SDK |

> 温度读取针对 `Mac14,2` SMC 键验证；其他机型或缺失数据时相关指标显示 “—”，其余功能不受影响（详见“数据与限制”）。

## 🧰 技术栈

- Swift 6 · SwiftUI · AppKit · Charts · CoreAudio
- Swift Package Manager（`Package.swift`）
- 采样：CPU / GPU / 网络按设置中的刷新频率采样（默认 1 秒，可调 0.5 / 1 / 2 / 5 秒）；温度与其余指标较慢；数据保留有界历史。
- 国际化：运行时字符串表 + SwiftUI 环境注入，切换语言无需重启。
- 更新校验：CryptoKit（Ed25519 + SHA-256）。

## 📄 License

[MIT](LICENSE) © 2026 [zhuyanwei](mailto:zyw090111@163.com)

## 🙏 致谢

- 界面设计参考 [docs/prototype.svg](docs/prototype.svg) 与 [docs/uninstall-design.md](docs/uninstall-design.md)。
- 卸载交互设计参考 [Mole](https://github.com/tw93/Mole) 的产品思路（实现独立，不依赖其代码）。

## ⭐ Star 趋势

如果你喜欢这个项目，欢迎点个 ⭐ 支持一下！增长趋势如下：

<!-- 请将下方 URL 中的 `OWNER/REPO` 替换为你实际的 GitHub 仓库路径，例如 `yourname/v5xs` -->
<p align="center">
  <a href="https://star-history.com/#zyw/v5xs&Date">
    <img src="https://api.star-history.com/svg?repos=zyw/v5xs&type=Date" alt="v5xs Star History" width="80%">
  </a>
</p>
