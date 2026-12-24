//
//  NewCategoryView.swift
//  URnetwork
//
//  New category (DESIGN-UI B8): a fresh address for a site, or one the person
//  has.
//

import SwiftUI
import URnetworkSdk

struct NewCategoryView: View {
    let open: SidecarOpen<BurnerRoute>
    let onPair: () -> Void

    var body: some View {
        SidecarScreen(open: NewCategoryController.init) { screen, controller in
            NewCategoryPage(screen: screen, controller: controller, open: open, onPair: onPair)
        }
    }
}

private struct NewCategoryPage: View {
    let screen: NewCategoryScreen?
    let controller: NewCategoryController?
    let open: SidecarOpen<BurnerRoute>
    let onPair: () -> Void

    @State private var query = ""

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(
            title: screen?.created == nil
                ? sidecarText("burner_new_category") : sidecarText("burner_category_created")
        ) {
            if let elsewhere = screen?.elsewhere {
                // no address that the mail's own device wouldn't take
                KitSection {
                    BurnerElsewhere(receiver: elsewhere, onPair: onPair) { open(.indexer) }
                }
            } else {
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
        .burnerFoot(isShown: screen != nil && shown.body == .content && screen?.elsewhere == nil) {
            if let screen {
                foot(screen)
            }
        }
    }

    @ViewBuilder
    private func content(_ screen: NewCategoryScreen) -> some View {
        if !screen.vaultErrorId.isEmpty {
            KitSection {
                KitMessage(text: BurnerSecretWords.vault(screen.vaultErrorId), isInCard: true)
            }
        }
        if let created = screen.created {
            self.created(created)
        } else {
            KitSection(note: sidecarText("burner_coming_new_category_line")) {
                BurnerEditField(
                    label: sidecarText("burner_category_site"),
                    kind: .login,
                    isEnabled: !screen.task.isRunning
                ) { controller?.editSite($0) }
            }
            if !screen.choices.rows.isEmpty || screen.canSearch {
                KitSection(title: sidecarText("burner_category_use_existing")) {
                    if screen.canSearch {
                        KitSearch(text: $query, label: sidecarText("burner_search_title"))
                            .padding(.bottom, KitSpace.gap(.tight))
                            .onChange(of: query) { controller?.search($0) }
                    }
                    KitRows(rows: screen.choices.rows) { choice in
                        KitRow(
                            title: choice.name,
                            supporting: burnerAddress(choice.address),
                            end: .go(),
                            action: { open(.category(label: choice.id, isAddingSite: true)) }
                        )
                    }
                    BurnerMore(edges: screen.choices.edges, count: screen.choices.rows.count) {
                        controller?.loadMore()
                    }
                }
            }
        }
    }

    /// The address that was made and, once drawn, its login's password.
    @ViewBuilder
    private func created(_ created: NewCategoryScreen.Created) -> some View {
        KitSection(note: created.isLoginMissing ? sidecarText("burner_category_partial") : nil) {
            KitGroup {
                KitRow(
                    title: burnerAddress(created.address),
                    end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(created.address) })
                )
                if created.hasPassword, let controller {
                    let password = controller.newPassword()
                    if !password.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            KitRow(title: String(localized: "Password"))
                            BurnerSecretText(text: password)
                                .padding(.bottom, KitSpace.s)
                        }
                    }
                } else if created.canAddPassword {
                    KitRow(
                        title: String(localized: "Password"),
                        end: created.passwordTask.isRunning
                            ? .busy
                            : .act(KitAction(label: String(localized: "Create")) { controller?.addPassword() })
                    )
                }
            }
        }
        if let said = created.passwordTask.words(
            unknown: sidecarText("burner_category_write_unknown"),
            // the address stands: only its password can't be made here
            refused: { _ in BurnerSecretWords.unavailable }
        ) {
            KitNote(text: said)
                .padding(.top, KitSpace.gap(.tight))
        }
    }

    private func foot(_ screen: NewCategoryScreen) -> some View {
        BurnerSaid(words: screen.task.words(unknown: sidecarText("burner_category_write_unknown")) { errorId in
            errorId == SdkSidecarMailErrorNotConsented
                ? sidecarText("burner_logins_not_consented") : sidecarText("burner_unavailable")
        }) {
            if let created = screen.created, !created.isLoginMissing {
                KitButton(
                    action: KitAction(label: sidecarText("burner_category_open")) {
                        // what was made takes the form's place
                        open.replace(with: .category(label: created.label))
                    },
                    weight: .primary,
                    isFullWidth: true
                )
            } else {
                KitButton(
                    action: KitAction(
                        label: screen.created != nil || screen.task.state == SdkSidecarMailTaskWaiting
                            ? String(localized: "Retry") : String(localized: "Create"),
                        isEnabled: screen.canCreate
                    ) {
                        controller?.create()
                    },
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: screen.task.isRunning
                )
            }
        }
    }
}
