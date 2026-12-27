//
//  SupportAutomatic.swift
//  URnetwork
//
//  The switch for automatic failure reports, under what the person's agents
//  may do in Support (DESIGN-COMPUTE 28.6). What a report holds stands beside
//  it before it is turned on. The sdk reads and sets the grant, which is off
//  until then and ends by itself.
//

import SwiftUI
import URnetworkSdk

struct SupportAutomaticScreen: SidecarScreenValue {
    var version: Int64 = 0
    /// false until the grant is read, and on a device that keeps none
    var isShown = false
    var isOn = false
    var untilMillis: Int64 = 0
    var dayCount = 0
    /// the network's policy lets no report go
    var isNetworkOff = false
    var canSet = false
    var hasFailed = false
}

final class SupportAutomaticController: SidecarScreenController {
    private let reports: SdkSidecarSupportAutomaticViewController

    init?(_ source: SidecarSource) {
        guard let reports = source.sidecar.openSupportAutomaticViewController(source.api) else { return nil }
        self.reports = reports
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = reports.add(SupportAutomaticChanges(changed))
        return { sub?.close() }
    }

    func start() { reports.start() }
    func stop() { reports.stop() }
    func close() { reports.close() }

    func read(after held: SupportAutomaticScreen?) -> SupportAutomaticScreen? {
        guard let now = reports.getSnapshot(), now.version != held?.version else { return nil }
        return SupportAutomaticScreen(
            version: now.version, isShown: now.shown, isOn: now.on, untilMillis: now.untilMillis,
            dayCount: now.dayCount, isNetworkOff: now.networkOff, canSet: now.canSet, hasFailed: now.failed
        )
    }

    /// Returns at once.
    func setOn(_ isOn: Bool) { reports.set(isOn) }
}

/// The controller's listener, on an sdk thread.
private final class SupportAutomaticChanges: NSObject, SdkSidecarSupportAutomaticListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func supportAutomaticChanged() { changed() }
}

enum SupportAutomaticWords {
    /// Under the switch: when it ends, or whose policy keeps it off.
    static func line(_ screen: SupportAutomaticScreen) -> String? {
        if screen.isOn {
            return sidecarDate(millis: screen.untilMillis).map {
                sidecarText("support_automatic_until", $0.formatted(date: .abbreviated, time: .omitted))
            }
        }
        return screen.isNetworkOff ? sidecarText("support_agents_policy") : nil
    }
}

struct SupportAutomaticSection: View {
    var body: some View {
        SidecarScreen(isPart: true, open: SupportAutomaticController.init) { screen, controller in
            if let screen, screen.isShown {
                KitOutcome(screen.hasFailed ? sidecarText("support_not_saved") : nil)
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("support_automatic"),
                            supporting: SupportAutomaticWords.line(screen),
                            end: .toggle(isOn: screen.isOn) { controller?.setOn($0) },
                            isEnabled: screen.canSet && controller != nil,
                            isWhole: true
                        )
                    }
                    KitNote(text: sidecarText("support_automatic_detail", screen.dayCount))
                        .padding(.top, KitSpace.s)
                }
            }
        }
    }
}
