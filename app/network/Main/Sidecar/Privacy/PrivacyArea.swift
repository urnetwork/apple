//
//  PrivacyArea.swift
//  URnetwork
//
//  What leaves the network, and what was agreed to (Settings).
//

import SwiftUI

enum PrivacyRoute: Hashable {
    case privacy
    /// its two lists, each on a page of its own once one is long (T40, T41)
    case redacted
    case saved
    /// what the record holds of a session, a message or an entry is erased for
    /// good, after the person read what goes
    case erase(RecordEraseTarget)
    /// what each service can see, for the person and for their network
    case disclosures
    #if os(iOS)
    /// what the closed app tells of
    case notices
    #endif
}

struct PrivacyArea: View {
    let route: PrivacyRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .privacy:
            PrivacyView(open: open)
        case .redacted:
            PrivacyListView(isSaved: false, open: open)
        case .saved:
            PrivacyListView(isSaved: true, open: open)
        case .erase(let target):
            RecordEraseView(target: target)
        case .disclosures:
            DisclosuresView()
        #if os(iOS)
        case .notices:
            NoticeSettingsView()
        #endif
        }
    }
}
