//
//  BurnerArea.swift
//  URnetwork
//
//  The Burner tab: its screens and where each opens (DESIGN-UI B1 to B26).
//

import SwiftUI
import URnetworkSdk

struct BurnerArea: View {
    /// A page is one thing's, on one Sidecar.
    private struct PageId: Hashable {
        let route: BurnerRoute
        let sourceId: AnyHashable?
    }

    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var host: SidecarHost

    let navigator: SidecarNavigator<BurnerRoute>

    @StateObject private var lists = MailLists()

    var body: some View {
        SidecarAreaView(
            navigator: navigator,
            hasLists: true,
            tabIcon: "ur.symbols.tab.burner"
        ) { open in
            BurnerHomeView(open: open, onPair: pair)
        } page: { route, open in
            page(route, open)
                // another thing in the same place is another screen, with a
                // controller of its own; and what is typed in a page goes with
                // the controller that had it
                .id(PageId(route: route, sourceId: host.ready.map { AnyHashable($0.id) }))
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

    /// Settings, Models, where a model for this device is got.
    private func openModels() {
        deepLinkRouter.open(.place(.account([.sidecar(.models(.models))])))
    }

    /// Storage, whose wizard moves the mail with it (ST7).
    private func openStorage() {
        deepLinkRouter.open(.place(.account([.sidecar(.storage(.home))])))
    }

    /// The credits that pay for an indexer's month.
    private func openCredits() {
        deepLinkRouter.open(.place(.account([.sidecar(.computeBalance(.home))])))
    }

    /// An indexer on a machine in the person's own cloud (CL1).
    private func openCloud() {
        let setup = CloudRoute.setup(purposeId: SdkSidecarCloudForIndexer, machineId: "")
        deepLinkRouter.open(.place(.account([.sidecar(.cloud(setup))])))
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
        case .composeLink(let messageId, let number):
            ComposeView(place: .link(messageId: messageId, number: number), open: open)
        case .kept(let key):
            ComposeView(place: .kept(key: key), open: open)
        case .outbox:
            OutboxView(open: open)
        #if os(macOS)
        case .browsers:
            BrowsersView()
        case .passkey(let loginId):
            PasskeyUseView(loginId: loginId, open: open)
        #endif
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
        case .blocked(let filter):
            BlockedView(filter: filter, open: open)
        case .rules:
            RulesView(open: open, onModels: openModels)
        case .spam:
            MailSpamView(onModels: openModels)
        case .forwarding:
            ForwardingView()
        case .records:
            RecordsView(open: open)
        case .recordsDomain(let domain):
            RecordsDomainView(domain: domain)
        case .removedDeletions:
            RemovedDeletionsView(onLeave: { open.close() })
        case .indexer:
            IndexerView(places: IndexerPlaces(
                onPair: pair, onMove: openStorage, onCredits: openCredits, onCloud: openCloud,
                onMailRecords: { open(.records) }
            ))
        case .fill:
            FillSettingsView(onPair: pair)
        case .search(let address, let category, let groupRepoId):
            SearchView(address: address, category: category, groupRepoId: groupRepoId, open: open)
        }
    }
}
