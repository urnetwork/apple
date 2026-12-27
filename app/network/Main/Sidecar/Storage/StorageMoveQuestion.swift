//
//  StorageMoveQuestion.swift
//  URnetwork
//
//  What a move asks once more before a button acts, the device's own lock that
//  comes before a yes, and the lists of going on without the device that did
//  the moving (decisions 1292, 1322, 1341 and 1357).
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

/// A button's question: its title, what the yes means, and what can't be kept
/// where the move goes on without a device. Leaving it as it is comes first, and
/// the other waits until all of it was on the screen.
struct StorageMoveQuestion: View {
    let button: StorageButton
    let move: StorageMoveScreen.Move
    let isBusy: Bool
    let isEnabled: Bool
    let onStay: () -> Void
    let onAct: () -> Void

    /// What the yes agrees to, all of it.
    private struct Asked: Hashable {
        let lines: [StorageLine]
        let left: [StorageMoveScreen.Move.Left]
    }

    private var left: [StorageMoveScreen.Move.Left] {
        button.actionId == SdkSidecarStorageActionGoOnWithout ? move.left : []
    }

    var body: some View {
        KitSheet(
            heading: button.question.first.flatMap { StorageLineWords.text($0, to: move.to) } ?? act.label,
            request: AnyHashable(Asked(lines: button.question, left: left))
        ) {
            StorageLinesView(lines: Array(button.question.dropFirst()), to: move.to)
            if !left.isEmpty {
                KitSection { StorageMoveLeftRows(move: move) }
            }
        } foot: {
            KitButtonPair(secondary: stay, primary: act, isBusy: isBusy)
        }
    }

    var stay: KitAction {
        KitAction(label: StorageLineWords.button(button.stayWordId) ?? String(localized: "Cancel"), run: onStay)
    }

    var act: KitAction {
        KitAction(
            label: StorageLineWords.button(button.wordId) ?? "", isDanger: button.isDanger, isEnabled: isEnabled,
            needsAll: true, run: onAct
        )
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
