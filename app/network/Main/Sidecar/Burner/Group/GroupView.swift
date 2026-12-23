//
//  GroupView.swift
//  URnetwork
//
//  A group (DESIGN-UI B16): its address, its people and its latest mail, with
//  Add people over it (B17).
//

import SwiftUI
import URnetworkSdk

struct GroupView: View {
    let address: String
    let open: SidecarOpen<BurnerRoute>
    let onTeam: () -> Void

    var body: some View {
        SidecarScreen(open: { GroupController($0, address: address) }) { screen, controller in
            GroupPage(screen: screen, controller: controller, open: open, onTeam: onTeam)
        }
    }
}

private struct GroupPage: View {
    let screen: GroupScreen?
    let controller: GroupController?
    let open: SidecarOpen<BurnerRoute>
    let onTeam: () -> Void

    /// what is asked once before it is done, of the group the person saw
    @State private var confirmation: KitConfirmation?
    @State private var query = ""

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: title, menu: menu) {
            if screen?.isDeleted == true {
                KitSection {
                    KitMessage(
                        text: sidecarText("burner_group_deleted"),
                        action: KitAction(label: String(localized: "Done")) { open.close() }
                    )
                }
            } else {
                if let said {
                    KitNote(text: said)
                        .padding(.top, KitSpace.gap(.tight))
                }
                KitRead(
                    shown: shown,
                    words: burnerReadWords(shown, empty: sidecarText("burner_group_unavailable")),
                    skeletonCount: 5,
                    onRetry: { controller?.retry() }
                ) {
                    if let screen {
                        content(screen)
                    }
                }
            }
        }
        .kitConfirmation($confirmation)
        .signedInSheet(isPresented: Binding(
            get: { screen?.people != nil },
            set: { isPresented in
                if !isPresented {
                    controller?.closeAdd()
                }
            }
        )) {
            if let screen, let people = screen.people {
                GroupAddSheet(screen: screen, people: people, controller: controller) {
                    controller?.closeAdd()
                    onTeam()
                }
            }
        }
    }

    private var title: String {
        let name = screen?.name ?? ""
        return name.isEmpty ? sidecarText("burner_group") : name
    }

    private var said: String? {
        screen?.task.words(unknown: sidecarText("burner_group_write_unknown")) { _ in
            sidecarText("burner_unavailable")
        }
    }

    private var menu: [KitAction] {
        guard let screen, shown.body == .content, !screen.isDeleted, screen.manages else { return [] }
        let repoId = screen.repoId
        let delete = KitAction(label: sidecarText("burner_group_delete"), isDanger: true) {
            controller?.delete(repoId)
        }
        return [
            KitAction(label: delete.label, isDanger: true, isEnabled: screen.canManage) {
                confirmation = KitConfirmation(
                    title: delete.label,
                    message: sidecarText("burner_group_delete_line"),
                    action: delete
                )
            },
        ]
    }

    @ViewBuilder
    private func content(_ screen: GroupScreen) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: burnerAddress(screen.address),
                    end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(screen.address) })
                )
            }
        }
        KitSection(
            title: sidecarText("burner_group_people_heading") + " " + screen.personCount.formatted(),
            action: screen.manages
                ? KitAction(label: sidecarText("burner_group_add_people"), isEnabled: screen.canManage) {
                    controller?.openAdd()
                } : nil
        ) {
            persons(screen)
        }
        KitSection(title: sidecarText("burner_folder_inbox")) {
            mail(screen)
        }
    }

    @ViewBuilder
    private func persons(_ screen: GroupScreen) -> some View {
        if screen.canSearchPersons {
            KitSearch(text: $query, label: sidecarText("burner_search_title"))
                .padding(.bottom, KitSpace.gap(.tight))
                .onChange(of: query) { controller?.searchPersons($0) }
        }
        KitRows(rows: screen.persons.rows) { person in
            KitRow(
                title: GroupWords.name(person),
                supporting: GroupWords.line(person),
                end: end(of: person, screen)
            )
        }
        BurnerMore(edges: screen.persons.edges, count: screen.persons.rows.count) {
            controller?.loadMorePersons()
        }
    }

    private func end(of person: GroupPerson, _ screen: GroupScreen) -> KitEnd {
        if screen.task.isRunning, screen.act == SdkSidecarMailGroupActRemove, screen.actPersonId == person.id {
            return .busy
        }
        guard person.canRemove else { return .none }
        let repoId = screen.repoId
        let question = sidecarText("burner_group_remove_person_accessibility", GroupWords.name(person))
        let remove = KitAction(label: String(localized: "Remove"), isDanger: true) {
            controller?.remove(person.id, from: repoId)
        }
        return .menu(
            [
                KitAction(label: remove.label, isDanger: true, isEnabled: screen.canManage) {
                    confirmation = KitConfirmation(
                        title: question,
                        message: sidecarText("burner_group_remove_line"),
                        action: remove
                    )
                },
            ],
            label: question
        )
    }

    /// The latest of its inbox (B20), and the way to all of it.
    @ViewBuilder
    private func mail(_ screen: GroupScreen) -> some View {
        KitRows(rows: screen.mail.rows) { row in
            MailRowView(row: row, day: "", isSelected: false, onOpen: { open(.message(id: row.id)) })
        }
        KitGroup {
            KitRow(
                title: sidecarText("burner_category_open_inbox"),
                supporting: CategoryWords.mail(screen.mailShown.body),
                end: .go(screen.mailUnread.flatMap { $0.isAny ? $0.words : nil }),
                action: { open(.inbox(address: screen.address, groupRepoId: screen.repoId)) }
            )
        }
        .padding(.top, screen.mail.rows.isEmpty ? 0 : KitSpace.gap(.tight))
    }
}

/// Add people (B17), over the group.
private struct GroupAddSheet: View {
    let screen: GroupScreen
    let people: GroupPeople
    let controller: GroupController?
    let onTeam: () -> Void

    private var isAdding: Bool { screen.act == SdkSidecarMailGroupActAdd }

    var body: some View {
        KitSheet(heading: sidecarText("burner_group_add_people")) {
            KitSection {
                GroupPeoplePicker(people: people, controller: controller, onTeam: onTeam)
            }
        } foot: {
            if people.scope != SdkSidecarMailPeopleTeam || people.count == 0 {
                KitButton(action: cancel, isFullWidth: true)
            } else {
                BurnerSaid(words: !isAdding ? nil : screen.task.words(
                    unknown: sidecarText("burner_group_write_unknown"),
                    refused: { _ in sidecarText("burner_group_partial") }
                )) {
                    KitButtonPair(
                        secondary: cancel,
                        primary: KitAction(
                            label: KitRules.facts([
                                sidecarText("burner_group_add_people"),
                                people.chosenCount == 0 ? nil : people.chosenCount.formatted(),
                            ]) ?? "",
                            isEnabled: screen.canAdd
                        ) {
                            controller?.add()
                        },
                        isBusy: isAdding && screen.task.isRunning
                    )
                }
            }
        }
    }

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel")) { controller?.closeAdd() }
    }
}
