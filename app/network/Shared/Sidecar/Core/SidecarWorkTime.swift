//
//  SidecarWorkTime.swift
//  URnetwork
//
//  The time that sessions on this iPhone or iPad go on in after their person
//  left the app (the sdk's sidecar_app_host_work.go, which says what may go on
//  and what ends it). iOS gives half a minute to every app. From iOS 26 on it
//  can give more, with a notice of its own that stands while they run and has a
//  button to stop them. It ends a task that seems to stand still, so this tells
//  it how far they are. A model on the phone itself runs only for the app in
//  front.
//

#if os(iOS)
import BackgroundTasks
import UIKit
@preconcurrency import URnetworkSdk
import UserNotifications

@MainActor
final class SidecarWorkTime {
    /// one of the app's ids in BGTaskSchedulerPermittedIdentifiers
    private static let taskId = (Bundle.main.bundleIdentifier ?? "") + ".sessions.at-work"
    private static let noticeId = "network.ur.sidecar.work"
    private static let reportSeconds: TimeInterval = 5
    private static let day: TimeInterval = 24 * 60 * 60

    private let host: SdkSidecarAppHost
    /// the sidecar pauses now, which takes a moment of iOS's too
    private let pausing: @MainActor () -> Void

    private var isAway = false
    /// iOS was asked for time, and the sessions go on in it
    private var isAtWork = false
    /// their end was told, or needed no notice
    private var isEndTold = false
    private var short = UIBackgroundTaskIdentifier.invalid
    private var long: BGTask?
    private var isLongKnown = false
    private var reports: Timer?

    init(host: SdkSidecarAppHost, pausing: @escaping @MainActor () -> Void) {
        self.host = host
        self.pausing = pausing
        // else iOS doesn't say how full it is
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    /// The person left the app, and the host knows it.
    func left() {
        guard !isAway else { return }
        isAway = true
        host.setPower(Self.power())
        guard let work = host.getSnapshot()?.work, work.stateId.isEmpty, work.mayGoOn else {
            follow()
            return
        }
        short = UIApplication.shared.beginBackgroundTask(withName: "sidecar sessions") { [weak self] in
            self?.shortIsOver()
        }
        guard short != .invalid else {
            host.endWork(SdkSidecarAppWorkOs)
            follow()
            return
        }
        isAtWork = true
        host.beginWork(Self.limitMillis(remaining: UIApplication.shared.backgroundTimeRemaining), ownModels: false)
        if #available(iOS 26.0, *) {
            askForLonger(count: work.count)
        }
        reports = Timer.scheduledTimer(withTimeInterval: Self.reportSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.report() }
        }
        follow()
    }

    /// The app is in front again.
    func returned() {
        isAway = false
        isEndTold = false
        endTime(isDone: true)
        // one of an earlier run of the app too
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.noticeId])
    }

    /// Reads where the host says that they stand, each time it changed.
    func follow() {
        guard isAway, let work = host.getSnapshot()?.work, work.stateId != SdkSidecarAppWorkRunning else { return }
        if isAtWork {
            // first, so that there is a moment left for the pause and the notice
            pausing()
            endTime(isDone: work.stateId != SdkSidecarAppWorkPaused)
        }
        guard !work.stateId.isEmpty, !isEndTold else { return }
        isEndTold = true
        if work.notify, let text = Self.endText(stateId: work.stateId, reasonId: work.reasonId) {
            Self.show(text, isQuiet: work.quiet)
        }
    }

    // MARK: iOS's time

    /// `remaining` is without end while iOS still counts the app as in front.
    nonisolated static func limitMillis(remaining: TimeInterval) -> Int64 {
        Int64(max(0, min(day, remaining)) * 1000)
    }

    private func shortIsOver() {
        if long == nil {
            host.endWork(SdkSidecarAppWorkTime)
            follow()
        }
        endShort()
    }

    private func endShort() {
        guard short != .invalid else { return }
        UIApplication.shared.endBackgroundTask(short)
        short = .invalid
    }

    private func endTime(isDone: Bool) {
        isAtWork = false
        reports?.invalidate()
        reports = nil
        if isLongKnown {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskId)
        }
        long?.setTaskCompleted(success: isDone)
        long = nil
        endShort()
    }

    /// Asked while the app is still in front, as iOS wants it. Where it has no
    /// room for it now, the short time is all there is.
    @available(iOS 26.0, *)
    private func askForLonger(count: Int) {
        if !isLongKnown {
            isLongKnown = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskId, using: .main) { [weak self] task in
                MainActor.assumeIsolated {
                    guard let self else {
                        task.setTaskCompleted(success: true)
                        return
                    }
                    self.longBegins(task)
                }
            }
        }
        guard isLongKnown else { return }
        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.taskId, title: "URnetwork", subtitle: sidecarText("work_notice_running", count)
        )
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            print("[SidecarWorkTime]half a minute and no more: \(error.localizedDescription)")
        }
    }

    private func longBegins(_ task: BGTask) {
        guard isAtWork, long == nil else {
            task.setTaskCompleted(success: true)
            return
        }
        long = task
        task.expirationHandler = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.longIsOver() }
            }
        }
        // iOS doesn't say how long it is
        host.beginWork(Self.limitMillis(remaining: Self.day), ownModels: false)
        report()
        endShort()
    }

    /// iOS took the time back, or the person pressed Stop in its notice, which
    /// it doesn't tell apart.
    private func longIsOver() {
        host.endWork(SdkSidecarAppWorkOs)
        follow()
    }

    private func report() {
        host.setPower(Self.power())
        if #available(iOS 26.0, *), let task = long as? BGContinuedProcessingTask, let work = host.getSnapshot()?.work {
            task.progress.totalUnitCount = Int64(SdkSidecarAppWorkProgressWhole)
            task.progress.completedUnitCount = Int64(work.progress)
        }
        follow()
    }

    private static func power() -> SdkSidecarAppPower? {
        let device = UIDevice.current
        let power = SdkNewSidecarAppPower()
        power?.batteryPercent = device.batteryLevel < 0 ? -1 : Int((device.batteryLevel * 100).rounded())
        power?.charging = device.batteryState == .charging || device.batteryState == .full
        power?.powerSave = ProcessInfo.processInfo.isLowPowerModeEnabled
        power?.heatId = heatId(ProcessInfo.processInfo.thermalState)
        return power
    }

    nonisolated static func heatId(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return SdkSidecarAppHeatNormal
        case .fair: return SdkSidecarAppHeatWarm
        case .serious: return SdkSidecarAppHeatHot
        case .critical: return SdkSidecarAppHeatCritical
        @unknown default: return SdkSidecarAppHeatHot
        }
    }

    // MARK: the notice of the end

    /// A locked phone shows it too, so it doesn't say which session it is. Nil
    /// for a state that is no end.
    nonisolated static func endText(stateId: String, reasonId: String) -> String? {
        guard stateId == SdkSidecarAppWorkPaused else {
            return stateId == SdkSidecarAppWorkDone ? sidecarText("work_notice_done") : nil
        }
        switch reasonId {
        case SdkSidecarAppWorkBattery: return sidecarText("work_notice_paused_battery")
        case SdkSidecarAppWorkPowerSave: return sidecarText("work_notice_paused_power_save")
        case SdkSidecarAppWorkHot: return sidecarText("work_notice_paused_hot")
        case SdkSidecarAppWorkTime: return sidecarText("work_notice_paused_time")
        case SdkSidecarAppWorkModel: return sidecarText("work_notice_paused_model")
        default: return sidecarText("work_notice_paused_os")
        }
    }

    private static func show(_ text: String, isQuiet: Bool) {
        let content = UNMutableNotificationContent()
        content.body = text
        if isQuiet {
            content.interruptionLevel = .passive
        } else {
            content.sound = .default
        }
        // iOS shows none where the person turned them off
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: noticeId, content: content, trigger: nil))
    }
}
#endif
