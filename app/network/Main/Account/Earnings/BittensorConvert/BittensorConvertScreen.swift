//
//  BittensorConvertScreen.swift
//  URnetwork
//
//  Convert SN25α to TAO, a sheet over Earnings from the payout card's link: the
//  key on this device sells its SN25α, and the TAO lands on the same key. It
//  draws the sdk's snapshot (BittensorConvertInfo) and calls its actions; every
//  number and every rule about it is the sdk's. One confirm sends once. The
//  controller opens with this screen and closes with it, and what was sent goes
//  on without either.
//

import SwiftUI
import URnetworkSdk

struct BittensorConvertScreen: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.presentationActive) private var presentationActive

    @StateObject private var model: BittensorConvertModel
    let dismiss: () -> Void

    @FocusState private var amountFocused: Bool

    init(makeConvert: @escaping () -> BittensorConverting, dismiss: @escaping () -> Void) {
        _model = StateObject(wrappedValue: BittensorConvertModel(convert: makeConvert()))
        self.dismiss = dismiss
    }

    private var convert: BittensorConvertInfo {
        model.info
    }

    /// The states that show the amount and its numbers.
    private var showsForm: Bool {
        convert.screen == SdkBittensorConvertScreenForm || convert.screen == SdkBittensorConvertScreenLoading
    }

    /// The states that wait for something, with no button.
    private var waits: Bool {
        convert.screen == SdkBittensorConvertScreenSending || convert.screen == SdkBittensorConvertScreenWaiting
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.l) {
                header
                if showsForm {
                    form
                }
                if let label = text(convert.actionLabelId) {
                    UrButton(
                        text: LocalizedStringKey(label),
                        action: act,
                        enabled: convert.actionEnabled,
                        isProcessing: convert.busy,
                        accessibilityIdentifier: "earnings.convert.action"
                    )
                }
                // a finished conversion's primary button closes the screen
                if convert.action != SdkBittensorConvertActionDone {
                    Button(action: dismiss) {
                        Text("Close")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("earnings.convert.close")
                }
                BittensorFundsDisclaimerText(disclaimer: convert.fundsDisclaimer, boxed: true)
            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(themeManager.currentTheme.backgroundColor)
        .onChange(of: presentationActive) { active in
            if active {
                model.checkNow()
            }
        }
        .onDisappear {
            model.close()
        }
    }

    private func text(_ id: String) -> String? {
        BittensorConvertText.text(id, convert: convert)
    }

    private func act() {
        switch convert.action {
        case SdkBittensorConvertActionConfirm:
            amountFocused = false
            model.confirm()
        case SdkBittensorConvertActionStartOver:
            model.startOver()
        case SdkBittensorConvertActionRetry:
            model.checkNow()
        case SdkBittensorConvertActionDone:
            dismiss()
        default:
            break
        }
    }

    // MARK: the state

    @ViewBuilder
    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            if let title = text(convert.titleId) {
                Text(verbatim: title)
                    .font(themeManager.currentTheme.toolbarTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if waits {
                ProgressView()
                    .controlSize(.small)
            }
        }
        if let bodyText = text(convert.bodyId) {
            Text(verbatim: bodyText)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        // on the form the error is under the field, and elsewhere it may be the
        // body already
        if !showsForm, convert.errorId != convert.bodyId, let error = text(convert.errorId) {
            Text(verbatim: error)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: the form

    private var form: some View {
        VStack(alignment: .leading, spacing: KitSpace.l) {
            balance
            amountField
            VStack(alignment: .leading, spacing: KitSpace.s) {
                row("You get about", value: convert.receiveText, loading: convert.estimating)
                row("Sells for at least", value: convert.minimumText, loading: convert.estimating)
                row("Network fee", value: convert.feeText, loading: convert.estimating)
                row("Price of 1 SN25α", value: convert.priceText, loading: convert.estimating || isLoading)
            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .cornerRadius(KitRadius.group)
            if let note = text(convert.feeNoteId) {
                noteText(note)
            }
            if let note = text(convert.remainderNoteId) {
                noteText(note)
            }
        }
    }

    private var isLoading: Bool {
        convert.screen == SdkBittensorConvertScreenLoading
    }

    private var balance: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            row("On this key", value: convert.balanceText, loading: true)
            // the TAO the fee can come from
            row(nil, value: convert.taoBalanceText, loading: true)
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
        .accessibilityElement(children: .combine)
    }

    private var amountField: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            HStack {
                UrLabel(text: "Amount")
                Spacer()
                Button(action: model.useMax) {
                    Text("Max")
                        .font(themeManager.currentTheme.secondaryBodyBoldFont)
                        .foregroundColor(.urLightBlue)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!convert.canUseMax)
                .opacity(convert.canUseMax ? 1 : 0.38)
                .accessibilityIdentifier("earnings.convert.max")
            }
            TextField("", text: Binding(
                get: { model.amount },
                set: { model.edit($0) }
            ))
                .textFieldStyle(.roundedBorder)
                .font(themeManager.currentTheme.kitCodeFont)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .focused($amountFocused)
                .disabled(!convert.canEdit)
                .accessibilityLabel(Text("Amount"))
                .accessibilityIdentifier("earnings.convert.amount")
            if let error = text(convert.errorId) {
                Text(verbatim: error)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("earnings.convert.error")
            }
        }
    }

    /// A number beside its label. The line keeps its height with no number: a
    /// placeholder while one is on its way, else nothing.
    private func row(_ label: LocalizedStringKey?, value: String, loading: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            if let label {
                Text(label)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            Spacer(minLength: 0)
            // an empty number still measures as one line
            Text(verbatim: value.isEmpty ? " " : value)
                .font(themeManager.currentTheme.kitCodeFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .multilineTextAlignment(.trailing)
                .overlay(alignment: .trailing) {
                    if value.isEmpty && loading {
                        Skeleton(width: 96, height: 12)
                    }
                }
        }
        .accessibilityElement(children: .combine)
    }

    private func noteText(_ value: String) -> some View {
        Text(verbatim: value)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    let themeManager = ThemeManager.shared
    BittensorConvertScreen(makeConvert: { BittensorConvertPreview() }, dismiss: {})
        .environmentObject(themeManager)
        .background(themeManager.currentTheme.backgroundColor)
}
