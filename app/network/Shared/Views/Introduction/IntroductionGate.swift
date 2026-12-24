//
//  IntroductionGate.swift
//  URnetwork
//

import SwiftUI

/// Decides whether the post-signup introduction is shown and records that it
/// finished.
///
/// The introduction runs once for a network created on this device. Signing
/// in arms it in memory (`introductionComplete == false`) and in the SDK's
/// persisted local state (`canPromptIntroFunnel`). Finishing or skipping it
/// has to clear both: a view whose state is rebuilt (a re-created navigation
/// root, a scene the system restores) re-reads the gate, and clearing only
/// the presented flag brought the introduction back.
enum IntroductionGate {

    /// Pro networks and an unknown balance never see the introduction; every
    /// other network sees it until it is marked complete.
    static func shouldDisplay(
        introductionComplete: Bool,
        isPro: Bool,
        balanceUnavailable: Bool = false
    ) -> Bool {
        if isPro || balanceUnavailable {
            return false
        }
        return !introductionComplete
    }

    /// Marks the introduction finished in memory and persists it, so no
    /// rebuilt view or later launch shows it again. `persist` writes the SDK
    /// flag; it runs before the caller navigates away.
    static func finish(introductionComplete: Binding<Bool>, persist: () -> Void) {
        persist()
        if !introductionComplete.wrappedValue {
            introductionComplete.wrappedValue = true
        }
    }
}

#if os(macOS)
/// The introduction closed on the Mac by a click outside or Escape, which is
/// neither Skip nor its end (the offer page and the pages after it finish it):
/// it comes back once, at the app's next start, and
/// closed again it counts as finished. Remembered on this Mac for the one
/// network; the SDK's flag, which the phones share, changes only as it
/// finishes.
@MainActor
struct IntroductionReturn {

    enum Closing {
        /// finished before it closed, or opened by hand
        case nothing
        /// closed for the first time
        case returns
        /// closed again
        case finishes
    }

    /// One start of the app: every window and every rebuilt view shares it.
    @MainActor
    final class Start {
        static let current = Start()
        fileprivate var closedNetworkId: String?
    }

    static let defaultsKey = "introduction.closedNetworkId"

    var defaults = UserDefaults.standard
    var start = Start.current

    /// Whether this start shows the introduction again to `networkId`.
    func isDue(networkId: String?) -> Bool {
        guard let networkId, !networkId.isEmpty else {
            return false
        }
        return defaults.string(forKey: Self.defaultsKey) == networkId
            && start.closedNetworkId != networkId
    }

    /// The sheet is gone. A network that isn't known can't come back to it.
    func closed(networkId: String?, introductionComplete: Bool) -> Closing {
        if isDue(networkId: networkId) {
            return .finishes
        }
        if introductionComplete {
            return .nothing
        }
        guard let networkId, !networkId.isEmpty else {
            return .finishes
        }
        defaults.set(networkId, forKey: Self.defaultsKey)
        start.closedNetworkId = networkId
        return .returns
    }

    /// `networkId` has Pro, bought since it closed the introduction: that one
    /// isn't coming back, not even when Pro ends.
    func hasPro(networkId: String?) {
        if let networkId, defaults.string(forKey: Self.defaultsKey) == networkId {
            clear()
        }
    }

    /// Finished: nothing comes back.
    func clear() {
        defaults.removeObject(forKey: Self.defaultsKey)
    }
}
#endif
