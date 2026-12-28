//
//  OtherPlanNotice.swift
//  URnetwork
//
//  The plan cards' other-plan notice (see OtherPlan): a crypto payment
//  arrived beside another Pro plan. Under the payment failed notice and laid
//  out as it is, never a dialog or a system notification, and in every build.
//  Nothing here touches the connection.
//

import SwiftUI

struct OtherPlanNotice: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

    let otherPlan: OtherPlan
    /// ur.io's Manage Subscription, with a new one-time code for each tap.
    let updatePaymentMethodURL: () async -> URL
    /// The user closed the notice.
    let close: () -> Void

    /// A tap is still making its code, so another tap waits for it.
    @State private var isOpening = false

    var body: some View {
        // words from a newer sdk: nothing rather than the wrong sentence
        if let message = SubscriptionStateText.otherPlanMessage(otherPlan) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text(message)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("acceptance.otherPlan.notice")

                    if otherPlan.renewalOff {
                        Spacer(minLength: KitSpace.s)

                        Button(action: close) {
                            Image(systemName: "xmark")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                                .padding(KitSpace.xs)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Close"))
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("acceptance.otherPlan.close")
                    }
                }

                if otherPlan.cancelUrl != nil {
                    Button(action: cancelOtherPlan) {
                        Text("Cancel the other plan")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                    }
                    .disabled(isOpening)
                    .accessibilityIdentifier("acceptance.otherPlan.cancel")
                }
            }
            .padding(.vertical, KitSpace.s)
        }
    }

    private func cancelOtherPlan() {
        guard !isOpening else {
            return
        }
        isOpening = true
        Task {
            let url = await otherPlan.cancelLink(updatePaymentMethodURL: updatePaymentMethodURL)
            isOpening = false
            if let url {
                openURL(url)
            }
        }
    }
}
