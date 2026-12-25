//
//  BotProgramModelView.swift
//  URnetwork
//
//  The model of a program's next version, with its mentor and its fallback
//  (DESIGN-UI T4, from T14 and T31): the picker, once the version that it
//  edits is known.
//

import SwiftUI
import URnetworkSdk

struct BotProgramModelView: View {
    let programId: String
    let links: BotProgramLinks
    /// it is saved
    let onDone: () -> Void

    /// the version this page opened on: a save makes another one, and the
    /// picker that saved it stays until it says so
    @State private var target: ModelPickerTarget?

    var body: some View {
        if let target {
            ModelPickerView(
                target: target,
                links: ModelPickerLinks(
                    settings: { links.open(.account(.models(.models))) },
                    plans: { links.open(.account(.plans(.home))) },
                    google: { links.open(.account(.plans(.google))) },
                    tiers: { links.open(.account(.models(.tiers))) },
                    providers: { links.open(.account(.models(.providers))) },
                    key: { links.open(.account(.plans($0.isEmpty ? .home : .key($0)))) }
                ),
                onDone: { _ in onDone() }
            )
        } else {
            SidecarScreen(open: { BotProgramController($0, programId: programId) }) { screen, controller in
                KitScreen(title: sidecarText("models_title")) {
                    KitRead(
                        shown: screen?.shown ?? .loading,
                        words: .page(empty: sidecarText("programs_failed"), failed: sidecarText("programs_failed")),
                        skeletonCount: 6,
                        onRetry: { controller?.retry() }
                    ) {
                        // with them the picker is next
                        if screen?.page?.models == nil {
                            KitSection { KitMessage(text: sidecarText("sidecar_state_unavailable"), isInCard: true) }
                        }
                    }
                    .padding(.top, KitSpace.gap(.block))
                }
                .onAppear { take(screen) }
                .kitOnChange(of: screen?.page?.models?.versionId) { _ in take(screen) }
            }
        }
    }

    private func take(_ screen: BotProgramScreen?) {
        guard let models = screen?.page?.models else { return }
        target = ModelPickerTarget(
            use: .program(id: programId, version: models.versionId), task: models.taskId, pick: models.pickId
        )
    }
}
