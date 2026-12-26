//
//  ComputeBar.swift
//  URnetwork
//
//  The compute balance as every bar of it shows: the storage that the plan
//  includes, which is used before any of the balance, then what was used since
//  the plan's renewal or in the last 30 days, what is set aside, and what is
//  available. The sdk's controller makes every sum and share, and reads again
//  with each read of the transfer balance. There is one for the app, which
//  SidecarShell keeps on the sign-in, with a sidecar or without, so the bars
//  of every window say the same. It is on while the shell is open, and
//  otherwise there is no compute balance anywhere. The widgets' bar is written
//  from it.
//

import Combine
import Foundation
import URnetworkSdk

@MainActor
final class ComputeBar: ObservableObject {

    /// Nil before the controller first answers for this sign-in, and while it
    /// is off.
    @Published private(set) var screen: ComputeBarScreen?

    /// The compute balance is there for this account: its bars and its page.
    @Published private(set) var isOn = false

    /// What the bars draw now: nothing, and no room for it, while it is off.
    /// While the next answer is on its way there is what the last one had: no
    /// bar where there was none, and room for the included storage where it
    /// had some, so that nothing moves.
    var drawn: ComputeBarScreen {
        isOn ? screen ?? settled(ComputeBarScreen()) : ComputeBarScreen(isShown: false)
    }

    private let holder = SidecarScreenHolder<SdkApi, ComputeBarController> { ComputeBarController(api: $0) }
    private let widget: ComputeBarWidget
    private var subscription: AnyCancellable?

    private var api: SdkApi?
    private var id: AnyHashable?
    private var person = ""
    private var isForeground = true
    /// the controller that is open knows whether it is on
    private var isTold = false
    /// it is off, and nothing is kept of when it was on
    private var isForgotten = false
    // what the controller is told, kept for the one that opens next
    private var sidecar: SdkSidecar?

    /// What the last answer had, kept through a restart.
    private enum Last: String {
        case bar
        /// this person has no bar
        case hidden
        /// it began with the storage that the plan includes
        case storage
    }
    private var last: Last {
        get { defaults.string(forKey: Self.lastKey).flatMap(Last.init) ?? .bar }
        set {
            if newValue != last {
                defaults.set(newValue.rawValue, forKey: Self.lastKey)
            }
        }
    }
    private let defaults: UserDefaults
    private static let lastKey = "sidecar.compute-bar.last"

    init(widget: ComputeBarWidget? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.widget = widget ?? ComputeBarWidget()
        subscription = holder.$screen
            .sink { [weak self] screen in
                self?.take(screen)
            }
    }

    /// The network space's api and the sign-in it holds, none signed out. A
    /// controller is one sign-in's. `person` is whose it is, "" signed out or
    /// while the app hasn't read it yet.
    func follow(_ api: SdkApi?, id: AnyHashable?, person: String) {
        if person != self.person {
            if !self.person.isEmpty {
                // the widgets don't keep one person's balance for the next
                forget()
            }
            self.person = person
        }
        self.api = api
        self.id = id
        follow()
    }

    /// Whether the shell is open for this account, which alone decides whether
    /// there is a compute balance. `isKnown` is false while the shell has no
    /// answer yet, as each start of the app begins: there is no bar then, but
    /// what the widgets show stays.
    func setOn(_ isOn: Bool, isKnown: Bool) {
        if isOn != self.isOn {
            self.isOn = isOn
            if let controller = holder.controller, isTold {
                controller.setOn(isOn)
            }
            if isOn {
                isForgotten = false
            } else {
                screen = nil
            }
        }
        if !isOn, isKnown, !isForgotten {
            forget()
            isForgotten = true
        }
    }

    /// The sidecar tells of a charge on this device. None before it closes.
    func attach(_ sidecar: SdkSidecar?) {
        self.sidecar = sidecar
        holder.controller?.attach(sidecar)
    }

    /// The app is in front in any window. Behind, nothing is read.
    func setForeground(_ isForeground: Bool) {
        self.isForeground = isForeground
        follow()
    }

    /// Reads again, for the person's Retry.
    func refresh() {
        holder.controller?.refresh()
    }

    private func follow() {
        holder.follow(api, id: id, isShown: isForeground)
    }

    private func forget() {
        widget.clear()
        last = .bar
    }

    /// The controller's next screen. What it says while it is off, or before it
    /// is told that it is on, is that there is no bar, which is no answer.
    func take(_ next: ComputeBarScreen?) {
        guard let next else {
            isTold = false
            screen = nil
            return
        }
        guard isTold else {
            // it has just opened
            isTold = true
            holder.controller?.attach(sidecar)
            holder.controller?.setOn(isOn)
            return
        }
        guard isOn else { return }
        let drawn = settled(next)
        screen = drawn
        widget.write(drawn)
    }

    /// The screen as it is drawn: one without an answer keeps the last one's
    /// form.
    func settled(_ screen: ComputeBarScreen) -> ComputeBarScreen {
        var settled = screen
        if screen.hasNoBar {
            last = .hidden
        } else if screen.hasAmounts {
            last = screen.hasStorage ? .storage : .bar
        } else {
            settled.isShown = last != .hidden
            settled.hasStorage = last == .storage
        }
        return settled
    }
}

/// What a bar of the compute balance draws.
struct ComputeBarScreen: SidecarScreenValue, Equatable {

    /// the whole width, of which the parts are given
    static let allPoints: Int64 = 10_000

    var version: Int64 = 0
    /// False where the server has no compute, or this person may not see what
    /// the network spends, and before the controller is told that it is on:
    /// there is no bar then, and no room for one.
    var isShown = true
    var shown = KitShown.loading
    /// the first UTC day that the used part counts from
    var sinceDay = ""

    /// The plan includes storage that this network can use: the bar and its
    /// legend begin with it.
    var hasStorage = false
    /// can be above what is included, which the balance then pays for
    var storageUsedByteCount: Int64 = 0
    var storageIncludedByteCount: Int64 = 0

    var usedNanoUsd: Int64 = 0
    var setAsideNanoUsd: Int64 = 0
    /// below 0 for a balance that ran under
    var availableNanoUsd: Int64 = 0

    // of `allPoints`, in the bar's order; what is available is the rest of the
    // track. All 0 for an empty bar
    var storageUsedPoints: Int64 = 0
    var storageLeftPoints: Int64 = 0
    var usedPoints: Int64 = 0
    var setAsidePoints: Int64 = 0
    var availablePoints: Int64 = 0

    /// The amounts are known: the last ones, where a later read failed, and
    /// zeros for somebody who never bought compute.
    var hasAmounts: Bool { shown.body == .content || shown.body == .empty }

    var isLoading: Bool { shown.body == .skeleton }

    /// The answer is that this person has no bar.
    var hasNoBar: Bool { shown.body == .unavailable || shown.body == .notAllowed }

    /// A Retry of the bar's own, where the transfer bar above it has none.
    func offersRetry(transferOffersRetry: Bool) -> Bool {
        shown.body == .failed && shown.canRetry && !transferOffersRetry
    }
}

final class ComputeBarController: SidecarScreenController {

    private let bar: SdkSidecarComputeBarViewController

    init?(api: SdkApi) {
        guard let bar = api.openSidecarComputeBarViewController() else { return nil }
        self.bar = bar
    }

    // MARK: SidecarScreenController

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = bar.add(ComputeBarChanged(changed))
        return { sub?.close() }
    }

    func start() { bar.start() }
    func stop() { bar.stop() }
    func close() { bar.close() }

    func read(after held: ComputeBarScreen?) -> ComputeBarScreen? {
        bar.getSnapshot().map(ComputeBarScreen.init)
    }

    // MARK: what the app tells it

    func setOn(_ isOn: Bool) { bar.setOn(isOn) }
    func attach(_ sidecar: SdkSidecar?) { bar.attach(sidecar) }
    func refresh() { bar.refresh() }
}

/// The controller's listener, on an sdk thread.
private final class ComputeBarChanged: NSObject, SdkSidecarComputeBarViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func computeBarChanged() {
        changed()
    }
}

extension ComputeBarScreen {
    init(_ snapshot: SdkSidecarComputeBarSnapshot) {
        self.init(
            version: snapshot.version,
            isShown: snapshot.shown,
            shown: KitShown(snapshot.read),
            sinceDay: snapshot.periodStartDay,
            hasStorage: snapshot.storageShown,
            storageUsedByteCount: snapshot.storageUsedByteCount,
            storageIncludedByteCount: snapshot.storageIncludedByteCount,
            usedNanoUsd: snapshot.usedNanoUsd,
            setAsideNanoUsd: snapshot.setAsideNanoUsd,
            availableNanoUsd: snapshot.availableNanoUsd,
            storageUsedPoints: snapshot.storageUsedPoints,
            storageLeftPoints: snapshot.storageLeftPoints,
            usedPoints: snapshot.usedPoints,
            setAsidePoints: snapshot.setAsidePoints,
            availablePoints: snapshot.availablePoints
        )
    }
}

/// The bar's words, the same in the app and, written by it, in the widgets.
enum ComputeBarWords {
    static var name: String { sidecarText("account_compute_balance") }

    /// What is available, nil while it isn't known.
    static func amount(_ screen: ComputeBarScreen) -> String? {
        screen.hasAmounts ? KitMoney.text(nanoUsd: screen.availableNanoUsd, form: .balance) : nil
    }

    /// "3.2 GB of 10 GB", nil where no storage is included or it isn't known.
    static func storage(_ screen: ComputeBarScreen) -> String? {
        guard screen.hasStorage, screen.hasAmounts else { return nil }
        return storage(used: screen.storageUsedByteCount, included: screen.storageIncludedByteCount)
    }

    /// The sizes are written as the Storage page writes them.
    static func storage(used: Int64, included: Int64) -> String {
        sidecarText("compute_storage_used_of", sidecarSize(used), sidecarSize(included))
    }

    /// The whole bar for a screen reader: its name alone while the amounts
    /// aren't known.
    static func label(_ screen: ComputeBarScreen) -> String {
        guard screen.hasAmounts else { return name }
        let used = KitMoney.text(nanoUsd: screen.usedNanoUsd, form: .balance)
        let setAside = KitMoney.text(nanoUsd: screen.setAsideNanoUsd, form: .balance)
        let available = KitMoney.text(nanoUsd: screen.availableNanoUsd, form: .balance)
        guard screen.hasStorage else { return sidecarText("compute_bar_label", used, setAside, available) }
        return sidecarText(
            "compute_bar_label_storage", sidecarSize(screen.storageUsedByteCount),
            sidecarSize(screen.storageIncludedByteCount), used, setAside, available
        )
    }

    /// "Used since Dec 14", nil while it isn't known.
    static func since(_ screen: ComputeBarScreen) -> String? {
        guard screen.hasAmounts else { return nil }
        return ModelWords.day(screen.sinceDay).map { sidecarText("compute_used_since", $0) }
    }
}

/// Hands the widgets the bar as the app draws it, words included: they have
/// neither the sdk nor the sidecar's texts. What a read is still to answer, or
/// could not, leaves what they show.
@MainActor
final class ComputeBarWidget {
    private let load: () -> WidgetComputeSnapshot?
    private let save: (WidgetComputeSnapshot?) -> Bool
    private let reload: () -> Void

    init(
        load: @escaping () -> WidgetComputeSnapshot? = WidgetSnapshotStore.loadCompute,
        save: @escaping (WidgetComputeSnapshot?) -> Bool = WidgetSnapshotStore.saveCompute,
        reload: @escaping () -> Void = WidgetRefresh.reloadDashboard
    ) {
        self.load = load
        self.save = save
        self.reload = reload
    }

    func write(_ screen: ComputeBarScreen) {
        guard !screen.hasNoBar else {
            clear()
            return
        }
        guard let next = WidgetComputeSnapshot(screen), next != load() else { return }
        if save(next) {
            reload()
        }
    }

    /// No bar: none is shown to this person, or another one signed in.
    func clear() {
        if load() != nil, save(nil) {
            reload()
        }
    }
}

extension WidgetComputeSnapshot {
    init?(_ screen: ComputeBarScreen) {
        guard screen.isShown, let amount = ComputeBarWords.amount(screen) else { return nil }
        self.init(
            name: ComputeBarWords.name,
            amount: amount,
            label: ComputeBarWords.label(screen),
            isBelowZero: screen.availableNanoUsd < 0,
            storageUsedPoints: screen.storageUsedPoints,
            storageLeftPoints: screen.storageLeftPoints,
            usedPoints: screen.usedPoints,
            setAsidePoints: screen.setAsidePoints,
            availablePoints: screen.availablePoints
        )
    }
}
