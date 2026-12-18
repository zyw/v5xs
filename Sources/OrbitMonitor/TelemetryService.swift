import CryptoKit
import Foundation

/// 匿名软件监测上报（Kingfisher）：仅依赖 Foundation + CryptoKit，
/// 后台异步发送，失败静默忽略，绝不阻塞启动或影响正常使用。
enum TelemetryService {
    private static let collectURL = URL(string: "https://kingfisher-api.v5ai.xin/v1/collect/app")!
    private static let appSlug = "v5xs"
    private static let saltKey = "\(appSlug).telemetry.device_salt"
    private static let dailyUsesDayKey = "\(appSlug).telemetry.daily_uses_day"
    private static let dailyUsesCountKey = "\(appSlug).telemetry.daily_uses_count"

    /// 常驻心跳间隔：6 小时（配合 10 分钟 timer tolerance，几乎零能耗）。
    private static let heartbeatInterval: TimeInterval = 6 * 3_600
    /// 功能使用上报最小发送间隔：60 秒内的连续操作合并为一次上报，避免刷接口。
    private static let featureUseCooldown: TimeInterval = 60

    @MainActor private static var heartbeatTimer: Timer?
    @MainActor private static var lastHeartbeatAt: Date?
    @MainActor private static var lastHeartbeatDay: String?
    @MainActor private static var lastFeatureUseSentAt: Date?
    @MainActor private static var pendingFeatureFlushTask: Task<Void, Never>?
    @MainActor private static var isScreenSleeping = false

    private static func deviceHash() -> String {
        let defaults = UserDefaults.standard
        var salt = defaults.string(forKey: saltKey) ?? ""
        if salt.isEmpty {
            salt = UUID().uuidString
            defaults.set(salt, forKey: saltKey)
        }
        let digest = SHA256.hash(data: Data("\(appSlug)-device-v1:\(salt):macos".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 当日日期键（本地时区 yyyy-MM-dd），用于按天统计 daily_uses 与跨天心跳。
    private static func todayKey(for date: Date = Date()) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// 读取当日已累计的使用次数（至少为 1）。
    @MainActor
    private static func currentDailyUses() -> Int {
        let defaults = UserDefaults.standard
        let today = todayKey()
        guard defaults.string(forKey: dailyUsesDayKey) == today else { return 1 }
        return max(1, defaults.integer(forKey: dailyUsesCountKey))
    }

    /// 递增当日使用次数并返回最新值。
    @MainActor
    private static func incrementDailyUses() -> Int {
        let defaults = UserDefaults.standard
        let today = todayKey()
        let next: Int
        if defaults.string(forKey: dailyUsesDayKey) == today {
            next = max(0, defaults.integer(forKey: dailyUsesCountKey)) + 1
        } else {
            defaults.set(today, forKey: dailyUsesDayKey)
            next = 1
        }
        defaults.set(next, forKey: dailyUsesCountKey)
        return next
    }

    // MARK: - 生命周期与埋点入口

    /// 启动时调用：发送 launch 事件并开启低功耗常驻心跳。
    @MainActor
    static func start() {
        let now = Date()
        lastHeartbeatAt = now
        lastHeartbeatDay = todayKey(for: now)
        send("launch", dailyUses: currentDailyUses())
        scheduleHeartbeatTimer()
    }

    /// 退出前调用：清理定时器与未触发的合并上报任务。
    @MainActor
    static func stop() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        pendingFeatureFlushTask?.cancel()
        pendingFeatureFlushTask = nil
    }

    /// 同步锁屏/唤醒状态：锁屏期间跳过心跳，唤醒后若已跨天或超过心跳间隔则补发一次。
    @MainActor
    static func setScreenSleeping(_ sleeping: Bool) {
        isScreenSleeping = sleeping
        if !sleeping {
            sendHeartbeatIfNeeded()
        }
    }

    /// 记录一次核心功能使用（自动累计当日 daily_uses 并做 60 秒节流合并）。
    @MainActor
    static func recordFeatureUse() {
        let count = incrementDailyUses()
        let now = Date()
        if let last = lastFeatureUseSentAt, now.timeIntervalSince(last) < featureUseCooldown {
            guard pendingFeatureFlushTask == nil else { return }
            let remaining = max(1, featureUseCooldown - now.timeIntervalSince(last))
            pendingFeatureFlushTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                guard !Task.isCancelled else { return }
                pendingFeatureFlushTask = nil
                lastFeatureUseSentAt = Date()
                send("feature_use", dailyUses: currentDailyUses())
            }
            return
        }
        pendingFeatureFlushTask?.cancel()
        pendingFeatureFlushTask = nil
        lastFeatureUseSentAt = now
        send("feature_use", dailyUses: count)
    }

    @MainActor
    private static func scheduleHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        let timer = Timer(timeInterval: heartbeatInterval, repeats: true) { _ in
            MainActor.assumeIsolated {
                sendHeartbeatIfNeeded()
            }
        }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    @MainActor
    private static func sendHeartbeatIfNeeded() {
        guard !isScreenSleeping else { return }
        let now = Date()
        let today = todayKey(for: now)
        let crossedDay = lastHeartbeatDay != today
        let intervalElapsed = lastHeartbeatAt.map { now.timeIntervalSince($0) >= heartbeatInterval } ?? true
        guard crossedDay || intervalElapsed else { return }

        lastHeartbeatAt = now
        lastHeartbeatDay = today
        send("heartbeat", dailyUses: currentDailyUses())
    }

    // MARK: - 底层上报

    /// eventType: install | launch | heartbeat | feature_use
    static func send(_ eventType: String = "launch", dailyUses: Int = 1) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let v = ProcessInfo.processInfo.operatingSystemVersion

        let payload: [String: Any] = [
            "app_slug": appSlug,
            "device_hash": deviceHash(),
            "os": "macos",
            "os_version": "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)",
            "app_version": version,
            "event_type": eventType,
            "daily_uses": dailyUses,
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }

        var request = URLRequest(url: collectURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 4
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("V5XS/\(version)", forHTTPHeaderField: "User-Agent")
        request.httpBody = body
        URLSession.shared.dataTask(with: request) { _, _, _ in }.resume()
    }
}
