import AppKit
import Charts
import MonitorCore
import SwiftUI

@MainActor
private enum MonitorByteFormatter {
    private static let memory: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .memory
        return f
    }()
    private static let file: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()
    private static let binary: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .binary
        return f
    }()

    static func memoryString(_ bytes: Int64) -> String { memory.string(fromByteCount: bytes) }
    static func fileString(_ bytes: Int64) -> String { file.string(fromByteCount: bytes) }
    static func binaryString(_ bytes: Int64) -> String { binary.string(fromByteCount: bytes) }
}

struct MonitorPanel: View {
    @ObservedObject var store: MonitorStore
    @ObservedObject var updates: UpdateChecker
    @ObservedObject var updateFlow: UpdateFlow
    @Environment(\.localization) private var loc
    @Environment(\.appTheme) private var theme
    let onOpenSettings: () -> Void
    let onOpenUpdateSettings: () -> Void
    let onOpenUninstaller: () -> Void
    @State private var headerHovering = false
    private var chartPoints: [NetworkPoint] {
        let start = Date().addingTimeInterval(-60)
        return store.networkHistory.filter { $0.time >= start }
    }

    private var p: ThemePalette { theme.palette }

    private var hasAvailableUpdate: Bool {
        if updateFlow.isReadyToRestart { return true }
        if case .available = updates.state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            HStack(spacing: 7) {
                cpuCard
                gpuCard
            }
            HStack(spacing: 7) {
                memoryCard
                diskCard
            }
            HStack(alignment: .top, spacing: 7) {
                networkCard
                thermalCard
            }
            batteryCard
            mediaPrivacyCard
            processCard
            HStack(spacing: 6) {
                Button(loc.t(.settings), action: onOpenSettings)
                    .foregroundStyle(p.ink)
                if hasAvailableUpdate {
                    Button(action: onOpenUpdateSettings) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(updateFlow.isReadyToRestart ? p.accent : p.amber)
                                .frame(width: 6, height: 6)
                            Text(loc.t(updateFlow.isReadyToRestart ? .updateBadgeReady : .updateBadgeAvailable))
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(updateFlow.isReadyToRestart ? p.accent : p.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (updateFlow.isReadyToRestart ? p.accent : p.amber).opacity(0.14),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                // 版本号与刷新频率都会变，用 %@ 占位让各语言自行排版。
                Text(loc.t(.footerFormat,
                           updates.currentVersionText,
                           store.refreshRate.shortDescription))
                    .foregroundStyle(p.muted)
                Spacer()
                Button(loc.t(.quit)) { NSApp.terminate(nil) }
                    .foregroundStyle(p.ink)
            }
            .font(.system(size: 10))
            .buttonStyle(.plain)
            .padding(.horizontal, 5)
        }
        .padding(10)
        .frame(width: 430, alignment: .top)
        .foregroundStyle(p.ink)
        .background(p.background)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: healthSymbol(for: store.healthScore))
                        .font(.system(size: 22))
                        .foregroundStyle(healthColor(for: store.healthScore))
                    Text(store.healthScore.map(String.init) ?? "—")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    Text(store.healthScore.map(HealthScore.label(for:)) ?? loc.t(.healthCollecting))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(p.muted)
                }
                Spacer()
                Button(action: onOpenUninstaller) {
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(loc.t(.appManagerShort))
                            .font(.system(size: 10, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(headerHovering ? p.accentOnFill : p.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        headerHovering ? p.accent : p.accent.opacity(0.14),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 5) {
                badge(store.chipName ?? loc.t(.chipUnknown))
                badge("\(store.machine.memoryBytes / 1_073_741_824) GB")
                let version = ProcessInfo.processInfo.operatingSystemVersion
                badge("macOS \(version.majorVersion).\(version.minorVersion)")
                let uptime = store.machine.bootTime.flatMap {
                    UptimeText.describe(seconds: Date().timeIntervalSince($0))
                } ?? loc.t(.notAvailable)
                badge(uptime)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(p.card, in: RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(headerHovering ? p.accent.opacity(0.55) : p.line.opacity(theme.isDark ? 0 : 0.6), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 13))
        .onTapGesture { onOpenUninstaller() }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { headerHovering = hovering }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(loc.t(.openUninstallerHint))
        .help(loc.t(.uninstallHint))
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.system(size: 9, weight: .medium))
            .foregroundStyle(p.badgeFg)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(p.badgeBg, in: RoundedRectangle(cornerRadius: 5))
    }

    private var cpuCard: some View {
        MetricCard(title: loc.t(.cpu), accessory: cpuCoreText) {
            Text(store.cpu.map { "\(Int($0.rounded()))%" } ?? loc.t(.notAvailable))
                .font(.system(size: 25, weight: .bold, design: .rounded))
            Chart(store.cpuHistory.suffix(60)) { point in
                LineMark(x: .value(loc.t(.timeAxis), point.time),
                         y: .value(loc.t(.usageAxis), point.value))
                    .foregroundStyle(p.accent)
                    .interpolationMethod(.catmullRom)
            }
            .chartYScale(domain: 0...100)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 21)
        }
    }

    private var cpuCoreText: String {
        if let performance = store.machine.performanceCores,
           let efficiency = store.machine.efficiencyCores {
            return loc.t(.coresPerfEff, store.machine.cpuCores, performance, efficiency)
        }
        return loc.t(.coresLabel, store.machine.cpuCores)
    }

    private var gpuCard: some View {
        MetricCard(title: loc.t(.gpuActivity),
                   accessory: store.gpuCores.map { loc.t(.coresLabel, $0) } ?? loc.t(.gpuCoresUnknown)) {
            Text(store.gpuUsage.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: 25, weight: .bold, design: .rounded))
            if store.gpuUsage != nil {
                Chart(store.gpuHistory) { point in
                    LineMark(x: .value(loc.t(.timeAxis), point.time),
                             y: .value(loc.t(.usageAxis), point.value))
                        .foregroundStyle(p.blue)
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 21)
                .accessibilityLabel(loc.t(.gpuActivityHistory))
            } else {
                Text(loc.t(.gpuNotAvailable))
                    .font(.system(size: 9))
                    .foregroundStyle(p.muted)
                    .frame(maxWidth: .infinity, minHeight: 21, alignment: .bottomLeading)
                    .lineLimit(2)
            }
        }
    }

    private var memoryFraction: Double {
        min(Double(store.memoryUsed ?? 0) / Double(max(store.machine.memoryBytes, 1)), 1)
    }

    private var memoryPressureText: String {
        if memoryFraction >= 0.90 { return loc.t(.memoryPressureHigh) }
        if memoryFraction >= 0.75 { return loc.t(.memoryPressureElevated) }
        return loc.t(.memoryPressureNormal)
    }

    private var memoryCard: some View {
        let percent = Int((memoryFraction * 100).rounded())
        let compressedText = MonitorByteFormatter.memoryString(Int64(store.memoryCompressed ?? 0))
        let totalText = MonitorByteFormatter.memoryString(Int64(store.machine.memoryBytes))
        return MetricCard(
            title: loc.t(.memory),
            accessory: store.memoryUsed == nil ? "" : memoryPressureText,
            accessoryColor: usageColor(fraction: memoryFraction, normal: p.accent)
        ) {
            Text(store.memoryUsed.map { MonitorByteFormatter.memoryString(Int64($0)) } ?? "—")
                .font(.system(size: 19, weight: .bold, design: .rounded))
            ProgressView(value: memoryFraction)
                .tint(usageColor(fraction: memoryFraction, normal: p.accent))
                .controlSize(.mini)
            HStack(spacing: 4) {
                Text(store.memoryCompressed != nil
                     ? loc.t(.memoryCompressedSummary, compressedText, percent)
                     : loc.t(.totalLabel, totalText))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                if store.memoryCompressed != nil {
                    Text(loc.t(.totalLabel, totalText))
                        .lineLimit(1)
                }
            }
            .font(.system(size: 9))
            .foregroundStyle(p.muted)
        }
    }

    private var diskCard: some View {
        MetricCard(title: loc.t(.freeSpace), accessory: store.diskTotal.map {
            loc.t(.totalLabel, MonitorByteFormatter.fileString($0))
        } ?? loc.t(.totalLabel, loc.t(.notAvailable)), symbol: "internaldrive") {
            Text(store.diskAvailable.map { MonitorByteFormatter.fileString($0) } ?? "—")
                .font(.system(size: 19, weight: .bold, design: .rounded))
            ProgressView(value: diskUsedFraction)
                .tint(usageColor(fraction: diskUsedFraction, normal: p.blue))
                .controlSize(.mini)
                .accessibilityLabel(loc.t(.diskUsedA11y))
                .accessibilityValue("\(Int(diskUsedFraction * 100))%")
            HStack(spacing: 4) {
                Text(loc.t(.readWrite, rate(store.diskRead), rate(store.diskWrite)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                Text(loc.t(.diskUsedPercent, Int((diskUsedFraction * 100).rounded())))
                    .foregroundStyle(usageColor(fraction: diskUsedFraction, normal: p.muted))
                    .lineLimit(1)
            }
            .font(.system(size: 9))
            .foregroundStyle(p.muted)
        }
    }

    private var diskUsedFraction: Double {
        guard let total = store.diskTotal, let available = store.diskAvailable, total > 0 else { return 0 }
        return min(1, max(0, 1 - Double(available) / Double(total)))
    }

    private var networkCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "globe").foregroundStyle(p.blue)
                Text(loc.t(.network)).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                Spacer()
                badge(store.networkType)
            }
            Text(rate(store.download))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityLabel(loc.t(.downloadRateA11y, rate(store.download)))
            if chartPoints.isEmpty {
                Text(loc.t(.waitingNetwork))
                    .font(.system(size: 9))
                    .foregroundStyle(p.muted)
                    .frame(maxWidth: .infinity, minHeight: 30)
            } else {
                Chart {
                    ForEach(chartPoints) { point in
                        LineMark(x: .value(loc.t(.timeAxis), point.time),
                                 y: .value(loc.t(.downloadAxis), point.download))
                            .foregroundStyle(p.accent)
                        LineMark(x: .value(loc.t(.timeAxis), point.time),
                                 y: .value(loc.t(.uploadAxis), point.upload))
                            .foregroundStyle(p.blue)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: true))
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 30)
                .accessibilityLabel(loc.t(.networkCurveA11y))
            }
            HStack {
                Text(loc.t(.uploadRate, rate(store.upload)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    HStack(spacing: 3) {
                        Circle().fill(p.accent).frame(width: 5, height: 5)
                        Text(loc.t(.download))
                    }
                    HStack(spacing: 3) {
                        Circle().fill(p.blue).frame(width: 5, height: 5)
                        Text(loc.t(.upload))
                    }
                }
                .lineLimit(1)
            }
            .font(.system(size: 9))
            .foregroundStyle(p.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 98, alignment: .topLeading)
        .panel()
    }

    private var thermalCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "thermometer.medium").foregroundStyle(tempColor(celsius: store.cpuTemperature))
                Text(loc.t(.temperature)).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                Spacer()
                badge(store.thermalDescription)
            }
            Text(temperature(store.cpuTemperature))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .accessibilityLabel(loc.t(.cpuTempA11y, temperature(store.cpuTemperature)))
            ProgressView(value: min(max((store.cpuTemperature ?? 0) / 110, 0), 1))
                .tint(tempColor(celsius: store.cpuTemperature))
                .controlSize(.mini)
                .frame(height: 30)
                .accessibilityLabel(loc.t(.cpuTempRatioA11y))
                .accessibilityValue(temperature(store.cpuTemperature))
            Text(loc.t(.footerFormat, loc.t(.gpuTempFormat, temperature(store.gpuTemperature)),
                        store.chipName ?? loc.t(.notAvailable)))
                .font(.system(size: 9))
                .foregroundStyle(p.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 98, alignment: .topLeading)
        .panel()
    }

    /// 方向 B 媒体与隐私融合卡：上方音量滑块/静音/声音设置入口，下方摄像头/麦克风/声音输出三态监控。
    private var mediaPrivacyCard: some View {
        let displayedVolume = store.audioMuted ? 0 : store.audioVolume
        let audioOutActive = store.audioOutInUse && !store.audioMuted
        let audioOutText: String = {
            if store.audioMuted { return loc.t(.audioMuted) }
            if store.audioOutInUse { return store.audioOutProcess ?? loc.t(.otherProcess) }
            return loc.t(.privacyIdle)
        }()
        return VStack(spacing: 8) {
            HStack(spacing: 9) {
                Button {
                    store.toggleAudioMute()
                } label: {
                    Image(systemName: speakerSymbol(volume: store.audioVolume, muted: store.audioMuted))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle((store.audioMuted || store.audioVolume <= 0.001) ? p.danger : p.ink)
                        .frame(width: 24, height: 22)
                        .background(p.badgeBg, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(!store.audioAvailable)
                .help(loc.t(.audioMuteTooltip))

                VolumeSlider(
                    value: displayedVolume,
                    enabled: store.audioAvailable,
                    fillColor: p.accent,
                    trackColor: p.ringTrack
                ) { newValue in
                    store.setAudioVolume(newValue)
                }

                Text("\(Int((displayedVolume * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(p.muted)
                    .frame(width: 34, alignment: .trailing)

                Button {
                    AudioMonitor.openSoundSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(p.muted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(loc.t(.audioSettingsTooltip, store.audioDeviceName ?? loc.t(.audioUnknownDevice)))
            }
            .opacity(store.audioAvailable ? 1 : 0.45)

            Divider().overlay(p.line)

            HStack(spacing: 8) {
                privacySensorCell(
                    title: loc.t(.privacyCamera),
                    subtitle: store.camInUse ? (store.camProcess ?? loc.t(.privacyInUseByOther)) : loc.t(.privacyIdle),
                    active: store.camInUse,
                    activeColor: p.blue
                )
                Rectangle().fill(p.line).frame(width: 1, height: 26)
                privacySensorCell(
                    title: loc.t(.privacyMicrophone),
                    subtitle: store.micInUse ? (store.micProcess ?? loc.t(.privacyInUseByOther)) : loc.t(.privacyIdle),
                    active: store.micInUse,
                    activeColor: p.amber
                )
                Rectangle().fill(p.line).frame(width: 1, height: 26)
                privacySensorCell(
                    title: loc.t(.audioOutput),
                    subtitle: audioOutText,
                    active: audioOutActive || store.audioMuted,
                    activeColor: store.audioMuted ? p.danger : p.accent
                )
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(p.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(theme.isDark ? .clear : p.line.opacity(0.6), lineWidth: 1)
        )
    }

    private func privacySensorCell(
        title: String,
        subtitle: String,
        active: Bool,
        activeColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle()
                    .fill(active ? activeColor : p.ringTrack)
                    .frame(width: 6.5, height: 6.5)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(active ? activeColor : p.muted)
                    .lineLimit(1)
            }
            Text(subtitle)
                .font(.system(size: 9))
                .foregroundStyle(active ? p.ink : p.muted)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func speakerSymbol(volume: Double, muted: Bool) -> String {
        if muted || volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private var batteryCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(loc.t(.battery)).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                Spacer()
                Text(loc.t(.localAndPeripherals))
                    .font(.system(size: 9))
                    .foregroundStyle(p.muted)
            }
            Divider().overlay(p.line)
            // 垂直居中：两个电量环与左侧 MacBook 区块按中心线对齐，
            // 间距固定 14pt，避免环体缩小后挤在一起。
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MacBook").font(.system(size: 10)).foregroundStyle(p.muted)
                    Text(store.batteryPercentage.map { "\($0)%" } ?? loc.t(.notAvailable))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(batteryColor(percent: store.batteryPercentage, fallback: p.ink))
                    Text(store.batteryStatus).font(.system(size: 9)).foregroundStyle(p.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Divider().frame(height: 44)
                HStack(spacing: 14) {
                    BatteryRing(symbol: "magicmouse.fill", name: loc.t(.mouse),
                                percentage: peripheral(kind: .mouse)?.percentage)
                    BatteryRing(symbol: "keyboard.fill", name: loc.t(.keyboard),
                                percentage: peripheral(kind: .keyboard)?.percentage)
                }
                .fixedSize()
                // 环缩小后右侧会多出空白，稍加右内边距让整体在卡片里居中。
                .padding(.trailing, 4)
            }
            // 显式指定居中，不依赖 HStack 默认对齐，避免日后改动布局时环体又被顶高。
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .panel()
    }

    private func peripheral(kind: PeripheralBattery.Kind) -> PeripheralBattery? {
        store.peripherals.first { $0.kind == kind }
    }

    private var processCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            // 与 ProcessRow 保持同一套水平内边距与列间距，否则「内存 / CPU」
            // 表头会和下面的数值列错开 5pt。
            HStack(spacing: 5) {
                Text(loc.t(.highUsageProcesses)).font(.system(size: 11, weight: .semibold))
                Spacer()
                Button {
                    store.refreshProcesses(sortBy: .memory)
                } label: {
                    Text(loc.t(.memoryColumn) + (store.processSort == .memory ? " ↓" : ""))
                        .foregroundStyle(store.processSort == .memory ? p.accent : p.muted)
                        .fontWeight(store.processSort == .memory ? .semibold : .regular)
                        .frame(width: 70, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    store.refreshProcesses(sortBy: .cpu)
                } label: {
                    Text(loc.t(.cpuColumn) + (store.processSort == .cpu ? " ↓" : ""))
                        .foregroundStyle(store.processSort == .cpu ? p.accent : p.muted)
                        .fontWeight(store.processSort == .cpu ? .semibold : .regular)
                        .frame(width: 48, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { store.refreshProcesses() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                    .font(.system(size: 9))
                    .buttonStyle(.plain)
                    .foregroundStyle(p.accent)
                    .frame(width: 22)
                    .accessibilityLabel(loc.t(.refreshProcessList))
            }
            .font(.system(size: 9))
            .foregroundStyle(p.muted)
            .padding(.horizontal, 5)
            if store.processes.isEmpty {
                Text(loc.t(.processListUnavailable))
                    .font(.system(size: 10))
                    .foregroundStyle(p.dim)
                    .padding(.horizontal, 5)
            } else {
                ThinScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(store.processes) { process in
                            ProcessRow(process: process) { store.refreshProcesses() }
                        }
                    }
                }
                .frame(height: 122)
            }
        }
        .panel()
    }

    private func rate(_ bytes: Double?) -> String {
        guard let bytes else { return "—" }
        return "\(MonitorByteFormatter.binaryString(Int64(bytes)))/s"
    }

    private func temperature(_ celsius: Double?) -> String {
        celsius.map { "\(Int($0.rounded()))°C" } ?? "—"
    }

    private func usageColor(fraction: Double, normal: Color) -> Color {
        if fraction >= 0.90 { return p.danger }
        if fraction >= 0.75 { return p.amber }
        return normal
    }

    private func tempColor(celsius: Double?) -> Color {
        guard let celsius else { return p.accent }
        if celsius >= 85 { return p.danger }
        if celsius >= 70 { return p.amber }
        return p.accent
    }

    private func batteryColor(percent: Int?, fallback: Color) -> Color {
        guard let percent else { return fallback }
        if percent <= 20 { return p.danger }
        if percent <= 35 { return p.amber }
        return fallback
    }

    private func healthSymbol(for score: Int?) -> String {
        guard let score else { return "sun.max.fill" }
        if score >= 80 { return "sun.max.fill" }
        if score >= 60 { return "sun.haze.fill" }
        return "exclamationmark.triangle.fill"
    }

    private func healthColor(for score: Int?) -> Color {
        guard let score else { return p.amber }
        if score >= 80 { return p.accent }
        if score >= 60 { return p.amber }
        return p.danger
    }
}

private struct VolumeSlider: View {
    let value: Double
    let enabled: Bool
    let fillColor: Color
    let trackColor: Color
    let onChange: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let clamped = min(1, max(0, value))
            let thumbSize: CGFloat = 15
            let usableWidth = max(width - thumbSize, 1)
            let fillWidth = max(thumbSize * 0.5, clamped * usableWidth + thumbSize * 0.5)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(height: 7)
                Capsule()
                    .fill(fillColor)
                    .frame(width: clamped <= 0.001 ? 0 : fillWidth, height: 7)
                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1)
                    .offset(x: clamped * usableWidth)
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard enabled else { return }
                        let raw = (gesture.location.x - thumbSize / 2) / usableWidth
                        onChange(min(1, max(0, raw)))
                    }
            )
        }
        .frame(height: 18)
    }
}

private struct MetricCard<Content: View>: View {
    let title: String
    let accessory: String
    var accessoryColor: Color? = nil
    var symbol: String? = nil
    @ViewBuilder let content: Content
    @Environment(\.appTheme) private var theme

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11))
                        .foregroundStyle(p.blue)
                }
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                Spacer(minLength: 1)
                Text(accessory)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(accessoryColor ?? p.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }
}

private struct BatteryRing: View {
    let symbol: String
    let name: String
    let percentage: Int?

    /// 环体直径。原来 49pt 会把整块电量区顶到上方的分隔线上，
    /// 收到 34pt 后与外设文字行、左侧 MacBook 百分比在视觉上齐平。
    private let diameter: CGFloat = 34
    private let lineWidth: CGFloat = 4
    @Environment(\.localization) private var loc
    @Environment(\.appTheme) private var theme

    private var ringColor: Color {
        let p = theme.palette
        guard let percentage else { return p.accent }
        if percentage <= 15 { return p.danger }
        if percentage <= 30 { return p.amber }
        return p.accent
    }

    var body: some View {
        let p = theme.palette
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(p.ringTrack, lineWidth: lineWidth)
                if let percentage {
                    Circle()
                        .trim(from: 0, to: CGFloat(percentage) / 100)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(p.ink.opacity(0.82))
            }
            .frame(width: diameter, height: diameter)
            Text("\(name) \(percentage.map { "\($0)%" } ?? loc.t(.notAvailable))")
                .font(.system(size: 9))
                .foregroundStyle(p.muted)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loc.t(.batteryPercentA11y,
                                    name,
                                    percentage.map { "\($0)%" } ?? loc.t(.unknown)))
    }
}

private struct ProcessRow: View {
    let process: ProcessReading
    let onAction: @MainActor @Sendable () -> Void
    @State private var hovering = false
    @Environment(\.localization) private var loc
    @Environment(\.appTheme) private var theme

    /// CPU 超过阈值时才用琥珀色提醒；其余连同进程名一起走暗色，整体压低亮度。
    private var cpuColor: Color {
        let p = theme.palette
        return process.cpuPercent > 50 ? p.amber : p.dim
    }

    var body: some View {
        let p = theme.palette
        HStack(spacing: 5) {
            Text(process.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(hovering ? p.accent : p.dim)
            Spacer(minLength: 4)
            Text(MonitorByteFormatter.memoryString(Int64(process.memoryBytes)))
                .frame(width: 70, alignment: .trailing)
                .foregroundStyle(p.dim)
            Text(String(format: "%.1f%%", process.cpuPercent))
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(cpuColor)
            Menu {
                Button(loc.t(.revealInFinder)) { ProcessActions.reveal(process) }
                Button(loc.t(.copyProcessName)) { ProcessActions.copy(process.name) }
                Button(loc.t(.copyPID)) { ProcessActions.copy("\(process.pid)") }
                Divider()
                // 用 ProcessInspector（libproc）判断可用性：NSRunningApplication 对
                // 非 GUI 进程恒为 nil，曾导致进程榜里绝大多数条目无法操作。
                Button(loc.t(.terminate)) {
                    ProcessActions.terminate(process, force: false, onComplete: onAction)
                }
                .disabled(!ProcessActions.canTerminate(process))
                Button(loc.t(.forceQuit) + "…", role: .destructive) {
                    ProcessActions.terminate(process, force: true, onComplete: onAction)
                }
                .disabled(!ProcessActions.canTerminate(process))
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 22, height: 18)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 22)
            // 悬停时才点亮操作入口；非悬停保持克制，避免整列图标抢视线。
            .foregroundStyle(hovering ? p.accent : p.dim)
            .opacity(hovering ? 1 : 0.7)
            .accessibilityLabel(loc.t(.processMenuLabel, process.name))
        }
        .font(.system(size: 10, weight: .medium))
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        // 悬停高亮：整行铺满可命中区域，避免只有文字部分响应鼠标。
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(hovering ? p.rowHover : Color.clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 5))
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct PanelCardModifier: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        let p = theme.palette
        content
            .padding(9)
            .background(p.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(theme.isDark ? .clear : p.line.opacity(0.6), lineWidth: 1)
            )
    }
}

private extension View {
    func panel() -> some View {
        modifier(PanelCardModifier())
    }
}

/// 设置页的分区。项目变多后单页 Form 会很长，改为左侧导航 + 右侧内容。
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, monitoring, update, language, about
    var id: String { rawValue }

    func title(_ loc: Localization) -> String {
        switch self {
        case .general: return loc.t(.settingsGeneral)
        case .monitoring: return loc.t(.settingsMonitoring)
        case .update: return loc.t(.settingsUpdate)
        case .language: return loc.t(.settingsLanguage)
        case .about: return loc.t(.settingsAbout)
        }
    }

    /// 导航项图标，便于快速定位。
    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .monitoring: return "waveform.path.ecg"
        case .update: return "arrow.triangle.2.circlepath"
        case .language: return "globe"
        case .about: return "info.circle"
        }
    }

    /// 导航项在图标的主题色。与整体深色风格保持一致：未选中时以主题色勾勒，
    /// 选中时落在蓝色高亮上转白。浅色/深色下都可读。
    var tint: Color {
        switch self {
        case .general: return Color(red: 0.52, green: 0.75, blue: 0.92)   // 蓝
        case .monitoring: return Color(red: 0.57, green: 0.86, blue: 0.72) // mint
        case .update: return Color(red: 0.96, green: 0.78, blue: 0.52)     // amber
        case .language: return Color(red: 0.62, green: 0.79, blue: 0.67)   // 青
        case .about: return Color(red: 0.64, green: 0.71, blue: 0.67)      // muted
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var section: SettingsSection = .general
}

struct SettingsPanel: View {
    @ObservedObject var store: MonitorStore
    @ObservedObject var updates: UpdateChecker
    @ObservedObject var localization: Localization
    @ObservedObject var flow: UpdateFlow
    /// 当前选中的分区。由外部持有（ObservableObject），
    /// 这样「检查更新」可以从菜单直接跳到「更新」页，切换侧栏也能立即重绘。
    @ObservedObject var navigation: SettingsNavigation
    @State private var launchAtLoginError: String?

    private var cacheDays: Int { Int(store.appCacheDays.rounded()) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            content
        }
        .frame(minWidth: 560, idealWidth: 620, maxWidth: .infinity,
               minHeight: 380, idealHeight: 440, maxHeight: .infinity)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsSection.allCases) { section in
                SidebarRow(section: section,
                           isSelected: navigation.section == section,
                           title: section.title(localization)) {
                    navigation.section = section
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 178)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    /// 右侧内容随选中分区切换；每个分区各自是一个 grouped Form。
    @ViewBuilder
    private var content: some View {
        switch navigation.section {
        case .general: generalPage
        case .monitoring: monitoringPage
        case .update: updatePage
        case .language: languagePage
        case .about: aboutPage
        }
    }

    private var generalPage: some View {
        Form {
            Section {
                Picker(localization.t(.menuBarAnimal), selection: $store.animal) {
                    // 显示本地化名称，tag 仍然是持久化标识
                    ForEach(Animal.allCases) { animal in
                        Text(animal.displayName).tag(animal)
                    }
                }
                Toggle(localization.t(.pauseAnimation), isOn: $store.animationPaused)
                Text(localization.t(.pauseAnimationHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(localization.t(.launchAtLogin), isOn: Binding(
                    get: { store.launchAtLogin },
                    set: { enabled in
                        do {
                            try store.setLaunchAtLogin(enabled)
                        } catch {
                            launchAtLoginError = localization.t(.cannotChangeLogin, error.localizedDescription)
                        }
                    }
                ))
                Text(localization.t(.launchAtLoginHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                let terminals = TerminalLauncher.availableTerminals(includingSelected: store.preferredTerminalApp)
                HStack {
                    Picker(localization.t(.settingsTerminalApp), selection: $store.preferredTerminalApp) {
                        ForEach(terminals) { terminal in
                            Text(terminal.name).tag(terminal.id)
                        }
                    }
                    Button(localization.t(.settingsTerminalChooseOther)) {
                        if let picked = TerminalLauncher.pickCustomTerminalApp() {
                            store.preferredTerminalApp = picked
                        }
                    }
                    .controlSize(.small)
                }
                Text(localization.t(.settingsTerminalAppHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let editors = EditorLauncher.availableEditors(includingSelected: store.preferredEditorApp)
                HStack {
                    Picker(localization.t(.settingsEditorApp), selection: $store.preferredEditorApp) {
                        Text(localization.t(.settingsEditorSystemDefault)).tag(EditorLauncher.systemDefaultID)
                        ForEach(editors) { editor in
                            Text(editor.name).tag(editor.id)
                        }
                    }
                    Button(localization.t(.settingsTerminalChooseOther)) {
                        if let picked = EditorLauncher.pickCustomEditorApp() {
                            store.preferredEditorApp = picked
                        }
                    }
                    .controlSize(.small)
                }
                Text(localization.t(.settingsEditorAppHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(localization.t(.themeLabel)) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(AppTheme.allCases) { item in
                        ThemeOptionCard(
                            theme: item,
                            title: item.displayName(localization),
                            isSelected: store.theme == item
                        ) {
                            store.theme = item
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .alert(localization.t(.operationFailed), isPresented: Binding(
            get: { launchAtLoginError != nil },
            set: { if !$0 { launchAtLoginError = nil } }
        )) {
            Button(localization.t(.ok)) { launchAtLoginError = nil }
        } message: {
            Text(launchAtLoginError ?? "")
        }
    }

    private var monitoringPage: some View {
        Form {
            Section {
                Picker(localization.t(.refreshRate), selection: $store.refreshRate) {
                    ForEach(RefreshRate.allCases, id: \.self) { rate in
                        Text(rate.title).tag(rate)
                    }
                }
                Text(store.refreshRate.detail + localization.t(.refreshRateHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } footer: {
                Text(localization.t(.refreshRateFooter))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Stepper(localization.t(.appCacheDays, cacheDays),
                        value: $store.appCacheDays, in: 1...365, step: 1)
                Text(localization.t(.appCacheHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker(localization.t(.settingsScanDepth), selection: Binding(
                    get: { max(1, min(UserDefaults.standard.integer(forKey: HiddenFilesScanner.scanDepthKey), 3)) },
                    set: { UserDefaults.standard.set($0, forKey: HiddenFilesScanner.scanDepthKey) }
                )) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                    Text("3").tag(3)
                }
                .pickerStyle(.segmented)
                Text(localization.t(.scanDepthDescription))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        }
        .formStyle(.grouped)
    }

    private var updatePage: some View {
        Form {
            UpdateSection(updates: updates, flow: flow, store: store)
        }
        .formStyle(.grouped)
    }

    private var languagePage: some View {
        Form {
            Picker(localization.t(.language), selection: Binding(
                get: { localization.language },
                set: { localization.set($0) }
            )) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.nativeName).tag(language)
                }
            }
            Text(localization.t(.languageHint))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(localization.t(.languageRestartHint))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var aboutPage: some View {
        Form {
            LabeledContent(localization.t(.aboutVersion), value: updates.currentVersionText)
            LabeledContent(localization.t(.aboutSystem), value: runtimeSystemText)
            LabeledContent(localization.t(.aboutCpu), value: store.chipName ?? localization.t(.unknown))
            LabeledContent(localization.t(.aboutUptime), value: uptimeText)

            Section(localization.t(.aboutLinks)) {
                linkRow(localization.t(.aboutWebsite), "https://v5xs.v5ai.xin")
                linkRow(localization.t(.aboutAppRepo), "https://github.com/zyw/v5xs")
                linkRow(localization.t(.aboutHomepage), "https://v5ai.xin")
            }

            Text(localization.t(.gpuTemperatureHint))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    /// 一行可点击的外链。用 Link 而不是 Button + openURL：
    /// Link 会自动带上系统的外链视觉样式（悬停变色、右键「打开链接」菜单）。
    private func linkRow(_ title: String, _ address: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Link(address, destination: URL(string: address)!)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(address)
        }
    }

    private var runtimeSystemText: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion)"
    }

    private var uptimeText: String {
        guard let boot = store.machine.bootTime else { return localization.t(.notAvailable) }
        return UptimeText.duration(seconds: Date().timeIntervalSince(boot))
            ?? localization.t(.notAvailable)
    }
}

/// 左侧导航的一行。用自定义样式而不是 List(selection:)，
/// 是为了在浅色/深色下都能得到一致的圆角选中态。
private struct SidebarRow: View {
    let section: SettingsSection
    let isSelected: Bool
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                // 图标的主题色底 + 白色图形（类似 macOS 系统设置里各类图标配色），
                // 选中时整行转蓝、图标落回主题色描边，未选中时图标保持彩色便于区分分区。
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.22) : section.tint.opacity(0.18))
                    Image(systemName: section.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white : section.tint)
                }
                .frame(width: 26, height: 26)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor
                          : (hovering ? Color.primary.opacity(0.06) : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ThemeOptionCard: View {
    let theme: AppTheme
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let p = theme.palette
        Button(action: action) {
            HStack(spacing: 8) {
                HStack(spacing: -4) {
                    ForEach(Array(theme.swatchColors.enumerated()), id: \.offset) { _, color in
                        Circle()
                            .fill(color)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(p.line, lineWidth: 1))
                    }
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(p.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(p.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(p.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? p.accent : (hovering ? p.muted : p.line), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
