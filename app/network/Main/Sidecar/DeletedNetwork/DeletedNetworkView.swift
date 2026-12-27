//
//  DeletedNetworkView.swift
//  URnetwork
//
//  "Your account was deleted", in place of the sign-in screen on a device that
//  still has its data and keys. It offers one thing, to erase them here, and
//  says first what goes that is saved nowhere else. No copy is offered: none
//  could be opened any more. Nothing is erased without the button, and "Not
//  now" leads on to the sign-in screen.
//

import SwiftUI

/// The sign-in screen, and that page first where there is something to erase.
struct DeletedNetworkFirst<SignIn: View>: View {
    @EnvironmentObject private var host: SidecarHost
    @StateObject private var holder = SidecarScreenHolder<() -> DeletedNetworkController?, DeletedNetworkController>({ $0() })

    @ViewBuilder let signIn: () -> SignIn

    var body: some View {
        ZStack {
            if let screen = holder.screen, screen.isShown {
                NavigationStack {
                    DeletedNetworkPage(screen: screen) { holder.controller?.answer($0, to: screen) }
                }
            } else {
                signIn()
            }
        }
        // for as long as the app is signed out: the sdk may hear why the
        // sign-in ended a moment after the app does
        .onAppear {
            holder.follow(host.openDeletedNetwork(), id: 0, isShown: true)
            host.nobodySignedIn()
        }
        .onDisappear { holder.follow(nil, id: nil, isShown: false) }
    }
}

private struct DeletedNetworkPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: DeletedNetworkScreen
    let answer: (DeletedNetworkScreen.Act) -> Void

    var body: some View {
        KitColumn {
            KitSection {
                Text(verbatim: screen.title)
                    .font(themeManager.currentTheme.kitHeadingFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(screen.lines, id: \.self) { line in
                KitSection { KitPlainText(text: line) }
            }
            KitRequestEnd()
        }
        // whose it is, where the sign-in named it
        .kitPage(title: screen.networkName.isEmpty ? String(localized: "URnetwork") : sidecarName(screen.networkName))
        .kitFoot(isShown: !screen.acts.isEmpty, request: AnyHashable([screen.key, screen.stateId] + screen.lines)) {
            if let last = screen.acts.last {
                if let first = screen.acts.first, first != last {
                    KitButtonPair(secondary: action(first), primary: action(last))
                } else {
                    KitButton(action: action(last), weight: last == .done ? .primary : .secondary, isFullWidth: true)
                }
            }
        }
        // each line comes in place of the last one
        .kitOnChange(of: screen.lines) { KitAnnouncement.say(([screen.title] + $0).joined(separator: " ")) }
    }

    private func action(_ act: DeletedNetworkScreen.Act) -> KitAction {
        let run = { answer(act) }
        switch act {
        case .erase:
            return KitAction(
                label: sidecarText("deleted_network_erase"), isDanger: true, isEnabled: screen.canErase, needsAll: true, run: run
            )
        case .tryAgain:
            return KitAction(label: String(localized: "Try again"), isDanger: true, isEnabled: screen.canErase, run: run)
        case .notNow:
            return KitAction(label: String(localized: "Not now"), run: run)
        case .done:
            return KitAction(label: String(localized: "Done"), run: run)
        }
    }
}
