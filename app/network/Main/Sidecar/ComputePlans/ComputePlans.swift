//
//  ComputePlans.swift
//  URnetwork
//
//  The plan sheets of the signed-in app (DESIGN-UI T63 to T68): one
//  controller for as long as somebody is signed in, so that a payment outlives
//  the page that began it. What it keeps over a restart is written at each
//  change: a payment nobody can tell of yet must not be sold again.
//

import Combine
import SwiftUI
import URnetworkSdk

@MainActor
final class ComputePlans: ObservableObject {
    /// What the controller opens on: whose sheets they are, and in which
    /// build.
    struct Source {
        let account: SidecarAccountSource
        let person: String
        let isBeta: Bool
    }

    /// What the app itself can do for a payment.
    struct App {
        /// opens a payment's page: whether a browser took it
        var openPage: (URL) async -> Bool
        /// reads again whether the network is a guest's
        var checkGuest: () -> Void
        /// runs a store's purchase where the store can be reached, or not at
        /// all: the Mac App Store's honors the tunnel, so the connection drops
        /// for it once the person agreed
        var reachingStore: (() async -> Void) async -> Void
    }

    @Published private(set) var screen: ComputePlansScreen?
    /// the sign-in that what was pressed waits for, over its sheet or page
    @Published private(set) var signIn: ComputeSignInStep?
    /// why the enclave's sheet opened, where a tap elsewhere wasn't enough
    @Published private(set) var enclaveWhy: String?

    /// the app's own sheets that these open over, the one in front last
    @Published private var sheetIds: [UUID] = []

    private let holder: SidecarScreenHolder<Source, ComputePlansController>
    private let kept: ComputePlansKept
    private let store: ComputeStore?
    private var app: App?
    private var following: AnyCancellable?

    private var person = ""
    private var written: ComputePlansKept.Value?
    /// the controller that was told what the app knows
    private weak var told: ComputePlansController?
    private var guestId = SdkSidecarComputeGuestUnknown
    private var proStore = ""
    private var proRenewals: [String: Int64] = [:]
    /// one that ended while no controller was open: a mail app with the code
    /// closes the sidecar
    private var endedSignIn: ComputeSignInStep?
    private var asked = ComputeAsked()

    init(kept: ComputePlansKept = .shared, store: ComputeStore? = ComputePlans.buildStore) {
        self.kept = kept
        self.store = store
        holder = SidecarScreenHolder { source in
            ComputePlansController(source.account, isBeta: source.isBeta, kept: kept.value(of: source.person))
        }
        following = holder.$screen.sink { [weak self] screen in
            self?.take(screen)
        }
    }

    /// The store of a build that sells through one.
    nonisolated static var buildStore: ComputeStore? {
        #if DIRECT_DOWNLOAD
        return nil
        #else
        return ComputeAppStore(family: .compute)
        #endif
    }

    /// The sheets' actions, nil while there is nothing to act on.
    var controller: ComputePlansController? { holder.controller }

    // MARK: what the shell tells

    /// Runs while the app does, for the person signed in.
    func follow(_ source: SidecarAccountSource?, id: AnyHashable?, person: String, isBeta: Bool, isActive: Bool, app: App) {
        self.app = app
        if person != self.person {
            // nothing of one person stays for the next
            self.person = person
            written = nil
            screen = nil
            signIn = nil
            endedSignIn = nil
            asked = ComputeAsked()
            guestId = SdkSidecarComputeGuestUnknown
            proStore = ""
            proRenewals = [:]
        }
        let ready = person.isEmpty ? nil : source.map { Source(account: $0, person: person, isBeta: isBeta) }
        holder.follow(ready, id: id.map { AnyHashable([$0, AnyHashable(person), AnyHashable(isBeta)]) }, isShown: isActive)
    }

    /// Whether the network is a guest's, an SdkSidecarComputeGuest*: one has to
    /// add a sign-in before they pay.
    static func guestId(claim: Bool?, balance: SubscriptionBalanceViewModel) -> String {
        guard claim == true || balance.isGuestKnown else {
            return SdkSidecarComputeGuestUnknown
        }
        return GuestAccount.isGuest(guestModeClaim: claim, serverGuest: balance.isGuest)
            ? SdkSidecarComputeGuestYes : SdkSidecarComputeGuestNo
    }

    func setGuest(_ next: String) {
        guard next != guestId else { return }
        guestId = next
        controller?.setGuest(next)
    }

    /// The store that renews UR Pro, "" for none.
    func setProStore(_ store: String) {
        guard store != proStore else { return }
        proStore = store
        controller?.setProStore(store)
    }

    /// When UR Pro renews, by its store. A store that isn't here doesn't renew
    /// it.
    func setProRenewals(_ renewals: [String: Int64]) {
        guard renewals != proRenewals else { return }
        let ended = proRenewals.keys.filter { renewals[$0] == nil }
        proRenewals = renewals
        ended.forEach { controller?.setProRenewal($0, millis: 0) }
        renewals.forEach { controller?.setProRenewal($0.key, millis: $0.value) }
    }

    // MARK: what a page asks

    /// Opens a sheet (SdkSidecarComputeSheet*), or with "" the one that the
    /// action needs: model, enclave, search or storage.
    func open(_ sheetId: String, actionId: String) {
        ask { $0.open(sheetId, actionId: actionId) }
    }

    /// Starts an enclave, for the network's mail and search or for the
    /// person's agents (T67). `why` stands at the sheet's top.
    func openEnclave(isIndexer: Bool, why: String? = nil) {
        ask { $0.openEnclave(isIndexer: isIndexer) }
        enclaveWhy = why
    }

    func open(_ request: ComputePlansScreen.Request) {
        ask { $0.open(request) }
    }

    // a press that comes while the sidecar opens is not lost
    private func ask(_ open: @escaping (ComputePlansController) -> Void) {
        enclaveWhy = nil
        if let controller {
            open(controller)
        } else {
            asked.ask(open)
        }
    }

    /// What was pressed goes on by itself once the sign-in is there, and is
    /// dropped where the person left the step.
    func signInAdded() { signIn?.isDone = true }

    func closeSignIn() { signIn?.isShown = false }

    /// It is gone from the screen, so that what follows can open.
    func signInEnded() {
        guard let step = signIn else { return }
        signIn = nil
        if let controller {
            controller.done(0, kindId: step.kindId, outcomeId: step.outcomeId)
        } else {
            endedSignIn = step
        }
    }

    // MARK: where they open

    /// Only what is in front can open a sheet: the sheet `id`, or the app
    /// itself, which is nil.
    func opens(over id: UUID?) -> Bool { sheetIds.last == id }

    func sheetOpened(_ id: UUID) {
        if !sheetIds.contains(id) {
            sheetIds.append(id)
        }
    }

    func sheetClosed(_ id: UUID) {
        sheetIds.removeAll { $0 == id }
    }

    // MARK: each snapshot

    private func take(_ next: ComputePlansScreen?) {
        // the sheet that a person left for their browser is there when they
        // come back, although a phone closes the sidecar meanwhile
        guard let next else { return }
        screen = next
        keep(next)
        guard let controller else { return }
        if told !== controller {
            told = controller
            begin(controller)
        }
        for handoff in next.handoffs {
            run(handoff, controller)
        }
    }

    // at once and at each change: a restart finds it
    private func keep(_ screen: ComputePlansScreen) {
        let value = ComputePlansKept.Value(state: screen.savedState, suggestionId: screen.suggestionId)
        guard value != written else { return }
        written = value
        kept.set(value, of: person)
    }

    private func begin(_ controller: ComputePlansController) {
        controller.setGuest(guestId)
        controller.setProStore(proStore)
        proRenewals.forEach { controller.setProRenewal($0.key, millis: $0.value) }
        if let endedSignIn {
            self.endedSignIn = nil
            controller.done(0, kindId: endedSignIn.kindId, outcomeId: endedSignIn.outcomeId)
        }
        asked.take()?(controller)
        if let store {
            Task {
                // the purchases that the server hasn't answered for
                for proof in await store.proofs() {
                    controller.report(proof)
                }
            }
        }
    }

    private func run(_ handoff: ComputePlansScreen.Handoff, _ controller: ComputePlansController) {
        guard let app, controller.take(handoff.id) else { return }
        if let step = ComputeSignInStep(handoff, purchaseStateId: screen?.purchase.stateId ?? "") {
            // answered once the step ends
            signIn = step
            return
        }
        // each on its own: the store's sheet may stay open for long
        let productIds = screen?.plans.map(\.productId).filter { !$0.isEmpty } ?? []
        Task {
            await ComputeHandoffs(target: controller, store: store, productIds: productIds, app: app).run(handoff)
        }
    }
}

/// A sign-in that the person's own press asked for. Only a handoff opens one,
/// never a sheet that opened or what a button says: an agent that ran out of
/// credit opens a sheet too.
struct ComputeSignInStep {
    /// the handoff that asked for it: a guest adds a sign-in, or the person signs
    /// in to the account again, which no agent on this device can
    let kindId: String
    /// what the account's sign-in is for
    let why: String
    var isShown = true
    var isDone = false

    /// Nil for a handoff that asks for no sign-in.
    init?(_ handoff: ComputePlansScreen.Handoff, purchaseStateId: String) {
        kindId = handoff.kindId
        switch handoff.kindId {
        case SdkSidecarComputeHandoffAddSignIn:
            why = ""
        case SdkSidecarComputeHandoffAccountSignIn:
            // one sign-in is for one of the two: a payment, or pay as you go
            why = purchaseStateId == SdkSidecarComputePurchaseAccountSignIn
                ? sidecarText("compute_buy_sign_in") : sidecarText("compute_paygo_sign_in")
        default:
            return nil
        }
    }

    var outcomeId: String { isDone ? SdkSidecarComputeOutcomeDone : SdkSidecarComputeOutcomeCancelled }
}

extension ComputePlans.App {
    @MainActor
    init(openURL: OpenURLAction, balance: SubscriptionBalanceViewModel, connect: ConnectViewModel) {
        self.init(
            openPage: { url in
                await withCheckedContinuation { opened in
                    openURL(url) { opened.resume(returning: $0) }
                }
            },
            checkGuest: {
                Task { await balance.fetchSubscriptionBalance() }
            },
            reachingStore: { await connect.purchaseAroundConnection($0) }
        )
    }
}

/// A sheet that a person asked for before there was a controller to open it:
/// the last one, and for a moment only, since later they are elsewhere.
struct ComputeAsked {
    static let keptSeconds: TimeInterval = 5

    private var open: ((ComputePlansController) -> Void)?
    private var askedAt = Date.distantPast

    mutating func ask(at: Date = Date(), _ open: @escaping (ComputePlansController) -> Void) {
        self.open = open
        askedAt = at
    }

    /// Gives it once.
    mutating func take(now: Date = Date()) -> ((ComputePlansController) -> Void)? {
        defer { open = nil }
        return now.timeIntervalSince(askedAt) <= Self.keptSeconds ? open : nil
    }
}

private struct ComputePlansKey: EnvironmentKey {
    static let defaultValue: ComputePlans? = nil
}

extension EnvironmentValues {
    /// The plan sheets of the signed-in app, nil outside of it.
    var computePlans: ComputePlans? {
        get { self[ComputePlansKey.self] }
        set { self[ComputePlansKey.self] = newValue }
    }
}

extension View {
    /// Has the plan sheets over the signed-in app, for every page in it.
    func hasComputePlans(api: SdkApi, urApiService: UrApiServiceProtocol) -> some View {
        modifier(ComputePlansHost(api: api, urApiService: urApiService))
    }
}

private struct ComputePlansHost: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var balance: SubscriptionBalanceViewModel
    @EnvironmentObject private var connect: ConnectViewModel
    @ObservedObject private var storeTest = StoreTestBuild.shared
    @StateObject private var plans = ComputePlans()

    let api: SdkApi
    let urApiService: UrApiServiceProtocol

    private struct Followed: Equatable {
        let sourceId: AnyHashable?
        let person: String
        let isBeta: Bool
        let isActive: Bool
    }

    func body(content: Content) -> some View {
        content
            .environment(\.computePlans, plans)
            .modifier(ComputePlansPresenting(plans: plans, urApiService: urApiService))
            .onAppear { follow(followed) }
            .onChange(of: followed) { follow($0) }
            .onChange(of: guestId) { plans.setGuest($0) }
            .onChange(of: balance.currentSubscriptionStoreClass) { plans.setProStore($0) }
            .task(id: "\(person) \(balance.currentSubscriptionStoreClass)") { await readRenewals() }
            .onChange(of: plans.screen?.purchase.stateId == SdkSidecarComputePurchaseDone) { isDone in
                if isDone {
                    // the rest of the app learns of the plan
                    Task { await balance.fetchSubscriptionBalance() }
                }
            }
    }

    /// Whose sheets they are: a member of this network.
    private var person: String {
        guard let claims = deviceManager.parsedJwt, let networkId = claims.networkId?.idStr,
              // in a personal network its one person is its owner
              let memberId = (claims.memberId ?? claims.userId)?.idStr else { return "" }
        return networkId + "/" + memberId
    }

    private var followed: Followed {
        Followed(
            sourceId: host.accountSource?.id, person: person, isBeta: storeTest.isOn,
            isActive: presentationActive
        )
    }

    private var guestId: String {
        ComputePlans.guestId(claim: deviceManager.parsedJwt?.guestMode, balance: balance)
    }

    private func follow(_ followed: Followed) {
        plans.follow(
            host.accountSource?.source, id: followed.sourceId, person: followed.person, isBeta: followed.isBeta,
            isActive: followed.isActive,
            app: .init(openURL: openURL, balance: balance, connect: connect)
        )
        plans.setGuest(guestId)
        plans.setProStore(balance.currentSubscriptionStoreClass)
    }

    private func readRenewals() async {
        guard !person.isEmpty, !balance.currentSubscriptionStoreClass.isEmpty else {
            plans.setProRenewals([:])
            return
        }
        // a read that failed says nothing
        guard let windows = await ProWindowReading.read(api: api), !Task.isCancelled else { return }
        var renewals: [String: Int64] = [:]
        for window in windows where window.renews {
            if let end = window.end {
                renewals[window.storeClass] = Int64(end.timeIntervalSince1970 * 1000)
            }
        }
        plans.setProRenewals(renewals)
    }
}
