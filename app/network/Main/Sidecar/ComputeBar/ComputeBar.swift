//
//  ComputeBar.swift
//  URnetwork
//
//  The compute balance as every bar of it shows: what was used since the
//  plan's renewal or in the last 30 days, what is set aside, and what is
//  available. The sdk's controller makes every sum and share, and reads again
//  with each read of the transfer balance. There is one for the app, which
//  SidecarShell keeps on the sign-in, with a sidecar or without, so the bars
//  of every window say the same. The widgets' bar is written from it.
//

import Combine
import Foundation
import URnetworkSdk

@MainActor
final class ComputeBar: ObservableObject {

    /// Nil before the controller first answers for this sign-in.
    @Published private(set) var screen: ComputeBarScreen?

    /// What the bars draw now. Where the last answer was that there is no bar,
    /// none shows while the next one is on its way: it would go again.
    var drawn: ComputeBarScreen { screen ?? ComputeBarScreen(isShown: !wasHidden) }

    private let holder = SidecarScreenHolder<SdkApi, ComputeBarController> { ComputeBarController(api: $0) }
    private let widget: ComputeBarWidget
    private var subscription: AnyCancellable?

    private var api: SdkApi?
    private var id: AnyHashable?
    private var person = ""
    private var isForeground = true
    // what the controller is told, kept for the one that opens next
    private var sidecar: SdkSidecar?

    /// The last answer was that this person has no bar, kept through a restart.
    private var wasHidden: Bool {
        get { defaults.bool(forKey: Self.hiddenKey) }
        set {
            if newValue != wasHidden {
                defaults.set(newValue, forKey: Self.hiddenKey)
            }
        }
    }
    private let defaults: UserDefaults
    private static let hiddenKey = "sidecar.compute-bar.hidden"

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
                widget.clear()
                wasHidden = false
            }
            self.person = person
        }
        self.api = api
        self.id = id
        follow()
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

    private func take(_ next: ComputeBarScreen?) {
        let isFirst = screen == nil && next != nil
        let next = next.map { settled($0) }
        screen = next
        if isFirst {
            // its controller has just opened, and was told nothing yet
            holder.controller?.attach(sidecar)
        }
        if let next {
            widget.write(next)
        }
    }

    /// The screen as it is drawn, which a read without an answer doesn't
    /// change from no bar to one.
    func settled(_ screen: ComputeBarScreen) -> ComputeBarScreen {
        var settled = screen
        if !screen.isShown || screen.hasAmounts {
            wasHidden = !screen.isShown
        } else if wasHidden {
            settled.isShown = false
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
    /// the network spends: there is no bar then, and no room for one.
    var isShown = true
    var shown = KitShown.loading
    /// the first UTC day that the used part counts from
    var sinceDay = ""

    var usedNanoUsd: Int64 = 0
    var setAsideNanoUsd: Int64 = 0
    /// below 0 for a balance that ran under
    var availableNanoUsd: Int64 = 0

    // of `allPoints`; what is available is the rest of the track. All 0 for an
    // empty bar
    var usedPoints: Int64 = 0
    var setAsidePoints: Int64 = 0
    var availablePoints: Int64 = 0

    /// The amounts are known: the last ones, where a later read failed, and
    /// zeros for somebody who never bought compute.
    var hasAmounts: Bool { shown.body == .content || shown.body == .empty }

    var isLoading: Bool { shown.body == .skeleton }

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
            usedNanoUsd: snapshot.usedNanoUsd,
            setAsideNanoUsd: snapshot.setAsideNanoUsd,
            availableNanoUsd: snapshot.availableNanoUsd,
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

    /// The whole bar for a screen reader: its name alone while the amounts
    /// aren't known.
    static func label(_ screen: ComputeBarScreen) -> String {
        guard screen.hasAmounts else { return name }
        return sidecarText(
            "compute_bar_label",
            KitMoney.text(nanoUsd: screen.usedNanoUsd, form: .balance),
            KitMoney.text(nanoUsd: screen.setAsideNanoUsd, form: .balance),
            KitMoney.text(nanoUsd: screen.availableNanoUsd, form: .balance)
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
        guard screen.isShown else {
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
            usedPoints: screen.usedPoints,
            setAsidePoints: screen.setAsidePoints,
            availablePoints: screen.availablePoints
        )
    }
}
