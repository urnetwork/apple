//
//  SetUpView.swift
//  URnetwork
//
//  The first run of Burner, Bot and Storage on the account's first device: what
//  is set up here, the 12 words of the recovery code, and what came of it. On a
//  device that is set up the same page makes a code.
//

import LocalAuthentication
import SwiftUI
import URnetworkSdk

struct SetUpView: View {
    /// leaves the page
    let close: () -> Void

    var body: some View {
        // a resize that builds the page anew goes on with the words it shows
        SidecarScreen(pageId: "", on: .opened(SetUpController.init)) { screen, controller in
            SetUpPage(screen: screen, controller: controller, close: close)
        }
    }
}

private struct SetUpPage: View {
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarSignIn) private var signIn
    @Environment(\.presentationActive) private var presentationActive

    let screen: SetUpScreen?
    let controller: SetUpController?
    let close: () -> Void

    /// the person wants to go on without the words, and reads what that costs
    @State private var isLeaving = false
    /// the buttons have stood where they are for a moment
    @State private var isSettled = false
    /// the device asks who holds it
    @State private var isConfirming = false
    @State private var hasLock = true
    @State private var confirmation: KitConfirmation?

    /// Each pair of buttons stands where others stood until now, so the second
    /// tap of a double one does nothing.
    private static let settleNanoseconds: UInt64 = 1_000_000_000

    var body: some View {
        page
            .kitPage(title: screen?.title ?? sidecarText("set_up_title"))
            .kitFoot(isShown: hasFoot) { foot }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: leave)
                }
            }
            // a sheet pulled down by accident would take the words with it
            .interactiveDismissDisabled(screen?.words != nil || isConfirming)
            .kitConfirmation($confirmation)
            .task(id: [screen?.stateId ?? "", isLeaving ? "leaving" : ""]) {
                isSettled = false
                guard (try? await Task.sleep(nanoseconds: Self.settleNanoseconds)) != nil else { return }
                isSettled = true
            }
            .kitOnChange(of: screen?.stateId) { _ in isLeaving = false }
            .onChange(of: isLeaving) { isLeaving in
                if isLeaving, let screen {
                    KitAnnouncement.say(screen.leavingLines.joined(separator: " "))
                }
            }
            .onChange(of: screen?.lines.first) { line in
                if let line {
                    KitAnnouncement.say(line)
                }
            }
            .onAppear {
                hasLock = DeviceLock.isSet
                controller?.setOffline(host.help.isOffline)
            }
            .kitOnChange(of: controller.map { ObjectIdentifier($0) }) { _ in
                controller?.setOffline(host.help.isOffline)
            }
            .onChange(of: host.help.isOffline) { controller?.setOffline($0) }
            // the person comes back, perhaps from setting one
            .kitOnChange(of: presentationActive) { _ in hasLock = DeviceLock.isSet }
    }

    @ViewBuilder
    private var page: some View {
        if let screen, screen.stateId != SetUpName.reading || screen.isOffline {
            KitColumn { content(screen) }
        } else if screen != nil || host.opened != nil {
            KitColumn {
                KitSection { KitSkeleton(count: 1) }
            }
        } else {
            SidecarHostStateView()
        }
    }

    @ViewBuilder
    private func content(_ screen: SetUpScreen) -> some View {
        ForEach(screen.lines, id: \.self) { line in
            KitSection { KitPlainText(text: line) }
        }
        ForEach(screen.notes, id: \.self) { note in
            KitPageNote(note)
        }
        if screen.stateId == SetUpName.intro, !hasLock {
            // without one nothing asks who holds the device
            KitPageNote(sidecarText("set_up_no_screen_lock"))
        }
        if let words = screen.words {
            KitSection { SetUpWordGrid(words: words.list) }
        }
        if let error = screen.error {
            KitNote(text: error, tone: .danger)
                .padding(.top, KitSpace.gap(.block))
                .onAppear { KitAnnouncement.say(error) }
        }
        KitPageNote(screen.isOffline ? sidecarText("sidecar_state_no_connection") : nil)
        if screen.stateId == SetUpName.intro {
            RestoreOffer()
            LeftStorageGroup()
        }
    }

    // MARK: the foot

    private var hasFoot: Bool {
        guard let screen else { return false }
        return screen.isEnded || [SetUpName.intro, SetUpName.words].contains(screen.stateId)
    }

    @ViewBuilder
    private var foot: some View {
        if let screen {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                switch screen.stateId {
                case SetUpName.intro:
                    begin(screen)
                case SetUpName.words where isLeaving:
                    leaving(screen)
                case SetUpName.words:
                    KitButton(
                        action: KitAction(
                            label: sidecarText("set_up_wrote_down"), isEnabled: !screen.isOffline,
                            run: once { confirm { $0.wroteDown() } }
                        ),
                        weight: .primary,
                        isFullWidth: true,
                        isBusy: isConfirming
                    )
                    KitButton(
                        action: KitAction(
                            label: sidecarText("set_up_later"), isEnabled: !isConfirming, run: once { isLeaving = true }
                        ),
                        weight: .text
                    )
                default:
                    if screen.canCreateCode {
                        if let note = screen.createNote {
                            KitPlainText(text: note)
                        }
                        createCode(screen)
                    }
                    KitButton(
                        action: KitAction(label: String(localized: "Done"), run: close),
                        weight: .secondary,
                        isFullWidth: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func begin(_ screen: SetUpScreen) -> some View {
        if screen.errorId == SetUpName.errorSignIn {
            // an older sign-in can't, and another press wouldn't mend it
            if let signIn {
                KitButton(
                    action: KitAction(label: String(localized: "Sign in")) { confirmation = signIn.again },
                    weight: .primary,
                    isFullWidth: true
                )
            }
        } else {
            KitButton(
                action: KitAction(label: sidecarText("set_up_action"), isEnabled: controller != nil) {
                    if screen.setsUpAtOnce {
                        confirm { $0.begin() }
                    } else {
                        controller?.begin()
                    }
                },
                weight: .primary,
                isFullWidth: true,
                isBusy: isConfirming
            )
        }
    }

    /// The way on without the words, which says first what that costs.
    @ViewBuilder
    private func leaving(_ screen: SetUpScreen) -> some View {
        ForEach(screen.leavingLines, id: \.self) { KitPlainText(text: $0) }
        KitButton(
            action: KitAction(
                label: screen.isCodeOnly ? sidecarText("stay") : String(localized: "Back"), run: once { isLeaving = false }
            ),
            weight: .primary,
            isFullWidth: true
        )
        if screen.isCodeOnly {
            // nothing changes, so nothing is confirmed
            KitButton(action: KitAction(label: sidecarText("bot_sessions_leave"), run: once(close)), weight: .text)
        } else {
            KitButton(
                action: KitAction(
                    label: sidecarText("set_up_without_words"), isEnabled: !screen.isOffline,
                    run: once { confirm { $0.goWithout() } }
                ),
                weight: .text,
                isBusy: isConfirming
            )
        }
    }

    private func createCode(_ screen: SetUpScreen) -> some View {
        KitButton(
            action: KitAction(
                label: screen.codeId == SetUpName.codeNone
                    ? sidecarText("recovery_code_create") : sidecarText("recovery_code_create_new")
            ) { controller?.createCode() },
            // with a code that counts, or waits, there is nothing to do here
            weight: [SetUpName.codeOn, SetUpName.codeApproval].contains(screen.codeId) ? .text : .primary,
            isFullWidth: true
        )
    }

    // MARK: what the person does

    private func once(_ act: @escaping () -> Void) -> () -> Void {
        { if isSettled { act() } }
    }

    private func leave() {
        if screen?.asksBeforeLeaving == true, !isLeaving {
            isLeaving = true
        } else {
            close()
        }
    }

    /// Runs `act` once the device's own lock said that the person is there.
    private func confirm(_ act: @escaping (SetUpController) -> Void) {
        guard !isConfirming, let controller else { return }
        isConfirming = true
        Task { @MainActor in
            let isThere = await DeviceLock.confirm(reason: sidecarText("set_up_title"), on: host)
            isConfirming = false
            if isThere {
                act(controller)
            } else {
                controller.notConfirmed()
            }
        }
    }
}

/// The device's own lock, which says who holds it.
enum DeviceLock {
    /// False for a device with no passcode, whose lock asks nobody.
    static var isSet: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
            || (error as? LAError)?.code != .passcodeNotSet
    }

    /// Face ID, Touch ID, or the device's passcode or password. A device with
    /// no passcode has nothing to ask for, so that counts as confirmed.
    static func confirm(reason: String) async -> Bool {
        await BittensorDeviceAuthenticator().authenticate(reason: reason)
    }

    /// The same, for something that the sidecar does then: the lock's own screen
    /// counts as leaving the app, and a paused sidecar takes on no work.
    @MainActor
    static func confirm(reason: String, on host: SidecarHost) async -> Bool {
        let isThere = await confirm(reason: reason)
        await host.waitOutPause()
        return isThere
    }
}

/// The words in their order: English words in every language, so from the
/// left. They are kept out of screenshots, recordings, the app switcher's
/// picture and the clipboard.
private struct SetUpWordGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.presentationActive) private var presentationActive

    let words: [String]

    #if os(iOS)
    @State private var isCaptured = false
    #else
    private let isCaptured = false
    #endif

    var body: some View {
        let shown = isCaptured || !presentationActive ? words.map { _ in BurnerSecretText.mask } : words
        BittensorKeyProtectedWords(words: shown, columns: typeSize.isAccessibilitySize ? 1 : 2, isLeftToRight: true)
            // the protected layer has nothing for a screen reader
            .accessibilityChildren {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, word in
                    Text(verbatim: "\(index + 1). \(word)")
                }
            }
            .privacySensitive()
            #if os(iOS)
            .onAppear { isCaptured = UIScreen.main.isCaptured }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                isCaptured = UIScreen.main.isCaptured
            }
            #elseif os(macOS)
            .background(BittensorKeyWindowPrivacy())
            #endif
    }
}
