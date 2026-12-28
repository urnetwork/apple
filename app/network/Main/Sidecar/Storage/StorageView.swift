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
private enum StorageDetail: Equatable {
    case cap
    case export
    /// a repository's own page, by its id
    case repository(String)

    private static let ofRepository = "repository:"

    init?(key: String) {
        switch key {
        case "cap": self = .cap
        case "export": self = .export
        default:
            guard key.hasPrefix(Self.ofRepository) else { return nil }
            self = .repository(String(key.dropFirst(Self.ofRepository.count)))
        }
    }

    var key: String {
        switch self {
        case .cap: return "cap"
        case .export: return "export"
        case .repository(let id): return Self.ofRepository + id
        }
    }
}

struct StorageView: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    /// the repository that the page was opened for has been opened: going back
    /// from it shows the list
    @State private var hasOpened = false

    let open: SidecarAccountOpen
    /// the repository to open the page with, "" for none
    var repositoryKey = ""

    var body: some View {
        SidecarDetailScreen(
            open: StorageController.init,
            detailId: { screen, openKey in
                switch openKey.flatMap(StorageDetail.init(key:)) {
                case .cap where screen.part != nil, .export where screen.canExport: return openKey
                case .repository(let id) where screen.repository(id) != nil: return openKey
                default: return nil
                }
            }
        ) { screen, controller, openDetail in
            StoragePage(
                screen: screen ?? StorageScreen(),
                controller: controller,
                openDetail: { openDetail($0.key) },
                openPairing: { open(.storage(.pairing)) },
                openMove: { open(.storage(.moveTo($0))) },
                openMachines: { open(.cloud(.machines(machineId: ""))) },
                openMachine: { open(.cloud(.machines(machineId: $0))) },
                openMoveOut: { open(.storage(.moveTo(.device))) },
                openOldVersions: { open(.storage(.oldVersions)) },
                openUnsentChanges: { open(.storage(.unsentChanges)) },
                openTakeout: { open(.storage(.takeout)) },
                openJoin: { open(.storage(.join)) },
                openBringBack: { open(.storage(.bringBack)) },
                openCopies: { open(.storage(.copies)) },
                onPlanEnd: { open.planEnd($0, on: deepLinkRouter) }
            )
            .onAppear {
                guard !hasOpened, !repositoryKey.isEmpty else { return }
                hasOpened = true
                // it shows once the list is read, if it is in it
                openDetail(StorageDetail.repository(repositoryKey).key)
            }
        } detail: { screen, openKey, controller in
            switch openKey.flatMap(StorageDetail.init(key:)) {
            case .repository(let id):
                if let repository = screen.repository(id) {
                    RepositoryPage(
                        repository: repository, actId: screen.actId, controller: controller,
                        openFolders: { open(.storage(.folders(key: repository.id, name: repository.name))) }
                    )
                }
            case .cap:
                if let part = screen.part {
                    StorageCapPage(
                        part: part, isSaving: screen.actId == SdkSidecarStorageActCap, controller: controller
                    )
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
    @Environment(\.sidecarBesideId) private var besideId
    @Environment(\.sidecarEnter) private var enter

    let screen: StorageScreen
    let controller: StorageController?
    let openDetail: (StorageDetail) -> Void
    let openPairing: () -> Void
    /// moving the storage
    let openMove: (StorageMoveLook) -> Void
    /// the machines in the person's own cloud (CL10)
    let openMachines: () -> Void
    let openMachine: (_ key: String) -> Void
    /// out of an enclave, to where the storage can go
    let openMoveOut: () -> Void
    let openOldVersions: () -> Void
    let openUnsentChanges: () -> Void
    let openTakeout: () -> Void
    let openJoin: () -> Void
    let openBringBack: () -> Void
    let openCopies: () -> Void
    /// a page that the card of a plan's end opens
    let onPlanEnd: (StorageAct) -> Void

    private var openRepositoryId: String? {
        guard case .repository(let id) = besideId.flatMap(StorageDetail.init(key:)) else { return nil }
        return id
    }

    private func opensMachines(_ place: StorageScreen.Place) -> Bool {
        place.id == SdkSidecarStorageWhereCloudVm || place.id == SdkSidecarStorageWhereCloudEnclave
    }

    var body: some View {
        let unread = sidecarText("storage_unread")
        KitScreen(title: sidecarText("account_storage")) {
            enclave
            SidecarWarningLine(place: .storage)
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            if let planEnd = screen.planEnd {
                StoragePlanEndCard(planEnd: planEnd, onOpen: onPlanEnd)
            }
            if let notOpen = StorageWords.notOpen(screen.notOpenId) {
                KitSection {
                    KitMessage(text: notOpen, isInCard: true)
                }
            }
            // over the read, which fails meanwhile
            if let moving = screen.moving {
                KitSection {
                    KitMessage(text: StorageWords.moving(moving), isInCard: true)
                }
            }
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
                                    StorageWords.cloud(place), StorageWords.included(screen),
                                    screen.sync.map(StorageWords.sync),
                                ]),
                                end: opensMachines(place) ? .go() : .none,
                                action: opensMachines(place) ? openMachines : nil
                            )
                        }
                    } else if screen.isPlaceNotKnown {
                        KitMessage(text: sidecarText("storage_where_not_known"))
                    } else {
                        KitMessage(text: unread, action: KitAction(label: String(localized: "Retry")) { controller?.refresh() })
                    }
                    apart
                }
            }
            if screen.shown.body == .content {
                if let join = screen.join {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("storage_join_title"),
                                supporting: StorageJoinWords.row(join),
                                end: .go(),
                                isWhole: true,
                                action: openJoin
                            )
                        }
                    }
                }
                ForEach(Array(StorageWords.about(screen).enumerated()), id: \.offset) { _, line in
                    KitPageNote(line)
                }
                thisDevice
            }
            // on every device, and whatever could be read
            KitSection {
                KitGroup {
                    if 0 < screen.unsentCount {
                        KitRow(
                            title: sidecarText("unsent_row", screen.unsentCount),
                            end: .go(),
                            isWhole: true,
                            action: openUnsentChanges
                        )
                    }
                    KitRow(
                        title: sidecarText("old_versions_title"),
                        supporting: sidecarText("old_versions_row_line"),
                        end: .go(),
                        isWhole: true,
                        action: openOldVersions
                    )
                }
            }
            if let repositories = screen.repositories {
                StorageRepositoriesGroup(
                    repositories: repositories,
                    controller: controller,
                    selectedId: openRepositoryId,
                    onOpen: { openDetail(.repository($0.id)) }
                )
            }
            if screen.shown.body == .content {
                more
            }
            LeftStorageGroup(onUse: enter.map { enter in { enter(.takeBack(chosenId: $0)) } })
        }
    }

    /// That this device's storage isn't the network's, and what stayed here.
    @ViewBuilder
    private var apart: some View {
        if let words = StorageWords.apart(screen.apartId) {
            KitPageNote(words)
            if screen.apartId == SdkSidecarStorageApartSomeLeft {
                ForEach(Array(screen.apartNames.enumerated()), id: \.offset) { _, name in
                    KitNote(text: sidecarName(name))
                }
                if screen.apartMoreCount != 0 {
                    KitNote(text: sidecarText("storage_copy_take_over_missing_more", screen.apartMoreCount))
                }
            }
        }
    }

    /// What waits on the person before anything else.
    @ViewBuilder
    private var waits: some View {
        if screen.isMissingKeys {
            KitAttention(title: SidecarDeviceWords.storageKeysMissing, actions: [])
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
            KitSection(title: String(localized: "This device")) {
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
                                : .toggle(isOn: backup.isOn) { controller?.setBackup(isOn: $0) },
                            isWhole: true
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
            isSelected: besideId == StorageDetail.cap.key,
            action: { openDetail(.cap) }
        )
    }

    /// Read apart from the page, which can't be read while the storage is
    /// closed.
    private var enclave: some View {
        SidecarScreen(isPart: true, open: StorageEnclaveController.init) { line, controller in
            // a part of a page has to draw a view at all times
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: 0)
                    .accessibilityHidden(true)
                if let line {
                    StorageEnclaveNotice(line: line, controller: controller, onMachine: openMachine, onMove: openMoveOut)
                }
            }
        }
    }

    @ViewBuilder
    private var more: some View {
        KitSection {
            KitGroup {
                if screen.canMoveToHosted {
                    KitRow(title: sidecarText("storage_move_to_urnetwork"), end: .go(), action: { openMove(.pro) })
                }
                if screen.canMoveHome {
                    KitRow(title: sidecarText("storage_home_row"), end: .go(), action: { openMove(.home) })
                }
                if screen.canMoveToDevice {
                    KitRow(title: sidecarText("storage_device_row"), end: .go(), action: { openMove(.device) })
                }
                if screen.canPair {
                    KitRow(
                        title: sidecarText("storage_pair_title"),
                        end: .go(screen.pairedCount == 0 ? nil : screen.pairedCount.formatted()),
                        action: openPairing
                    )
                }
                if screen.canKeepCopies {
                    KitRow(
                        title: sidecarText("storage_copy_title"),
                        supporting: screen.copyCount == 0
                            ? sidecarText("storage_copy_none") : sidecarText("storage_copy_count", screen.copyCount),
                        end: .go(),
                        isWhole: true,
                        action: openCopies
                    )
                }
                if screen.canExport {
                    KitRow(
                        title: sidecarText("programs_export"),
                        supporting: exportLine,
                        end: .go(),
                        isSelected: besideId == StorageDetail.export.key,
                        action: { openDetail(.export) }
                    )
                }
                if screen.canBringBack {
                    KitRow(title: sidecarText("storage_back_title"), end: .go(), action: openBringBack)
                }
                TakeoutRow(onOpen: openTakeout)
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
    @EnvironmentObject private var fields: SidecarFields

    let part: StorageScreen.Part
    let isSaving: Bool
    let controller: StorageController?

    /// the choice is of the cap it was made over
    private var choice: Binding<Int64> {
        fields.binding("\(part.id) \(part.capByteCount)", part.capByteCount)
    }

    var body: some View {
        let chosen = choice.wrappedValue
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
                    ForEach(part.choices, id: \.self) { byteCount in
                        KitRow(
                            title: StorageWords.capChoice(byteCount),
                            end: .choice(isChosen: byteCount == chosen),
                            isEnabled: !isSaving,
                            action: { choice.wrappedValue = byteCount }
                        )
                    }
                }
            }
            KitPageNote(effect(of: chosen))
        }
    }

    private func effect(of chosen: Int64) -> String {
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

/// The export as a page of its own, where another page leads to it.
struct StorageExportView: View {
    /// the Storage page of a device that was removed, where no sidecar runs
    /// for the other pages
    var isAfterRemoval = false

    var body: some View {
        SidecarScreen(
            on: isAfterRemoval ? .opened(StorageController.init) : .sidecar(StorageController.init)
        ) { screen, controller in
            StorageExportPage(screen: screen ?? StorageScreen(), controller: controller)
        }
    }
}

/// The export over the page that led to it, with Close: from the page of a
/// removed device and from its sign-out's question.
struct StorageExportSheet: View {
    var isAfterRemoval = false
    let close: () -> Void

    var body: some View {
        NavigationStack {
            StorageExportView(isAfterRemoval: isAfterRemoval)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: close)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: KitSpace.dialog, idealWidth: TabletLayout.contentWidth, minHeight: 480)
        #endif
    }
}

/// ST5: a sealed copy of the store in a folder the person chose.
private struct StorageExportPage: View {
    let screen: StorageScreen
    let controller: StorageController?

    @State private var isChoosing = false

    private var isRunning: Bool { screen.export?.stateId == SdkSidecarStorageExportRunning }

    var body: some View {
        KitScreen(
            title: sidecarText(isSignedOut ? "account_storage" : "programs_export"),
            primary: isRunning ? nil : primary
        ) {
            if isSignedOut {
                if let place = screen.place {
                    KitSection {
                        KitGroup {
                            KitRow(title: StorageWords.place(place), supporting: StorageWords.cloud(place))
                        }
                    }
                }
                KitPageNote(StorageWords.apart(screen.apartId))
            }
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

    private var isSignedOut: Bool { screen.apartId == SdkSidecarStorageApartSignedOut }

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
            if export.leftOutCount != 0 {
                StorageLeftOut()
            }
        }
    }
}
