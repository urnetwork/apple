//
//  SignOutQuestion.swift
//  URnetwork
//
//  Asks what a sign-out takes before it (D-UI-151), over the signed-in window.
//

import SwiftUI

/// The question, once for each window. A press for another page closes it
/// first: the window can't open one over it.
struct SignOutQuestionHost: ViewModifier {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarEnter) private var enter
    @ObservedObject var signOut: SidecarSignOut
    /// what the sheet shows as it slides away
    @StateObject private var last = SidecarLast<SignOutScreen>()
    @State private var next: (() -> Void)?
    @State private var isShowingStorage = false

    func body(content: Content) -> some View {
        content
            .signedInSheet(
                isPresented: Binding(
                    get: { signOut.screen != nil },
                    set: { isPresented in
                        if !isPresented {
                            signOut.cancel()
                        }
                    }
                ),
                onDismiss: {
                    last.forget()
                    let run = next
                    next = nil
                    run?()
                }
            ) {
                let _ = last.keep(signOut.screen)
                if let screen = signOut.screen ?? last.value {
                    SignOutSheet(screen: screen, cancel: signOut.cancel) { act in
                        next = page(for: act)
                        signOut.answer(act, to: screen)
                    }
                }
            }
            .signedInSheet(isPresented: $isShowingStorage) {
                StorageExportSheet(isAfterRemoval: host.signedOutStorage) { isShowingStorage = false }
            }
    }

    private func page(for act: SignOutScreen.Act) -> (() -> Void)? {
        switch act {
        case .createCode:
            // on a device that is set up the set-up page makes a code
            return { enter?(.setUp) }
        case .showWork:
            return { deepLinkRouter.open(.place(.bot([.unsavedWork]))) }
        case .exportStorage:
            return { isShowingStorage = true }
        case .showDevices:
            return { deepLinkRouter.open(.place(.account([.sidecar(.otherDevices(.home))]))) }
        default:
            return nil
        }
    }
}

private struct SignOutSheet: View {
    let screen: SignOutScreen
    let cancel: () -> Void
    let answer: (SignOutScreen.Act) -> Void

    var body: some View {
        KitSheet(heading: screen.title, request: screen.asked.map { AnyHashable($0) }) {
            if screen.stepId == SignOutStep.reading {
                KitSection { KitSkeleton(count: 1) }
            }
            ForEach(screen.lines, id: \.self) { line in
                KitSection { KitPlainText(text: line) }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                // first, and never pressed for the person
                if screen.offersExport, let export = action(.exportStorage) {
                    KitButton(action: export, isFullWidth: true)
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !screen.isSigningOut, run: cancel),
                    primary: action(screen.primary) ?? KitAction(
                        label: String(localized: "Sign out"), isDanger: true, isEnabled: false
                    ) {},
                    isBusy: screen.primary == nil
                )
                ForEach(screen.others.compactMap(action)) { other in
                    KitButton(action: other, weight: .text)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(screen.isSigningOut)
        .kitOnChange(of: screen.stepId) { _ in
            KitAnnouncement.say(([screen.title] + screen.lines).joined(separator: " "))
        }
    }

    private func action(_ act: SignOutScreen.Act?) -> KitAction? {
        guard let act else { return nil }
        let run = { answer(act) }
        switch act {
        case .signOut:
            return KitAction(label: String(localized: "Sign out"), isDanger: true, needsAll: true, run: run)
        case .deleteStorage:
            return KitAction(label: sidecarText("sign_out_storage_delete"), isDanger: true, needsAll: true, run: run)
        case .leaveStorage, .leave:
            return KitAction(label: sidecarText("sign_out_leave"), needsAll: true, run: run)
        case .tryAgain:
            return KitAction(label: String(localized: "Try again"), run: run)
        case .createCode:
            return KitAction(label: sidecarText("recovery_code_create"), run: run)
        case .showDevices:
            return KitAction(label: sidecarText("other_device_title"), run: run)
        case .showWork:
            return KitAction(label: sidecarText("kept_title"), run: run)
        case .exportStorage:
            return KitAction(label: sidecarText("storage_export"), run: run)
        }
    }
}
