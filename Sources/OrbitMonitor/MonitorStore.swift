import AppKit
import Combine
import MonitorCore
import Network
import ServiceManagement

/// 菜单栏动物形象。
///
/// `rawValue` 是**持久化标识**，必须保持不变（用户已保存的选择依赖它）；
/// 界面上显示的名称一律走 `displayName`，跟随界面语言。
enum Animal: String, CaseIterable, Identifiable {
    // 只保留 Resources/Animals 里确有雪碧图的形象。
    // 之前有 fox 但没有对应图片，运行时只能退化为代码手绘，
    // 与其他动物风格不一致，已移除。
    case cat, rabbit, dog, horse, dinosaur, frog, chicken, duck, fish
    case tabbing, bolt, dragon, panda, tiger
    case cheetah, wolf, deer, squirrel, kangaroo, swallow, swimmer

    var id: String { rawValue }

    /// 跟随界面语言的显示名。
    var displayName: String {
        switch self {
        case .cat: return Strings.current(.animalCat)
        case .rabbit: return Strings.current(.animalRabbit)
        case .tabbing: return Strings.current(.animalTabbing)
        case .bolt: return Strings.current(.animalBolt)
        case .dragon: return Strings.current(.animalDragon)
        case .panda: return Strings.current(.animalPanda)
        case .tiger: return Strings.current(.animalTiger)
        case .dog: return Strings.current(.animalDog)
        case .horse: return Strings.current(.animalHorse)
        case .dinosaur: return Strings.current(.animalDinosaur)
        case .frog: return Strings.current(.animalFrog)
        case .chicken: return Strings.current(.animalChicken)
        case .duck: return Strings.current(.animalDuck)
        case .fish: return Strings.current(.animalFish)
        case .cheetah: return Strings.current(.animalCheetah)
        case .wolf: return Strings.current(.animalWolf)
        case .deer: return Strings.current(.animalDeer)
        case .squirrel: return Strings.current(.animalSquirrel)
        case .kangaroo: return Strings.current(.animalKangaroo)
        case .swallow: return Strings.current(.animalSwallow)
        case .swimmer: return Strings.current(.animalSwimmer)
        }
    }
}

enum ProcessSort: String, CaseIterable, Sendable {
    case memory, cpu
}

@MainActor
final class MonitorStore: ObservableObject {
    @Published var cpu: Double?
    @Published var memoryUsed: UInt64?
    @Published var memoryCompressed: UInt64?
    @Published var diskAvailable: Int64?
    @Published var diskTotal: Int64?
    @Published var diskRead: Double?
    @Published var diskWrite: Double?
    @Published var batteryPercentage: Int?
    @Published var batteryStatus = Strings.current(.batteryNoInfo)
    @Published var peripherals: [PeripheralBattery] = []
    @Published var processes: [ProcessReading] = []
    @Published var gpuCores: Int?
    @Published var chipName: String?
    @Published var networkType = "—"
    /// 监测页面的采样频率。改后立即重建定时器，无需重启。
    @Published var refreshRate: RefreshRate {
        didSet {
            guard oldValue != refreshRate else { return }
            UserDefaults.standard.set(refreshRate.rawValue, forKey: Self.refreshRateKey)
            configureTimer()
        }
    }
    @Published var gpuUsage: Double?
    @Published var gpuHistory: [MetricPoint] = []
    @Published var cpuTemperature: Double?
    @Published var gpuTemperature: Double?
    @Published var cpuHistory: [MetricPoint] = []
    @Published var networkHistory: [NetworkPoint] = []
    @Published var download: Double?
    @Published var upload: Double?
    @Published var animal: Animal {
        didSet { UserDefaults.standard.set(animal.rawValue, forKey: "animal") }
    }
    @Published var theme: AppTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey) }
    }
    @Published var processSort: ProcessSort = .memory
    @Published var animationPaused: Bool {
        didSet { UserDefaults.standard.set(animationPaused, forKey: "animationPaused") }
    }
    /// 已安装应用列表缓存时长（天）。改后立即写入，卸载窗口下次读取新值。
    @Published var appCacheDays: Double {
        didSet { AppListCacheSetting.set(appCacheDays) }
    }
    /// 「在终端中打开」使用的终端应用标识（Bundle ID 或自定义 `.app` 路径）。
    @Published var preferredTerminalApp: String {
        didSet { TerminalLauncher.setPreferredIdentifier(preferredTerminalApp) }
    }
    /// 「用默认编辑器打开」使用的编辑器应用标识（空串表示系统默认，否则为 Bundle ID 或 `.app` 路径）。
    @Published var preferredEditorApp: String {
        didSet { EditorLauncher.setPreferredIdentifier(preferredEditorApp) }
    }
    /// 是否每 24 小时自动检查更新。
    @Published var autoCheckUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckUpdates, forKey: "autoCheckUpdates") }
    }
    /// 发现新版本后是否自动下载（不自动安装）。
    @Published var autoDownloadUpdates: Bool {
        didSet { UserDefaults.standard.set(autoDownloadUpdates, forKey: "autoDownloadUpdates") }
    }
    /// 下载校验完成后是否自动重启安装。
    /// 默认关闭：这会让应用自行退出并重启，属于侵入性操作，应由用户显式开启。
    @Published var autoInstallUpdates: Bool {
        didSet { UserDefaults.standard.set(autoInstallUpdates, forKey: "autoInstallUpdates") }
    }
    /// 摄像头 / 麦克风 / 声音输出状态（用于面板里的「媒体与隐私」卡片）。
    @Published var micInUse = false
    @Published var micProcess: String?
    @Published var camInUse = false
    @Published var camProcess: String?
    @Published var audioOutInUse = false
    @Published var audioOutProcess: String?
    @Published var audioVolume: Double = 0
    @Published var audioMuted: Bool = false
    @Published var audioDeviceName: String?
    @Published var audioAvailable: Bool = false

    let machine = MachineDetails()
    private let sampler = SystemSampler()
    private let bluetoothMonitor = BluetoothBatteryMonitor()
    private let privacyMonitor = PrivacyMonitor()
    private let audioMonitor = AudioMonitor()
    private var reportedPeripherals: [PeripheralBattery] = []
    private var blePeripherals: [PeripheralBattery] = []
    private var timer: Timer?
    private static let refreshRateKey = "refreshRate"
    private static let legacyLowLatencyKey = "lowLatencyMode"
    private static let themeKey = "appTheme"
    private var pathMonitor: NWPathMonitor?
    private var lastSlowSample: Date?
    private var lastPanelSlowSample: Date?
    private var lastBluetoothProfilerSample: Date?
    private var lastAudioInteraction: Date?
    private var lastNonZeroAudioVolume: Double = 0.24
    private var smoothedCPU: Double?
    private var isStarted = false
    private var isPanelVisible = false
    private var isScreenSleeping = false
    private var isTrayAnimationActive = true
    private var hasLoadedGPUDetails = false
    private var isPeripheralSampling = false
    private var isProcessSampling = false

    /// 托盘动画速度变化回调：供 AppDelegate 按实际帧间隔调度定时器，避免 60Hz 空转轮询。
    var onPaceChanged: ((AnimalPace) -> Void)?

    var pace: AnimalPace {
        AnimalPace.forLoad(smoothedCPU ?? cpu ?? 0)
    }

    var thermalDescription: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: Strings.current(.thermalNominal)
        case .fair: Strings.current(.thermalFair)
        case .serious: Strings.current(.thermalSerious)
        case .critical: Strings.current(.thermalCritical)
        @unknown default: Strings.current(.unknown)
        }
    }

    var thermalLevel: ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .fair
        }
    }

    var healthScore: Int? {
        let diskUsedFraction: Double? = {
            guard let total = diskTotal, let available = diskAvailable, total > 0 else { return nil }
            return min(1, max(0, 1 - Double(available) / Double(total)))
        }()
        return HealthScore.value(
            cpu: smoothedCPU,
            memoryFraction: memoryUsed.map { Double($0) / Double(max(machine.memoryBytes, 1)) },
            thermal: thermalLevel,
            diskUsedFraction: diskUsedFraction
        )
    }

    init() {
        animal = Animal(rawValue: UserDefaults.standard.string(forKey: "animal") ?? "") ?? .cat
        theme = AppTheme(rawValue: UserDefaults.standard.string(forKey: Self.themeKey) ?? "") ?? .forestDark
        animationPaused = UserDefaults.standard.bool(forKey: "animationPaused")
        // 旧版本只有一个 lowLatencyMode 布尔开关，迁移到新的多档刷新频率后继续生效。
        // 注意先算出值再赋给属性：refreshRate 带 didSet，赋值时读取 self 会触发
        // 「used before all stored properties are initialized」，所以全程用局部变量。
        let defaults = UserDefaults.standard
        let initialRate: RefreshRate
        if let stored = defaults.string(forKey: Self.refreshRateKey) {
            initialRate = RefreshRate.stored(stored)
        } else {
            initialRate = RefreshRate.migratingFromLowLatency(
                defaults.bool(forKey: Self.legacyLowLatencyKey)
            )
            defaults.set(initialRate.rawValue, forKey: Self.refreshRateKey)
        }
        refreshRate = initialRate
        appCacheDays = AppListCacheSetting.days
        preferredTerminalApp = TerminalLauncher.preferredIdentifier
        preferredEditorApp = EditorLauncher.preferredIdentifier
        // 默认值：自动检查开、自动下载关、自动安装关。
        // 用 object(forKey:) 而不是 bool(forKey:)，以便区分「未设置」与「设为 false」。
        let hasAutoCheck = defaults.object(forKey: "autoCheckUpdates") != nil
        autoCheckUpdates = hasAutoCheck ? defaults.bool(forKey: "autoCheckUpdates") : true
        autoDownloadUpdates = defaults.bool(forKey: "autoDownloadUpdates")
        autoInstallUpdates = defaults.bool(forKey: "autoInstallUpdates")
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        bluetoothMonitor.onUpdate = { [weak self] devices in
            self?.blePeripherals = devices
            self?.updatePeripherals()
        }
        privacyMonitor.onUpdate = { [weak self] status in
            guard let self else { return }
            if self.micInUse != status.micInUse { self.micInUse = status.micInUse }
            if self.micProcess != status.micProcess { self.micProcess = status.micProcess }
            if self.camInUse != status.camInUse { self.camInUse = status.camInUse }
            if self.camProcess != status.camProcess { self.camProcess = status.camProcess }
            if self.audioOutInUse != status.audioOutInUse { self.audioOutInUse = status.audioOutInUse }
            if self.audioOutProcess != status.audioOutProcess { self.audioOutProcess = status.audioOutProcess }
        }
        // 启动时即开始轻量核心指标采样（CPU/GPU/网络/磁盘/内存/温度/电量），保证任意时刻打开面板都有连续曲线与最新数值；
        // 重型采集（ps、system_profiler、CoreBluetooth、隐私与音量监控）仍仅在面板可见时按需执行。
        sample()
        configureTimer()
    }

    /// 面板（Popover 或预览窗口）显示状态变化时切换面板专属重型采集。
    /// - 显示时：立即启用网络类型监听、蓝牙电量监听、GPU 型号读取，并刷新进程/外设/隐私/音量；
    /// - 隐藏时：停止重型采集与网络类型监听，但保持轻量核心采样持续运行，确保图表连贯不断档。
    func setPanelVisible(_ visible: Bool) {
        guard isPanelVisible != visible else { return }
        isPanelVisible = visible
        if visible {
            startPathMonitorIfNeeded()
            bluetoothMonitor.start()
            ensureGPUDetailsLoaded()
            lastPanelSlowSample = nil
            if lastSlowSample == nil {
                sample()
            } else {
                refreshPanelMetrics(at: Date())
            }
        } else {
            stopPathMonitor()
        }
    }

    /// 同步托盘动画是否处于活跃状态（未暂停且未开启系统「减弱动态效果」）。
    func setTrayAnimationActive(_ active: Bool) {
        guard isTrayAnimationActive != active else { return }
        isTrayAnimationActive = active
    }

    /// 屏幕熄屏/锁屏时彻底暂停后台采样，亮屏后自动恢复。
    func setScreenSleeping(_ sleeping: Bool) {
        guard isScreenSleeping != sleeping else { return }
        isScreenSleeping = sleeping
        configureTimer()
        if !sleeping, isStarted {
            sample()
        }
    }

    /// 按需读取一次芯片名与 GPU 核心数（内部会调用 system_profiler，避免启动即拉起子进程）。
    func ensureGPUDetailsLoaded() {
        guard !hasLoadedGPUDetails else { return }
        hasLoadedGPUDetails = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let details = SystemSampler.gpuDetails()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.gpuCores = details.cores
                self.chipName = details.chipName
            }
        }
    }

    private func startPathMonitorIfNeeded() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let label: String
            if path.status != .satisfied { label = Strings.current(.netOffline) }
            else if path.usesInterfaceType(.wifi) { label = Strings.current(.netWifi) }
            else if path.usesInterfaceType(.wiredEthernet) { label = Strings.current(.netEthernet) }
            else if path.usesInterfaceType(.cellular) { label = Strings.current(.netCellular) }
            else { label = Strings.current(.netOther) }
            Task { @MainActor [weak self] in
                guard let self, self.networkType != label else { return }
                self.networkType = label
            }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
        pathMonitor = monitor
    }

    private func stopPathMonitor() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    /// 按当前休眠状态与刷新频率（重新）创建采样定时器。
    ///
    /// 本方法无条件幂等：先失效旧定时器，再按当前频率建新的；
    /// 仅在锁屏/熄屏时停表，亮屏常驻期间持续采集轻量核心指标，保证图表连贯。
    private func configureTimer() {
        timer?.invalidate()
        timer = nil
        guard isStarted, !isScreenSleeping else { return }

        let interval = refreshRate.interval
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        // 只放宽、不收紧：允许系统合并唤醒，菜单栏常驻应用更省电。
        newTimer.tolerance = min(interval * 0.1, 0.5, interval * 0.5)
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func stop() {
        isStarted = false
        timer?.invalidate()
        timer = nil
        stopPathMonitor()
        bluetoothMonitor.onUpdate = nil
        bluetoothMonitor.stop()
        privacyMonitor.onUpdate = nil
        onPaceChanged = nil
    }

    /// 隐私状态轮询（仅在面板可见时按慢采样节拍触发）。
    private func refreshPrivacy() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.privacyMonitor.refresh()
        }
    }

    private func sample() {
        let now = Date()
        // 若因熄屏休眠等原因出现明显时间断层，先清空过旧历史点，避免图表用一条长直线跨过休眠间隙。
        let maxHistoryGap = max(refreshRate.interval * 4, 15)

        if let value = sampler.cpuUsage() {
            cpu = value
            smoothedCPU = (smoothedCPU ?? value) * 0.4 + value * 0.6
            if let last = cpuHistory.last, now.timeIntervalSince(last.time) > maxHistoryGap {
                cpuHistory.removeAll()
            }
            cpuHistory.append(MetricPoint(time: now, value: value))
            if cpuHistory.count > 60 {
                cpuHistory.removeFirst(cpuHistory.count - 60)
            }
            if isTrayAnimationActive {
                onPaceChanged?(pace)
            }
        }
        let nextGPU = SystemSampler.gpuUsage()
        if gpuUsage != nextGPU { gpuUsage = nextGPU }
        if let nextGPU {
            if let last = gpuHistory.last, now.timeIntervalSince(last.time) > maxHistoryGap {
                gpuHistory.removeAll()
            }
            gpuHistory.append(MetricPoint(time: now, value: nextGPU))
            if gpuHistory.count > 60 {
                gpuHistory.removeFirst(gpuHistory.count - 60)
            }
        } else if !gpuHistory.isEmpty {
            gpuHistory.removeAll()
        }
        if let rates = sampler.networkRates(at: now) {
            download = rates.download
            upload = rates.upload
            if let last = networkHistory.last, now.timeIntervalSince(last.time) > maxHistoryGap {
                networkHistory.removeAll()
            }
            networkHistory.append(NetworkPoint(time: now, download: rates.download, upload: rates.upload))
            if networkHistory.count > 120 {
                networkHistory.removeFirst(networkHistory.count - 120)
            }
        } else {
            if download != nil { download = nil }
            if upload != nil { upload = nil }
            if let last = networkHistory.last, now.timeIntervalSince(last.time) > 10 {
                networkHistory.removeAll()
            }
        }
        if let rates = sampler.diskRates(at: now) {
            diskRead = rates.read
            diskWrite = rates.write
        } else {
            if diskRead != nil { diskRead = nil }
            if diskWrite != nil { diskWrite = nil }
        }

        // 轻量慢指标（温度/内存/磁盘空间/本机电池）：常驻每 15 秒更新，保证打开面板时健康分与各卡片数值立即可用。
        if lastSlowSample.map({ now.timeIntervalSince($0) >= 15 }) ?? true {
            lastSlowSample = now
            let temperatures = SystemSampler.temperatures()
            if cpuTemperature != temperatures.cpu { cpuTemperature = temperatures.cpu }
            if gpuTemperature != temperatures.gpu { gpuTemperature = temperatures.gpu }
            if let mem = SystemSampler.memorySnapshot() {
                if memoryUsed != mem.usedBytes { memoryUsed = mem.usedBytes }
                if memoryCompressed != mem.compressedBytes { memoryCompressed = mem.compressedBytes }
            } else {
                if memoryUsed != nil { memoryUsed = nil }
                if memoryCompressed != nil { memoryCompressed = nil }
            }
            if let disk = SystemSampler.diskSpace() {
                if diskAvailable != disk.available { diskAvailable = disk.available }
                if diskTotal != disk.total { diskTotal = disk.total }
            } else {
                if diskAvailable != nil { diskAvailable = nil }
                if diskTotal != nil { diskTotal = nil }
            }
            if let battery = SystemSampler.battery() {
                if batteryPercentage != battery.percentage { batteryPercentage = battery.percentage }
                if batteryStatus != battery.status { batteryStatus = battery.status }
            }
        }

        if isPanelVisible {
            refreshPanelMetrics(at: now)
        }
    }

    /// 面板专属采集（音量、隐私占用、外设电量、高占用进程）：仅在面板打开时运行，避免后台拉起子进程。
    private func refreshPanelMetrics(at now: Date) {
        if lastAudioInteraction.map({ now.timeIntervalSince($0) >= 0.45 }) ?? true {
            let audio = audioMonitor.snapshot()
            if audio.volume > 0 { lastNonZeroAudioVolume = audio.volume }
            if abs(audioVolume - audio.volume) > 0.001 { audioVolume = audio.volume }
            if audioMuted != audio.isMuted { audioMuted = audio.isMuted }
            if audioDeviceName != audio.deviceName { audioDeviceName = audio.deviceName }
            if audioAvailable != audio.available { audioAvailable = audio.available }
        }
        guard lastPanelSlowSample.map({ now.timeIntervalSince($0) >= 15 }) ?? true else { return }
        lastPanelSlowSample = now
        refreshPrivacy()
        bluetoothMonitor.refresh()
        refreshPeripherals(at: now)
        refreshProcesses()
    }

    private func refreshPeripherals(at now: Date) {
        guard !isPeripheralSampling else { return }
        let includeProfiler = lastBluetoothProfilerSample.map { now.timeIntervalSince($0) >= 30 } ?? true
        if includeProfiler {
            lastBluetoothProfilerSample = now
        }
        isPeripheralSampling = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let snapshot = SystemSampler.peripheralSnapshot(includeBluetoothProfiler: includeProfiler)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isPeripheralSampling = false
                self.reportedPeripherals = snapshot.batteries
                if !snapshot.kinds.isEmpty {
                    self.bluetoothMonitor.updateKinds(snapshot.kinds)
                }
                self.updatePeripherals()
            }
        }
    }

    private func updatePeripherals() {
        var byName = Dictionary(uniqueKeysWithValues: reportedPeripherals.map { ($0.name, $0) })
        for battery in blePeripherals { byName[battery.name] = battery }
        peripherals = byName.values.sorted { $0.name < $1.name }
    }

    func setAudioVolume(_ value: Double) {
        let clamped = min(1, max(0, value))
        lastAudioInteraction = Date()
        audioVolume = clamped
        if clamped > 0 {
            lastNonZeroAudioVolume = clamped
            audioMuted = false
        }
        audioMonitor.setVolume(clamped)
    }

    func toggleAudioMute() {
        lastAudioInteraction = Date()
        if audioMuted || audioVolume <= 0.001 {
            audioMuted = false
            if audioVolume <= 0.001 {
                let target = lastNonZeroAudioVolume > 0.01 ? lastNonZeroAudioVolume : 0.24
                audioVolume = target
                audioMonitor.setVolume(target)
            }
            audioMonitor.setMuted(false)
        } else {
            if audioVolume > 0 { lastNonZeroAudioVolume = audioVolume }
            audioMuted = true
            audioMonitor.setMuted(true)
        }
    }

    func refreshProcesses(sortBy: ProcessSort? = nil) {
        if let sortBy {
            processSort = sortBy
        }
        guard !isProcessSampling else { return }
        isProcessSampling = true
        let sortByCPU = processSort == .cpu
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let current = SystemSampler.processes(sortByCPU: sortByCPU)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isProcessSampling = false
                self.processes = current
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }
}
