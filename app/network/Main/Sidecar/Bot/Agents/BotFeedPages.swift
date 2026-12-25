//
//  BotFeedPages.swift
//  URnetwork
//
//  The controllers of T5, which the page and the pane beside the run share:
//  the feed with its message, what the agents ask the person to approve, and
//  what runs would send although their review failed.
//

import Combine
import SwiftUI
import URnetworkSdk

@MainActor
final class BotFeedPages: ObservableObject {
    let feed = BotHolder(BotFeedController.init)
    let approvals = BotHolder(BotApprovalsController.init)
    let deliveries = BotHolder(BotDeliveriesController.init)
    /// a delivery's run is taken up through these (T10)
    let sessions = BotHolder(BotSessionsController.init)

    let kept: BotRunKept

    private weak var resumed: BotFeedController?
    private var draftVersion: Int64 = 0
    /// the agent to write to once there is a controller to ask
    private var addressee: String?
    /// the places that show it. One opens before the other has gone
    private var places: Set<UUID> = []
    private var subscription: AnyCancellable?

    init(kept: BotRunKept) {
        self.kept = kept
        subscription = feed.$screen.sink { [weak self] in self?.follow($0) }
    }

    func follow(_ host: SidecarHost, isShown: Bool, in place: UUID) {
        if let account = host.ready?.account {
            kept.belong(networkId: account.networkId, deviceClientId: account.deviceClientId)
        }
        if isShown {
            places.insert(place)
        } else {
            places.remove(place)
        }
        let id = host.ready.map { AnyHashable($0.id) }
        feed.follow(host.source, id: id, isShown: !places.isEmpty)
        approvals.follow(host.source, id: id, isShown: !places.isEmpty)
        deliveries.follow(host.source, id: id, isShown: !places.isEmpty)
        sessions.follow(host.source, id: id, isShown: !places.isEmpty)
    }

    private func follow(_ screen: BotFeedScreen?) {
        guard let controller = feed.controller else { return }
        if controller !== resumed {
            resumed = controller
            draftVersion = screen?.composer.draftVersion ?? 0
            if !kept.feedDraft.isEmpty {
                controller.setDraft(kept.feedDraft, cursor: kept.feedDraft.utf16.count)
            }
        } else if let composer = screen?.composer, draftVersion < composer.draftVersion {
            // a mention was chosen, the message went, or there is an agent to
            // write to
            draftVersion = composer.draftVersion
            kept.typeToAgents(composer.draft)
        }
        if let addressee {
            self.addressee = nil
            controller.messageAgent(addressee)
        }
    }

    // MARK: what the person does

    func type(_ text: String) {
        guard text != kept.feedDraft else { return }
        let cursor = BotDraft.cursor(from: kept.feedDraft, to: text)
        kept.typeToAgents(text)
        feed.controller?.setDraft(text, cursor: cursor)
    }

    /// The message is to go to this agent.
    func message(_ name: String) {
        if let controller = feed.controller {
            controller.messageAgent(name)
        } else {
            addressee = name
        }
    }
}

enum BotDraft {
    /// Where the person is in what they changed, in UTF-16 units: after the
    /// piece that is new. The system's field doesn't say it before iOS 18.
    static func cursor(from old: String, to new: String) -> Int {
        let old = Array(old.utf16)
        let new = Array(new.utf16)
        let most = min(old.count, new.count)
        var before = 0
        while before < most, old[before] == new[before] {
            before += 1
        }
        var after = 0
        while after < most - before, old[old.count - 1 - after] == new[new.count - 1 - after] {
            after += 1
        }
        return new.count - after
    }
}

/// Runs a page's controllers while a place shows them: not under another
/// page, and not behind another tab. Each place has a name of its own, since
/// one opens before the other has gone.
struct BotPlaceFollowing: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive
    @EnvironmentObject private var host: SidecarHost
    @State private var isOnScreen = false
    @State private var place = UUID()

    let follow: (_ host: SidecarHost, _ isShown: Bool, _ place: UUID) -> Void

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnScreen = true
                follow(host, presentationActive, place)
            }
            .onDisappear {
                isOnScreen = false
                follow(host, false, place)
            }
            .onChange(of: presentationActive) { follow(host, isOnScreen && $0, place) }
            .kitOnChange(of: host.ready?.id) { _ in follow(host, isOnScreen && presentationActive, place) }
    }
}
