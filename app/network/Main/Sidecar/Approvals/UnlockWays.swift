//
//  UnlockWays.swift
//  URnetwork
//
//  What a person can do where this Mac couldn't ask them for its unlock: the
//  request still waits. Which ways there are, and their order, is the sdk's.
//

import SwiftUI
import URnetworkSdk

enum UnlockWay {
    /// Nil for one that this app doesn't know.
    static func words(_ way: String) -> String? {
        switch way {
        case SdkSidecarUnlockWayDevice: return sidecarText("unlock_way_device")
        case SdkSidecarUnlockWayPackage: return sidecarText("unlock_way_package")
        case SdkSidecarUnlockWayPassword: return sidecarText("unlock_way_password")
        case SdkSidecarUnlockWayTerminal: return sidecarText("unlock_way_terminal")
        case SdkSidecarUnlockWayHere: return sidecarText("unlock_way_here")
        case SdkSidecarUnlockWayKey: return sidecarText("unlock_way_key")
        case SdkSidecarUnlockWayBrowser: return sidecarText("unlock_way_browser")
        default: return nil
        }
    }

    /// Our site sells plans, and a build from the App Store leads to nothing
    /// that is paid elsewhere: there the line says where to go, and opens
    /// nothing.
    static func site(for distribution: BillingDistribution) -> URL? {
        switch distribution {
        case .appStore: return nil
        case .direct: return URL(string: "https://ur.io/app")
        }
    }
}

/// Under the line that says why the request wasn't answered, a row each.
struct UnlockWayRows: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @Environment(\.openURL) private var openURL

    let ways: [String]

    private struct Row: Identifiable {
        let id: String
        let words: String
    }

    private var rows: [Row] {
        ways.compactMap { way in UnlockWay.words(way).map { Row(id: way, words: $0) } }
    }

    var body: some View {
        if !rows.isEmpty {
            KitSection {
                KitRows(rows: rows) { row in
                    let act = act(row.id)
                    KitRow(title: row.words, end: act == nil ? .none : .go(), isWhole: true, action: act)
                }
            }
        }
    }

    private func act(_ way: String) -> (() -> Void)? {
        switch way {
        case SdkSidecarUnlockWayKey:
            return { deepLinkRouter.open(.place(.account([.sidecar(.privacy(.privacy))]))) }
        case SdkSidecarUnlockWayBrowser:
            return UnlockWay.site(for: .current).map { site in { openURL(site) } }
        default:
            return nil
        }
    }
}
