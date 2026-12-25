//
//  StorageMoveTeam.swift
//  URnetwork
//
//  What a move to our servers asks of the person (decisions 1292 and 1322):
//  the offer before a Team is paid for, with all that it means, and going on
//  without the device that did the moving.
//

import SwiftUI
import URnetworkSdk

/// A Team's storage lies with us, and this person's is on a device of their
/// own. Nothing has moved yet, and the storage can't be moved back, so the
/// press waits until all of it was on the screen.
struct StorageMoveOffer: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let move: StorageMoveScreen.Move
    let screen: StorageMoveScreen
    let controller: StorageMoveController?
    /// Not now: back to where the person came from
    let onLeave: () -> Void

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    var body: some View {
        let blocked = StorageMoveWords.blocked(move)
        let lines = StorageMoveWords.offer(move)
        KitScreen(title: sidecarText("storage_move_title")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            // over the text and not in the bar, which would cut it on a phone
            KitSection {
                Text(verbatim: sidecarText("storage_move_offer_title"))
                    .font(themeManager.currentTheme.kitHeadingFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            KitSection { KitPlainText(text: StorageMoveWords.whereItIs(move)) }
            if let blocked {
                KitSection {
                    KitMessage(
                        text: blocked,
                        action: KitAction(label: String(localized: "Retry"), isEnabled: isIdle) { controller?.refresh() },
                        isInCard: true
                    )
                }
            } else {
                KitSection {
                    KitGroup {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            KitRow(title: line, isWhole: true)
                        }
                    }
                }
                KitSection { KitPlainText(text: sidecarText("storage_move_offer_no_charge")) }
                KitRequestEnd()
            }
        }
        .kitFoot(isShown: true, request: blocked == nil ? AnyHashable([StorageMoveWords.whereItIs(move)] + lines) : nil) {
            if blocked == nil, move.canStart || !screen.actId.isEmpty {
                KitButtonPair(secondary: notNow, primary: agree, isBusy: screen.actId == SdkSidecarStorageMoveActStart)
            } else {
                KitButton(action: notNow, isFullWidth: true)
            }
        }
    }

    private var notNow: KitAction { KitAction(label: String(localized: "Not now"), run: onLeave) }

    /// Of what was shown: with another plan by then nothing moves.
    var agree: KitAction {
        KitAction(
            label: sidecarText("storage_move_offer_action"), isEnabled: move.canStart && isIdle, needsAll: true
        ) { controller?.start(move, to: "") }
    }
}

/// Going on without the device: what was only there is gone. Waiting comes
/// first, and the other waits until all of it was on the screen.
struct StorageMoveLostSheet: View {
    let move: StorageMoveScreen.Move
    let isBusy: Bool
    let isEnabled: Bool
    let onWait: () -> Void
    let onGoOn: () -> Void

    var body: some View {
        let lost = StorageMoveWords.lost(move)
        KitSheet(heading: lost.title, request: AnyHashable([lost.body, lost.gone, lost.changes ?? ""])) {
            KitSection { KitPlainText(text: lost.body) }
            KitSection { KitNote(text: lost.gone, tone: .danger) }
            if let changes = lost.changes {
                KitSection { KitPlainText(text: changes) }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: sidecarText("storage_move_lost_wait"), run: onWait),
                primary: goOn,
                isBusy: isBusy
            )
        }
    }

    var goOn: KitAction {
        KitAction(
            label: sidecarText("storage_move_lost_go_on"), isDanger: true, isEnabled: isEnabled, needsAll: true,
            run: onGoOn
        )
    }
}
