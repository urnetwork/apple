//
//  StorageRepositories.swift
//  URnetwork
//
//  The git repositories on Account > Storage (DESIGN.md 11.11, owner decision
//  1176): the person's own by their names, the others that this device opens,
//  and a new one. Only the person makes one. They live where the page says
//  that the network's data does.
//

import SwiftUI
import URnetworkSdk

struct StorageRepositories {
    struct Repository: Identifiable, Equatable {
        let id: String
        /// the person's name for it, "" for none
        let name: String
        /// what git clones, "" where it isn't known here
        let address: String
        let isForTeam: Bool
        /// an SdkSidecarStorageRepository* value: what this device may do in it
        let accessId: String
        /// making it was cut short, on this device or on `deviceName`
        let isUnfinished: Bool
        let deviceName: String
        /// what this device has opened of it can be kept here, and is
        var canKeepOffline = false
        var keepsOffline = false
        /// it is finished and this person can read it, so its rules for folders too
        var canOpenFolders = false

        /// The same name finishes it here.
        var canFinish: Bool { isUnfinished && deviceName.isEmpty }
    }

    struct Answer: Equatable {
        /// that was asked for
        let name: String
        /// an SdkSidecarRepositoryRefused* value, "" for one that was made
        let refusalId: String
        /// the one that was made, or that has the name
        let repository: Repository?
    }

    var shown = KitShown.loading
    var rows: [Repository] = []
    var canMake = false
    var hasTeam = false
    var isMaking = false
    var answer: Answer?
}

extension StorageRepositories {
    init(_ repositories: SdkSidecarStorageRepositories) {
        shown = KitShown(repositories.read)
        rows = (0..<(repositories.rows?.len() ?? 0)).compactMap { repositories.rows?.get($0).map(Repository.init) }
        canMake = repositories.canMake
        hasTeam = repositories.hasTeam
        isMaking = repositories.making
        answer = repositories.answer.map {
            Answer(name: $0.name, refusalId: $0.refusalId, repository: $0.repository.map(Repository.init))
        }
    }
}

extension StorageRepositories.Repository {
    init(_ repository: SdkSidecarStorageRepository) {
        self.init(
            id: repository.key, name: repository.name, address: repository.address, isForTeam: repository.forTeam,
            accessId: repository.accessId, isUnfinished: repository.unfinished, deviceName: repository.deviceName,
            canKeepOffline: repository.canKeepOffline, keepsOffline: repository.keepsOffline,
            canOpenFolders: repository.canOpenFolders
        )
    }
}

enum StorageRepositoryWords {
    static func title(_ repository: StorageRepositories.Repository) -> String {
        repository.name.isEmpty ? sidecarAddress(repository.id) : sidecarName(repository.name)
    }

    static func row(_ repository: StorageRepositories.Repository) -> String? {
        KitRules.facts([
            unfinished(repository),
            access(repository.accessId),
            repository.isForTeam ? sidecarText("storage_repository_shown") : nil,
        ])
    }

    /// Of another device it is never said that it failed there.
    private static func unfinished(_ repository: StorageRepositories.Repository) -> String? {
        guard repository.isUnfinished else { return nil }
        return repository.deviceName.isEmpty
            ? sidecarText("storage_repository_unfinished")
            : sidecarText("storage_repository_unfinished_device", sidecarName(repository.deviceName))
    }

    private static func access(_ id: String) -> String? {
        switch id {
        case SdkSidecarStorageRepositoryReads: return sidecarText("storage_repository_reads")
        case SdkSidecarStorageRepositoryClosed: return sidecarText("storage_repository_closed")
        default: return nil
        }
    }

    static func answer(_ answer: StorageRepositories.Answer) -> String {
        guard !answer.refusalId.isEmpty else {
            return sidecarText("storage_repository_made", sidecarName(answer.repository?.name ?? answer.name))
        }
        return sidecarText(errorWordsIds[answer.refusalId] ?? "storage_repository_error_failed")
    }

    private static let errorWordsIds: [String: String] = [
        SdkSidecarRepositoryRefusedTaken: "storage_repository_error_taken",
        SdkSidecarRepositoryRefusedElsewhere: "storage_repository_error_elsewhere",
        SdkSidecarRepositoryRefusedUnfinished: "storage_repository_error_unfinished",
        SdkSidecarRepositoryRefusedName: "storage_repository_error_name",
        SdkSidecarRepositoryRefusedNoTeam: "storage_repository_error_no_team",
        SdkSidecarRepositoryRefusedDirectory: "storage_repository_error_directory",
        SdkSidecarRepositoryRefusedFull: "storage_repository_error_full",
        SdkSidecarRepositoryRefusedHolderOffline: "storage_repository_error_holder_offline",
        SdkSidecarRepositoryRefusedUnreachable: "storage_repository_error_unreachable",
        SdkSidecarRepositoryRefusedMaxCount: "storage_repository_error_max_count",
        SdkSidecarRepositoryRefusedDevice: "storage_repository_error_device",
        SdkSidecarRepositoryRefusedCantRead: "storage_repository_error_cant_read",
        SdkSidecarRepositoryRefusedNotEnrolled: "storage_repository_error_not_enrolled",
        SdkSidecarRepositoryRefusedUnavailable: "storage_repository_error_unavailable",
    ]
}

/// The part of the page. It has a read of its own.
struct StorageRepositoriesGroup: View {
    let repositories: StorageRepositories
    let controller: StorageController?
    /// the one whose page is open beside the list
    let selectedId: String?
    let onOpen: (StorageRepositories.Repository) -> Void

    @State private var isNaming = false

    var body: some View {
        KitSection(title: sidecarText("storage_repositories")) {
            // while the form is open it says how it went
            if !isNaming {
                if repositories.isMaking {
                    KitProgressLines(
                        progress: .indefinite, dot: .working, words: sidecarText("storage_repository_making")
                    )
                    .padding(.bottom, KitSpace.gap(.tight))
                } else if let answer = repositories.answer {
                    KitMessage(
                        text: StorageRepositoryWords.answer(answer),
                        action: KitAction(label: sidecarText("dismiss")) { controller?.dismissRepositoryAnswer() },
                        isInCard: true
                    )
                    .padding(.bottom, KitSpace.gap(.tight))
                }
            }
            KitRead(
                shown: repositories.shown,
                words: .page(
                    empty: sidecarText("storage_repositories_none"), failed: sidecarText("storage_repositories_failed")
                ),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                KitRows(rows: repositories.rows) { repository in
                    StorageRepositoryRow(
                        repository: repository,
                        onFinish: finish(repository),
                        isSelected: repository.id == selectedId,
                        // one that isn't made yet has nothing to open
                        onOpen: repository.isUnfinished ? nil : { onOpen(repository) }
                    )
                }
            }
            if repositories.canMake {
                KitButton(
                    action: KitAction(
                        label: sidecarText("storage_repository_new"),
                        isEnabled: controller != nil && !repositories.isMaking
                    ) {
                        controller?.dismissRepositoryAnswer()
                        isNaming = true
                    }
                )
                .padding(.top, KitSpace.gap(.tight))
            }
        }
        .sidecarSheet(isNaming ? "new" : nil, id: { $0 }, onClose: { isNaming = false }) { _ in
            StorageRepositorySheet(repositories: repositories, controller: controller) { isNaming = false }
        }
    }

    /// Nil where there is nothing to finish from here.
    private func finish(_ repository: StorageRepositories.Repository) -> (() -> Void)? {
        guard repository.canFinish, repositories.canMake, !repositories.isMaking, let controller else { return nil }
        return { controller.makeRepository(repository.name, isForTeam: repository.isForTeam) }
    }
}

struct StorageRepositoryRow: View {
    let repository: StorageRepositories.Repository
    var onFinish: (() -> Void)?
    var isSelected = false
    var onOpen: (() -> Void)?

    var body: some View {
        let title = StorageRepositoryWords.title(repository)
        VStack(alignment: .leading, spacing: 0) {
            KitRow(
                title: title, supporting: StorageRepositoryWords.row(repository), end: end, isSelected: isSelected,
                action: onOpen
            )
            if !repository.address.isEmpty {
                KitCode(text: repository.address)
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.bottom, KitSpace.m)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: sidecarText("storage_repository_address", title)))
                    .accessibilityValue(Text(verbatim: repository.address))
            }
        }
    }

    /// One text action beside the name, or both in a menu.
    private var end: KitEnd {
        var actions: [KitAction] = []
        if let onFinish {
            actions.append(KitAction(label: sidecarText("bot_thr_finish"), run: onFinish))
        }
        if !repository.address.isEmpty {
            actions.append(KitAction(label: String(localized: "Copy")) {
                // the address itself: git refuses the marks of a screen's text
                KitCopy.copy(repository.address)
            })
        }
        switch actions.count {
        case 0: return onOpen == nil ? .none : .go()
        case 1: return .act(actions[0])
        default: return .menu(actions, label: StorageRepositoryWords.title(repository))
        }
    }
}

/// A new one: its name, and whether the Team sees it. It goes on when this
/// closes.
struct StorageRepositorySheet: View {
    let repositories: StorageRepositories
    let controller: StorageController?
    let onClose: () -> Void

    @State private var name = ""
    @State private var isForTeam = false

    private var refused: StorageRepositories.Answer? {
        repositories.answer.flatMap { $0.refusalId.isEmpty ? nil : $0 }
    }

    /// The same name finishes what was begun.
    private var isToFinish: Bool {
        refused?.refusalId == SdkSidecarRepositoryRefusedUnfinished && refused?.name == trimmed
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        KitSheet(heading: sidecarText("storage_repository_new")) {
            if let refused {
                let words = StorageRepositoryWords.answer(refused)
                KitSection {
                    KitMessage(text: words, isInCard: true)
                        .onAppear { KitAnnouncement.say(words) }
                }
                // the one that has the name
                if let repository = refused.repository {
                    KitSection {
                        KitGroup { StorageRepositoryRow(repository: repository) }
                    }
                }
            }
            KitSection {
                BotFormField(
                    label: String(localized: "Name"), value: name, kind: .name,
                    note: sidecarText("storage_repository_name_note"), isEnabled: !repositories.isMaking
                ) { name = $0 }
            }
            if repositories.hasTeam {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("storage_repository_for_team"),
                            supporting: sidecarText("storage_repository_for_team_note"),
                            end: .toggle(isOn: isForTeam) { isForTeam = $0 },
                            isEnabled: !repositories.isMaking,
                            isWhole: true
                        )
                    }
                }
            }
            if repositories.isMaking {
                KitSection {
                    KitProgressLines(
                        progress: .indefinite, dot: .working, words: sidecarText("storage_repository_making")
                    )
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(
                    label: repositories.isMaking ? String(localized: "Close") : String(localized: "Cancel"),
                    run: onClose
                ),
                primary: KitAction(
                    label: isToFinish ? sidecarText("bot_thr_finish") : sidecarText("storage_repository_new"),
                    isEnabled: !trimmed.isEmpty && controller != nil
                ) { controller?.makeRepository(trimmed, isForTeam: repositories.hasTeam && isForTeam) },
                isBusy: repositories.isMaking
            )
        }
        // it was made: the page says so
        .kitOnChange(of: repositories.answer) { answer in
            if let answer, answer.refusalId.isEmpty {
                onClose()
            }
        }
    }
}
