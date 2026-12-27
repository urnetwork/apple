//
//  SpamReportSheet.swift
//  URnetwork
//
//  Before the first message that is reported as spam (DESIGN-UI B20): what a
//  report sends, and whom it tells. Closing it is no answer.
//

import SwiftUI

struct SpamReportSheet: View {
    /// an SdkSidecarMailReportTo* value
    let reportTo: String
    /// true for the report
    let onAnswer: (Bool) -> Void

    var body: some View {
        let words = sidecarText("burner_spam_report_notice")
        KitSheet(heading: MailWords.reportQuestion(to: reportTo), request: AnyHashable(words)) {
            KitSection {
                KitPlainText(text: words)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: sidecarText("burner_spam_report_no")) { onAnswer(false) },
                primary: KitAction(label: sidecarText("burner_spam_report_yes"), needsAll: true) { onAnswer(true) }
            )
        }
        .presentationDetents([.medium, .large])
    }
}
