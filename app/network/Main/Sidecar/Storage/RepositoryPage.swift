//
//  RepositoryPage.swift
//  URnetwork
//
//  Account > Storage > a repository: its address, whether it stays on this
//  device, whether the Team sees it, and who may open it.
//

import SwiftUI
import URnetworkSdk

struct RepositoryPage: View {
    let repository: StorageRepositories.Repository
    /// what of the storage is being saved, an SdkSidecarStorageAct*, "" for
    /// nothing
    let actId: String
    let controller: StorageController?
    let openFolders: () -> Void

    var body: some View {
        KitScreen(title: StorageRepositoryWords.title(repository)) {
            KitSection {
                KitGroup { StorageRepositoryRow(repository: repository) }
            }
            if repository.canKeepOffline {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("storage_keep_offline"),
                            supporting: sidecarText("storage_keep_offline_note"),
                            // what is saved and never the press
                            end: actId == SdkSidecarStorageActOffline
                                ? .busy
                                : .toggle(isOn: repository.keepsOffline) {
                                    controller?.setKeptOffline(repository, $0)
                                },
                            isEnabled: actId.isEmpty && controller != nil,
                            isWhole: true
                        )
                    }
                }
            }
            if repository.canOpenFolders {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("repo_folders_title"), end: .go(), action: openFolders)
                    }
                }
            }
            SidecarScreen(
                isPart: true,
                open: { TeamProjectsController($0, repositoryId: repository.id, name: repository.name) }
            ) { screen, access in
                RepositoryAccess(
                    name: StorageRepositoryWords.title(repository),
                    screen: RepositoryAccess.screen(screen, of: repository.id),
                    controller: access,
                    // Storage says beside each whether the Team sees it
                    onShown: { controller?.refresh() }
                )
            }
            // the access of another one has a controller of its own
            .id(repository.id + "\n" + repository.name)
        }
    }
}

/// Whether the Team sees the repository, and who may open it. Nothing where
/// there is nothing to say of it: the rest of the page stays.
struct RepositoryAccess: View {
    let name: String
    let screen: TeamProjectsScreen?
    let controller: TeamProjectsController?
    let onShown: () -> Void

    /// Never the access of a repository that was open before.
    static func screen(_ screen: TeamProjectsScreen?, of repositoryId: String) -> TeamProjectsScreen? {
        screen?.page?.id == repositoryId ? screen : nil
    }

    private var page: TeamProjectsScreen.Page? { screen?.page }

    /// It was shown to the Team, or taken away from it.
    private var isChanged: Bool {
        guard let notice = screen?.notice, notice.isDone else { return false }
        return notice.actId == SdkSidecarTeamProjectActShow || notice.actId == SdkSidecarTeamProjectActHide
    }

    var body: some View {
        // a part of a page has to draw a view at all times
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 0)
                .accessibilityHidden(true)
            if let page {
                TeamProjectNotice(notice: screen?.notice) { controller?.dismissNotice() }
                if page.readId == SdkSidecarReadContent {
                    if page.canManage {
                        managed(page)
                    } else if let answered = TeamProjectsWords.answeredOn(page.answeredOnName) {
                        KitSection(title: sidecarText("approval_field_access")) {
                            KitPlainText(text: answered)
                        }
                    }
                }
            }
        }
        .kitOnChange(of: isChanged) { isChanged in
            if isChanged {
                onShown()
            }
        }
        .sidecarSheet(page?.end, id: { "\($0.id)" }, onClose: { controller?.cancelEnd() }) { end in
            SidecarQuestion(
                title: TeamProjectsWords.endTitle(end, of: name),
                message: sidecarText("repo_access_end_line"),
                confirm: KitAction(label: sidecarText("repo_access_end"), isDanger: true) { controller?.confirm(end) },
                onCancel: { controller?.cancelEnd() }
            )
        }
    }

    @ViewBuilder
    private func managed(_ page: TeamProjectsScreen.Page) -> some View {
        if page.canShow {
            KitSection(title: sidecarText("approval_field_access")) {
                KitGroup {
                    KitRow(
                        title: sidecarText("storage_repository_for_team"),
                        supporting: sidecarText(
                            page.isShown ? "storage_repository_for_team_note" : "repo_access_show_note"
                        ),
                        end: page.isChanging ? .busy : .toggle(isOn: page.isShown) { controller?.setShown($0) },
                        isEnabled: controller != nil,
                        isWhole: true
                    )
                }
            }
        }
        KitSection(title: sidecarText("repo_access_who")) {
            if page.access.isEmpty {
                KitPlainNote(text: sidecarText("repo_access_nobody"))
            } else {
                KitRows(rows: page.access) { access in
                    KitRow(
                        title: TeamProjectsWords.who(access.personName, access.deviceName),
                        supporting: TeamProjectsWords.facts(access),
                        end: access.isEnding
                            ? .busy
                            : .act(KitAction(label: sidecarText("repo_access_end"), isDanger: true) {
                                controller?.askEnd(of: access)
                            }),
                        titleLines: 2
                    )
                    .privacySensitive()
                }
            }
        }
    }
}
