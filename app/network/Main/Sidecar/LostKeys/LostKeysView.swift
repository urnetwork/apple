//
//  LostKeysView.swift
//  URnetwork
//
//  A device that lost its keys: what opens what it kept here, or starting new,
//  with what that costs and who then lets it in.
//

import SwiftUI

struct LostKeysView: View {
    /// leaves the page
    let close: () -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .opened(LostKeysController.init)) { screen, controller in
            LostKeysPage(screen: screen, controller: controller, close: close)
                // what was typed is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct LostKeysPage: View {
    @EnvironmentObject private var host: SidecarHost

    let screen: LostKeysScreen?
    let controller: LostKeysController?
    let close: () -> Void

    @State private var pass = ""
    @State private var code = ""
    @State private var confirmation: KitConfirmation?

    var body: some View {
        page
            .kitPage(title: sidecarText("lost_keys_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: close)
                }
            }
            .kitConfirmation($confirmation)
            .onAppear {
                controller?.setOffline(host.help.isOffline)
                leaveOnceOver(screen?.isOver)
            }
            .onChange(of: host.help.isOffline) { controller?.setOffline($0) }
            .onChange(of: screen?.isOver) { leaveOnceOver($0) }
            // what it asked has changed
            .kitOnChange(of: screen?.question) { _ in confirmation = nil }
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
                    words: KitReadWords(empty: "", failed: sidecarText("lost_keys_text")),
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
    private func content(_ screen: LostKeysScreen) -> some View {
        KitSection { KitPlainText(text: sidecarText("lost_keys_text")) }
        if screen.hasPassField {
            KitSection {
                EntryForm(
                    field: EntryField(
                        label: sidecarText("old_passphrase"), text: $pass, kind: .password, isEnabled: screen.canUnlock,
                        useCount: screen.tryCount
                    ),
                    // the code's field says when the next try is taken
                    error: screen.hasCodeField ? screen.passError : screen.passError ?? screen.codeError(time: Self.time),
                    isBusy: screen.stateId == LostKeysName.opening,
                    act: KitAction(label: sidecarText("lost_keys_open")) { controller?.open(pass: pass) }
                )
            }
        }
        if screen.hasCodeField {
            KitSection {
                EntryForm(
                    field: EntryField(
                        label: sidecarText("recovery_code"), text: $code, isEnabled: screen.canUnlock,
                        useCount: screen.tryCount
                    ),
                    help: sidecarText("lost_keys_code_help"),
                    error: screen.codeError(time: Self.time),
                    isBusy: screen.stateId == LostKeysName.opening,
                    act: KitAction(label: sidecarText("lost_keys_open")) { controller?.open(code: code) }
                )
            }
        }
        start(screen)
    }

    @ViewBuilder
    private func start(_ screen: LostKeysScreen) -> some View {
        KitPageNote(screen.admitterLine)
        KitPageNote(screen.isOffline ? sidecarText("lost_keys_no_connection") : nil)
        if let error = screen.startError {
            EntryError(text: error)
                .padding(.top, KitSpace.gap(.tight))
        }
        if screen.offersStart {
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("lost_keys_start"), isEnabled: screen.canStartNew) {
                        confirmation = KitConfirmation(
                            title: sidecarText("lost_keys_start_title"),
                            message: screen.question,
                            action: KitAction(label: sidecarText("lost_keys_start"), isDanger: true) {
                                controller?.startNew()
                            }
                        )
                    },
                    // with a way to open it all, that comes first
                    weight: screen.hasCodeField || screen.hasPassField ? .text : .secondary,
                    isBusy: screen.stateId == LostKeysName.starting
                )
            }
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    private func leaveOnceOver(_ isOver: Bool?) {
        if isOver == true {
            close()
        }
    }
}
