//
//  DirectLinks.swift
//  URnetwork
//
//  "Direct connections" at the foot of the Bridge (DESIGN-UI BR1): whether the
//  network's devices reach each other straight where they can, one switch for
//  the whole network, over the sdk's SidecarDirectLinksViewController. There
//  is no row until the sdk knows how the switch stands.
//

import SwiftUI
import URnetworkSdk

struct DirectLinksScreen: SidecarScreenValue {
    var version: Int64 = 0
    var shown = KitShown.loading
    var isOn = false
    var canChange = false
    var isSaving = false
    /// this person or this device can't change it
    var isFixed = false
    /// an SdkSidecarDirectLinksError*, "" for none
    var errorId = ""
}

final class DirectLinksController: SidecarScreenController {
    private let links: SdkSidecarDirectLinksViewController

    init?(_ source: SidecarSource) {
        guard let links = source.sidecar.openDirectLinksViewController(source.api) else { return nil }
        self.links = links
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = links.add(DirectLinksChanges(changed))
        return { sub?.close() }
    }

    func start() { links.start() }
    func stop() { links.stop() }
    func close() { links.close() }

    func read(after held: DirectLinksScreen?) -> DirectLinksScreen? {
        links.getSnapshotSince(held?.version ?? 0).map {
            DirectLinksScreen(
                version: $0.version, shown: KitShown($0.read), isOn: $0.on, canChange: $0.canChange,
                isSaving: $0.saving, isFixed: $0.isFixed, errorId: $0.errorId
            )
        }
    }

    /// Returns at once.
    func setOn(_ isOn: Bool) { links.setOn(isOn) }
}

/// The controller's listener, on an sdk thread.
private final class DirectLinksChanges: NSObject, SdkSidecarDirectLinksViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func directLinksViewChanged() { changed() }
}

enum DirectLinksWords {
    static func line(isOn: Bool) -> String { sidecarText(isOn ? "direct_links_on" : "direct_links_off") }

    /// What stands below the row: what came of the last tap, else who can
    /// change it where this person can't.
    static func note(_ screen: DirectLinksScreen) -> (text: String, tone: KitTone?)? {
        switch screen.errorId {
        case "":
            return screen.isFixed ? (sidecarText("direct_links_admin"), nil) : nil
        case SdkSidecarDirectLinksErrorOffline:
            return (sidecarText("direct_links_error_offline"), .danger)
        case SdkSidecarDirectLinksErrorRole:
            return (sidecarText("direct_links_admin"), .danger)
        default:
            return (sidecarText("direct_links_error_failed"), .danger)
        }
    }
}

struct DirectLinksRow: View {
    var body: some View {
        SidecarScreen(isPart: true, open: DirectLinksController.init) { screen, controller in
            if let screen, screen.shown.body == .content {
                let note = DirectLinksWords.note(screen)
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("direct_links_title"),
                            supporting: DirectLinksWords.line(isOn: screen.isOn),
                            end: .toggle(isOn: screen.isOn) { controller?.setOn($0) },
                            isEnabled: screen.canChange && !screen.isSaving && controller != nil,
                            isWhole: true
                        )
                    }
                    if let note {
                        KitNote(text: note.text, tone: note.tone)
                            .padding(.top, KitSpace.s)
                            .onAppear {
                                if note.tone != nil {
                                    KitAnnouncement.say(note.text)
                                }
                            }
                    }
                }
            } else {
                // a part draws at all times, or it never starts
                Color.clear
                    .frame(height: 0)
                    .accessibilityHidden(true)
            }
        }
    }
}
