//
//  FileLinksGroup.swift
//  URnetwork
//
//  The file links on Bridge, under the devices: making one, getting the file of
//  one, and those this device serves, each with its end.
//

import SwiftUI
import URnetworkSdk

/// The page that the group is on, and the sheets over it. The page holds the
/// controller, so that a row that scrolls away ends nothing.
struct FileLinksPage<Page: View>: View {
    @ViewBuilder let page: (FileLinksGroup) -> Page

    var body: some View {
        SidecarScreen(pageId: "file-links", isPart: true, open: FileLinksController.init) { screen, controller in
            FileLinksDesk(screen: screen ?? FileLinksScreen(), controller: controller, page: page)
        }
    }
}

private struct FileLinksDesk<Page: View>: View {
    let screen: FileLinksScreen
    let controller: FileLinksController?
    @ViewBuilder let page: (FileLinksGroup) -> Page

    @State private var isPicking = false
    @State private var pick: FileLinkPick?
    @State private var isOpening = false
    @State private var confirmation: KitConfirmation?

    var body: some View {
        page(FileLinksGroup(
            screen: screen, controller: controller, onMake: { isPicking = true }, onOpen: { isOpening = true },
            onEnd: { confirmation = ending($0) }
        ))
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.data]) { chosen in
            if case .success(let file) = chosen {
                pick = FileLinkPick(picked: file)
            }
        }
        .sidecarSheet(pick, id: \.id, onClose: closeMade) { pick in
            FileLinkMakeSheet(screen: screen, controller: controller, pick: pick, onClose: closeMade)
        }
        .sidecarSheet(isOpening ? "open" : nil, id: { $0 }, onClose: { isOpening = false }) { _ in
            FileLinkOpenSheet(screen: screen, controller: controller) { isOpening = false }
        }
        .kitConfirmation($confirmation)
    }

    private func closeMade() {
        controller?.closeMade()
        pick?.drop()
        pick = nil
    }

    private func ending(_ link: FileLinksScreen.Link) -> KitConfirmation {
        KitConfirmation(
            title: sidecarText("filelink_end_title"), message: sidecarText("filelink_end_line"),
            action: KitAction(label: sidecarText("filelink_end"), isDanger: true) { controller?.end(link) }
        )
    }
}

struct FileLinksGroup: View {
    let screen: FileLinksScreen
    let controller: FileLinksController?
    let onMake: () -> Void
    let onOpen: () -> Void
    let onEnd: (FileLinksScreen.Link) -> Void

    var body: some View {
        KitSection(title: sidecarText("filelink_title")) {
            KitGroup {
                KitRow(
                    title: sidecarText("filelink_make"), supporting: sidecarText("filelink_row"), end: .go(),
                    isEnabled: controller != nil, isWhole: true, action: onMake
                )
                KitRow(
                    title: sidecarText("filelink_open"), end: .go(), isEnabled: controller != nil, isWhole: true,
                    action: onOpen
                )
            }
            if !screen.endErrorId.isEmpty {
                KitMessage(text: FileLinksWords.error(screen.endErrorId), isInCard: true)
                    .padding(.top, KitSpace.gap(.tight))
            }
        }
        KitSection {
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("filelink_empty"), failed: sidecarText("filelink_error_failed")),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                KitRows(rows: screen.links) { link in
                    KitRow(
                        title: FileLinksWords.title(link), supporting: FileLinksWords.row(link), end: end(link),
                        supportingLines: 3
                    )
                }
            }
        }
    }

    private func end(_ link: FileLinksScreen.Link) -> KitEnd {
        guard !link.isEnding else { return .busy }
        return .menu(
            [KitAction(label: sidecarText("filelink_end"), isDanger: true, isEnabled: controller != nil) { onEnd(link) }],
            label: FileLinksWords.title(link)
        )
    }
}
