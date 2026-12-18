import AppKit
import MonitorCore

@MainActor
enum ProcessActions {
    private static var inFlightPIDs: Set<Int32> = []

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func reveal(_ target: ProcessReading) {
        // 只有真的是 .app 包内可执行文件，才谈得上「在访达中显示」。
        guard let url = appBundleURL(for: target), ProcessInspector.stillRunning(target) else {
            alert(Strings.current(.cannotLocateAppFile))
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// 是否可以对这个进程执行终止类操作。
    /// 注意：不要用 `NSRunningApplication(processIdentifier:)` 作为判据——它只识别 GUI 应用，
    /// 对 java、各类 Helper、守护进程一律返回 nil，而这些正是进程榜里的主要成员。
    static func canTerminate(_ target: ProcessReading) -> Bool {
        !inFlightPIDs.contains(target.pid)
            && ProcessTerminationGuard.blockReason(for: target) == nil
            && ProcessInspector.stillRunning(target)
    }

    static func terminate(
        _ target: ProcessReading,
        force: Bool,
        onComplete: @escaping @MainActor () -> Void = {}
    ) {
        guard !inFlightPIDs.contains(target.pid) else { return }

        let displayName = displayName(of: target)

        if let reason = ProcessTerminationGuard.blockReason(for: target) {
            alert(reason == .differentOwner
                  ? Strings.current(.permissionDenied)
                  : Strings.current(.protectedProcessBlocked, displayName))
            return
        }

        guard ProcessInspector.stillRunning(target) else {
            alert(Strings.current(.processGone))
            return
        }

        if force {
            let dialog = NSAlert()
            dialog.messageText = Strings.current(.forceQuitPrompt, displayName)
            dialog.informativeText = Strings.current(.forceQuitMessage, Int(target.pid))
            dialog.addButton(withTitle: Strings.current(.cancel))
            let forceButton = dialog.addButton(withTitle: Strings.current(.forceQuit))
            forceButton.hasDestructiveAction = true
            dialog.alertStyle = .warning
            guard dialog.runModal() == .alertSecondButtonReturn else { return }
            guard ProcessInspector.stillRunning(target) else {
                alert(Strings.current(.processChangedDuringConfirm))
                return
            }
        }

        inFlightPIDs.insert(target.pid)
        TelemetryService.recordFeatureUse()
        Task { @MainActor in
            defer {
                inFlightPIDs.remove(target.pid)
                onComplete()
            }
            if force {
                await performForceQuit(target, displayName: displayName)
            } else {
                await performGracefulTerminate(target, displayName: displayName)
            }
        }
    }

    private static func performGracefulTerminate(_ target: ProcessReading, displayName: String) async {
        // GUI 应用优先通过 NSRunningApplication.terminate() 发送标准退出事件（等价于 ⌘Q），
        // 给应用保存状态与弹出保存提示的机会；未退出时绝不自动升级为 SIGKILL。
        if let app = NSRunningApplication(processIdentifier: target.pid), !app.isTerminated {
            let accepted = app.terminate()
            if accepted {
                _ = await waitForExit(of: target, timeout: 2.5, intervalNanoseconds: 150_000_000)
                return
            }
            guard ProcessInspector.stillRunning(target) else { return }
        }

        if let code = ProcessInspector.send(target.pid, SIGTERM) {
            if code != ESRCH {
                alert(Strings.current(.cannotTerminate,
                                      displayName,
                                      ProcessInspector.errorDescription(code)))
            }
            return
        }
        _ = await waitForExit(of: target, timeout: 2.0, intervalNanoseconds: 150_000_000)
    }

    private static func performForceQuit(_ target: ProcessReading, displayName: String) async {
        // 两阶段退出：先发 SIGTERM 给最多 0.8s 刷盘/释放锁的宽限期，再复核身份后强杀，
        // 避免无条件 SIGKILL 破坏临时状态，同时防止宽限期内 PID 复用导致误杀。
        if let code = ProcessInspector.send(target.pid, SIGTERM) {
            if code == ESRCH { return }
            if code == EPERM {
                alert(Strings.current(.cannotForceTerminate,
                                      displayName,
                                      ProcessInspector.errorDescription(code)))
                return
            }
        } else if await waitForExit(of: target, timeout: 0.8, intervalNanoseconds: 100_000_000) {
            return
        }

        guard ProcessInspector.stillRunning(target) else { return }

        if let app = NSRunningApplication(processIdentifier: target.pid), !app.isTerminated {
            _ = app.forceTerminate()
            if await waitForExit(of: target, timeout: 0.3, intervalNanoseconds: 100_000_000) {
                return
            }
        }

        guard ProcessInspector.stillRunning(target) else { return }

        if let code = ProcessInspector.send(target.pid, SIGKILL) {
            if code != ESRCH {
                alert(Strings.current(.cannotForceTerminate,
                                      displayName,
                                      ProcessInspector.errorDescription(code)))
            }
            return
        }
        _ = await waitForExit(of: target, timeout: 1.0, intervalNanoseconds: 100_000_000)
    }

    private static func waitForExit(
        of target: ProcessReading,
        timeout: TimeInterval,
        intervalNanoseconds: UInt64
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while ProcessInspector.stillRunning(target) {
            if Date() >= deadline { return false }
            try? await Task.sleep(nanoseconds: intervalNanoseconds)
        }
        return true
    }

    /// 进程在界面上的可读名称；GUI 应用优先用本地化名称。
    private static func displayName(of target: ProcessReading) -> String {
        if let application = NSRunningApplication(processIdentifier: target.pid),
           let name = application.localizedName {
            return name
        }
        return target.name
    }

    /// 若进程位于某个 .app 内，返回该 .app 的 URL。
    private static func appBundleURL(for target: ProcessReading) -> URL? {
        if let url = NSRunningApplication(processIdentifier: target.pid)?.bundleURL {
            return url
        }
        // 非 GUI 进程没有 NSRunningApplication，退化为按路径向上找 .app 祖先目录。
        guard let range = target.executablePath.range(of: ".app/", options: .backwards) else { return nil }
        return URL(fileURLWithPath: String(target.executablePath[..<range.lowerBound]) + ".app")
    }

    private static func alert(_ text: String) {
        let dialog = NSAlert()
        dialog.messageText = Strings.current(.operationIncomplete)
        dialog.informativeText = text
        dialog.runModal()
    }
}
