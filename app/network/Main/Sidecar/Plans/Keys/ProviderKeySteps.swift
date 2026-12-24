//
//  ProviderKeySteps.swift
//  URnetwork
//
//  The steps of an act on a provider key, one sheet for all of them: the
//  address, who reads what is sent there, the key itself, its limit and its
//  models. The sdk says which comes next, and leaving the sheet ends the act
//  and lets go of the key.
//

import SwiftUI
import URnetworkSdk

struct ProviderKeyStepping: ViewModifier {
    let screen: ProviderKeysScreen?
    let controller: ProviderKeysController?
    /// the place that shows the steps now
    var isOpen = true

    func body(content: Content) -> some View {
        content
            // one act is one sheet, whatever its step
            .sidecarSheet(
                isOpen ? screen?.step : nil, id: { $0.actId + " " + $0.providerId }, onClose: { controller?.cancel() }
            ) {
                ProviderKeyStepSheet(step: $0, screen: screen ?? ProviderKeysScreen(), controller: controller)
            }
    }
}

struct ProviderKeyStepSheet: View {
    let step: ProviderKeysScreen.Step
    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?

    var body: some View {
        switch step.kindId {
        case SdkSidecarProviderKeyStepAddress:
            ProviderKeyAddressStep(step: step, screen: screen, controller: controller)
        case SdkSidecarProviderKeyStepTerms:
            terms
        case SdkSidecarProviderKeyStepKey:
            ProviderKeyFieldStep(step: step, screen: screen, controller: controller)
        case SdkSidecarProviderKeyStepUnreachable:
            unreachable
        case SdkSidecarProviderKeyStepChoices:
            ProviderKeyChoicesStep(step: step, screen: screen, controller: controller)
        case SdkSidecarProviderKeyStepWarning:
            KitSheet(heading: ProviderKeysWords.title(step), request: AnyHashable([step.revision, step.text])) {
                changed(sidecarText("disclosures_changed"))
                KitPageNote(step.text)
            } foot: {
                pair(turnOn)
            }
        case SdkSidecarProviderKeyStepConfirm:
            SidecarQuestion(
                title: sidecarText("provider_key_remove_title", sidecarName(step.name)),
                message: [
                    step.isChanged ? sidecarText("agent_prefs_moved") : nil,
                    sidecarText("provider_key_remove_body", sidecarName(step.reader)),
                ].compactMap { $0 }.joined(separator: "\n\n"),
                confirm: KitAction(label: String(localized: "Remove"), isDanger: true) { controller?.proceed(step) },
                onCancel: cancel
            )
        default:
            waiting
        }
    }

    // MARK: what is read whole before the yes

    /// Who reads what is sent there. Opened from the key's page it is only
    /// read.
    private var terms: some View {
        KitSheet(
            heading: ProviderKeysWords.title(step),
            request: AnyHashable([step.revision, step.text] + step.exposed + step.privateLines)
        ) {
            changed(sidecarText("disclosures_changed"))
            KitPageNote(step.text)
            lines(step.exposed, title: sidecarText("support_exposed"))
            lines(step.privateLines, title: sidecarText("support_private"))
        } foot: {
            if let understood {
                pair(understood)
            } else {
                KitButton(action: KitAction(label: String(localized: "Done"), run: cancel), isFullWidth: true)
            }
        }
    }

    /// The yes to the terms, nil where they are only read again.
    var understood: KitAction? {
        guard step.actId != SdkSidecarProviderKeyActRead else { return nil }
        return KitAction(label: sidecarText("bot_run_understand"), needsAll: true) { controller?.proceed(step) }
    }

    /// Another program may spend from the key from then on.
    var turnOn: KitAction {
        KitAction(label: sidecarText("turn_on"), needsAll: true) { controller?.proceed(step) }
    }

    @ViewBuilder
    private func lines(_ lines: [String], title: String) -> some View {
        if !lines.isEmpty {
            KitSection(title: title) {
                KitGroup {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        KitRow(title: line, isWhole: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func changed(_ words: String) -> some View {
        if step.isChanged {
            KitSection {
                KitMessage(text: words, isInCard: true)
                    .onAppear { KitAnnouncement.say(words) }
            }
        }
    }

    // MARK: the provider is asked

    private var unreachable: some View {
        KitSheet(heading: ProviderKeysWords.title(step)) {
            KitSection {
                KitMessage(
                    text: sidecarText("provider_key_error_unreachable", sidecarName(step.reader)), isInCard: true
                )
            }
            KitPageNote(sidecarText("provider_key_unreachable_save"))
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: sidecarText("provider_key_save_unchecked")) { controller?.proceed(step) },
                primary: KitAction(label: String(localized: "Try again")) { controller?.tryAgain() }
            )
        }
    }

    private var waiting: some View {
        KitSheet(heading: ProviderKeysWords.title(step)) {
            if step.kindId != SdkSidecarProviderKeyStepOpening {
                let words = step.kindId == SdkSidecarProviderKeyStepChecking
                    ? sidecarText("provider_key_checking", sidecarName(step.reader)) : sidecarText("provider_key_saving")
                KitPageNote(words)
                    .onAppear { KitAnnouncement.say(words) }
            }
            KitSkeleton(count: step.kindId == SdkSidecarProviderKeyStepOpening ? 3 : 1)
                .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButton(
                action: KitAction(
                    label: String(localized: "Cancel"), isEnabled: step.kindId != SdkSidecarProviderKeyStepSaving,
                    run: cancel
                ),
                isFullWidth: true
            )
        }
    }

    private func pair(_ primary: KitAction) -> some View {
        KitButtonPair(secondary: KitAction(label: String(localized: "Cancel"), run: cancel), primary: primary)
    }

    private func cancel() {
        controller?.cancel()
    }
}

/// What wasn't taken, with the provider's own words.
private struct ProviderKeyStepError: View {
    let step: ProviderKeysScreen.Step
    let screen: ProviderKeysScreen

    private var words: String? {
        if step.isChanged {
            return sidecarText("agent_prefs_moved")
        }
        if !step.errorId.isEmpty {
            return ProviderKeysWords.error(
                step.errorId, name: step.reader, otherName: step.otherName,
                most: step.errorId == SdkSidecarProviderKeyErrorManyModels
                    ? screen.mostModelCount : screen.mostAddressCount
            )
        }
        return step.isKeyAgain && step.kindId == SdkSidecarProviderKeyStepKey ? sidecarText("provider_key_again") : nil
    }

    var body: some View {
        if let words {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: words, tone: step.errorId.isEmpty ? nil : .danger)
                ProviderSaid(name: step.reader, text: step.providerText)
            }
            .onAppear { KitAnnouncement.say(words) }
            .onChange(of: words) { KitAnnouncement.say($0) }
        }
    }
}

/// The provider's own words, told apart from the app's: plain text, whatever
/// is in it.
struct ProviderSaid: View {
    let name: String
    let text: String

    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: sidecarText("provider_key_said", sidecarName(name)))
                KitCode(text: text, isWords: true)
            }
        }
    }
}

// MARK: an address

private struct ProviderKeyAddressStep: View {
    @State private var name: String
    @State private var address: String

    let step: ProviderKeysScreen.Step
    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?

    init(step: ProviderKeysScreen.Step, screen: ProviderKeysScreen, controller: ProviderKeysController?) {
        self.step = step
        self.screen = screen
        self.controller = controller
        _name = State(initialValue: step.name)
        _address = State(initialValue: step.address)
    }

    /// One that stands keeps its name.
    private var isNamed: Bool { step.actId != SdkSidecarProviderKeyActReplace }

    var body: some View {
        KitSheet(heading: ProviderKeysWords.title(step)) {
            ProviderKeyStepError(step: step, screen: screen)
                .padding(.top, KitSpace.gap(.block))
            if isNamed {
                BotFormField(
                    label: String(localized: "Name"), value: name, kind: .name,
                    note: sidecarText("provider_key_error_name")
                ) { name = $0 }
                    .padding(.top, KitSpace.gap(.block))
            }
            BotFormField(
                label: sidecarText("burner_address_label"), value: address, kind: .name,
                note: sidecarText("provider_key_address_form"), hint: ProviderKeysWords.addressExample
            ) { address = $0 }
                .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancel() },
                primary: KitAction(
                    label: String(localized: "Continue"),
                    isEnabled: !Self.isBlank(address) && (!isNamed || !Self.isBlank(name))
                ) { controller?.submitAddress(name: name, address: address) }
            )
        }
    }

    private static func isBlank(_ text: String) -> Bool { !text.contains { !$0.isWhitespace } }
}

// MARK: the key

/// Shown once, to the person who types it. The field is empty again in the
/// step that hands it over, and as the sheet goes.
private struct ProviderKeyFieldStep: View {
    @Environment(\.openURL) private var openURL
    @StateObject private var entry = SecretEntry()
    @State private var workspace = ""

    let step: ProviderKeysScreen.Step
    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?

    var body: some View {
        KitSheet(heading: ProviderKeysWords.title(step)) {
            ProviderKeyStepError(step: step, screen: screen)
                .padding(.top, KitSpace.gap(.block))
            SecretField(
                label: ProviderKeysWords.title(step), entry: entry, note: sidecarText("provider_key_kept"),
                hasEye: true, screenshotNote: sidecarText("provider_key_screenshot")
            )
            .padding(.top, KitSpace.gap(.block))
            if step.needsWorkspace {
                BotFormField(label: sidecarText("provider_key_workspace"), value: workspace, kind: .name) {
                    workspace = $0
                }
                .padding(.top, KitSpace.gap(.block))
            }
            // the provider's page of keys alone, never one with a price
            if let page = URL(string: step.keyPageUrl), page.scheme == "https" {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("provider_key_make", sidecarName(step.name)), end: .go()) {
                            openURL(page)
                        }
                    }
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancel() },
                primary: KitAction(label: String(localized: "Continue"), isEnabled: !entry.isEmpty && controller != nil) {
                    controller?.submitKey(entry.take(), workspace: workspace)
                }
            )
        }
        .secretForm()
        .onDisappear { entry.clear() }
    }
}

// MARK: the limit and the models

/// Both on one page: with a limit, a model needs a price.
private struct ProviderKeyChoicesStep: View {
    /// from how many models on a search helps
    private static let searchFrom = 13

    /// as the person typed it, nil until they do
    @State private var limit: String?
    /// what the person switched to, as an amount that is none changes nothing
    /// in the sdk
    @State private var isUnlimited: Bool?
    @State private var query = ""
    @State private var added = ""
    @State private var addedCount = 0
    /// the model whose price is open
    @State private var pricedId = ""

    let step: ProviderKeysScreen.Step
    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?

    private var hasNoLimit: Bool { isUnlimited ?? step.isUnlimited }
    /// The provider named none, so that the person does.
    private var isListMissing: Bool {
        step.listId == SdkSidecarProviderKeyListNone || step.listId == SdkSidecarProviderKeyListUnread
    }

    var body: some View {
        KitSheet(heading: ProviderKeysWords.title(step)) {
            KitPageNote(step.isOpen ? sidecarText("provider_key_open_address") : nil)
            if !hasNoLimit {
                BotFormField(
                    label: sidecarText("provider_key_limit_field"), value: limit ?? step.limitText, kind: .amount
                ) {
                    limit = $0
                    controller?.setLimit($0)
                }
                .padding(.top, KitSpace.gap(.block))
            }
            KitSection(
                note: hasNoLimit ? nil : sidecarText("provider_key_limit_exact", sidecarName(step.reader))
            ) {
                KitGroup {
                    KitRow(title: String(localized: "No limit"), end: .toggle(isOn: hasNoLimit) { isOn in
                        isUnlimited = isOn
                        if isOn {
                            controller?.setNoLimit()
                        } else {
                            controller?.setLimit(limit ?? step.limitText)
                        }
                    })
                }
            }
            models
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                ProviderKeyStepError(step: step, screen: screen)
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancel() },
                    primary: KitAction(
                        label: String(localized: "Save"), isEnabled: step.canSave && hasNoLimit == step.isUnlimited
                    ) { controller?.proceed(step) }
                )
            }
        }
        .onChange(of: query) { controller?.searchModels($0) }
    }

    @ViewBuilder
    private var models: some View {
        KitSection(
            title: sidecarText("models_title"),
            note: 0 < step.unpricedCount ? sidecarText("provider_key_unpriced") : nil
        ) {
            if Self.searchFrom <= step.modelCount || !query.isEmpty {
                KitSearch(text: $query, label: sidecarText("provider_key_search"))
            }
            if step.models.isEmpty, !query.isEmpty {
                KitMessage(text: sidecarText("picker_none"), isInCard: true)
            } else if !step.models.isEmpty {
                KitGroup {
                    ForEach(step.models, content: row)
                    if step.hasMoreModels {
                        KitRow(
                            title: sidecarText("bot_run_show_more"),
                            end: .value((step.modelCount - step.models.count).formatted())
                        ) { controller?.moreModels() }
                    }
                }
            }
            if step.listId == SdkSidecarProviderKeyListLoading {
                KitSkeleton(count: 2)
            }
        }
        if isListMissing {
            KitSection(note: sidecarText("provider_key_list_none", sidecarName(step.reader))) {
                BotFormField(label: sidecarText("provider_key_model_name"), value: added, kind: .name) { added = $0 }
                    // the field is empty again once its name was added
                    .id(addedCount)
                KitButton(
                    action: KitAction(
                        label: sidecarText("add"), isEnabled: added.contains { !$0.isWhitespace }
                    ) {
                        controller?.addModel(added)
                        added = ""
                        addedCount += 1
                    },
                    weight: .text
                )
            }
        }
    }

    @ViewBuilder
    private func row(_ model: ProviderKeysScreen.Model) -> some View {
        KitRow(
            title: model.title,
            supporting: model.canChoose ? ProviderKeysWords.price(model.price) : sidecarText("provider_key_no_tools"),
            end: .toggle(isOn: model.isChosen) { controller?.set(model, isChosen: $0) },
            isEnabled: model.canChoose,
            isWhole: true
        )
        // a price that the provider or the list says isn't the person's to
        // change
        if model.isChosen, model.price?.isPersons != false {
            if pricedId == model.id {
                ProviderKeyPriceFields(model: model, controller: controller)
                    .id(model.id)
            } else {
                KitButton(
                    action: KitAction(label: sidecarText("provider_key_set_price")) { pricedId = model.id },
                    weight: .text
                )
                .padding(.horizontal, KitSpace.s)
            }
        }
    }
}

/// What a model costs and how much it takes, where nobody else says.
private struct ProviderKeyPriceFields: View {
    @State private var input: String
    @State private var output: String

    let model: ProviderKeysScreen.Model
    let controller: ProviderKeysController?

    init(model: ProviderKeysScreen.Model, controller: ProviderKeysController?) {
        self.model = model
        self.controller = controller
        _input = State(initialValue: model.price?.inputText ?? "")
        _output = State(initialValue: model.price?.outputText ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            BotFormField(label: sidecarText("provider_key_price_in"), value: input, kind: .amount) {
                input = $0
                send()
            }
            BotFormField(label: sidecarText("provider_key_price_out"), value: output, kind: .amount) {
                output = $0
                send()
            }
            BotFormField(
                label: sidecarText("provider_key_window"),
                value: model.isWindowAssumed ? "" : String(model.windowTokenCount), kind: .amount,
                hint: model.isWindowAssumed ? model.windowTokenCount.formatted() : ""
            ) {
                if let count = Int64($0) {
                    controller?.setWindow(model, tokenCount: count)
                }
            }
        }
        .padding(.vertical, KitSpace.m)
    }

    /// Both at once: one alone is no price.
    private func send() {
        if !input.isEmpty, !output.isEmpty {
            controller?.setPrice(model, input: input, output: output)
        }
    }
}
