//
//  FillSettingsView.swift
//  URnetwork
//
//  "Fill in other apps" (DESIGN-UI B8): the row on Burner's home, and its page
//  with the way to the system's switch. The person turns Burner on in the
//  system's settings, and only there; what fills then comes by itself.
//

import SwiftUI
import URnetworkSdk

enum FillSettingsWords {
    /// The row's end.
    static func state(_ screen: FillSettingsScreen) -> String {
        switch screen.stateId {
        case SdkSidecarFillOn, SdkSidecarFillPreparing, SdkSidecarFillNotReady: return String(localized: "On")
        default: return String(localized: "Off")
        }
    }

    /// Under the row, only where it is on and doesn't fill.
    static func line(_ screen: FillSettingsScreen) -> String? {
        screen.stateId == SdkSidecarFillNotReady ? problem(screen.problemId) : nil
    }

    /// Where the switch is, by the names that this system's settings have.
    static var place: String {
        if #available(iOS 18.0, macOS 15.0, *) {
            return sidecarText("fill_settings_place")
        }
        return sidecarText("fill_settings_place_passwords")
    }

    /// Why the logins aren't here, or may be older than Burner's.
    static func problem(_ problemId: String) -> String {
        switch problemId {
        case SdkSidecarFillProblemReceiverAway: return sidecarText("fill_problem_receiver_away")
        case SdkSidecarFillProblemNotPaired: return sidecarText("fill_problem_not_paired")
        case SdkSidecarFillProblemNoBurner: return sidecarText("fill_problem_no_burner")
        case SdkSidecarFillProblemNotAllowed: return sidecarText("burner_logins_not_consented")
        default: return sidecarText("fill_problem_failed")
        }
    }

    /// What fills now.
    static func ready(_ screen: FillSettingsScreen) -> String {
        var lines: [String] = []
        if screen.checkedAt != nil {
            lines.append(sidecarText("fill_login_count", screen.loginCount))
        } else {
            // the last run of the app wrote them, and this one hasn't looked
            lines.append(sidecarText("fill_ready"))
        }
        if let checkedAt = screen.checkedAt {
            lines.append(sidecarText("fill_checked", checkedAt.formatted(date: .omitted, time: .shortened)))
        }
        return lines.joined(separator: "\n")
    }
}

/// On Burner's home. Nothing stands here where this device can't fill.
struct FillRow: View {
    @EnvironmentObject private var host: SidecarHost

    let isSelected: Bool
    let open: () -> Void

    var body: some View {
        let fill = host.openFillSettings()
        SidecarScreen(isPart: true, open: { _ in fill?() }) { (screen: FillSettingsScreen?, _: FillSettingsController?) in
            // always there: a part without a view never appears, and its
            // controller would not start
            VStack(alignment: .leading, spacing: 0) {
                if let screen, screen.isThere {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("fill_in_other_apps"),
                                supporting: FillSettingsWords.line(screen),
                                end: .go(FillSettingsWords.state(screen)),
                                isSelected: isSelected,
                                action: open
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FillSettingsView: View {
    @EnvironmentObject private var host: SidecarHost

    let onPair: () -> Void

    var body: some View {
        let fill = host.openFillSettings()
        SidecarScreen(open: { _ in fill?() }) { (screen: FillSettingsScreen?, controller: FillSettingsController?) in
            FillSettingsPage(screen: screen, controller: controller, onPair: onPair)
        }
    }
}

private struct FillSettingsPage: View {
    @Environment(\.scenePhase) private var scenePhase

    let screen: FillSettingsScreen?
    let controller: FillSettingsController?
    let onPair: () -> Void

    var body: some View {
        KitScreen(title: sidecarText("fill_in_other_apps")) {
            KitPageNote(sidecarText("fill_settings_about"))
            if let screen, !screen.stateId.isEmpty {
                KitSection { state(screen) }
                if 0 < screen.waitingCount {
                    KitSection {
                        KitMessage(text: sidecarText("fill_waiting", screen.waitingCount), isInCard: true)
                    }
                }
                if screen.isCut {
                    KitNote(text: sidecarText("fill_more_logins", screen.loginCount))
                }
            } else {
                KitSection { KitSkeleton(count: 2) }
            }
        }
        // back from the system's settings
        .kitOnChange(of: scenePhase) { phase in
            if phase == .active {
                controller?.refresh()
            }
        }
    }

    @ViewBuilder
    private func state(_ screen: FillSettingsScreen) -> some View {
        switch screen.stateId {
        case SdkSidecarFillUnavailable:
            KitMessage(text: sidecarText("fill_unavailable"), isInCard: true)
        case SdkSidecarFillNoPasscode:
            KitMessage(text: sidecarText("fill_no_passcode"), isInCard: true)
        case SdkSidecarFillPreparing:
            KitMessage(text: sidecarText("fill_preparing"), isInCard: true)
        case SdkSidecarFillNotReady:
            KitMessage(text: FillSettingsWords.problem(screen.problemId), action: help(screen.problemId), isInCard: true)
        case SdkSidecarFillOn:
            KitMessage(text: FillSettingsWords.ready(screen), isInCard: true)
            if !screen.problemId.isEmpty {
                KitMessage(
                    text: FillSettingsWords.problem(screen.problemId), action: help(screen.problemId), isInCard: true
                )
                .padding(.top, KitSpace.s)
            }
        default:
            KitMessage(text: FillSettingsWords.place)
            KitButton(
                action: KitAction(label: sidecarText("turn_on"), isEnabled: screen.canTurnOn) { controller?.turnOn() },
                weight: .primary, isFullWidth: true
            )
        }
    }

    private func help(_ problemId: String) -> KitAction? {
        switch problemId {
        case SdkSidecarFillProblemNotPaired:
            return KitAction(label: sidecarText("burner_provider_pair"), run: onPair)
        case SdkSidecarFillProblemNoBurner, SdkSidecarFillProblemNotAllowed:
            // what helps is on Burner's home, a step back
            return nil
        default:
            return KitAction(label: String(localized: "Retry")) { controller?.refresh() }
        }
    }
}
