//
//  StorageMoveTeam.swift
//  URnetwork
//
//  What a move to our servers asks of the person (decisions 1292, 1322 and
//  1341): the offer, before a Team is paid for or on Pro, with all that it
//  means, and going on without the device that did the moving.
//

import SwiftUI
import URnetworkSdk

/// The storage is on the person's own devices, and a plan keeps it with us.
/// Nothing has moved yet, it can't be moved back, and the yes gives each device
/// that stands here full access, so the press waits until all of it was on the
/// screen.
struct StorageMoveOffer: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let move: StorageMoveScreen.Move
    let screen: StorageMoveScreen
    let controller: StorageMoveController?
    /// Not now: back to where the person came from
    let onLeave: () -> Void
    let onSupport: () -> Void

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    var body: some View {
        let blocked = StorageMoveWords.blocked(move)
        let lines = StorageMoveWords.offer(move)
        KitScreen(title: sidecarText("storage_move_title")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            // over the text and not in the bar, which would cut it on a phone
            KitSection {
                Text(verbatim: StorageMoveWords.offerTitle(move))
                    .font(themeManager.currentTheme.kitHeadingFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let blocked {
                if let there = StorageMoveWords.offerThere(move) {
                    KitSection { KitPlainText(text: there) }
                }
                KitSection {
                    KitMessage(
                        text: blocked,
                        action: KitAction(label: String(localized: "Retry"), isEnabled: isIdle) { controller?.refresh() },
                        isInCard: true
                    )
                }
                if !move.supportId.isEmpty {
                    KitSection {
                        KitButton(
                            action: KitAction(label: sidecarText("storage_move_support"), run: onSupport), weight: .text
                        )
                    }
                }
            } else {
                KitSection {
                    KitGroup {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            KitRow(title: line.text, supporting: line.note, isWhole: true)
                        }
                    }
                }
                KitSection { KitPlainText(text: StorageMoveWords.offerEnd(move)) }
                KitRequestEnd()
            }
        }
        .kitFoot(isShown: true, request: blocked == nil ? AnyHashable(lines) : nil) {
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
            label: StorageMoveWords.offerAction(move), isEnabled: move.canStart && isIdle, needsAll: true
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
