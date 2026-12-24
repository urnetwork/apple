//
//  KeptView.swift
//  URnetwork
//
//  Unsaved work (DESIGN-UI T85): each folder that this device keeps of a
//  session, what is in it and what becomes of that. A push is reviewed first,
//  and a delete names all that goes.
//

import SwiftUI
import URnetworkSdk

struct KeptView: View {
    var body: some View {
        SidecarScreen(open: KeptController.init) { screen, controller in
            KeptPage(screen: screen ?? KeptScreen(), controller: controller)
        }
    }
}

/// The way there from Left open, for as long as there is any.
struct KeptWaits: View {
    let screen: KeptScreen?
    let onOpen: () -> Void

    var body: some View {
        if let screen, screen.isWaiting {
            KitGroup {
                KitRow(
                    title: sidecarText("kept_title"),
                    // not read isn't none
                    supporting: screen.shown.body == .failed
                        ? String(localized: "Couldn't load. Check your connection and try again.") : nil,
                    end: .go(screen.count == 0 ? nil : screen.count.formatted()),
                    action: onOpen
                )
            }
        }
    }
}

private struct KeptPage: View {
    /// a question that opens over the page
    private enum Asked {
        case delete(KeptScreen.Folder)
        case push(KeptScreen.Push)

        var id: String {
            switch self {
            case .delete(let folder): return "delete:" + folder.id
            case .push(let push): return "push:" + push.digest
            }
        }
    }

    @State private var deletingId = ""

    let screen: KeptScreen
    let controller: KeptController?

    private var asked: Asked? {
        if let folder = screen.folders.first(where: { $0.id == deletingId }) {
            return .delete(folder)
        }
        return screen.push.map(Asked.push)
    }

    var body: some View {
        KitScreen(title: sidecarText("kept_title")) {
            if let words = KeptWords.notice(screen.notice) {
                KitSection {
                    KitMessage(
                        text: words,
                        action: KitAction(label: String(localized: "Got it")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                    .onAppear { KitAnnouncement.say(words) }
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("kept_empty"),
                    failed: String(localized: "Couldn't load. Check your connection and try again."),
                    unavailable: screen.unreadId.isEmpty ? nil : KeptWords.refusal(screen.unreadId)
                ),
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                if screen.isDiskLow {
                    KitSection {
                        KitMessage(text: sidecarText("kept_disk_low"), isInCard: true)
                    }
                }
                KitPageNote(sidecarText("kept_note"))
                ForEach(screen.folders, content: folder)
            }
        }
        .sidecarSheet(asked, id: \.id, onClose: close) { asked in
            switch asked {
            case .delete(let folder):
                KeptDeleteSheet(folder: folder, screen: screen, onClose: close) { controller?.delete(folder) }
            case .push(let push):
                KeptPushSheet(push: push, screen: screen, onClose: close) { controller?.send(push) }
            }
        }
        // the page says how it went
        .onChange(of: screen.notice.id) {
            if !$0.isEmpty {
                deletingId = ""
            }
        }
    }

    private func close() {
        if deletingId.isEmpty {
            controller?.closePush()
        }
        deletingId = ""
    }

    private func folder(_ folder: KeptScreen.Folder) -> some View {
        let isFree = !folder.isBusy && !screen.isActing
        let isDeleting = screen.actId == SdkSidecarKeptActDelete && screen.actKey == folder.id
        return KitSection(title: KeptWords.name(folder)) {
            KitGroup {
                KitRow(
                    title: folder.keptAt.map { sidecarWhen($0) } ?? KeptWords.name(folder),
                    supporting: KeptWords.state(folder),
                    end: isDeleting ? .busy : .act(
                        KitAction(label: String(localized: "Delete"), isDanger: true, isEnabled: isFree) {
                            controller?.dismissNotice()
                            deletingId = folder.id
                        }
                    ),
                    isWhole: true
                )
                #if os(macOS)
                // where it stands helps on a computer alone
                if !folder.path.isEmpty {
                    KitCode(text: folder.path)
                        .padding(.horizontal, KitSpace.edge)
                        .padding(.vertical, KitSpace.s)
                }
                #endif
                ForEach(folder.repositories) { repository in
                    row(repository, in: folder, isFree: isFree)
                }
            }
        }
    }

    private func row(
        _ repository: KeptScreen.Repository, in folder: KeptScreen.Folder, isFree: Bool
    ) -> some View {
        let isReviewing = screen.actId == SdkSidecarKeptActReviewPush && screen.actKey == folder.id
        return KitRow(
            title: KeptWords.name(repository),
            supporting: KitRules.facts([KeptWords.work(repository), KeptWords.way(repository.wayId)]),
            end: !repository.canPush ? .none : isReviewing ? .busy : .act(
                KitAction(label: sidecarText("kept_push_review"), isEnabled: isFree) {
                    controller?.dismissNotice()
                    controller?.review(repository, in: folder)
                }
            ),
            isWhole: true
        )
    }
}

/// What a push would change at its host, drawn as an agent's push is.
struct KeptPushSheet: View {
    let push: KeptScreen.Push
    let screen: KeptScreen
    let onClose: () -> Void
    let onSend: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("kept_push_review"), request: AnyHashable([push.digest] + push.detail.asked)) {
            KitSection {
                ApprovalRequest(approval: push.detail)
                    .padding(.horizontal, KitSpace.edge)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: send,
                isBusy: screen.actId == SdkSidecarKeptActPush
            )
        }
    }

    var send: KitAction {
        KitAction(label: sidecarText("kept_push_send"), isEnabled: !screen.isActing, needsAll: true, run: onSend)
    }
}

/// All that is lost, by name: nobody can bring it back.
struct KeptDeleteSheet: View {
    let folder: KeptScreen.Folder
    let screen: KeptScreen
    let onClose: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let lost = KeptWords.lost(folder)
        KitSheet(heading: sidecarText("kept_delete_ask"), request: AnyHashable([folder.id] + lost)) {
            KitPageNote(sidecarText("kept_delete_note"))
            KitSection {
                KitGroup {
                    ForEach(Array(lost.enumerated()), id: \.offset) { _, line in
                        KitRow(title: line, isWhole: true)
                    }
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: delete,
                isBusy: screen.isActing
            )
        }
    }

    var delete: KitAction {
        KitAction(
            label: String(localized: "Delete"), isDanger: true, isEnabled: !screen.isActing, needsAll: true,
            run: onDelete
        )
    }
}
