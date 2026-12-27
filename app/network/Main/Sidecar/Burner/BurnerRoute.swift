//
//  BurnerRoute.swift
//  URnetwork
//
//  Burner's screens under its home, as its navigation names them. An address,
//  a label or a message's id is in one; no code, password or text of a
//  message ever is.
//

import URnetworkSdk

enum BurnerRoute: SidecarRoute {
    /// B3
    case allInboxes
    /// B4 and B20, one inbox by its address. A group's names its repository
    /// too, so another that takes its address isn't shown for it
    case inbox(address: String, groupRepoId: String = "")
    /// B14, every message of one category, by its label
    case categoryInbox(label: String)
    /// B12, by its id
    case message(id: String)
    /// B5, of one inbox or one category, or of everything
    case search(address: String = "", category: String = "", groupRepoId: String = "")
    /// B6 by its label, with the form of a new login over it (B8)
    case category(label: String, isAddingSite: Bool = false)
    /// B8's new category, inside the app
    case newCategory
    /// B15
    case newGroup
    /// B16
    case group(address: String)
    /// B18, of one inbox, or the inboxes to choose from with ""
    case mailTools(address: String = "", groupRepoId: String = "")
    /// B23 and B24, the senders of the inboxes or of Spam
    case cleanup(isSpam: Bool)
    /// B26, who sent a message, by its id
    case blockSender(messageId: String)
    /// B25, at an SdkSidecarMailBlockedFilter* or at everything with ""
    case blocked(filter: String = "")
    /// what a model on the device may do with the mail by itself, from B18
    case rules
    /// what looks for spam in new mail, and who is told of it, from B18
    case spam
    /// the address outside the network that mail goes on to, from B18
    case forwarding
    /// one decision of B25 by its key, changed to `choice`
    case changeSender(key: String, choice: String)
    /// B21, every domain of the network's mail
    case records
    /// one of them, with its Fix (B22)
    case recordsDomain(domain: String)
    /// what removed devices had deleted, for the person to say
    case removedDeletions
    /// B10 and B11
    case indexer
    /// a new message, from an inbox's address or "" for none
    case compose(from: String)
    case reply(id: String)
    case forward(id: String)
    /// as a link of a message asks for it, by its number there
    case composeLink(messageId: String, number: Int)
    /// what was written and not sent, and what is on its way
    case outbox
    /// one of those, by its key
    case kept(key: String)
    /// B8, whether Burner fills in other apps on this device
    case fill
    #if os(macOS)
    /// the web browsers on this Mac that may ask Burner
    case browsers
    /// how a login's passkey is used, by the login's id
    case passkey(loginId: String)
    #endif

    var pane: SidecarPane {
        switch self {
        case .allInboxes, .inbox, .categoryInbox:
            return .list
        default:
            return .detail
        }
    }

    /// Only a link to one message names a screen of Burner's.
    init?(screenId: String) {
        nil
    }

    init?(screenId: String, itemId: String) {
        guard screenId == SdkSidecarShellScreenMailMessage, !itemId.isEmpty else { return nil }
        self = .message(id: itemId)
    }
}

extension SidecarOpen where Route == BurnerRoute {
    /// Opens a screen in the place of this one: a form's, once it made the
    /// thing.
    func replace(with route: BurnerRoute) {
        guard let origin, let index = navigator.path.lastIndex(of: origin) else { return }
        navigator.set(Array(navigator.path[..<index]) + [route])
    }
}
