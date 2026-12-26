//
//  StorageMoveTeam.swift
//  URnetwork
//
//  What a move to our servers asks of the person (decisions 1292, 1322, 1341
//  and 1357): the offer, before a Team is paid for or on Pro, with all that it
//  means, the yes of the person's second device, and going on without the
//  device that did the moving. Each asks the device's own lock first.
//

import SwiftUI
import URnetworkSdk

/// Asks the device's own lock who is there before a yes that can't be taken
/// back, one question at a time. A prompt that was closed changes nothing.
@MainActor
final class StorageMoveLock: ObservableObject {
    @Published private(set) var isAsking = false

    private let confirm: @MainActor (_ reason: String, _ host: SidecarHost) async -> Bool

    init(
        confirm: @escaping @MainActor (_ reason: String, _ host: SidecarHost) async -> Bool = {
            await DeviceLock.confirm(reason: $0, on: $1)
        }
    ) {
        self.confirm = confirm
    }

    func ask(_ reason: String, on host: SidecarHost, then act: @escaping @MainActor () -> Void) {
        guard !isAsking else { return }
        isAsking = true
        Task {
            let isThere = await confirm(reason, host)
            isAsking = false
            if isThere {
                act()
            }
        }
    }
}

/// The storage is on the person's own devices, and a plan keeps it with us.
/// Nothing has moved yet, it can't be moved back, and the yes gives each device
/// that stands here full access, so the press waits until all of it was on the
/// screen.
struct StorageMoveOffer: View {
    @EnvironmentObject private var host: SidecarHost

    let move: StorageMoveScreen.Move
    let screen: StorageMoveScreen
    let controller: StorageMoveController?
    @ObservedObject var lock: StorageMoveLock
    /// Not now: back to where the person came from
    let onLeave: () -> Void
    let onSupport: () -> Void

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil && !lock.isAsking }

    var body: some View {
        let blocked = StorageMoveWords.blocked(move)
        let lines = StorageMoveWords.offer(move)
        KitScreen(title: sidecarText("storage_move_title")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            StorageMoveHeading(text: StorageMoveWords.offerTitle(move))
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
        KitAction(label: StorageMoveWords.offerAction(move), isEnabled: move.canStart && isIdle, needsAll: true) {
            lock.ask(StorageMoveWords.offerTitle(move), on: host) { controller?.start(move, to: "") }
        }
    }
}

/// A question's title over its text and not in the bar, which would cut it on a
/// phone.
private struct StorageMoveHeading: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String

    var body: some View {
        KitSection {
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The person's second device has a storage of its own, which joins the one that
/// is with us once they say yes here. Until then nothing of it goes anywhere, and
/// Not now leaves the question for later. The press waits until all of it was on
/// the screen, since some of it is lost with the yes.
struct StorageMoveAsk: View {
    @EnvironmentObject private var host: SidecarHost

    let move: StorageMoveScreen.Move
    let screen: StorageMoveScreen
    let controller: StorageMoveController?
    @ObservedObject var lock: StorageMoveLock
    let onLeave: () -> Void

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil && !lock.isAsking }

    var body: some View {
        let asked = StorageMoveWords.ask(move)
        KitScreen(title: sidecarText("storage_move_title")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            StorageMoveHeading(text: asked.title)
            if let joins = asked.joins {
                KitSection { KitPlainText(text: joins) }
            }
            ForEach(asked.costs, id: \.self) { cost in
                KitSection { KitMessage(text: cost, isInCard: true) }
            }
            KitSection { KitPlainText(text: asked.stays) }
            KitRequestEnd()
        }
        .kitFoot(isShown: true, request: AnyHashable(asked)) {
            if move.canStart || !screen.actId.isEmpty {
                KitButtonPair(secondary: notNow, primary: agree, isBusy: screen.actId == SdkSidecarStorageMoveActStart)
            } else {
                KitButton(action: notNow, isFullWidth: true)
            }
        }
    }

    private var notNow: KitAction { KitAction(label: String(localized: "Not now"), run: onLeave) }

    /// Of what was shown: once another name stands there, it is asked again.
    var agree: KitAction {
        KitAction(
            label: sidecarText("storage_move_ask_action"), isEnabled: move.canStart && isIdle, needsAll: true
        ) {
            lock.ask(StorageMoveWords.ask(move).title, on: host) { controller?.start(move, to: "") }
        }
    }
}

/// What can't be kept without the device that brought it, and why.
struct StorageMoveLeftRows: View {
    let move: StorageMoveScreen.Move

    var body: some View {
        KitGroup {
            ForEach(move.left) { left in
                KitRow(
                    title: StorageMoveWords.name(left), supporting: StorageMoveWords.reason(left, in: move), isWhole: true
                )
            }
        }
    }
}

/// The devices to turn on before going on without the one that is lost.
struct StorageMoveTurnOnRows: View {
    let move: StorageMoveScreen.Move

    var body: some View {
        KitSection { KitPlainText(text: sidecarText("storage_move_turn_on_first")) }
        KitSection {
            KitGroup {
                ForEach(move.turnOn) { device in
                    KitRow(
                        title: StorageMoveWords.name(device), supporting: StorageMoveWords.facts(device), isWhole: true
                    )
                }
            }
        }
    }
}

/// Going on without the device: what was only there is gone. Where it brought
/// something that can't be kept, that is named and asked once more. Waiting
/// comes first, and the other waits until all of it was on the screen.
struct StorageMoveLostSheet: View {
    let move: StorageMoveScreen.Move
    let isBusy: Bool
    let isEnabled: Bool
    let onWait: () -> Void
    let onGoOn: () -> Void

    var body: some View {
        let lost = StorageMoveWords.lost(move)
        KitSheet(heading: lost.title, request: AnyHashable(lost)) {
            KitSection { KitPlainText(text: lost.body) }
            if !lost.left.isEmpty {
                KitSection { StorageMoveLeftRows(move: move) }
            }
            if let gone = lost.gone {
                KitSection { KitNote(text: gone, tone: .danger) }
            }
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
