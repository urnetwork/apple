//
//  PasskeyUseView.swift
//  URnetwork
//
//  How a passkey of Burner's is used on this Mac: its site is opened in the web
//  browser, which asks Burner. Opened from a login that has one (B6).
//

#if os(macOS)
import SwiftUI
import URnetworkSdk

struct PasskeyUseScreen: SidecarScreenValue {
    let version: Int64
    let shown: KitShown
    let site: String
    let username: String
    /// "" for none to open
    let url: String
    /// a browser here can use it
    let isReady: Bool
    /// the page Web browsers can help
    let canConnect: Bool
}

final class PasskeyUseController: SidecarScreenController {
    private let passkey: SdkSidecarPasskeyUseViewController

    init?(_ source: SidecarSource, loginId: String) {
        guard let passkey = source.sidecar.openPasskeyUseViewController(source.api, entryId: loginId) else { return nil }
        self.passkey = passkey
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = passkey.add(PasskeyUseChanges(changed))
        return { sub?.close() }
    }

    func start() { passkey.start() }
    func stop() { passkey.stop() }
    func close() { passkey.close() }

    func read(after held: PasskeyUseScreen?) -> PasskeyUseScreen? {
        passkey.getSnapshotSince(held?.version ?? 0).map {
            PasskeyUseScreen(
                version: $0.version, shown: KitShown($0.read), site: $0.site, username: $0.username, url: $0.url,
                isReady: $0.ready, canConnect: $0.canConnect
            )
        }
    }

    func retry() { passkey.refresh() }
}

/// How the sdk calls back, on a thread of its own.
private final class PasskeyUseChanges: NSObject, SdkSidecarPasskeyUseListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func passkeyUseChanged() { changed() }
}

struct PasskeyUseView: View {
    let loginId: String
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: { PasskeyUseController($0, loginId: loginId) }) { screen, controller in
            PasskeyUsePage(screen: screen, onRetry: { controller?.retry() }, onBrowsers: { open(.browsers) })
        }
    }
}

private struct PasskeyUsePage: View {
    @Environment(\.openURL) private var openURL

    let screen: PasskeyUseScreen?
    let onRetry: () -> Void
    let onBrowsers: () -> Void

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("passkey_use_title")) {
            KitSection {
                KitRead(
                    shown: shown,
                    words: burnerReadWords(shown, empty: sidecarText("burner_category_login_unavailable")),
                    isInCard: true,
                    onRetry: onRetry
                ) {
                    if let screen {
                        KitGroup {
                            KitRow(
                                title: burnerAddress(screen.site),
                                supporting: screen.username.isEmpty ? nil : burnerAddress(screen.username),
                                isWhole: true
                            )
                        }
                    }
                }
            }
            if let screen, shown.body == .content {
                KitSection {
                    KitPlainText(text: sidecarText("passkey_use_body", burnerAddress(screen.site)))
                }
                if !screen.isReady, screen.canConnect {
                    KitSection(note: sidecarText("passkey_use_connect")) {
                        KitGroup {
                            KitRow(title: sidecarText("browsers_title"), end: .go(), action: onBrowsers)
                        }
                    }
                }
            }
        }
        .burnerFoot(isShown: shown.body == .content && !(screen?.url ?? "").isEmpty) {
            if let screen {
                KitButton(
                    action: KitAction(label: sidecarText("passkey_use_open", burnerAddress(screen.site))) {
                        if let url = URL(string: screen.url) {
                            openURL(url)
                        }
                    },
                    weight: .primary,
                    isFullWidth: true
                )
            }
        }
    }
}
#endif
