//
//  BurnerArea.swift
//  URnetwork
//
//  The Burner tab: its screens and where each opens (DESIGN-UI B1 to B26).
//

import SwiftUI

struct BurnerArea: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let navigator: SidecarNavigator<BurnerRoute>
    /// the profile's name, "" while it isn't known
    let profileName: String

    @StateObject private var lists = MailLists()

    var body: some View {
        SidecarAreaView(
            navigator: navigator,
            hasLists: true,
            nothingChosen: sidecarText("burner_choose_place")
        ) { open in
            BurnerHomeView(open: open, profileName: profileName, onPair: pair)
        } page: { route, open in
            page(route, open)
                // another thing in the same place is another screen, with a
                // controller of its own
                .id(route)
        }
        .environmentObject(lists)
    }

    /// ST18: this device's pairing with the one that has the mail.
    private func pair() {
        deepLinkRouter.open(.place(.account([.sidecar(.otherDevices(.home))])))
    }

    /// Where people join the network, for a group to have them.
    private func openTeam() {
        deepLinkRouter.open(.place(.account([.sidecar(.team(.home))])))
    }

    /// Settings, Automatic approvals: what is done without asking.
    private func openApprovals() {
        deepLinkRouter.open(.place(.account([.sidecar(.approvals(.automatic))])))
    }

    @ViewBuilder
    private func page(_ route: BurnerRoute, _ open: SidecarOpen<BurnerRoute>) -> some View {
        switch route {
        case .allInboxes:
            MailListView(place: .allInboxes, route: route, open: open)
        case .inbox(let address, let groupRepoId):
            MailListView(place: .inbox(address: address, groupRepoId: groupRepoId), route: route, open: open)
        case .categoryInbox(let label):
            MailListView(place: .category(label: label), route: route, open: open)
        case .message(let id):
            MessageView(id: id, open: open)
        case .compose(let from):
            ComposeView(place: .new(from: from), open: open)
        case .reply(let id):
            ComposeView(place: .reply(messageId: id), open: open)
        case .forward(let id):
            ComposeView(place: .forward(messageId: id), open: open)
        case .kept(let key):
            ComposeView(place: .kept(key: key), open: open)
        case .outbox:
            OutboxView(open: open)
        case .category(let label, let isAddingSite):
            CategoryView(label: label, isAddingSite: isAddingSite, open: open)
        case .newCategory:
            NewCategoryView(open: open, onPair: pair)
        case .newGroup:
            NewGroupView(open: open, onTeam: openTeam, onPair: pair)
        case .group(let address):
            GroupView(address: address, open: open, onTeam: openTeam)
        case .mailTools(let address, let groupRepoId):
            MailToolsView(address: address, groupRepoId: groupRepoId, open: open, onApprovals: openApprovals)
        case .cleanup(let isSpam):
            CleanupView(place: .senders(isSpam: isSpam), open: open)
        case .blockSender(let messageId):
            CleanupView(place: .sender(messageId: messageId), open: open)
        case .changeSender(let key, let choice):
            CleanupView(place: .change(key: key, choice: choice), open: open)
        case .blocked:
            BlockedView(open: open)
        case .records:
            RecordsView(open: open)
        case .recordsDomain(let domain):
            RecordsDomainView(domain: domain)
        default:
            SidecarComing(title: sidecarText("tab_burner"))
        }
    }
}
