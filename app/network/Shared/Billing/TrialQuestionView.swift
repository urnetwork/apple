//
//  TrialQuestionView.swift
//  URnetwork
//
//  The question after a free trial that didn't start, inside the sheet that sells
//  Pro (macOS, direct-download build), where the checkout page was: why, what a
//  yes charges, and its buttons (see TrialQuestion).
//

#if os(macOS)

import SwiftUI

struct TrialQuestionView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let state: TrialQuestionState
    @ObservedObject var store: StripeSubscriptionStore

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {

            if let title = TrialQuestionText.title(state) {
                Text(verbatim: title)
                    .font(themeManager.currentTheme.secondaryTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(verbatim: TrialQuestionText.text(state))
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.trialQuestion.text")

            if let terms = TrialQuestionText.terms(state) {
                Text(verbatim: terms)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer().frame(height: KitSpace.xs)

            if state.isClosed {
                UrButton(text: "Close", action: { store.endTrialQuestion() })
            } else {
                if let pay = TrialQuestionText.pay(state) {
                    UrButton(
                        text: LocalizedStringKey(pay),
                        action: { store.answerTrialQuestion(subscribe: true) },
                        enabled: !state.isAnswering,
                        isProcessing: state.isAnswering,
                        accessibilityIdentifier: "acceptance.trialQuestion.pay"
                    )
                }
                StillWorkingText(active: state.isAnswering)
                if let otherWay = TrialQuestionText.otherWay(state) {
                    UrButton(
                        text: LocalizedStringKey(otherWay),
                        action: { store.takeTrialQuestionOtherWay() },
                        style: .secondary,
                        accessibilityIdentifier: "acceptance.trialQuestion.otherWay"
                    )
                }
                UrButton(
                    text: "Not now",
                    action: { store.answerTrialQuestion(subscribe: false) },
                    style: .secondary,
                    enabled: !state.isAnswering,
                    accessibilityIdentifier: "acceptance.trialQuestion.notNow"
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        // a declined card or an unknown outcome shows only here
        .sheetWaits(state.isAnswering)
    }
}

#endif
