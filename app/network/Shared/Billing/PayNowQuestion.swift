//
//  PayNowQuestion.swift
//  URnetwork
//
//  "Skip the trial and pay now" after the server refused to start the free trial
//  (owner 2026-12-29): the button stays, and first says what is charged today. When to
//  ask is the sdk's rule (Api.StripePayNowQuestion), which keeps the refused trial
//  whichever page started it. The question stands where the checkout page would
//  (StripeSubscriptionStore.checkoutView). Only the direct download sells through Stripe.
//

import Foundation
import URnetworkSdk
#if os(macOS)
import SwiftUI
#endif

/// The question's words, for the prices the page shows.
struct PayNowQuestion: Equatable {
    /// Today's charge, in the title, the text and the button.
    let price: String
    /// What is charged today and every later year.
    let chargeLine: String
    /// When the free trial can be started again; nil when the server didn't say.
    let retryAt: Date?

    init(shown: PlanPresentation, firstYear: Bool, retryAt: Date?) {
        let price = (shown.firstYearPrice ?? shown.yearly).display
        self.price = price
        self.chargeLine = firstYear
            ? String(
                format: String(localized: "If you pay now, %@ is charged today for the first year, then %@ every year."),
                price, shown.yearly.display
            )
            : String(format: String(localized: "If you pay now, %@ is charged today, then every year."), price)
        self.retryAt = retryAt
    }

    var title: String {
        String(format: String(localized: "Pay %@ today, without the free trial?"), price)
    }

    var retryLine: String? {
        retryAt.map { String(format: String(localized: "You can start the free trial again after %@."), CheckoutRefusal.retryTime($0)) }
    }

    var pay: String {
        String(format: String(localized: "Pay %@ now"), price)
    }
}

#if os(macOS)

struct PayNowQuestionView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let question: PayNowQuestion
    @ObservedObject var store: StripeSubscriptionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: question.title)
                .font(themeManager.currentTheme.titleFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)

            if let retryLine = question.retryLine {
                Text(verbatim: retryLine)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(verbatim: question.chargeLine)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)

            Spacer().frame(height: 4)

            UrButton(
                text: LocalizedStringKey(question.pay),
                action: { store.answerPayNowQuestion(pay: true) },
                accessibilityIdentifier: "acceptance.payNowQuestion.pay"
            )
            UrButton(
                text: "Wait for the free trial",
                action: { store.answerPayNowQuestion(pay: false) },
                style: .outlineSecondary,
                accessibilityIdentifier: "acceptance.payNowQuestion.wait"
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

#endif
