//
//  StorageView.swift
//  URnetwork
//
//  Account > Storage (DESIGN-UI ST2 to ST5): where the network's data lives,
//  this device's part of it, and an export.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

/// What is open over the page.
private enum StorageDetail: String {
    case cap
    case export
}

struct StorageView: View {
    let open: SidecarAccountOpen

    @State private var opened: StorageDetail?

    var body: some View {
        SidecarDetailScreen(
            open: StorageController.init,
            detailId: { screen in
                switch opened {
                case .cap where screen.part != nil, .export where screen.canExport: return opened?.rawValue
                default: return nil
                }
            },
            onCloseDetail: { _ in opened = nil }
        ) { screen, controller in
            StoragePage(
                screen: screen ?? StorageScreen(),
                controller: controller,
                openDetail: { opened = $0 },
                openPairing: { open(.storage(.pairing)) }
            )
        } detail: { screen, controller in
            switch opened {
            case .cap:
                if let part = screen.part {
                    StorageCapPage(
                        part: part, isSaving: screen.actId == SdkSidecarStorageActCap, controller: controller
                    )
                    // the choice is of the cap it was made over
                    .id("\(part.id) \(part.capByteCount)")
                }
            case .export:
                StorageExportPage(screen: screen, controller: controller)
            case nil:
                EmptyView()
            }
        }
    }
}

private struct StoragePage: View {
    let screen: StorageScreen
    let controller: StorageController?
    let openDetail: (StorageDetail) -> Void
    let openPairing: () -> Void

    var body: some View {
        let unread = sidecarText("storage_unread")
        KitScreen(title: sidecarText("account_storage")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            KitSection {
                KitRead(
                    shown: screen.shown,
                    words: .page(empty: unread, failed: unread),
                    onRetry: { controller?.refresh() }
                ) {
                    waits
                    if screen.hasUnreadParts {
                        KitStaleLine(text: sidecarText("storage_part_unread")) { controller?.refresh() }
                    }
                    if let place = screen.place {
                        KitGroup {
                            KitRow(
                                title: StorageWords.place(place),
                                supporting: KitRules.facts([
                                    StorageWords.cloud(place), screen.sync.map(StorageWords.sync),
                                ])
                            )
                        }
                    } else {
                        KitMessage(text: unread, action: KitAction(label: String(localized: "Retry")) { controller?.refresh() })
                    }
                }
            }
            if screen.shown.body == .content {
                ForEach(Array(StorageWords.about(screen).enumerated()), id: \.offset) { _, line in
                    KitPageNote(line)
                }
                thisDevice
                more
            }
        }
    }

    /// What waits on the person before anything else.
    @ViewBuilder
    private var waits: some View {
        if screen.isMissingKeys {
            KitAttention(title: sidecarText("storage_keys_missing"), actions: [])
                .padding(.bottom, KitSpace.gap(.block))
        }
        if !screen.fullHolderName.isEmpty {
            KitAttention(
                title: sidecarText("storage_full_on_holder", sidecarName(screen.fullHolderName)),
                message: sidecarText("storage_full_body"),
                actions: screen.part?.id == SdkSidecarStoragePartStore
                    ? [KitAction(label: sidecarText("storage_cap_change")) { openDetail(.cap) }]
                    : []
            )
            .padding(.bottom, KitSpace.gap(.block))
        }
    }

    @ViewBuilder
    private var thisDevice: some View {
        if screen.part != nil || screen.backup != nil {
            KitSection(title: sidecarText("manage_devices_this_device")) {
                KitGroup {
                    if let part = screen.part {
                        row(part)
                    }
                    if let backup = screen.backup {
                        KitRow(
                            title: sidecarText("storage_backup_switch"),
                            supporting: backup.isOn && !backup.isApplied
                                ? sidecarText("storage_backup_not_yet")
                                : sidecarText("storage_backup_line"),
                            end: screen.actId == SdkSidecarStorageActBackup
                                ? .busy
                                : .toggle(isOn: backup.isOn) { controller?.setBackup(isOn: $0) }
                        )
                    }
                }
            }
        }
    }

    private func row(_ part: StorageScreen.Part) -> some View {
        let isStore = part.id == SdkSidecarStoragePartStore
        let used = sidecarSize(part.usedByteCount)
        return KitRow(
            title: isStore ? sidecarText("storage_part_store") : sidecarText("storage_part_cache"),
            supporting: isStore && part.diskByteCount != 0
                ? sidecarText("storage_size_and_room", used, sidecarSize(part.diskFreeByteCount))
                : used,
            end: screen.actId == SdkSidecarStorageActCap ? .busy : .go(StorageWords.cap(part.capByteCount)),
            action: { openDetail(.cap) }
        )
    }

    @ViewBuilder
    private var more: some View {
        if screen.canPair || screen.canExport {
            KitSection {
                KitGroup {
                    if screen.canPair {
                        KitRow(
                            title: sidecarText("storage_pair_title"),
                            end: .go(screen.pairedCount == 0 ? nil : screen.pairedCount.formatted()),
                            action: openPairing
                        )
                    }
                    if screen.canExport {
                        KitRow(
                            title: sidecarText("programs_export"),
                            supporting: exportLine,
                            end: .go(),
                            action: { openDetail(.export) }
                        )
                    }
                }
            }
        }
    }

    private var exportLine: String? {
        switch screen.export?.stateId {
        case SdkSidecarStorageExportRunning:
            return sidecarText("storage_exporting", sidecarSize(screen.export?.byteCount ?? 0))
        case SdkSidecarStorageExportFailed:
            return sidecarText("storage_export_stopped")
        default:
            return screen.exportWaitsForName.isEmpty
                ? nil
                : sidecarText("storage_export_waits", sidecarName(screen.exportWaitsForName))
        }
    }
}

/// What an act that didn't simply succeed says, until the person puts it away.
struct StorageNotice: View {
    let id: String
    let text: String
    let onDismiss: () -> Void

    var body: some View {
        if let notice = StorageWords.notice(id, text) {
            KitSection {
                KitMessage(
                    text: notice,
                    action: KitAction(label: sidecarText("dismiss"), run: onDismiss),
                    isInCard: true
                )
                .onAppear { KitAnnouncement.say(notice) }
            }
        }
    }
}

/// ST4: no cap or a size, with what follows from one below what is used.
private struct StorageCapPage: View {
    let part: StorageScreen.Part
    let isSaving: Bool
    let controller: StorageController?

    @State private var chosen: Int64

    init(part: StorageScreen.Part, isSaving: Bool, controller: StorageController?) {
        self.part = part
        self.isSaving = isSaving
        self.controller = controller
        _chosen = State(initialValue: part.capByteCount)
    }

    var body: some View {
        let choices = StorageWords.capChoices(capByteCount: part.capByteCount, diskByteCount: part.diskByteCount)
        KitScreen(
            title: sidecarText("storage_cap"),
            primary: KitAction(
                label: String(localized: "Save"), isEnabled: chosen != part.capByteCount && controller != nil
            ) { controller?.saveCap(chosen, of: part) },
            isBusy: isSaving
        ) {
            KitPageNote(sidecarText("storage_used_now", sidecarSize(part.usedByteCount)))
            KitSection {
                KitGroup {
                    ForEach(choices, id: \.self) { byteCount in
                        KitRow(
                            title: byteCount == 0 ? sidecarText("storage_cap_none") : sidecarSize(byteCount),
                            end: .choice(isChosen: byteCount == chosen),
                            isEnabled: !isSaving,
                            action: { chosen = byteCount }
                        )
                    }
                }
            }
            KitPageNote(effect)
        }
    }

    private var effect: String {
        switch controller?.capEffect(chosen) {
        case SdkSidecarStorageCapRefuses: return sidecarText("storage_cap_refuses")
        case SdkSidecarStorageCapLetsGo: return sidecarText("storage_cap_lets_go")
        default:
            return part.id == SdkSidecarStoragePartStore
                ? sidecarText("storage_cap_store_note")
                : sidecarText("storage_cap_cache_note")
        }
    }
}

/// ST5: a sealed copy of the store in a folder the person chose.
private struct StorageExportPage: View {
    let screen: StorageScreen
    let controller: StorageController?

    @State private var isChoosing = false

    private var isRunning: Bool { screen.export?.stateId == SdkSidecarStorageExportRunning }

    var body: some View {
        KitScreen(title: sidecarText("programs_export"), primary: isRunning ? nil : primary) {
            KitPageNote(sidecarText("storage_export_about"))
            if !screen.exportWaitsForName.isEmpty {
                KitPageNote(sidecarText("storage_export_waits", sidecarName(screen.exportWaitsForName)))
            }
            if let export = screen.export {
                KitSection { state(export) }
            }
            if isRunning {
                KitPageNote(sidecarText("storage_export_open_app"))
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { chosen in
            if case .success(let folder) = chosen {
                controller?.startExport(in: folder)
            }
        }
    }

    private var primary: KitAction {
        if screen.export?.stateId == SdkSidecarStorageExportFailed {
            return KitAction(label: sidecarText("templates_resume")) { controller?.resumeExport() }
        }
        return KitAction(
            label: sidecarText("storage_export_choose"),
            isEnabled: screen.exportWaitsForName.isEmpty && controller != nil
        ) { isChoosing = true }
    }

    @ViewBuilder
    private func state(_ export: StorageScreen.Export) -> some View {
        let size = sidecarSize(export.byteCount)
        switch export.stateId {
        case SdkSidecarStorageExportRunning:
            KitProgressLines(
                progress: .indefinite, dot: .working, words: size, activity: sidecarText("storage_export_copying")
            )
        case SdkSidecarStorageExportFailed:
            KitMessage(
                text: export.errorText.isEmpty ? sidecarText("storage_export_stopped") : export.errorText, isInCard: true
            )
        default:
            KitProgressLines(dot: .good, words: sidecarText("storage_export_done", size))
        }
    }
}
