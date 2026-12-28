//
//  WelcomeBackSheet.swift
//  URnetwork
//
//  The welcome-back sheet (Reengagement), on the first start after 30 or
//  more days without a connection: what changed since then, one-tap Connect,
//  and the five one-tap "why did you stop" answers, which are optional. When
//  it shows and what it lists are the sdk's (ReengageInApp); this file holds
//  the words, and the main screen's presentation of the sheet, of the
//  Connect On Demand offer and of the product-updates prompt
//  (ReengagementPrompts).
//

import SwiftUI
import URnetworkSdk

struct WelcomeBackSheet: View {

    @EnvironmentObject var themeManager: ThemeManager

    let welcomeBack: WelcomeBack
    let shown: () -> Void
    let connect: () -> Void
    // an answer (SdkReengageReason*); true when the sdk took it
    let answer: (String) -> Bool
    let notNow: () -> Void

    // an answer was taken: the thanks replaces the five
    @State private var answered = false

    var body: some View {
        StatsSheetContainer(title: "Welcome back") {
            ScrollView {
                VStack(alignment: .leading, spacing: KitSpace.xl) {

                    changes

                    UrButton(text: "Connect", action: connect)

                    whyStopped

                    // plain text, so it does not read as a sixth answer
                    Button(action: notNow) {
                        Text("Not now")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundStyle(themeManager.currentTheme.textMutedColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, KitSpace.m)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KitSpace.l)
                // a wide window keeps the sheet in the readable column
                .tabletReadableColumn()
                .padding(.bottom, KitSpace.l)
            }
        }
        .onAppear(perform: shown)
    }

    /// The changes since the last connection that apply here, under their
    /// heading; with none, the line that the connection is ready.
    @ViewBuilder
    private var changes: some View {
        let paragraphs = welcomeBack.highlights.compactMap(Self.paragraph)
        if paragraphs.isEmpty {
            Text("Your connection is ready. One tap connects you.")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundStyle(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                Text("What changed since you last connected")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundStyle(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundStyle(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// "Why did you stop?" and the five answers in the sdk's order, or the
    /// thanks once one was taken.
    private var whyStopped: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text("Why did you stop?")
                .font(themeManager.currentTheme.secondaryTitleFont)
                .foregroundStyle(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if answered {
                Text("Thanks for telling us.")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundStyle(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Optional. One tap is enough.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundStyle(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(Self.reasonIds, id: \.self) { reason in
                    if let label = Self.reasonLabel(reason) {
                        UrButton(
                            text: label,
                            action: {
                                if answer(reason) {
                                    answered = true
                                }
                            },
                            style: .secondary
                        )
                    }
                }
            }
        }
    }

    /// A "what changed" item's paragraph; nil for one the app has no words for.
    private static func paragraph(_ highlight: String) -> LocalizedStringKey? {
        switch highlight {
        case SdkReengageHighlightConnectionFixes:
            return "Steadier connections. The new version of the app fixes many of the drops and reconnects people wrote to us about."
        case SdkReengageHighlightConnectionRegion:
            return "A Connection region setting for people in mainland China. Choose China, and the app finds our servers through local resolvers when the usual ones are blocked."
        case SdkReengageHighlightPostQuantum:
            return "Post Quantum Encryption is on by default in the app. It seals your session between your device and the provider."
        default:
            return nil
        }
    }

    /// The answers in the sdk's order (the re-engagement email's five).
    private static var reasonIds: [String] {
        guard let list = SdkReengageReasons() else {
            return []
        }
        return (0..<list.len()).map { list.get($0) }
    }

    /// An answer's button; nil for one the app has no words for.
    private static func reasonLabel(_ reason: String) -> LocalizedStringKey? {
        switch reason {
        case SdkReengageReasonStopped:
            return "It stopped working"
        case SdkReengageReasonSlow:
            return "It was too slow"
        case SdkReengageReasonNotNeeded:
            return "I don't need a VPN right now"
        case SdkReengageReasonSwitched:
            return "I switched to another VPN"
        case SdkReengageReasonOther:
            return "Something else"
        default:
            return nil
        }
    }
}

/**
 * The main screen's re-engagement prompts (Reengagement): the welcome-back
 * sheet, the Connect On Demand offer after a connection, and the one-time
 * product-updates prompt, which only points to the Settings row and collects
 * nothing. Each waits for the main screen to be in front with nothing else
 * up (the introduction is never covered), then shows once, one at a time.
 * The main screen coming to the front is the start or foreground the sdk
 * asks about. A modifier, so the iOS tab view and the macOS split view share
 * one presentation.
 */
struct ReengagementPrompts: ViewModifier {

    // something else is up (the introduction, the welcome offer): nothing
    // shows over it
    let suppressed: Bool
    // the app's one-tap connect, on the connect screen
    let connect: () -> Void
    // the feedback screen
    let openFeedback: () -> Void
    // Account › Settings at the product-updates row
    let openProductUpdatesSettings: () -> Void

    @ObservedObject private var reengagement = Reengagement.shared
    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.presentationActive) private var presentationActive

    @State private var welcomeBack: WelcomeBack? = nil
    // how the sheet is closing, read as it closes
    @State private var welcomeBackExit = WelcomeBackExit.dismissed
    @State private var autoConnectOfferPresented = false
    @State private var productUpdatesPromptPresented = false

    private enum WelcomeBackExit {
        // Not now, the close button, or a swipe
        case dismissed
        case connect
        // "Something else", which goes on to the feedback screen
        case feedback
    }

    func body(content: Content) -> some View {
        content
            .sheetOffTheFold(item: $welcomeBack, onDismiss: welcomeBackClosed) { presented in
                WelcomeBackSheet(
                    welcomeBack: presented,
                    shown: {
                        reengagement.welcomeBackShown()
                    },
                    connect: {
                        close(.connect)
                    },
                    answer: { reason in
                        guard reengagement.submitStopReason(reason) else {
                            return false
                        }
                        if reason == SdkReengageReasonOther {
                            close(.feedback)
                        }
                        return true
                    },
                    notNow: {
                        close(.dismissed)
                    }
                )
                .environmentObject(ThemeManager.sheet)
            }
            .alert("Connect automatically?", isPresented: $autoConnectOfferPresented) {
                Button("Turn on") {
                    reengagement.autoConnectOfferAccepted()
                }
                Button("Not now", role: .cancel) {
                    reengagement.autoConnectOfferDismissed()
                }
            } message: {
                Text("Turn on Connect On Demand, and URnetwork reconnects on its own after a restart or a network change, until you disconnect.")
            }
            // a dialog closes only through its buttons: Escape on macOS is
            // the cancel button
            .alert("Get product news by email?", isPresented: $productUpdatesPromptPresented) {
                Button("Open Settings") {
                    reengagement.productUpdatesPromptClosed(openSettings: true)
                    openProductUpdatesSettings()
                }
                Button("Not now", role: .cancel) {
                    reengagement.productUpdatesPromptClosed(openSettings: false)
                }
            } message: {
                Text("Your account has no email address. Add one in Settings to get product news and tips. Nothing turns on unless you choose it.")
            }
            .onAppear {
                reengagement.setMainScreenPresented(presentationActive)
                present()
            }
            .onDisappear {
                reengagement.setMainScreenPresented(false)
            }
            .onChange(of: presentationActive) { active in
                reengagement.setMainScreenPresented(active)
                present()
            }
            .onChange(of: suppressed) { _ in
                present()
            }
            .onChange(of: reengagement.pendingWelcomeBack) { _ in
                present()
            }
            .onChange(of: reengagement.pendingAutoConnectOffer) { _ in
                present()
            }
            .onChange(of: autoConnectOfferPresented) { presented in
                if !presented {
                    present()
                }
            }
            .onChange(of: reengagement.pendingProductUpdatesPrompt) { _ in
                present()
            }
            .onChange(of: productUpdatesPromptPresented) { presented in
                if !presented {
                    present()
                }
            }
    }

    /// Shows what waits, one at a time: the sheet first, then the offer,
    /// then the product-updates prompt.
    private func present() {
        guard presentationActive, !suppressed, welcomeBack == nil, !autoConnectOfferPresented,
              !productUpdatesPromptPresented else {
            return
        }
        if let next = reengagement.takeWelcomeBack() {
            welcomeBackExit = .dismissed
            welcomeBack = next
        } else if reengagement.takeAutoConnectOffer() {
            autoConnectOfferPresented = true
        } else if reengagement.takeProductUpdatesPrompt() {
            productUpdatesPromptPresented = true
        }
    }

    private func close(_ exit: WelcomeBackExit) {
        welcomeBackExit = exit
        welcomeBack = nil
    }

    /// The sheet is gone: the sdk hears how it closed, then the app connects
    /// or opens the feedback screen, now that nothing covers them.
    private func welcomeBackClosed() {
        let exit = welcomeBackExit
        welcomeBackExit = .dismissed
        reengagement.welcomeBackClosed(connect: exit == .connect)
        switch exit {
        case .connect:
            connect()
        case .feedback:
            openFeedback()
        case .dismissed:
            break
        }
        present()
    }
}

extension View {
    /// The re-engagement prompts on the main screen (ReengagementPrompts).
    func reengagementPrompts(
        suppressed: Bool,
        connect: @escaping () -> Void,
        openFeedback: @escaping () -> Void,
        openProductUpdatesSettings: @escaping () -> Void
    ) -> some View {
        modifier(ReengagementPrompts(
            suppressed: suppressed,
            connect: connect,
            openFeedback: openFeedback,
            openProductUpdatesSettings: openProductUpdatesSettings
        ))
    }
}
