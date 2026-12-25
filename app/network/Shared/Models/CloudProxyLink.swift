//
//  CloudProxyLink.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

/// The cloud proxies page on ur.io. The app has no protocol switch: someone who
/// needs WireGuard, SOCKS or an HTTPS proxy (an app or a device that cannot run
/// the VPN) creates one there, and Settings links to it. The link carries no
/// credential; ur.io asks the user to sign in when it needs to.
///
/// An App Store build may not send someone to a purchase outside the store, and
/// ur.io sells Pro: so its link says that a store's app opened the page
/// (`store_app=1`), which then shows no price, plan or purchase.
enum CloudProxyLink {
    static let url = url(for: .current)

    static func url(for distribution: BillingDistribution) -> URL {
        switch distribution {
        case .appStore:
            return URL(string: "https://ur.io/app/proxies?store_app=1")!
        case .direct:
            return URL(string: "https://ur.io/app/proxies")!
        }
    }
}

/// What the "Use on a TV, console or router" row in Settings says and opens
/// (the sdk's HostedProxiesStatus.entry). A store app may not send someone to a
/// purchase outside the store, and once hosted proxies are part of Pro the page
/// sells it: so the row then names no plan beside the link, and for an account
/// that needs Pro it opens the app's own Get Pro and never the page.
enum HostedProxiesEntry: Equatable {
    /// SdkHostedProxiesEntryUnchanged: the server doesn't report hosted proxies
    /// as part of Pro
    case unchanged
    /// SdkHostedProxiesEntrySite: they are, and the account has them
    case site
    /// SdkHostedProxiesEntryUpgrade: the account needs Pro for one
    case upgrade

    /// A value this app doesn't know reads as before.
    init(_ entry: String) {
        switch entry {
        case SdkHostedProxiesEntrySite:
            self = .site
        case SdkHostedProxiesEntryUpgrade:
            self = .upgrade
        default:
            self = .unchanged
        }
    }

    /// The muted note under the row's title.
    var note: String {
        switch self {
        case .unchanged:
            return String(localized: "Opens ur.io in your browser. WireGuard, OpenVPN and SOCKS need Pro; HTTPS doesn't.")
        case .site:
            return String(localized: "Opens ur.io in your browser.")
        case .upgrade:
            return String(localized: "Hosted proxies are part of Pro.")
        }
    }

    /// The row's trailing mark: out to the browser, or on in the app.
    var symbolName: String {
        switch self {
        case .unchanged, .site:
            return "arrow.up.right.square"
        case .upgrade:
            return "chevron.right"
        }
    }

    /// The row opens the app's Get Pro in place of the page.
    var opensUpgrade: Bool {
        self == .upgrade
    }
}
