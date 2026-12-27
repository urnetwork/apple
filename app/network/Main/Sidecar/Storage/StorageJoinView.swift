//
//  StorageJoinView.swift
//  URnetwork
//
//  Account > Storage > Bring this device's files in (DESIGN-UI ST7): this device
//  has a storage of its own beside its network's. One page and one yes: the
//  number that both devices show, what comes along, and what stays.
//

import SwiftUI
import URnetworkSdk

struct StorageJoinView: View {
    /// leaves the page once there is nothing to bring
    let onLeave: () -> Void

    var body: some View {
        SidecarScreen(open: StorageJoinController.init) { screen, controller in
            StorageJoinPage(screen: screen ?? StorageJoinScreen(), controller: controller, onLeave: onLeave)
        }
    }
}

private struct StorageJoinPage: View {
    let screen: StorageJoinScreen
    let controller: StorageJoinController?
    let onLeave: () -> Void

    /// the answer on its way is a no
    @State private var isNo = false

    private var isIdle: Bool { controller != nil && screen.actId.isEmpty }
    private var isAnswering: Bool { screen.actId == SdkSidecarStorageJoinActAnswer }

    var body: some View {
        let unread = sidecarText("storage_unread")
        KitScreen(title: sidecarText("storage_join_title"), primary: primary, isBusy: isPrimaryBusy) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            KitRead(
                shown: screen.shown,
                words: .page(empty: unread, failed: unread),
                onRetry: { controller?.refresh() }
            ) {
                stands
                parts
                readers
                ForEach(Array(StorageJoinWords.names(screen).enumerated()), id: \.offset) { _, line in
                    KitPageNote(line)
                }
                StorageBroughtStays(
                    stays: screen.stays,
                    busyKey: screen.actId == SdkSidecarStorageJoinActBring ? screen.actKey : "",
                    onBring: isIdle ? { controller?.bring($0) } : nil
                )
            }
        }
        .kitFoot(isShown: screen.canAnswer || isAnswering) { answers }
        .keepsAwake(
            .move, screen.stateId == SdkSidecarStorageJoinBringing && screen.progress.waitsId.isEmpty
        )
        .kitOnChange(of: screen.stateId) { _ in
            if let last = StorageJoinWords.lines(screen).last { KitAnnouncement.say(last) }
        }
        .onAppear { leaveOnceOver(screen.isOver) }
        .kitOnChange(of: screen.isOver) { leaveOnceOver($0) }
    }

    /// Where the join stands.
    @ViewBuilder
    private var stands: some View {
        ForEach(StorageJoinWords.lines(screen), id: \.self) { KitPageNote($0) }
        if screen.stateId == SdkSidecarStorageJoinLooking {
            KitSection {
                KitProgressLines(dot: .working, words: sidecarText("storage_join_looking"))
            }
        }
        if screen.stateId == SdkSidecarStorageJoinBringing {
            KitSection {
                StorageBroughtBar(
                    progress: screen.progress, holderName: screen.holderName,
                    activity: sidecarText("storage_join_bringing")
                )
            }
        }
        if !screen.numberText.isEmpty {
            KitSection {
                KitCode(text: screen.numberText)
            }
        }
    }

    @ViewBuilder
    private var parts: some View {
        if !screen.parts.isEmpty {
            KitSection(title: sidecarText("storage_join_comes")) {
                KitGroup {
                    ForEach(screen.parts) { part in
                        if let title = StorageBroughtWords.part(part) {
                            KitRow(
                                title: title,
                                end: part.byteCount == 0 ? .none : .value(sidecarSize(part.byteCount)),
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
        if screen.canAnswer || isAnswering {
            KitPageNote(sidecarText("storage_join_both_stay"))
        }
    }

    @ViewBuilder
    private var readers: some View {
        ForEach(screen.readers) { reader in
            let isBusy = screen.actId == SdkSidecarStorageJoinActReaders && screen.actKey == reader.id
            KitSection {
                KitAttentionCard(title: StorageJoinWords.reader(reader), request: AnyHashable(reader.id)) {
                    EmptyView()
                } acts: {
                    KitButtonPair(
                        secondary: KitAction(label: sidecarText("storage_join_readers_leave"), isEnabled: isIdle) {
                            controller?.leaveOut(reader)
                        },
                        primary: KitAction(
                            label: sidecarText("storage_join_readers_allow"), isEnabled: isIdle, needsAll: true
                        ) { controller?.allow(reader) },
                        isBusy: isBusy
                    )
                }
            }
        }
    }

    private var answers: some View {
        let hasNumber = screen.stateId == SdkSidecarStorageJoinCompare
        return KitButtonPair(
            secondary: KitAction(
                label: hasNumber ? sidecarText("storage_pair_mismatch") : String(localized: "Not now"), isEnabled: isIdle
            ) {
                isNo = true
                controller?.answer(screen, false)
            },
            primary: KitAction(
                label: hasNumber ? sidecarText("storage_pair_match") : sidecarText("storage_join_bring"),
                isEnabled: isIdle
            ) {
                isNo = false
                controller?.answer(screen, true)
            },
            isBusy: isAnswering && !isNo,
            isSecondaryBusy: isAnswering && isNo
        )
    }

    private var primary: KitAction? {
        switch screen.stateId {
        case SdkSidecarStorageJoinDone, SdkSidecarStorageJoinDoneSome:
            return KitAction(label: String(localized: "Done"), isEnabled: isIdle) { controller?.done() }
        case SdkSidecarStorageJoinDeclined:
            return KitAction(label: sidecarText("storage_join_ask_again"), isEnabled: isIdle) { controller?.askAgain() }
        default:
            return nil
        }
    }

    private var isPrimaryBusy: Bool {
        screen.actId == SdkSidecarStorageJoinActDone || screen.actId == SdkSidecarStorageJoinActAskAgain
    }

    private func leaveOnceOver(_ isOver: Bool) {
        if isOver { onLeave() }
    }
}

enum StorageJoinWords {

    /// What the state says, over the number and the bar.
    static func lines(_ screen: StorageJoinScreen) -> [String] {
        lines(StorageScreen.Join(
            stateId: screen.stateId, holderKindId: screen.holderKindId, holderName: screen.holderName
        ))
    }

    private static func lines(_ join: StorageScreen.Join) -> [String] {
        let holder = sidecarName(join.holderName)
        let about = join.holderKindId == SdkSidecarStorageHolderHosted
            ? sidecarText("storage_join_about_hosted") : sidecarText("storage_join_about", holder)
        switch join.stateId {
        case SdkSidecarStorageJoinAway: return [sidecarText("storage_join_away", holder)]
        case SdkSidecarStorageJoinCompare: return [about, sidecarText("storage_join_compare", holder)]
        case SdkSidecarStorageJoinAsk: return [about]
        case SdkSidecarStorageJoinLetIn: return [sidecarText("storage_join_let_in", holder)]
        case SdkSidecarStorageJoinDone: return [sidecarText("storage_join_done")]
        // the page lists what stayed on this device
        case SdkSidecarStorageJoinDoneSome: return [sidecarText("storage_join_done_some")]
        case SdkSidecarStorageJoinDeclined: return [sidecarText("storage_join_declined")]
        default: return []
        }
    }

    /// The names that change, before the yes and after it.
    static func names(_ screen: StorageJoinScreen) -> [String] {
        let isBrought = [
            SdkSidecarStorageJoinBringing, SdkSidecarStorageJoinDone, SdkSidecarStorageJoinDoneSome,
        ].contains(screen.stateId)
        return screen.names.map {
            isBrought
                ? sidecarText("storage_join_name_is", sidecarName($0.name), sidecarName($0.asName))
                : sidecarText("storage_join_name_will", sidecarName($0.name), sidecarName($0.asName))
        }
    }

    static func reader(_ reader: StorageJoinScreen.Reader) -> String {
        let people = reader.peopleNames.map(sidecarName)
        let name = sidecarName(StorageBroughtWords.title(reader.name, kindId: reader.kindId))
        return reader.moreCount == 0
            ? sidecarText("storage_join_readers", people.formatted(.list(type: .and)), name)
            : sidecarText(
                "storage_join_readers_more", reader.moreCount, people.formatted(.list(type: .and, width: .narrow)), name
            )
    }

    /// What the row in Storage says under its title, in one line.
    static func row(_ join: StorageScreen.Join) -> String? {
        switch join.stateId {
        case SdkSidecarStorageJoinLooking: return sidecarText("storage_join_looking")
        case SdkSidecarStorageJoinBringing: return sidecarText("storage_join_bringing")
        default: return lines(join).first
        }
    }
}
