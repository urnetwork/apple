//
//  NewGroupView.swift
//  URnetwork
//
//  New group (DESIGN-UI B15): its address, what it is called, who is in it,
//  and whether others see it.
//

import SwiftUI
import URnetworkSdk

struct NewGroupView: View {
    let open: SidecarOpen<BurnerRoute>
    let onTeam: () -> Void
    let onPair: () -> Void

    var body: some View {
        SidecarScreen(open: NewGroupController.init) { screen, controller in
            NewGroupPage(screen: screen, controller: controller, open: open, onTeam: onTeam, onPair: onPair)
        }
    }
}

private struct NewGroupPage: View {
    let screen: NewGroupScreen?
    let controller: NewGroupController?
    let open: SidecarOpen<BurnerRoute>
    let onTeam: () -> Void
    let onPair: () -> Void

    private var shown: KitShown { screen?.shown ?? .loading }
    private var createdAddress: String { screen?.createdAddress ?? "" }

    private var actions: BurnerAddressActions {
        BurnerAddressActions(
            edit: { controller?.editAddress($0) },
            checkAgain: { controller?.retry() },
            create: { controller?.create() }
        )
    }

    var body: some View {
        KitScreen(
            title: createdAddress.isEmpty
                ? sidecarText("burner_new_group") : sidecarText("burner_group_created"),
            primary: primary,
            isBusy: screen?.form?.isCreating == true
        ) {
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: sidecarText("burner_mail_off")),
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    content(screen)
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        }
    }

    private var primary: KitAction? {
        guard let screen, shown.body == .content else { return nil }
        if !createdAddress.isEmpty {
            // what was made takes the form's place
            return KitAction(label: sidecarText("burner_group_open")) {
                open.replace(with: .group(address: createdAddress))
            }
        }
        guard screen.isOffered, screen.elsewhere == nil, let form = screen.form else { return nil }
        // its people count too
        let create = form.create(sidecarText("burner_group_create"), actions)
        return KitAction(label: create.label, isEnabled: screen.canCreate, run: create.run)
    }

    @ViewBuilder
    private func content(_ screen: NewGroupScreen) -> some View {
        if !createdAddress.isEmpty {
            KitSection(note: 0 < screen.failedCount ? sidecarText("burner_group_partial") : nil) {
                KitGroup {
                    KitRow(title: burnerAddress(createdAddress))
                }
            }
        } else if let elsewhere = screen.elsewhere {
            KitSection {
                BurnerElsewhere(receiver: elsewhere, onPair: onPair) { open(.indexer) }
            }
        } else if screen.isOffered, let form = screen.form {
            self.form(screen, form)
        } else {
            KitSection {
                KitMessage(text: sidecarText("burner_unavailable"))
            }
        }
    }

    @ViewBuilder
    private func form(_ screen: NewGroupScreen, _ form: BurnerAddressForm) -> some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                BurnerAddressField(form: form, actions: actions)
                BurnerEditField(
                    label: sidecarText("burner_inbox_name"),
                    isEnabled: !form.isCreating
                ) { controller?.editName($0) }
            }
        }
        KitSection(note: sidecarText("burner_group_new_line")) {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_group_private"),
                    end: .toggle(isOn: screen.isPrivate) { controller?.setPrivate($0) },
                    isEnabled: !form.isCreating
                )
            }
        }
        if let people = screen.people {
            KitSection(title: sidecarText("burner_group_people_heading")) {
                GroupPeoplePicker(people: people, controller: controller, onTeam: onTeam)
            }
        }
    }
}
