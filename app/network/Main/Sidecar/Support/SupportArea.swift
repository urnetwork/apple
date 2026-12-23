//
//  SupportArea.swift
//  URnetwork
//
//  The Support tab while the shell is open: the conversation (DESIGN-UI S1 to S3).
//  The survey, which has the tab in the shipped app, is then in Settings.
//

import SwiftUI

/// The screens under the conversation.
enum SupportRoute: SidecarRoute {
    init?(screenId: String) {
        nil
    }
}

struct SupportArea: View {
    let navigator: SidecarNavigator<SupportRoute>

    var body: some View {
        NavigationStack {
            SidecarComing(title: String(localized: "Support"))
        }
    }
}
