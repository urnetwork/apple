//
//  SidecarWarningLine.swift
//  URnetwork
//
//  On top of Burner and Storage, what is lost with this device alone. Where a
//  recovery code would help, the line leads to the page that makes one. It
//  can't be dismissed, and goes once something else could bring the person
//  back; the sdk's shell controller says when.
//

import SwiftUI

struct SidecarWarningLine: View {
    /// Storage alone also says that the store is this device's.
    enum Place {
        case burner
        case storage
    }

    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.sidecarEnter) private var enter

    let place: Place

    var body: some View {
        switch sidecarShell.screen.warning {
        case .onlyDevice, .onlyEnclave:
            let isEnclave = sidecarShell.screen.warning == .onlyEnclave
            let isOpenable = SidecarSettingsRow.recoveryCode.isOpenable && enter != nil
            line(
                isEnclave ? sidecarText("only_device_enclave") : sidecarText("only_device_hosted"),
                end: isOpenable ? .go() : .none,
                action: isOpenable ? { enter?(.setUp) } : nil
            )
        case .onlyStore where place == .storage:
            line(SetUpScreen.onlyDeviceStore)
        case .onlyStore, nil:
            EmptyView()
        }
    }

    private func line(_ text: String, end: KitEnd = .none, action: (() -> Void)? = nil) -> some View {
        KitSection {
            KitGroup {
                // a sentence, whole at every text size
                KitRow(title: text, end: end, titleLines: 12, action: action)
            }
        }
    }
}
