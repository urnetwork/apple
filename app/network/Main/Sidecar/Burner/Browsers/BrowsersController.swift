//
//  BrowsersController.swift
//  URnetwork
//
//  The web browsers that may ask Burner for a login, and the one that asks to
//  (the sdk's sidecar_browsers_view_controller.go). Nothing of them is logged:
//  not a browser's id, nor the number it shows.
//

#if os(macOS)
import Foundation
import URnetworkSdk

struct BrowsersScreen: SidecarScreenValue {
    struct Browser: Identifiable, Equatable, CustomStringConvertible, CustomReflectable {
        let id: String
        /// as the system calls its program
        let name: String
        var pairedAt: Date?
        /// nil for one that was never used
        var usedAt: Date?
        /// of one that asks: the number that the browser shows too
        var code = ""
        var canAct = false
        /// an SdkSidecarBrowserAct*, and what became of it
        var actId = SdkSidecarBrowserActNone
        var task = BurnerTask()

        var description: String { "Browser" }
        var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    /// where the extension is
    struct Store: Identifiable, Equatable {
        let name: String
        let url: String
        var id: String { url }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarBrowsersBlocked*
    var blockedId = SdkSidecarBrowsersBlockedNone
    var browsers: [Browser] = []
    var waiting: [Browser] = []
    var stores: [Store] = []

    /// The one that the person is asked about.
    var asking: Browser? { waiting.first }
}

final class BrowsersController: SidecarScreenController {
    private let browsers: SdkSidecarBrowsersViewController

    init?(_ source: SidecarSource) {
        guard let browsers = source.sidecar.openBrowsersViewController(source.api) else { return nil }
        self.browsers = browsers
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = browsers.add(BrowsersChanged(changed))
        return { sub?.close() }
    }

    func start() { browsers.start() }
    func stop() { browsers.stop() }
    func close() { browsers.close() }

    func read(after held: BrowsersScreen?) -> BrowsersScreen? {
        browsers.getSnapshotSince(held?.version ?? 0).map(BrowsersScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func retry() { browsers.refresh() }
    /// This Mac's unlock comes by itself after it.
    func allow(_ id: String) { browsers.allow(id) }
    func refuse(_ id: String) { browsers.refuse(id) }
    func remove(_ id: String) { browsers.remove(id) }
}

extension BrowsersScreen {
    init(_ snapshot: SdkSidecarBrowsersSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        blockedId = snapshot.blocked
        browsers = Self.browsers(snapshot.browsers)
        waiting = Self.browsers(snapshot.waiting)
        stores = sidecarValues(snapshot.stores?.len(), { snapshot.stores?.get($0) }) { Store(name: $0.name, url: $0.url) }
    }

    private static func browsers(_ list: SdkSidecarBrowserList?) -> [Browser] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            Browser(
                id: $0.id_,
                name: $0.name,
                pairedAt: sidecarDate(millis: $0.pairedMillis),
                usedAt: sidecarDate(millis: $0.usedMillis),
                code: $0.code,
                canAct: $0.canAct,
                actId: $0.act,
                task: BurnerTask($0.task)
            )
        }
    }
}

/// How the sdk calls back, on a thread of its own.
private final class BrowsersChanged: NSObject, SdkSidecarBrowsersListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func browsersChanged() { changed() }
}
#endif
