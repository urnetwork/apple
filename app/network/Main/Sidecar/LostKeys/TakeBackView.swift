//
//  TakeBackView.swift
//  URnetwork
//
//  The way back from having started new, where this device stored nothing
//  since: the old device opens here again.
//

import SwiftUI

struct TakeBackView: View {
    /// to the page that led here
    let back: () -> Void
    /// leaves both
    let close: () -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .opened(TakeBackController.init)) { screen, controller in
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
            .kitPage(title: sidecarText("take_back_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", action: back)
                }
            }
            .onAppear { leave(screen) }
            .onChange(of: screen?.stateId) { _ in leave(screen) }
            .onChange(of: screen?.isNothing) { _ in leave(screen) }
            // the entry was used up. A typing mistake stays to be corrected
            .onChange(of: screen?.tryCount) { _ in
                pass = ""
                code = ""
            }
    }

    @ViewBuilder
    private var page: some View {
        if screen == nil, host.opened == nil {
            SidecarHostStateView()
        } else {
            let shown = screen?.page ?? .loading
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
        if let loses = screen.loses(day: Self.day) {
            KitSection { KitPlainText(text: loses) }
        }
        if !screen.isStored {
            fields(screen)
        }
    }

    @ViewBuilder
    private func fields(_ screen: TakeBackScreen) -> some View {
        KitSection { KitPlainText(text: sidecarText("take_back_opens")) }
        if screen.hasPassField {
            KitSection {
                EntryForm(
                    field: EntryField(
                        label: sidecarText("old_passphrase"), text: $pass, kind: .password, isEnabled: screen.canTakeBack,
                        useCount: screen.tryCount
                    ),
                    error: screen.passError(time: Self.time),
                    isBusy: screen.stateId == TakeBackName.returning,
                    act: goBack { controller?.goBack(pass: pass) }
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
                    act: goBack { controller?.goBack(code: code) }
                )
            }
        }
    }

    private func goBack(_ run: @escaping () -> Void) -> KitAction {
        KitAction(label: sidecarText("take_back_action"), isDanger: true, run: run)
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
