//
//  AgentInstructionsView.swift
//  URnetwork
//
//  The person's own instructions (DESIGN-UI T34): their words in one field,
//  and Save once they changed them. Where another device saved newer words
//  meanwhile, those stand whole beside the draft and the person chooses.
//

import SwiftUI
import URnetworkSdk

struct AgentInstructionsView: View {
    var body: some View {
        SidecarScreen(open: AgentInstructionsController.init) { screen, controller in
            AgentInstructionsPage(screen: screen, controller: controller)
        }
    }
}

private struct AgentInstructionsPage: View {
    let screen: AgentInstructionsScreen?
    let controller: AgentInstructionsController?

    var body: some View {
        let instructions = screen?.instructions
        KitScreen(title: sidecarText("agent_prefs_instructions")) {
            KitSection {
                KitRead(
                    shown: screen?.shown ?? .loading,
                    words: .page(
                        empty: sidecarText("agent_prefs_unavailable"),
                        failed: sidecarText("agent_prefs_unavailable"),
                        notAllowed: sidecarText("sidecar_state_unavailable")
                    ),
                    onRetry: { controller?.retry() }
                ) {
                    if let instructions {
                        content(instructions)
                    }
                }
            }
        }
        .kitFoot(isShown: instructions?.hasDraft == true) {
            if let instructions {
                KitButtonPair(
                    secondary: KitAction(
                        label: String(localized: "Cancel"), isEnabled: screen?.isSaving != true
                    ) { controller?.discardDraft() },
                    primary: KitAction(
                        label: String(localized: "Save"), isEnabled: instructions.canSave
                    ) { controller?.save(instructions) },
                    isBusy: screen?.isSaving == true
                )
            }
        }
    }

    private func content(_ instructions: AgentInstructionsScreen.Instructions) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            KitNote(text: sidecarText("agent_prefs_explanation"))
            AgentInstructionsField(
                held: instructions.draft,
                hasDraft: instructions.hasDraft,
                isEnabled: instructions.canEdit,
                onChange: { controller?.setDraft($0) }
            )
            KitNote(text: Self.size(instructions))
            if let said = said(instructions) {
                KitNote(text: said)
                    .onAppear { KitAnnouncement.say(said) }
            }
            if instructions.hasNewer {
                // what a save would replace, whole, to take from
                KitCardText(text: instructions.text)
                    .textSelection(.enabled)
                    .privacySensitive()
            }
        }
    }

    private func said(_ instructions: AgentInstructionsScreen.Instructions) -> String? {
        switch screen?.failedId ?? "" {
        case "": return instructions.hasNewer ? sidecarText("bot_thr_changed") : nil
        case SdkSidecarAgentInstructionsChanged: return sidecarText("bot_thr_changed")
        case SdkSidecarAgentInstructionsOffline: return sidecarText("bot_thr_offline")
        case SdkSidecarAgentInstructionsUnsure: return sidecarText("bot_thr_unsure")
        default: return sidecarText("something_went_wrong")
        }
    }

    /// How large the text is, and when it last changed.
    private static func size(_ instructions: AgentInstructionsScreen.Instructions) -> String {
        KitRules.facts([
            sidecarText("agent_prefs_byte_count", instructions.byteCount, instructions.mostByteCount),
            instructions.changedAt.map { "\(sidecarText("agent_prefs_changed")) \(sidecarWhen($0))" },
        ]) ?? ""
    }
}

/// The field, as tall as its words. The controller holds the draft: its own
/// words that come back while more are typed change nothing, but a text
/// without a draft, as after Cancel, is taken.
private struct AgentInstructionsField: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @FocusState private var isFocused: Bool

    let held: String
    let hasDraft: Bool
    let isEnabled: Bool
    let onChange: (String) -> Void

    @State private var text: String

    init(held: String, hasDraft: Bool, isEnabled: Bool, onChange: @escaping (String) -> Void) {
        self.held = held
        self.hasDraft = hasDraft
        self.isEnabled = isEnabled
        self.onChange = onChange
        _text = State(initialValue: held)
    }

    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(4...)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
            .disabled(!isEnabled)
            .focused($isFocused)
            .accessibilityLabel(Text(verbatim: sidecarText("agent_prefs_instructions")))
            .privacySensitive()
            .modifier(BotFieldShape())
            .onChange(of: text) { onChange($0) }
            // by the draft that came with the words, not the one before
            .kitOnChange(of: held) { held in
                if text != held, !isFocused || !hasDraft {
                    text = held
                }
            }
    }
}
