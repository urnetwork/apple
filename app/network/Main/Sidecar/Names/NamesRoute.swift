//
//  NamesRoute.swift
//  URnetwork
//
//  The pages about a network's name, under Account's Profile. They need the
//  sign-in alone, so they are there on a device where no Sidecar runs too; only
//  the list of addresses reads the saved logins of one.
//

import SwiftUI
import URnetworkSdk

enum NamesRoute: Hashable {
    /// the network's name, the claim of one with X, and a claim on its own
    case home
    /// a case that a person decides
    case nameCase(id: String)
    /// a name claimed by a mark, or as one's own name
    case rights
    /// the saved logins that use an address under a name which goes
    case addresses(host: String)
}

struct NamesArea: View {
    let route: NamesRoute
    let api: SdkApi
    /// the network still has the name that it was given
    let isNameGiven: Bool
    let open: (NamesRoute) -> Void

    var body: some View {
        switch route {
        case .home:
            NamePageView(api: api, isNameGiven: isNameGiven, open: open)
        case .nameCase(let id):
            NameCaseView(caseId: id)
        case .rights:
            NameRightsView(open: open)
        case .addresses(let host):
            NameAddressesView(host: host)
        }
    }
}
