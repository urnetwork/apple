//
//  SidecarWakes.swift
//  URnetwork
//
//  What an iPhone does when a push wakes its closed app, and when the app
//  looks by itself from the refresh task (sidecar DESIGN §18.7). The sdk's
//  host opens a small sidecar, reads what waits for the person and says which
//  notices to show (its sidecar_app_host_wake.go). This asks it and shows them.
//
//  - A push names a class and nothing else, and a notice says only that
//    something waits. A tap opens the app there. Nothing here reads, answers
//    or decides a request.
//  - The host is asked right before each notice shows, and is told once it
//    stands. All go as the app opens and as the person signs out.
//  - The phone's push token is the server's while a sidecar is open in front,
//    and goes with the sign-out, without a network too.
//

import Combine
import Foundation
#if os(iOS)
import UIKit
// its objects may be called from any thread, which its headers don't say
@preconcurrency import URnetworkSdk
import UserNotifications

/// Something that waits for the person, as the sdk's host names it.
struct SidecarWaitingNotice: Equatable {
    /// names the notice to the phone: the same one again replaces it
    let key: String
    /// an SdkSidecarWakeNotice*
    let kindId: String
    /// what a tap opens, as the sdk's shell lands it
    let link: String
    /// how many things it tells of
    var count = 1
    /// an SdkSidecarWakeReason*, why a program or a session ended
    var reasonId = ""
    /// the person's quiet hours: no sound, and the screen stays dark
    var isQuiet = false

    /// News about the network's name, whose tap opens the page Name.
    static let networkNameId = "network_name"

    /// The words, the same on a locked phone. Nil for a kind that this build
    /// doesn't know, which isn't shown.
    var text: String? { 1 < count ? many : one }

    private var one: String? {
        switch kindId {
        case SdkSidecarWakeNoticeApproval: return sidecarText("sidecar_notice_approval")
        case SdkSidecarWakeNoticeAnswer: return sidecarText("sidecar_notice_answer")
        case SdkSidecarWakeNoticeHeld: return sidecarText("sidecar_notice_held")
        case SdkSidecarWakeNoticeSecurity: return sidecarText("sidecar_notice_security")
        case SdkSidecarWakeNoticeFinish: return finish
        case SdkSidecarWakeNoticeMail: return sidecarText("sidecar_notice_mail")
        case Self.networkNameId: return sidecarText("name_notify")
        default: return nil
        }
    }

    private var many: String? {
        switch kindId {
        case SdkSidecarWakeNoticeApproval, SdkSidecarWakeNoticeAnswer:
            return sidecarText("sidecar_notice_approval_many", count)
        case SdkSidecarWakeNoticeHeld: return sidecarText("sidecar_notice_held_many", count)
        case SdkSidecarWakeNoticeSecurity: return sidecarText("sidecar_notice_security_many", count)
        case SdkSidecarWakeNoticeFinish: return sidecarText("sidecar_notice_finish_many", count)
        case SdkSidecarWakeNoticeMail: return sidecarText("sidecar_notice_mail_many", count)
        default: return nil
        }
    }

    private var finish: String? {
        switch reasonId {
        case SdkSidecarWakeReasonGoalDone: return sidecarText("sidecar_notice_finish_done")
        case SdkSidecarWakeReasonStopped: return sidecarText("sidecar_notice_finish_stopped")
        case SdkSidecarWakeReasonFailed: return sidecarText("sidecar_notice_finish_failed")
        case SdkSidecarWakeReasonScheduleFailed: return sidecarText("programs_schedule_notice_failed")
        case SdkSidecarWakeReasonSchedulePaused: return sidecarText("programs_schedule_notice_paused")
        case SdkSidecarWakeReasonAnswered: return sidecarText("sidecar_notice_finish_answered")
        default: return nil
        }
    }
}

/// How the host answered a wake (SdkSidecarWakeResult).
struct SidecarWakeAnswer {
    /// an SdkSidecarWakeEnd*
    let endId: String
    var notices: [SidecarWaitingNotice] = []
    /// the notices to take away: answered or read elsewhere
    var endedKeys: [String] = []
}

/// What came of a wake, for iOS and for the next look.
enum SidecarWakeOutcome {
    /// it looked, and showed something or took something away
    case found
    /// it looked, and nothing was new
    case nothing
    /// it didn't look: the phone is locked since its start, or offline, or
    /// nobody has a sidecar here, or the app is in front
    case unread
}

/// What a push says: a class and a version, both the sdk's to read.
struct SidecarWakeHint: Equatable {
    let classId: String
    let version: String

    /// Nil for a push that is no wake.
    init?(userInfo: [AnyHashable: Any]) {
        guard let classId = userInfo["t"] as? String, !classId.isEmpty else { return nil }
        self.classId = classId
        version = (userInfo["v"] as? NSNumber)?.stringValue ?? userInfo["v"] as? String ?? ""
    }
}

/// The sdk's host as a wake uses it.
@MainActor
protocol SidecarWakeCore: AnyObject {
    /// Reads what waits, and answers in `budgetMillis` with what to show,
    /// once. What it returns ends the wake at once.
    func wake(
        classId: String, version: String, mayNotify: Bool, budgetMillis: Int64,
        ended: @escaping @MainActor (SidecarWakeAnswer) -> Void
    ) -> () -> Void
    /// Asked right before a notice shows, and once more when it stands.
    func mayShow(_ key: String) -> Bool
    /// The notice stands, and no wake shows it again. It is on file once this
    /// returns.
    func shown(_ key: String) async
}

/// The system's notifications as a wake uses them.
protocol SidecarNoticeShade: Sendable {
    func mayNotify() async -> Bool
    /// True once the system has it.
    func show(_ notice: SidecarWaitingNotice, ownerId: String) async -> Bool
    func takeAway(_ keys: [String])
    /// All of them go, but for the member's to keep; "" keeps none.
    func withdraw(keeping ownerId: String)
}

@MainActor
final class SidecarWakes {
    private let core: SidecarWakeCore
    private let shade: SidecarNoticeShade
    private let owner: BotNoticeOwner
    /// who signs out, while the host is still to hear of it. Another sign-in is
    /// another one, also the same person's
    private var leftId = ""

    init(core: SidecarWakeCore, shade: SidecarNoticeShade) {
        self.core = core
        self.shade = shade
        owner = BotNoticeOwner { shade.withdraw(keeping: $0) }
    }

    /// Where the host stands, and the sign-in it is for: the network and the
    /// device client, of which each sign-in has its own.
    func follow(_ state: SidecarHostState, networkId: String, clientId: String) {
        owner.follow(state)
        let id = BotNoticeOwner.id(networkId: networkId, memberId: clientId)
        guard !clientId.isEmpty, !BotNoticeOwner.forgets(state), id != owner.id, id != leftId else { return }
        owner.follow(networkId: networkId, memberId: clientId)
    }

    /// The person signs out: a wake that is under way shows them nothing more.
    func leave() {
        leftId = owner.id
        // nobody's from here on, and all of them go
        owner.follow(.revoked)
    }

    /// One wake. `ended` runs once, and then the phone may sleep again. What it
    /// returns ends it at once.
    func wake(
        classId: String, version: String, budgetMillis: Int64, ended: @escaping @MainActor (SidecarWakeOutcome) -> Void
    ) -> () -> Void {
        let run = SidecarWakeRun()
        Task { @MainActor in
            // an app that this wake started has told the host nothing of it yet
            let mayNotify = await shade.mayNotify()
            guard !run.isStopped else {
                ended(.unread)
                return
            }
            run.stopCore = core.wake(
                classId: classId, version: version, mayNotify: mayNotify, budgetMillis: budgetMillis
            ) { answer in
                Task { @MainActor in
                    await self.tell(answer)
                    ended(
                        answer.endId != SdkSidecarWakeEndRead ? .unread
                            : answer.notices.isEmpty && answer.endedKeys.isEmpty ? .nothing : .found
                    )
                }
            }
        }
        return { run.stop() }
    }

    private func tell(_ answer: SidecarWakeAnswer) async {
        shade.takeAway(answer.endedKeys)
        for notice in answer.notices {
            // nobody known, so nobody's to take away later
            let ownerId = owner.id
            guard !ownerId.isEmpty, core.mayShow(notice.key), await shade.show(notice, ownerId: ownerId) else { continue }
            guard owner.id == ownerId, core.mayShow(notice.key) else {
                // the person opened the app or signed out while the system took
                // it, and what stood was taken away before it did
                shade.takeAway([notice.key])
                continue
            }
            await core.shown(notice.key)
        }
    }
}

@MainActor
private final class SidecarWakeRun {
    private(set) var isStopped = false
    var stopCore: () -> Void = {}

    func stop() {
        isStopped = true
        stopCore()
    }
}

// MARK: the system's

/// The notices in the system's list.
struct SidecarNotices: SidecarNoticeShade {
    private static let linkKey = "sidecar_notice_link"
    private static let ownerKey = "sidecar_notice_owner"
    /// before the notice's own key, so that all of them can be told from the
    /// app's others
    private static let prefix = "network.ur.sidecar.waits."

    /// iOS has one switch for the app's notifications.
    func mayNotify() async -> Bool { await LocalNotificationScheduler.notificationsPermitted() }

    /// `ownerId` is its member's (BotNoticeOwner). Nil for a kind without words.
    static func content(_ notice: SidecarWaitingNotice, ownerId: String) -> UNMutableNotificationContent? {
        guard let text = notice.text else { return nil }
        let content = UNMutableNotificationContent()
        content.body = text
        if notice.isQuiet {
            content.interruptionLevel = .passive
        } else {
            content.sound = .default
        }
        content.userInfo[linkKey] = notice.link
        content.userInfo[ownerKey] = ownerId
        return content
    }

    func show(_ notice: SidecarWaitingNotice, ownerId: String) async -> Bool {
        guard await mayNotify(), let content = Self.content(notice, ownerId: ownerId) else { return false }
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: Self.prefix + notice.key, content: content, trigger: nil)
            )
            return true
        } catch {
            return false
        }
    }

    func takeAway(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: keys.map { Self.prefix + $0 })
    }

    func withdraw(keeping ownerId: String = "") {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let identifiers = delivered.map(\.request).filter {
                $0.identifier.hasPrefix(Self.prefix)
                    && (ownerId.isEmpty || $0.content.userInfo[Self.ownerKey] as? String != ownerId)
            }.map(\.identifier)
            if !identifiers.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: identifiers)
            }
        }
    }

    /// What a tapped one opens, nil for any other notification.
    static func link(_ notification: UNNotification) -> String? {
        notification.request.content.userInfo[linkKey] as? String
    }
}

/// Whether the person has unlocked the phone since it started. Before that iOS
/// keeps the sidecar's files and keys shut, so a wake reads nothing.
struct SidecarFirstUnlock {
    /// It holds nothing. iOS keeps it shut for as long as those.
    let file: URL?

    init(folder: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first) {
        file = folder?.appendingPathComponent("sidecar-first-unlock")
    }

    /// The app is in front, so the phone is unlocked.
    func note() {
        guard let file, !isPast else { return }
        try? Data("1".utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    var isPast: Bool {
        guard let file, let held = try? Data(contentsOf: file) else { return false }
        return !held.isEmpty
    }
}

/// iOS's time for one wake, held until the wake has ended.
@MainActor
final class SidecarWakeTime {
    /// ends the wake at once
    var stop: () -> Void = {}
    private var task = UIBackgroundTaskIdentifier.invalid

    func begin() {
        task = UIApplication.shared.beginBackgroundTask(withName: "sidecar wake") {
            // iOS ends the app where it still has a task as this returns
            self.stop()
            self.end()
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

/// When the app last looked by itself. A look also has the server hold what
/// wakes this phone for longer, and it is the only one to do so for a phone that
/// is on and isn't opened.
struct SidecarLookTime {
    private static let key = "sidecar_look_time"
    static var interval: TimeInterval { TimeInterval(SdkSidecarAppLookIphoneMillis) / 1000 }

    var defaults = UserDefaults.standard

    /// A clock that was set back makes one due.
    func isDue(now: Date = Date()) -> Bool {
        guard let last = defaults.object(forKey: Self.key) as? Date else { return true }
        return now < last || Self.interval <= now.timeIntervalSince(last)
    }

    func note(now: Date = Date()) { defaults.set(now, forKey: Self.key) }

    func forget() { defaults.removeObject(forKey: Self.key) }
}

// MARK: the phone's push token

/// The phone's token at the server, which wakes the closed app with it.
@MainActor
final class SidecarPushRegistration {
    /// asks iOS for the token, which it answers each time (AppDelegate)
    private let register: () -> Void
    /// has iOS deliver no push to the app any more, without a network too
    private let unregister: () -> Void

    /// Apple's push service, as the server names it
    static let platform = "apns"

    typealias Post = (_ token: String, _ answer: @escaping @MainActor (Bool) -> Void) -> Void

    private var targetId: Int64?
    private var post: Post = { _, _ in }
    private var posted = ""
    private var hasFailed = false

    init(register: @escaping () -> Void, unregister: @escaping () -> Void) {
        self.register = register
        self.unregister = unregister
    }

    /// The sidecar that is open in front, nil for none. `id` is another for
    /// each one.
    func follow(_ id: Int64?, post: @escaping Post) {
        guard id != targetId || hasFailed else { return }
        targetId = id
        self.post = post
        posted = ""
        hasFailed = false
        if id != nil {
            register()
        }
    }

    func take(_ token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        // one that comes with no sidecar open is asked for again with the next
        guard let id = targetId, !hex.isEmpty, hex != posted else { return }
        posted = hex
        post(hex) { [weak self] isPosted in
            guard let self, !isPosted, targetId == id else { return }
            // again the next time the person comes back
            hasFailed = true
        }
    }

    /// The person signs out: before the account's data goes.
    func leave() {
        // the sidecar may stay open a moment, and is given none
        post = { _, _ in }
        hasFailed = false
        unregister()
    }
}

// MARK: the sdk's

@MainActor
final class SidecarAppHostWakes: SidecarWakeCore {
    private let host: SdkSidecarAppHost

    init(_ host: SdkSidecarAppHost) {
        self.host = host
    }

    func wake(
        classId: String, version: String, mayNotify: Bool, budgetMillis: Int64,
        ended: @escaping @MainActor (SidecarWakeAnswer) -> Void
    ) -> () -> Void {
        // before the wake, which shows nothing until it was told
        Self.tell(host, mayNotify: mayNotify)
        let sub = host.wake(classId, version: version, budgetMillis: budgetMillis, callback: SidecarWakeEnded(ended))
        return { sub?.close() }
    }

    /// iOS has one switch for all of the app's notifications. The quiet hours
    /// go by the phone's own clock.
    nonisolated static func tell(_ host: SdkSidecarAppHost, mayNotify: Bool) {
        host.setTimeZone(TimeZone.current.identifier, offsetSeconds: TimeZone.current.secondsFromGMT())
        guard let allowed = SdkNewSidecarNotificationsAllowed() else { return }
        allowed.approvals = mayNotify
        allowed.mail = mayNotify
        allowed.finishes = mayNotify
        allowed.security = mayNotify
        host.setNotificationsAllowed(allowed)
    }

    func mayShow(_ key: String) -> Bool { host.mayShowNotice(key) }

    func shown(_ key: String) async {
        let host = host
        await Task.detached { host.noticeShown(key) }.value
    }
}

/// The answer to a token, on an sdk thread.
final class SidecarPushTokenPosted: NSObject, SdkSidecarResultCallbackProtocol {
    private let answer: @MainActor (Bool) -> Void

    init(_ answer: @escaping @MainActor (Bool) -> Void) {
        self.answer = answer
    }

    func result(_ result: SdkSidecarResult?, err: (any Error)?) {
        let isPosted = err == nil && result?.ok == true
        DispatchQueue.main.async { [answer] in
            MainActor.assumeIsolated { answer(isPosted) }
        }
    }
}

/// The wake's answer, on an sdk thread.
private final class SidecarWakeEnded: NSObject, SdkSidecarWakeCallbackProtocol {
    private let ended: @MainActor (SidecarWakeAnswer) -> Void

    init(_ ended: @escaping @MainActor (SidecarWakeAnswer) -> Void) {
        self.ended = ended
    }

    func wakeEnded(_ result: SdkSidecarWakeResult?) {
        let answer = SidecarWakeAnswer(
            endId: result?.endId ?? "",
            notices: sidecarValues(result?.notices?.len(), { result?.notices?.get($0) }) {
                SidecarWaitingNotice(
                    key: $0.key, kindId: $0.kindId, link: $0.link, count: $0.count, reasonId: $0.reasonId,
                    isQuiet: $0.quiet
                )
            },
            endedKeys: result?.endedKeys.map(sidecarStrings) ?? []
        )
        DispatchQueue.main.async { [ended] in
            MainActor.assumeIsolated { ended(answer) }
        }
    }
}
#endif

// MARK: a tap

/// A tap on a notice, held until a window is there to open what waits.
@MainActor
final class SidecarNoticeTaps: ObservableObject {
    static let shared = SidecarNoticeTaps()

    @Published private(set) var link: String?

    func tapped(_ link: String) {
        self.link = link
    }

    func consume() -> String? {
        guard let tapped = link else { return nil }
        link = nil
        return tapped
    }
}
