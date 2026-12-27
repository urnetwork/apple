//
//  SidecarShell.swift
//  URnetwork
//
//  The app's sidecar for every window: whether its tabs show and which, as the
//  sdk's shell controller says, and the one connection the screens open on
//  (SidecarHost). It is made with the app and follows its network space and
//  its device; where nothing opens the shell it holds one closed controller
//  and no Sidecar, and the app is the shipped one.
//

import Combine
import Foundation
import URnetworkSdk

@MainActor
final class SidecarShell: ObservableObject {

    @Published private(set) var screen = SidecarShellScreen.closed

    /// The Developer screen's switch, in a build that has it.
    @Published private(set) var isDeveloperShellOn: Bool

    let host = SidecarHost()

    /// Account's list, while the sidecar's tabs show.
    let accountList = SidecarAccountList()

    /// The compute balance's bars, with a sidecar or without.
    let computeBar = ComputeBar()

    private typealias Holder = SidecarScreenHolder<SdkApi, SidecarShellController>
    private let holder: Holder
    private var subscriptions: Set<AnyCancellable> = []

    private var isForeground = true
    private weak var deviceManager: DeviceManager?
    private var api: SdkApi?
    /// another for each network space, whose api the controller opens on
    private var apiCount = 0

    /// the device of the sign-in the host was last given or refused
    private var device: SdkDeviceRemote?
    /// another for each check: an answer for an earlier one is dropped
    private var checkCount = 0
    private let queue = DispatchQueue(label: "network.ur.sidecar.shell", qos: .userInitiated)

    /// a test channel's early access, as MainView read it for a device
    private var beta: (stateId: String, device: SdkDeviceRemote)?

    init() {
        isDeveloperShellOn = SidecarShellBuild.isDeveloperShellOn
        holder = Holder { SidecarShellController(api: $0) }
        host.onReady = { [weak self] ready in
            // the sdk's host hands its Sidecar to the shell itself
            self?.accountList.attach(ready?.sidecar)
            self?.computeBar.attach(ready?.sidecar)
            if let source = self?.host.source {
                TakeoutWatch.shared.followKept(source)
            }
        }
        holder.$screen
            .sink { [weak self] screen in
                self?.follow(screen)
            }
            .store(in: &subscriptions)
    }

    /// Follows the app's network space and sign-in, for the app's life.
    func follow(_ deviceManager: DeviceManager) {
        self.deviceManager = deviceManager
        // a published property tells of a change before it holds it, and a
        // sign-in changes several, so they are read once the turn is over
        Publishers.Merge4(
            deviceManager.$networkSpace.map { _ in () },
            deviceManager.$device.map { _ in () },
            deviceManager.$parsedJwt.map { _ in () },
            deviceManager.$accountSignInNotice.map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            self?.followSignIn()
        }
        .store(in: &subscriptions)
    }

    /// The app is in front in any window. Behind, the shell asks for no work
    /// that would move an icon.
    func setForeground(_ foreground: Bool) {
        isForeground = foreground
        host.setForeground(foreground)
        computeBar.setForeground(foreground)
        holder.controller?.setForeground(foreground)
        if foreground {
            holder.controller?.refreshAvailability()
        }
    }

    func setDeveloperShell(_ on: Bool) {
        guard SidecarShellBuild.hasDeveloperSwitch, isDeveloperShellOn != on else { return }
        SidecarShellBuild.setDeveloperShell(on)
        isDeveloperShellOn = on
        holder.controller?.setDeveloperShell(on)
    }

    /// Where a link lands, nil before the controller opens.
    func land(_ link: String) -> SidecarShellLanding? {
        holder.controller?.land(link)
    }

    /// The tabs are the answer for the sign-in held now. `screen` changes when
    /// this does.
    var isSettled: Bool {
        holder.controller?.isSettled ?? false
    }

    /// Where a link to a section lands, asked once `isSettled`.
    func land(section sectionId: String) -> SidecarShellLanding? {
        land("open_" + sectionId)
    }

    /// Whether the compute balance is there for the sign-in held now, for a link
    /// to it; nil before that is known.
    func hasComputeBalance() -> Bool? {
        guard isSettled else { return nil }
        followOpen()
        return computeBar.isOn
    }

    /// Where the survey is: a tab of its own, or Settings while the
    /// conversation has its tab.
    func landSurvey() -> SidecarShellLanding? {
        holder.controller?.landSurvey()
    }

    /// What a tap on a tab does while another, or the same one, shows.
    func tap(on tapped: MainNavigationTab, selected: MainNavigationTab, isAtHome: Bool) -> SidecarTabTap {
        holder.controller?.tap(on: tapped, selected: selected, isAtHome: isAtHome) ?? .open
    }

    /// The tab to show once the tabs changed: the same one where it is still
    /// there.
    func tab(afterGateChange selected: MainNavigationTab) -> MainNavigationTab {
        holder.controller?.tab(afterGateChange: selected) ?? .connect
    }

    /// The account's place in early access, an SdkSidecarShellBeta… name, as
    /// the plan of `device`'s sign-in says it. The sdk drops it in a build
    /// that isn't a test channel's.
    func setBeta(_ stateId: String, of device: SdkDeviceRemote) {
        beta = (stateId, device)
        check()
    }

    // MARK: the sign-in

    private func followSignIn() {
        guard let deviceManager else { return }
        let nextApi = deviceManager.api
        if nextApi !== api {
            api = nextApi
            apiCount += 1
        }
        // the shell runs for as long as the app does, shown or not
        holder.follow(api, id: apiCount, isShown: true)
        if deviceManager.device !== device {
            // the sign-in before this one closes now, not once the next one
            // is known
            device = deviceManager.device
            if beta?.device !== device {
                beta = nil
            }
            host.setAccount(nil, isGateOpen: false, shell: nil)
        }
        let signIn = device.map { AnyHashable([AnyHashable(apiCount), AnyHashable(ObjectIdentifier($0))]) }
        accountList.follow(device == nil ? nil : api, id: signIn)
        // the balance is one network's, and what is shown of it a person's
        let person = [deviceManager.parsedJwt?.networkId, deviceManager.parsedJwt?.userId]
            .compactMap { $0?.idStr }
            .joined(separator: " ")
        computeBar.follow(device == nil ? nil : api, id: signIn, person: person)
        followOpen()
        holder.controller?.refreshAvailability()
        host.signInChanged()
        check()
    }

    /// The controller's next screen, or nil once its network space is gone.
    private func follow(_ next: SidecarShellScreen?) {
        let next = next ?? .closed
        let isFirst = screen.version == 0
        if next != screen {
            screen = next
        }
        accountList.setPreview(next.isPreview)
        followOpen()
        if isFirst {
            // its controller has just opened, and heard nothing yet
            holder.controller?.setForeground(isForeground)
        }
        check()
    }

    /// The compute balance is there while the shell is open, and for nobody
    /// else. A preview isn't open. Exact, so a sign-in that ends takes it along
    /// before the tabs follow.
    private func followOpen() {
        let controller = device == nil ? nil : holder.controller
        computeBar.setOn(controller?.isOpen ?? false, isKnown: controller?.isSettled ?? false)
    }

    /// Asks whether the shell is open for the sign-in held now, exactly, and
    /// gives the host its account. The device's calls may wait on the tunnel,
    /// so they are made off the main actor.
    private func check() {
        checkCount += 1
        let id = checkCount
        guard let device, let controller = holder.controller,
              let networkId = deviceManager?.parsedJwt?.networkId?.idStr else {
            host.setAccount(nil, isGateOpen: false, shell: nil)
            return
        }
        let question = SidecarSignInCheck(
            controller: controller,
            device: device,
            betaStateId: beta?.device === device ? beta?.stateId : nil
        ) { [weak self] clientId, isOpen in
            guard let self, self.checkCount == id else { return }
            // early access was told just now
            self.followOpen()
            self.host.setAccount(
                clientId.isEmpty ? nil : SidecarHost.Account(
                    networkId: networkId, deviceClientId: clientId, device: device),
                isGateOpen: isOpen,
                shell: controller.shell
            )
        }
        queue.async {
            question.ask()
        }
    }
}

/// What the check asks, off the main actor, and who takes the answer on it.
/// Unchecked: the sdk's objects may be called from any thread.
private struct SidecarSignInCheck: @unchecked Sendable {
    let controller: SidecarShellController
    let device: SdkDeviceRemote
    /// early access as read for this sign-in, nil where it wasn't
    let betaStateId: String?
    let take: @MainActor (_ clientId: String, _ isOpen: Bool) -> Void

    func ask() {
        if let betaStateId {
            controller.setBeta(betaStateId, signInId: controller.signInId)
        }
        let clientId = device.getClientId()?.idStr ?? ""
        let isOpen = controller.isOpen
        DispatchQueue.main.async {
            take(clientId, isOpen)
        }
    }
}
