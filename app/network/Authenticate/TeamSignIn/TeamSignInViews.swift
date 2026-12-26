//
//  TeamSignInViews.swift
//  URnetwork
//
//  What the sign-in pages show of a Team's own sign-in (TeamSignIn): its
//  button beside the person's own ways, the question for their own account,
//  and the page of what came of it where that is no sign-in.
//

import SwiftUI
import URnetworkSdk

/// "Continue with your Team's sign-in", on a page where an address was
/// entered; nothing where no provider was found for it.
struct TeamSignInPart: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject private var teamSignIn = TeamSignIn.shared

    let address: String
    var isEnabled = true

    private var error: String? {
        teamSignIn.isPageFailed
            ? String(localized: "Something went wrong. Please try again later.")
            : teamSignIn.screen.error(address)
    }

    var body: some View {
        let isInBrowser = teamSignIn.screen.isInBrowser
        let isOffered = teamSignIn.screen.offers(address)
        if isInBrowser || isOffered || error != nil {
            VStack(spacing: KitSpace.s) {
                if isInBrowser {
                    Text(verbatim: Self.finishWords)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .onAppear { KitAnnouncement.say(Self.finishWords) }
                    KitButton(
                        action: KitAction(label: String(localized: "Cancel")) { teamSignIn.cancel() },
                        isFullWidth: true
                    )
                } else if isOffered {
                    UrButton(
                        text: "",
                        action: { teamSignIn.open() },
                        style: .outlineSecondary,
                        enabled: isEnabled,
                        isProcessing: teamSignIn.screen.isBusy,
                        accessibilityIdentifier: "acceptance.login.team",
                        words: String(localized: "Continue with your Team’s sign-in")
                    )
                }
                UrInlineErrorText(message: error)
            }
            .padding(.top, KitSpace.l)
        }
    }

    private static var finishWords: String {
        String(localized: "Finish signing in in your browser.")
    }
}

/// Over the usual ways to sign in, once a provider confirmed a work account
/// that belongs to no URnetwork account yet.
struct TeamLinkHead: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject private var teamSignIn = TeamSignIn.shared

    private var title: String {
        String(localized: "\(sidecarName(teamSignIn.screen.networkName)) confirmed your work account")
    }

    private var words: String {
        String(localized: "Now sign in to your URnetwork account, or create one. You do this once. After that, your Team’s sign-in is enough.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text(verbatim: title)
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: words)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            KitButton(action: KitAction(label: String(localized: "Cancel")) { teamSignIn.cancel() })
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, KitSpace.xl)
        .onAppear { KitAnnouncement.say("\(title) \(words)") }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("acceptance.login.team.link")
    }
}

/// What came of the sign-in, before the person goes on: to the sign-in pages,
/// or signed in to their own account where they had signed in to that.
struct TeamSignInNoticePage: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject private var teamSignIn = TeamSignIn.shared
    /// it stays drawn while the page slides away
    @State private var shown: TeamSignIn.Notice?

    var body: some View {
        let notice = teamSignIn.notice ?? shown
        KitColumn {
            if let notice {
                KitSection {
                    Text(verbatim: notice.title)
                        .font(themeManager.currentTheme.kitHeadingFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                KitSection { KitPlainText(text: notice.words) }
            }
        }
        .kitFoot(isShown: true) {
            KitButton(
                action: KitAction(label: String(localized: "Close")) { teamSignIn.closeNotice() },
                weight: .primary,
                isFullWidth: true
            )
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            shown = teamSignIn.notice
            if let notice { KitAnnouncement.say("\(notice.title) \(notice.words)") }
        }
    }
}

extension TeamSignIn.Notice {
    var title: String {
        switch self {
        case .waits(let team):
            return String(localized: "Waiting for an admin of \(sidecarName(team))")
        case .failed:
            return String(localized: "Continue with your Team’s sign-in")
        }
    }

    var words: String {
        switch self {
        case .waits:
            return String(localized: "An admin has to let you in. Then sign in through your Team again.")
        case .failed(let words):
            return words
        }
    }
}
