//
//  BrowsersView.swift
//  URnetwork
//
//  Burner settings, Web browsers: the browsers on this Mac that fill in logins
//  from Burner, each with its Disconnect, and where the extension is.
//

#if os(macOS)
import SwiftUI
import URnetworkSdk

enum BrowsersWords {
    /// Since when, and its last use.
    static func supporting(_ browser: BrowsersScreen.Browser) -> String {
        [
            KitRules.facts([
                browser.pairedAt.map { sidecarText("browsers_connected", burnerMoment($0)) },
                browser.usedAt.map { sidecarText("browsers_used", burnerMoment($0)) } ?? sidecarText("browsers_not_used"),
            ]),
            task(browser.task),
        ].compactMap { $0 }.joined(separator: "\n")
    }

    /// What became of the last act, nil for nothing to say: the person closed
    /// the system's prompt themselves, or it is done.
    static func task(_ task: BurnerTask) -> String? {
        guard task.state != SdkSidecarMailTaskRefused || SdkSidecarUnlockKindOf(task.errorId) == SdkSidecarUnlockKindNone
        else { return UnlockWords.refusal(task.errorId) }
        return task.words(unknown: sidecarText("burner_unavailable"), refused: burnerRefusal)
    }
}

/// In Burner settings: how a login gets into a web page and into any other
/// program on this Mac.
struct MacLoginsSection: View {
    let open: SidecarOpen<BurnerRoute>

    @ObservedObject private var browsers = MacBrowsers.shared
    @ObservedObject private var quickLogin = QuickLogin.shared

    private var hasBrowsers: Bool { browsers.screen?.blockedId == SdkSidecarBrowsersBlockedNone }

    var body: some View {
        if hasBrowsers || quickLogin.isAvailable {
            KitSection {
                KitGroup {
                    if hasBrowsers {
                        KitRow(
                            title: sidecarText("browsers_title"), supporting: sidecarText("browsers_line"), end: .go(),
                            action: { open(.browsers) }
                        )
                    }
                    if quickLogin.isAvailable {
                        KitRow(
                            title: sidecarText("quick_login_title"), supporting: sidecarText("quick_login_line"),
                            end: .go(), action: { quickLogin.open() }
                        )
                        QuickLoginShortcutRow()
                    }
                }
            }
        }
    }
}

struct BrowsersView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var browsers = MacBrowsers.shared

    @State private var confirmation: KitConfirmation?

    private var screen: BrowsersScreen? { browsers.screen }
    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("browsers_title")) {
            KitPageNote(sidecarText("browsers_explain"))
            KitSection {
                KitRead(
                    shown: shown,
                    words: burnerReadWords(shown, empty: sidecarText("browsers_none")),
                    isInCard: true,
                    onRetry: { browsers.controller?.retry() }
                ) {
                    if let screen {
                        KitRows(rows: screen.browsers) { row($0) }
                    }
                }
            }
            MacBrowserFolders()
            if let stores = screen?.stores, !stores.isEmpty {
                KitSection(title: sidecarText("browsers_extension")) {
                    KitRows(rows: stores) { store in
                        KitRow(title: store.name, end: .go(), action: {
                            if let url = URL(string: store.url) {
                                openURL(url)
                            }
                        })
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
    }

    private func row(_ browser: BrowsersScreen.Browser) -> some View {
        KitRow(
            title: sidecarName(browser.name),
            supporting: BrowsersWords.supporting(browser),
            end: browser.task.isRunning
                ? .busy
                : .act(KitAction(
                    label: String(localized: "Disconnect"), isDanger: true, isEnabled: browser.canAct
                ) { ask(browser) }),
            isWhole: true
        )
    }

    private func ask(_ browser: BrowsersScreen.Browser) {
        confirmation = KitConfirmation(
            title: sidecarText("browsers_disconnect_title", sidecarName(browser.name)),
            message: sidecarText("browsers_disconnect_body"),
            action: KitAction(label: String(localized: "Disconnect"), isDanger: true) {
                browsers.controller?.remove(browser.id)
            }
        )
    }
}
#endif
