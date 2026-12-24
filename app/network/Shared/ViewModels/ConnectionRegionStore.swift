//
//  ConnectionRegionStore.swift
//  URnetwork
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * The connection region (the ingress country): where the user says they
 * connect from. It picks the DNS the app uses to reach URnetwork's own names
 * (api, connect, extenders): its encrypted resolvers ahead of the defaults,
 * then an unencrypted last resort for URnetwork names only. It never changes
 * the tunnel's DNS (the "Traffic DNS" settings).
 *
 * The network space stores it (local only, never sent to the server) and
 * applies it in place from the next lookup. A running packet tunnel takes it
 * in place too: the app's device remote hands it to the tunnel's own copy of
 * the space (sdk device_remote_ingress_dns.go), so a region chosen from the
 * "Can't reach URnetwork" prompt over a stalled connect needs no reconnect.
 * The login screen control and the DNS settings picker read and write that one
 * value. "" is Other / Undisclosed.
 */

/// What the store reads from and writes to: the active network space, or a
/// fake in tests.
protocol ConnectionRegionSource: AnyObject {
    /// lower-case codes of the regions with a recommendation
    func regionCodes() -> [String]
    func dohUrls(_ code: String) -> [String]
    func plainDnsServers(_ code: String) -> [String]
    func storedCode() -> String
    /// stores `code` and returns the stored value ("" for unknown)
    func store(_ code: String) -> String
}

/// The sdk's regions and a network space's stored region.
final class NetworkSpaceConnectionRegionSource: ConnectionRegionSource {
    let networkSpace: SdkNetworkSpace

    init(_ networkSpace: SdkNetworkSpace) {
        self.networkSpace = networkSpace
    }

    func regionCodes() -> [String] {
        controlDohStrings(SdkIngressCountryCodes())
    }

    func dohUrls(_ code: String) -> [String] {
        controlDohStrings(SdkIngressDohUrls(code))
    }

    func plainDnsServers(_ code: String) -> [String] {
        controlDohStrings(SdkIngressPlainDnsServers(code))
    }

    func storedCode() -> String {
        networkSpace.getIngressCountryCode()
    }

    func store(_ code: String) -> String {
        networkSpace.setIngressCountryCode(code)
    }
}

/// One row of the picker. `code` "" is Other / Undisclosed.
struct ConnectionRegionOption: Identifiable, Equatable {
    let code: String
    let name: String

    var id: String { code }
}

/// The localized name of a region code, from the platform locale.
func connectionRegionName(_ code: String, locale: Locale = .current) -> String {
    if code.isEmpty {
        return String(localized: "Other / Undisclosed")
    }
    return locale.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased()
}

/// The picker rows in the sdk's order (SdkConnectionRegionOrder): Other /
/// Undisclosed first, then exactly the regions with a recommendation, by
/// their names in the locale's language, collated for it. The names are the
/// platform's.
func connectionRegionOptions(_ codes: [String], locale: Locale = .current) -> [ConnectionRegionOption] {
    let sdkCodes = SdkNewStringList()
    let sdkNames = SdkNewStringList()
    for code in codes {
        sdkCodes?.add(code)
        sdkNames?.add(connectionRegionName(code.lowercased(), locale: locale))
    }
    // the names' language, as a BCP 47 tag ("pt-BR")
    let language = locale.identifier(.bcp47)
    guard let order = SdkConnectionRegionOrder(sdkCodes, sdkNames, language) else {
        return [ConnectionRegionOption(code: "", name: connectionRegionName("", locale: locale))]
    }
    return (0..<order.len()).map { i in
        let code = order.get(i)
        return ConnectionRegionOption(code: code, name: connectionRegionName(code, locale: locale))
    }
}

/// The resolvers a region selects; both empty means the default resolvers.
struct ConnectionRegionResolvers: Equatable {
    let encrypted: [String]
    let plainFallback: [String]

    var usesDefaults: Bool {
        encrypted.isEmpty && plainFallback.isEmpty
    }
}

@MainActor
final class ConnectionRegionStore: ObservableObject {

    @Published private(set) var options: [ConnectionRegionOption] = []
    /// the stored region, "" for Other / Undisclosed
    @Published private(set) var selectedCode: String = ""

    private var source: ConnectionRegionSource?
    private let locale: Locale

    init(locale: Locale = .current) {
        self.locale = locale
    }

    var loaded: Bool {
        source != nil
    }

    /// Reads the regions and the stored value of `source` (re-read every
    /// time: the other control may have changed it).
    func setup(_ source: ConnectionRegionSource?) {
        self.source = source
        reload()
    }

    func setup(_ networkSpace: SdkNetworkSpace?) {
        setup(networkSpace.map { NetworkSpaceConnectionRegionSource($0) })
    }

    func reload() {
        guard let source else {
            options = connectionRegionOptions([], locale: locale)
            selectedCode = ""
            return
        }
        options = connectionRegionOptions(source.regionCodes(), locale: locale)
        selectedCode = source.storedCode()
    }

    var selectedName: String {
        connectionRegionName(selectedCode, locale: locale)
    }

    /// Stores `code` as the region and shows what the space stored.
    func select(_ code: String) {
        guard let source else {
            return
        }
        selectedCode = source.store(code)
    }

    func resolvers(_ code: String) -> ConnectionRegionResolvers {
        guard let source, !code.isEmpty else {
            return ConnectionRegionResolvers(encrypted: [], plainFallback: [])
        }
        return ConnectionRegionResolvers(
            encrypted: source.dohUrls(code),
            plainFallback: source.plainDnsServers(code)
        )
    }
}

// MARK: can't reach URnetwork

/**
 * Whether `error` raises the "Can't reach URnetwork" prompt: the app could not
 * reach URnetwork at all (DNS, dial, TLS, timeout), as opposed to an answer
 * from the platform (an HTTP status, a result error: auth or validation), and
 * not just once. The sdk's one rule for every app decides (sdk cant_reach.go
 * IsCantReachError), Apple's own URL loading errors included, by domain and
 * code: one failed call is not an outage, failures that last its hold are, and
 * a host that does not exist or a certificate that is not URnetwork's settle
 * it at once. The same failure raises the prompt on every platform (support
 * inbox 7956, 7973).
 */
func isCantReachUrnetworkError(_ error: Error) -> Bool {
    if error is CancellationError {
        return false
    }
    let nsError = error as NSError
    if nsError.domain == NSURLErrorDomain {
        return SdkIsCantReachError("\(NSURLErrorDomain) \(nsError.code)")
    }
    return SdkIsCantReachError(nsError.localizedDescription)
}

/**
 * The app-wide "Can't reach URnetwork" prompt. Api calls report their
 * failures, and a signed-in connect reports its window's diagnosis; a
 * can't-reach failure or a turn to the platform being unreachable raises the
 * prompt, which opens the connection region picker. It never changes the
 * region by itself. CantReachPromptState decides when it is over.
 */
@MainActor
final class CantReachUrnetworkPrompt: ObservableObject {

    static let shared = CantReachUrnetworkPrompt()

    @Published private(set) var visible = false

    /// Tells the sdk of the user's Close (sdk cant_reach.go).
    private let noteClosed: () -> Void

    init(noteClosed: @escaping () -> Void = { SdkNoteCantReachClosed() }) {
        self.noteClosed = noteClosed
    }

    private var state = CantReachPromptState() {
        didSet {
            if visible != state.visible {
                visible = state.visible
            }
        }
    }

    /// Raises the prompt for a can't-reach failure; returns whether it did.
    @discardableResult
    func report(_ error: Error) -> Bool {
        guard isCantReachUrnetworkError(error) else {
            return false
        }
        state.callFailed()
        return true
    }

    /// A signed-in connect's window report: raises the prompt when its
    /// diagnosis has just turned to the platform being unreachable, once per
    /// turn, as Windows does (the sdk's CantReachOnStall), and takes away the
    /// one it raised when its diagnosis turns to anything else. Returns whether
    /// it raised it.
    @discardableResult
    func reportStall(previousStallReason: String, stallReason: String) -> Bool {
        let turned = SdkCantReachOnStall(previousStallReason, stallReason)
        state.noteDiagnosis(turnedUnreachable: turned, unreachable: Self.isUnreachable(stallReason))
        return turned
    }

    /// A signed-in connect's connection and its window's diagnosis, as they
    /// are now.
    func noteConnection(connected: Bool, stallReason: String) {
        state.noteConnection(connected: connected, unreachable: Self.isUnreachable(stallReason))
    }

    /// The user closed it: failed calls don't raise it again until URnetwork
    /// answers, or a sign-in fails. The balance is read every minute, so
    /// without a connection it was back within a minute of a Close.
    func close() {
        noteClosed()
        state.dismiss()
    }

    /// It is over: a sign-in landed, or the user opened the picker.
    func dismiss() {
        state.dismiss()
    }

    /// Whether a diagnosis is the platform being unreachable: none turned to it.
    private static func isUnreachable(_ stallReason: String) -> Bool {
        SdkCantReachOnStall("", stallReason)
    }
}

/// The device's window reports (WindowStatus), for the can't-reach rule on a
/// signed-in connect (ConnectViewModel.makeWindowStatusListener).
final class CantReachWindowStatusListener: NSObject, SdkWindowStatusChangeListenerProtocol {

    private let c: (_ windowStatus: SdkWindowStatus?) -> Void

    init(c: @escaping (_ windowStatus: SdkWindowStatus?) -> Void) {
        self.c = c
    }

    func windowStatusChanged(_ windowStatus: SdkWindowStatus?) {
        c(windowStatus)
    }
}

/// Reports an api failure to the shared prompt and passes it on (for the
/// sdk callbacks, which may run off the main actor).
func reportUrnetworkReachability(_ error: Error) -> Error {
    if isCantReachUrnetworkError(error) {
        Task { @MainActor in
            CantReachUrnetworkPrompt.shared.report(error)
        }
    }
    return error
}
