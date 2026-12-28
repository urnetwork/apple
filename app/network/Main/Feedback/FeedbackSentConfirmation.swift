//
//  FeedbackSentConfirmation.swift
//  URnetwork
//
//  The feedback screen's confirmation after a send (owner 2026-12-17): the
//  thanks, the feedback's id, selectable and with Copy, so it can be quoted
//  to support, and how the logs' upload went when they went with it:
//  uploading, uploaded, refused for the server's rate limit (one upload per
//  network per 5 minutes), failed, or sent with no answer back. The words are
//  the app's; which outcome it is, the sdk decides
//  (SdkFeedbackLogUploadOutcomeFor, FeedbackLogUpload.Status).
//

import SwiftUI

struct FeedbackSentConfirmation: View {

    @EnvironmentObject var themeManager: ThemeManager

    let sent: FeedbackView.SentFeedback

    @State private var copied = false
    // the taps on Copy so far: a tap's reset of "Copied" does nothing once a
    // later tap has come
    @State private var copyCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Text("Sent! Thanks for your feedback.")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)

            if !sent.feedbackId.isEmpty {
                Text("Feedback ID")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)

                HStack(alignment: .firstTextBaseline, spacing: KitSpace.m) {
                    // one long word: left to right in every language,
                    // selectable
                    Text(verbatim: sent.feedbackId)
                        .font(themeManager.currentTheme.kitCodeFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)

                    Button(action: {
                        Self.copyToPasteboard(sent.feedbackId)
                        copied = true
                        copyCount += 1
                        let copy = copyCount
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if copyCount == copy {
                                copied = false
                            }
                        }
                    }) {
                        if copied {
                            Text("Copied")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                        } else {
                            Text("Copy")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(themeManager.currentTheme.accentTextColor)
                }
            }

            if let logs = sent.logs {
                logsLine(logs)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(KitSpace.m)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.small)
    }

    @ViewBuilder
    private func logsLine(_ status: FeedbackLogUpload.Status) -> some View {
        switch status {
        case .uploading:
            Text("Uploading logs…")
        case .uploaded:
            Text("Logs uploaded.")
        case .rateLimited:
            Text("Logs not uploaded: only one upload per network every 5 minutes. Try again later.")
        case .failed:
            Text("Logs upload failed.")
        case .unconfirmed:
            Text("Logs sent, but the upload did not confirm it finished.")
        }
    }

    private static func copyToPasteboard(_ value: String) {
        #if os(iOS)
        UIPasteboard.general.string = value
        #elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        #endif
    }
}
