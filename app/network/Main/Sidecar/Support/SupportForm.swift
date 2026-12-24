//
//  SupportForm.swift
//  URnetwork
//
//  The Support tab while this device's Sidecar can't start, which is when
//  somebody needs help most (DESIGN-UI S1): why, with what mends it, and at
//  the foot a field that needs only the sign-in. The sdk says when, and with
//  which reason (SidecarHost.help).
//

import SwiftUI
import URnetworkSdk

struct SupportForm: View {
    var body: some View {
        SidecarScreen(on: .signIn(SupportFormController.init)) { screen, controller in
            SupportFormPage(screen: screen ?? SupportFormScreen(), controller: controller)
                // what the person typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

struct SupportFormScreen: SidecarScreenValue {
    var version: Int64 = 0
    /// an SdkSidecarSupportForm* and an SdkSidecarSupportFormError*
    var stateId = SdkSidecarSupportFormWriting
    var errorId = SdkSidecarSupportFormErrorNone
    var isOffline = false
    var canSend = false
    /// the line that goes with the message, as it goes
    var attached = ""
    /// what the field holds, wherever `draftVersion` is another
    var draft = ""
    var draftVersion: Int64 = 0

    var isSending: Bool { stateId == SdkSidecarSupportFormSending }
}

final class SupportFormController: SidecarScreenController, SupportWriter {
    private let form: SdkSidecarSupportFormViewController
    /// on the holder's queue
    private var isRunning = false

    let isForm = true

    init?(_ api: SdkApi) {
        guard let form = api.openSidecarSupportFormViewController(AppClientInfo.bundleAppVersion) else { return nil }
        self.form = form
        SupportPictures.shared.holdKept(by: self)
        let kept = SupportDraft.shared.take(by: self)
        if !kept.isEmpty {
            restore(kept)
        }
    }

    func restore(_ message: String) {
        form.restore(message)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = form.add(SupportFormChanges(changed))
        return { sub?.close() }
    }

    func start() {
        isRunning = true
        SupportDraft.shared.goOn(self)
        form.start()
    }

    func stop() {
        isRunning = false
        SupportDraft.shared.keep(form.save(), of: self)
        form.stop()
    }

    func close() {
        if isRunning {
            isRunning = false
            SupportDraft.shared.keep(form.save(), of: self)
        }
        form.close()
        SupportPictures.shared.release(by: self)
    }

    func read(after held: SupportFormScreen?) -> SupportFormScreen? {
        sidecarRead(after: held, from: SupportFormScreen(), since: form.getSnapshotSince) { next, snapshot in
            next = SupportFormScreen(
                version: snapshot.version,
                stateId: snapshot.stateId,
                errorId: snapshot.errorId,
                isOffline: snapshot.offline,
                canSend: snapshot.canSend,
                attached: snapshot.attached,
                draft: snapshot.draft,
                draftVersion: snapshot.draftVersion
            )
            return true
        }
    }

    func setDraft(_ text: String) { form.setDraft(text) }
    func sendForm() { form.send() }

    func setHelp(_ help: SidecarHelp) {
        if !help.reasonId.isEmpty {
            form.setReason(help.reasonId)
        }
        form.setOffline(help.isOffline)
    }
}

/// The controller's listener, on an sdk thread.
private final class SupportFormChanges: NSObject, SdkSidecarSupportFormViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func supportFormChanged() {
        changed()
    }
}

private struct SupportFormPage: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var host: SidecarHost

    let screen: SupportFormScreen
    let controller: SupportFormController?

    @State private var text: String

    init(screen: SupportFormScreen, controller: SupportFormController?) {
        self.screen = screen
        self.controller = controller
        _text = State(initialValue: screen.draft)
    }

    var body: some View {
        SidecarHostStateView()
            .kitPage(title: String(localized: "Support"))
            .kitFoot(isShown: controller != nil) { foot }
            .modifier(SupportTyping(text: $text, draft: screen.draft, draftVersion: screen.draftVersion) {
                controller?.setDraft($0)
            })
            .onAppear { controller?.setHelp(host.help) }
            .onChange(of: host.help) { controller?.setHelp($0) }
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let line = SupportWords.form(screen) {
                Text(verbatim: line)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(
                        screen.errorId == SdkSidecarSupportFormErrorNone
                            ? themeManager.currentTheme.textColor
                            : themeManager.currentTheme.dangerColor
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .onAppear { KitAnnouncement.say(line) }
                    .onChange(of: line) { KitAnnouncement.say($0) }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: sidecarText("support_form_goes_to"))
                    .font(themeManager.currentTheme.kitDetailFont)
                // the very line that goes out, in no language
                Text(verbatim: screen.attached)
                    .font(themeManager.currentTheme.kitCodeFont)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            SupportInput(
                text: $text,
                isSending: screen.isSending,
                canSend: screen.canSend,
                isLive: controller != nil,
                onSend: { controller?.sendForm() }
            )
        }
    }
}
