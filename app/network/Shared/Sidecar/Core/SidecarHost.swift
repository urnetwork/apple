//
//  SidecarHost.swift
//  URnetwork
//
//  The app's one connection to the sidecar, for every window. SidecarShell
//  says when there may be one and for whom. The core runs in the app
//  (SidecarAppConnection). The screens open their view controllers on `ready`.
//

import Foundation
import URnetworkSdk

@MainActor
final class SidecarHost: ObservableObject {
    typealias Account = SidecarAppConnection.Account

    /// The open Sidecar of this sign-in. `id` is another for each one, so
    /// what belongs to an earlier one is told apart.
    typealias Ready = SidecarAppConnection.Ready

    @Published private(set) var state = SidecarHostState.off
    @Published private(set) var ready: Ready?
    /// The open Sidecar of this sign-in, whether or not it is in its network
    /// yet: for the pages that bring it in.
    @Published private(set) var opened: Ready?
    /// for Support's form
    @Published private(set) var help = SidecarHelp()
    @Published private(set) var signedOutStorage = false
    /// who the shell is open for, with or without a sidecar
    @Published private var account: Account?

    /// Each change of `ready`, once the sdk's host has let go of the one
    /// before.
    var onReady: (Ready?) -> Void = { _ in }

    /// The person's Sign out, which leaves the network first.
    private(set) lazy var signOut = SidecarSignOut(
        open: { [weak self] in self?.connection.openSignOut() },
        left: {
            TakeoutWatch.shared.forget()
            #if os(macOS)
            PickedFolders.shared.forget()
            #endif
        }
    )
    /// the sign-in now, whether or not the shell is open for it
    private weak var signedInDevice: SdkDeviceRemote?

    private let connection = SidecarAppConnection()

    init() {
        connection.onChange = { [weak self] in
            self?.publish()
        }
    }

    /// The sign-in, nil signed out, and whether `shell`, the sdk's, is open
    /// for it.
    func setAccount(_ account: Account?, isGateOpen: Bool, shell: SdkSidecarShellViewController?) {
        if signedInDevice !== account?.device {
            signedInDevice = account?.device
            // it was another one's question
            signOut.forget()
        }
        let open = isGateOpen ? account : nil
        if self.account?.device !== open?.device {
            self.account = open
        }
        connection.setAccount(account, isGateOpen: isGateOpen, shell: shell)
    }

    /// The credential changed, or its account asks for a new sign-in.
    func signInChanged() {
        connection.signInChanged()
    }

    /// The language the app shows its words in, for the texts the sdk has in
    /// several (BCP 47). iOS and macOS start the app again when it changes.
    nonisolated static var languageTag: String {
        Bundle.main.preferredLocalizations.first ?? ""
    }

    func setForeground(_ foreground: Bool) {
        connection.setForeground(foreground)
    }

    /// Whether a tuning runs in this app: an iPhone then gets longer to finish
    /// as the person leaves.
    func setTuning(_ isRunning: Bool) {
        #if os(iOS)
        connection.isTuning = isRunning
        #endif
    }

    /// Asks once more for what was refused, as the person pressed it.
    func retry() {
        connection.retry()
    }

    /// The network `id` is deleted, as the person confirmed on this device: what
    /// the device keeps of it goes (owner decisions 1170, 1181). `noted` runs
    /// once that can no longer be missed, and then the app may sign out.
    func eraseDeletedNetwork(_ id: String, noted: @escaping @MainActor () -> Void) {
        connection.eraseDeletedNetwork(id, noted: noted)
    }

    /// For the signed-out app: what asks about a network that is gone, nil
    /// where this device has nothing of a sidecar.
    func openDeletedNetwork() -> (() -> DeletedNetworkController?)? {
        connection.openDeletedNetwork()
    }

    /// For the signed-out app: nobody is signed in, so nothing of anybody fills
    /// in other apps.
    func nobodySignedIn() {
        connection.nobodySignedIn()
    }

    /// Opens Burner's page about filling in other apps, off the main actor. Nil
    /// before this device has anything of a sidecar.
    func openFillSettings() -> (() -> FillSettingsController?)? {
        connection.openFillSettings()
    }

    /// For the signed-out app: what asks about the data that earlier sign-ins
    /// left on this device, nil where it has nothing of a sidecar.
    func openLeftData(of networkSpace: SdkNetworkSpace) -> (() -> LeftDataController?)? {
        connection.openLeftData(of: networkSpace)
    }

    /// What joins a Team with the sign-in of an api, and keeps the invitation
    /// for the Team's Sidecar here.
    func openTeamJoin() -> (SdkApi) -> SdkSidecarTeamJoinViewController? {
        connection.openTeamJoin()
    }

    #if os(iOS)
    /// iOS gives the search some minutes in the background (SidecarSearchHost).
    /// `ended` runs once, when the app may sleep again.
    func runSearchWindow(_ ended: @escaping @MainActor () -> Void) {
        connection.runSearchWindow(ended)
    }

    /// iOS takes them back.
    func stopSearchWindow() {
        connection.stopSearchWindow()
    }

    /// Apple's push. `ended` runs once, when the app may sleep again.
    func wake(_ hint: SidecarWakeHint, ended: @escaping @MainActor (SidecarWakeOutcome) -> Void) {
        connection.wake(classId: hint.classId, version: hint.version, ended: ended)
    }

    /// The refresh task runs: the app looks by itself, as after a push.
    func look(_ time: SidecarLookTime = SidecarLookTime()) {
        guard time.isDue() else { return }
        connection.wake(classId: SdkSidecarWakeClassLook, version: "") { outcome in
            // one that couldn't look is made up for at the next task
            if outcome != .unread {
                time.note()
            }
        }
    }

    /// Settings, Notifications.
    func openNoticeSettings() -> (() -> NoticeSettingsController?)? { connection.openNoticeSettings() }

    /// The person answered the system's question for notifications.
    func noticesAllowedChanged() { connection.noticesAllowedChanged() }

    /// The phone's push token, which iOS gave.
    func setPushToken(_ token: Data) {
        connection.setPushToken(token)
    }

    /// Every sign-out begins here, a deleted account's too, before the
    /// account's data goes.
    func signOutStarted() {
        connection.signOutStarted()
    }
    #endif

    #if os(macOS)
    /// What quitting now would cost (QuitQuestion).
    var quitCost: QuitCost { connection.quitCost }

    /// The app quits. `closed` is called once the sidecar has closed and its
    /// folder is free, on any thread; at once where none was open.
    func close(_ closed: @escaping () -> Void) {
        connection.close(closed)
    }
    #endif

    /// There is no Sidecar and none is on its way: SidecarHostStateView says why.
    var isOff: Bool { ready == nil && !state.isWorking }

    /// What a screen opens on now, nil while there is no Sidecar.
    var source: SidecarSource? { ready.flatMap(Self.source(of:)) }

    /// Signing out asks what goes with this device, which is in its network or
    /// still keeps its storage.
    var asksAtSignOut: Bool { ready != nil || signedOutStorage }

    /// The link in AWS's console, with which the system opened the app: true
    /// where a sign-in waited for it. It is a secret of a few minutes and is
    /// never logged.
    func takesCloudLink(_ url: URL) -> Bool {
        guard CloudLink.isOne(url), let sidecar = ready?.sidecar else { return false }
        return sidecar.cloudConsoleLink(url.absoluteString)
    }

    /// What the pages open on that bring a device into its network.
    var openedSource: SidecarSource? { opened.flatMap(Self.source(of:)) }

    private static func source(of ready: Ready) -> SidecarSource? {
        guard let api = ready.account.device.getNetworkSpace()?.getApi() else { return nil }
        return SidecarSource(sidecar: ready.sidecar, api: api)
    }

    /// Returns once the sidecar goes on, for what follows a moment outside the
    /// app such as the device's own lock; after a few seconds at the latest.
    func waitOutPause() async {
        for _ in 0..<50 where state == .paused {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// What a screen that needs no sidecar opens on, nil signed out.
    var signIn: (api: SdkApi, id: AnyHashable)? {
        guard let account, let api = account.device.getNetworkSpace()?.getApi() else { return nil }
        return (api, AnyHashable(ObjectIdentifier(account.device)))
    }

    /// What a page of the account opens on, nil while the shell is closed: the
    /// sidecar, or the sign-in alone where none runs. One that is on its way is
    /// waited for: a page that changed its controller for it would lose what
    /// it shows.
    var accountSource: (source: SidecarAccountSource, id: AnyHashable)? {
        if let ready, let source = Self.source(of: ready) {
            return (.sidecar(source), AnyHashable(ready.id))
        }
        guard !state.isWorking, let signIn else { return nil }
        return (.signIn(signIn.api), signIn.id)
    }

    private func publish() {
        if state != connection.state {
            state = connection.state
        }
        if signedOutStorage != connection.signedOutStorage {
            signedOutStorage = connection.signedOutStorage
        }
        if help != connection.help {
            help = connection.help
        }
        let nextOpened = connection.opened
        if nextOpened?.id != opened?.id || nextOpened?.account.device !== opened?.account.device {
            opened = nextOpened
        }
        let next = connection.ready
        if next?.id != ready?.id || next?.account.device !== ready?.account.device {
            let isOther = next?.id != ready?.id
            ready = next
            if isOther {
                onReady(next)
            }
        }
    }
}

/// What a page of the account opens on: what the server keeps of an account
/// needs no sidecar, and one adds what only a device knows.
enum SidecarAccountSource {
    case sidecar(SidecarSource)
    case signIn(SdkApi)

    var api: SdkApi {
        switch self {
        case .sidecar(let source): return source.api
        case .signIn(let api): return api
        }
    }
}

/// What a screen's view controller opens on.
struct SidecarSource {
    let sidecar: SdkSidecar
    /// the network space's, which holds the sign-in a member's data is bound
    /// to: the sdk's openers that take an api take this one
    let api: SdkApi
}
