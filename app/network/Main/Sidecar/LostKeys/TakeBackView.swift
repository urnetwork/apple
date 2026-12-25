//
//  TakeBackView.swift
//  URnetwork
//
//  The way back to a device that is kept here beside the one in place: after
//  having started new, from the page of a device that waits, and from its row in
//  Storage. What this one has stored stays here too.
//

import SwiftUI

struct TakeBackView: View {
    /// the kept device that a row in Storage names, nil for whichever the code
    /// or the passphrase opens
    var chosenId: String?
    /// to the page that led here
    let back: () -> Void
    /// leaves both
    let close: () -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .opened { TakeBackController($0, chosenId: chosenId) }) { screen, controller in
            TakeBackPage(screen: screen, controller: controller, back: back, close: close)
                // what was typed is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct TakeBackPage: View {
    @EnvironmentObject private var host: SidecarHost

    let screen: TakeBackScreen?
    let controller: TakeBackController?
    let back: () -> Void
    let close: () -> Void

    @State private var pass = ""
    @State private var code = ""

    var body: some View {
        page
            .kitPage(title: (screen ?? TakeBackScreen()).title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", action: back)
                }
            }
            .onAppear { leave(screen) }
            .kitOnChange(of: screen?.stateId) { _ in leave(screen) }
            .kitOnChange(of: screen?.isNothing) { _ in leave(screen) }
            // the entry was used up. A typing mistake stays to be corrected
            .kitOnChange(of: screen?.tryCount) { _ in
                pass = ""
                code = ""
            }
    }

    @ViewBuilder
    private var page: some View {
        if screen == nil, host.opened == nil {
            SidecarHostStateView()
        } else {
            let shown = screen?.shown ?? .loading
            KitColumn {
                KitRead(
                    shown: shown,
                    words: KitReadWords(
                        // the way is gone: why stands in place of the page
                        empty: screen?.error ?? "",
                        failed: String(localized: "Couldn't load. Check your connection and try again.")
                    ),
                    skeletonCount: 2,
                    onRetry: { controller?.retry() }
                ) {
                    if let screen {
                        content(screen)
                    }
                }
                .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
            }
        }
    }

    @ViewBuilder
    private func content(_ screen: TakeBackScreen) -> some View {
        if let refusal = screen.refusal {
            // nothing is asked for that would do nothing
            KitSection {
                KitMessage(
                    text: refusal,
                    action: screen.canLookAgain
                        ? KitAction(label: String(localized: "Try again")) { controller?.retry() } : nil
                )
            }
        } else {
            ForEach(screen.about(day: Self.day), id: \.self) { line in
                KitSection { KitPlainText(text: line) }
            }
            fields(screen)
        }
    }

    @ViewBuilder
    private func fields(_ screen: TakeBackScreen) -> some View {
        if screen.needsNothing {
            if let error = screen.buttonError(time: Self.time) {
                KitNote(text: error, tone: .danger)
                    .padding(.top, KitSpace.gap(.block))
                    .onAppear { KitAnnouncement.say(error) }
            }
            KitSection {
                KitButton(
                    action: KitAction(label: screen.button, isEnabled: screen.canTakeBack) { controller?.goBack() },
                    isBusy: screen.stateId == TakeBackName.returning
                )
            }
        }
        if screen.hasPassField {
            KitSection {
                EntryForm(
                    field: EntryField(
                        label: sidecarText("old_passphrase"), text: $pass, kind: .password, isEnabled: screen.canTakeBack,
                        useCount: screen.tryCount
                    ),
                    error: screen.passError(time: Self.time),
                    isBusy: screen.stateId == TakeBackName.returning,
                    act: KitAction(label: screen.button) { controller?.goBack(pass: pass) }
                )
            }
        }
        if screen.hasCodeField {
            KitSection {
                EntryForm(
                    field: EntryField(
                        label: sidecarText("recovery_code"), text: $code, isEnabled: screen.canTakeBack,
                        useCount: screen.tryCount
                    ),
                    error: screen.codeError(time: Self.time),
                    isBusy: screen.stateId == TakeBackName.returning,
                    act: KitAction(label: screen.button) { controller?.goBack(code: code) }
                )
            }
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    private func leave(_ screen: TakeBackScreen?) {
        if screen?.stateId == TakeBackName.returned {
            close()
        } else if screen?.isNothing == true {
            back()
        }
    }
}
