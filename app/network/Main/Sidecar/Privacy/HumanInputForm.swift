//
//  HumanInputForm.swift
//  URnetwork
//
//  T42's inside: who asks, for what and where it goes, which the person checks
//  before they type; a field for each value; and Submit, after which the
//  device checks that it is them.
//

import SwiftUI
import URnetworkSdk
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct HumanInputForm: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @StateObject private var entry: HumanInputEntry

    let request: HumanInputScreen
    let controller: HumanInputController?

    init(request: HumanInputScreen, controller: HumanInputController?) {
        self.request = request
        self.controller = controller
        _entry = StateObject(wrappedValue: HumanInputEntry(count: request.fields.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let unverified = Self.unverified(request) {
                words(unverified, color: KitTone.caution.textColor)
                    .onAppear { KitAnnouncement.say(unverified) }
            }
            asked
            if request.canSubmit {
                ForEach(Array(request.fields.enumerated()), id: \.offset) { index, field in
                    self.field(field, at: index)
                }
                // no key submits, and Submit is not the default one
                KitButtonPair(
                    secondary: cancel,
                    primary: KitAction(label: sidecarText("private_submit"), isEnabled: controller != nil) {
                        controller?.submit(entry.take(request.fields), version: request.requestVersion)
                    }
                )
            } else {
                // no field that would look as if it could be answered here
                KitNote(text: sidecarText("private_cannot_answer"))
                KitButton(action: cancel, isFullWidth: true)
            }
            if 1 < request.pendingCount {
                KitNote(text: sidecarText("private_more_waiting", request.pendingCount - 1))
            }
        }
        .onDisappear { entry.clear() }
    }

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel"), isEnabled: controller != nil) {
            entry.clear()
            controller?.decline(version: request.requestVersion)
        }
    }

    @ViewBuilder
    private var asked: some View {
        let theme = themeManager.currentTheme
        // what the run read from outside comes first
        if request.isTainted {
            words(sidecarText("private_outside"), color: KitTone.caution.textColor)
        }
        Text(verbatim: Self.heading(request))
            .font(theme.kitHeadingFont)
            .foregroundColor(theme.textColor)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if !request.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // the agent wrote it: under its name, so it never reads as a
            // sentence of the app's
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: sidecarText("bot_agent_task"))
                    .font(theme.kitDetailFont)
                    .foregroundColor(theme.textMutedColor)
                words(request.task, color: theme.textColor)
            }
        }
        KitCode(text: request.call)
        if Self.longCall < request.callCharacterCount {
            // its end is out of sight
            KitNote(text: sidecarText("private_call_length", request.callCharacterCount))
        }
        if 0 < request.hiddenCount {
            words(sidecarText("programs_hidden_characters", request.hiddenCount), color: KitTone.caution.textColor)
        }
        if !request.destination.isEmpty {
            words(sidecarAddress(request.destination), color: theme.textColor)
        }
        if let why = Self.address(flagId: request.destinationFlagId, resembles: request.resembles) {
            words(why, color: KitTone.caution.textColor)
        }
        if let facts = Self.facts(request) {
            KitNote(text: facts)
        }
        if request.isInEnclave {
            KitNote(text: sidecarText("private_in_enclave"))
        }
    }

    /// Nothing was sent, and why the check didn't pass where that is known.
    static func unverified(_ request: HumanInputScreen) -> String? {
        guard request.isUnverified else { return nil }
        return [sidecarText("private_unverified"), PresenceWords.text(request.endedPresenceId)]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// A value of the same name that the person saved for another place.
    static func savedElsewhere(_ field: HumanInputScreen.Field, destination: String) -> String? {
        guard !field.savedFor.isEmpty else { return nil }
        return sidecarText(
            field.savedFor == destination ? "private_saved_other_connection" : "private_saved_elsewhere",
            sidecarName(field.label), sidecarAddress(field.savedFor)
        )
    }

    /// about what a small screen shows of it at once
    private static let longCall = 600

    /// Why to read the address twice. One this build doesn't know says so too.
    static func address(flagId: String, resembles: String = "") -> String? {
        guard resembles.isEmpty else {
            return sidecarText("private_address_resembles", sidecarAddress(resembles))
        }
        switch flagId {
        case "": return nil
        case SdkSidecarHumanInputAddressPlainHttp: return sidecarText("private_address_http")
        case SdkSidecarHumanInputAddressPunycode: return sidecarText("private_address_letters")
        case SdkSidecarHumanInputAddressLookalike: return sidecarText("private_address_lookalike")
        case SdkSidecarHumanInputAddressIp: return sidecarText("private_address_number")
        default: return sidecarText("private_address_unreadable")
        }
    }

    /// What the machine that gets it is, for an enclave: how it was seen, and
    /// how it reaches the internet. This is all the person has of it.
    static func facts(_ request: HumanInputScreen) -> String? {
        KitRules.facts([
            request.provider, BotRunWords.seen(label: request.label, isAlone: true), egress(request.egress),
        ])
    }

    /// Nil for a way that this build doesn't know: no words would be true.
    private static func egress(_ way: String) -> String? {
        switch way {
        case "none": return sidecarText("private_egress_none")
        case "direct": return sidecarText("private_egress_direct")
        case "auto", "exits": return sidecarText("private_egress_network")
        default: return nil
        }
    }

    static func heading(_ request: HumanInputScreen) -> String {
        let asked = request.fields.map(\.label).joined(separator: ", ")
        return request.agent.isEmpty || asked.isEmpty
            ? sidecarText("private_prompt") : sidecarText("private_prompt_agent", sidecarName(request.agent), asked)
    }

    private func words(_ text: String, color: Color) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func field(_ field: HumanInputScreen.Field, at index: Int) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: field.label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(!field.isSaved)
            if field.isSaved {
                KitNote(text: sidecarText("private_saved_check"))
            } else {
                HumanInputField(label: field.label, slot: entry.slots[index])
                    .modifier(BotFieldShape())
            }
            if let elsewhere = Self.savedElsewhere(field, destination: request.destination) {
                KitNote(text: elsewhere)
            }
        }
        if field.canUseForRun || field.canSave {
            KitGroup {
                if field.canUseForRun {
                    use(.run, sidecarText("private_use_run"), at: index)
                }
                if field.canSave {
                    use(.saved, sidecarText("private_save"), at: index)
                }
            }
        }
    }

    /// The two exclude one another, and neither is on at first.
    private func use(_ use: HumanInputUse, _ title: String, at index: Int) -> some View {
        KitRow(
            title: title,
            end: .toggle(isOn: entry.uses[index] == use) { entry.uses[index] = $0 ? use : .once },
            isWhole: true
        )
    }
}

/// The fields of one request. The characters live in the system's secure
/// fields alone until Submit takes them, and leave with the request.
@MainActor
final class HumanInputEntry: ObservableObject {
    /// Where one field is.
    @MainActor
    final class Slot {
        #if os(iOS)
        weak var field: UITextField?

        var text: String {
            get { field?.text ?? "" }
            set { field?.text = newValue }
        }
        #else
        weak var field: NSSecureTextField?

        var text: String {
            get { field?.stringValue ?? "" }
            set {
                // what is being typed is the editor's until it ends
                field?.abortEditing()
                field?.stringValue = newValue
            }
        }
        #endif
    }

    let slots: [Slot]
    @Published var uses: [HumanInputUse]

    init(count: Int) {
        slots = (0..<count).map { _ in Slot() }
        uses = Array(repeating: .once, count: count)
    }

    /// The values in the order of the fields, which are empty after it.
    func take(_ fields: [HumanInputScreen.Field]) -> [(bytes: PrivateBytes?, use: HumanInputUse)] {
        defer { clear() }
        return fields.enumerated().map { index, field in
            field.isSaved
                ? (nil, .once) : (PrivateBytes(slots[index].text), uses[index])
        }
    }

    func clear() {
        slots.forEach { $0.text = "" }
    }
}

#if os(iOS)
/// A field that shows dots, and that the keyboard learns nothing from. iOS
/// leaves a secure field out of screenshots and recordings, and turns other
/// makers' keyboards off for it.
private struct HumanInputField: UIViewRepresentable {
    let label: String
    let slot: HumanInputEntry.Slot

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.isSecureTextEntry = true
        field.textContentType = .password
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .none
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.returnKeyType = .done
        field.font = KitTextFace.body.font(at: context.environment.dynamicTypeSize)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(ThemePalette.typedTextColor)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        slot.field = field
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        slot.field = field
        field.accessibilityLabel = label
    }

    static func dismantleUIView(_ field: UITextField, coordinator: Coordinator) {
        field.text = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UITextFieldDelegate {
        /// Return only puts the keyboard away: it never submits.
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            return true
        }
    }
}
#else
/// A field that shows dots. While it is typed in, macOS keeps the keys from
/// other programs.
private struct HumanInputField: NSViewRepresentable {
    let label: String
    let slot: HumanInputEntry.Slot

    func makeNSView(context: Context) -> NSSecureTextField {
        let field = NSSecureTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.contentType = .password
        field.font = KitTextFace.body.font(at: context.environment.dynamicTypeSize)
        field.textColor = NSColor(ThemePalette.typedTextColor)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        slot.field = field
        return field
    }

    func updateNSView(_ field: NSSecureTextField, context: Context) {
        slot.field = field
        field.setAccessibilityLabel(label)
    }

    static func dismantleNSView(_ field: NSSecureTextField, coordinator: ()) {
        field.abortEditing()
        field.stringValue = ""
    }
}
#endif
