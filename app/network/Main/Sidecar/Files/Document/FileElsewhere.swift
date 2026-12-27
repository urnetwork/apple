//
//  FileElsewhere.swift
//  URnetwork
//
//  The file in another app: a private copy is handed to the system, and what is
//  saved there comes back as a change that the person still saves or undoes.
//

import SwiftUI
import URnetworkSdk

struct FileElsewhereRow: View {
    @Environment(\.scenePhase) private var scenePhase

    let document: FileDocument
    @ObservedObject var desk: FileDocumentDesk
    /// no app here opens it
    @State private var hasNone = false

    private var isOut: Bool { document.elsewhereId == SdkFileElsewhereOut }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if hasNone { KitNote(text: sidecarText("file_doc_elsewhere_none"), tone: .danger) }
            if isOut {
                KitGroup {
                    KitRow(
                        title: sidecarText("file_doc_elsewhere_out"),
                        end: .act(KitAction(label: sidecarText("file_doc_bring_back"), run: bringBack)), isWhole: true
                    )
                }
            }
        }
        .background(FileHandOver(url: desk.handedOver) { url, isOpen in
            hasNone = !isOpen
            if !isOpen { KitAnnouncement.say(sidecarText("file_doc_elsewhere_none")) }
            desk.handedOver(url)
        })
        // it does nothing where nothing was changed there
        .kitOnChange(of: scenePhase) { if $0 == .active, isOut { bringBack() } }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if isOut { bringBack() }
        }
        #endif
    }

    private func bringBack() { desk.act { $0.bringBack() } }
}

#if os(iOS)
import UIKit

/// Shows the system's list of apps for the file, once for each copy.
private struct FileHandOver: UIViewRepresentable {
    let url: URL?
    let onDone: (_ url: URL, _ isOpen: Bool) -> Void

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        guard let url, context.coordinator.url != url else { return }
        context.coordinator.url = url
        DispatchQueue.main.async {
            let interaction = UIDocumentInteractionController(url: url)
            // it holds nothing itself, and would go before the person chose
            context.coordinator.interaction = interaction
            onDone(url, interaction.presentOpenInMenu(from: view.bounds, in: view, animated: true))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var url: URL?
        var interaction: UIDocumentInteractionController?
    }
}

#elseif os(macOS)
import AppKit

private struct FileHandOver: View {
    let url: URL?
    let onDone: (_ url: URL, _ isOpen: Bool) -> Void

    var body: some View {
        Color.clear
            .kitOnChange(of: url) { url in
                guard let url else { return }
                onDone(url, NSWorkspace.shared.open(url))
            }
    }
}
#endif
