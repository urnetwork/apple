//
//  CategorySheets.swift
//  URnetwork
//
//  The step that is open over a category: a login's form (DESIGN-UI B8), a
//  new address (B13), a new password (B7), and who has sent a login's address
//  mail. The controller holds at most one, and closing it is its to know.
//

import SwiftUI
import URnetworkSdk

struct CategorySheets: ViewModifier {
    let screen: CategoryScreen?
    let controller: CategoryController?

    private var isOpen: Bool {
        guard let screen else { return false }
        return screen.form != nil || screen.addressRotation != nil || screen.passwordRotation != nil
            || screen.uses != nil
    }

    func body(content: Content) -> some View {
        content
            .signedInSheet(isPresented: Binding(get: { isOpen }, set: { isPresented in
                if !isPresented {
                    close()
                }
            })) {
                if let screen {
                    sheet(screen)
                }
            }
    }

    @ViewBuilder
    private func sheet(_ screen: CategoryScreen) -> some View {
        if let form = screen.form {
            CategoryLoginSheet(form: form, controller: controller, onClose: close)
                // another login's form is another form, with fields of its own
                .id(form.loginId)
        } else if let rotation = screen.addressRotation {
            CategoryAddressSheet(label: screen.label, rotation: rotation, controller: controller, onClose: close)
        } else if let rotation = screen.passwordRotation {
            CategoryPasswordSheet(rotation: rotation, controller: controller, onClose: close)
        } else if let uses = screen.uses {
            CategoryUsesSheet(shown: uses, domains: screen.usedDomains, onClose: close) {
                controller?.showUses(of: screen.usedLoginId)
            }
        }
    }

    private func close() {
        guard let screen else { return }
        if screen.form != nil {
            controller?.closeForm()
        } else if screen.addressRotation != nil {
            controller?.closeAddressRotation()
        } else if screen.passwordRotation != nil {
            controller?.closePasswordRotation()
        } else if screen.uses != nil {
            controller?.hideUses()
        }
    }
}

/// What a read within a sheet shows.
private struct CategoryPart<Content: View>: View {
    let shown: KitShown
    var empty = ""
    let onRetry: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        KitRead(
            shown: shown,
            words: burnerReadWords(shown, empty: empty, unavailable: BurnerSecretWords.unavailable),
            skeletonCount: 2,
            isInCard: true,
            onRetry: onRetry
        ) {
            content
        }
    }
}

/// What became of the last try, over the button that tries again.
struct BurnerSaid<Buttons: View>: View {
    let words: String?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let words {
                BurnerLine(text: words)
                    .onAppear { KitAnnouncement.say(words) }
            }
            buttons
        }
    }
}

/// A login's fields (B8). What is typed goes to the controller, and what
/// changed is all that is saved.
private struct CategoryLoginSheet: View {
    let form: CategoryScreen.Form
    let controller: CategoryController?
    let onClose: () -> Void

    private var isEnabled: Bool { !form.task.isRunning }

    var body: some View {
        KitSheet(
            heading: form.loginId.isEmpty
                ? sidecarText("burner_category_add_site") : sidecarText("burner_category_edit_login")
        ) {
            if !form.address.isEmpty {
                KitNote(text: burnerAddress(form.address))
                    .padding(.top, KitSpace.gap(.tight))
            }
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    BurnerEditField(
                        label: sidecarText("burner_category_site"),
                        begins: form.name,
                        kind: .login,
                        isEnabled: isEnabled
                    ) { controller?.editName($0) }
                    BurnerEditField(
                        label: String(localized: "Username"),
                        begins: form.username,
                        kind: .login,
                        isEnabled: isEnabled
                    ) { controller?.editUsername($0) }
                    BurnerEditField(
                        label: String(localized: "Password"),
                        kind: .password,
                        isEnabled: isEnabled
                    ) { controller?.editPassword($0) }
                    if form.hasPassword {
                        KitNote(text: sidecarText("burner_category_password_keep"))
                    }
                    notes
                }
            }
        } foot: {
            BurnerSaid(words: form.task.words(
                unknown: sidecarText("burner_category_write_unknown"),
                refused: CategoryWords.loginRefusal
            )) {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                    primary: KitAction(label: String(localized: "Save"), isEnabled: form.canSave) {
                        controller?.saveLogin()
                    },
                    isBusy: form.task.isRunning
                )
            }
        }
    }

    /// They are changed only once the person saw them.
    @ViewBuilder
    private var notes: some View {
        if form.loginId.isEmpty || form.notes?.body == .empty {
            notesField("")
        } else if let shown = form.notes {
            CategoryPart(shown: shown, onRetry: { controller?.showNotes() }) {
                notesField(controller?.loginNotes() ?? "")
            }
        } else {
            KitButton(
                action: KitAction(label: sidecarText("burner_category_edit_notes")) { controller?.showNotes() },
                weight: .text
            )
        }
    }

    private func notesField(_ begins: String) -> some View {
        BurnerEditField(
            label: sidecarText("burner_notes"),
            begins: begins,
            kind: .lines,
            isEnabled: isEnabled
        ) { controller?.editNotes($0) }
            .privacySensitive()
    }
}

/// Rotate address (B13): what becomes of the old one, and after it which sites
/// are to be told.
private struct CategoryAddressSheet: View {
    let label: String
    let rotation: CategoryScreen.AddressRotation
    let controller: CategoryController?
    let onClose: () -> Void

    private var isDone: Bool { !rotation.address.isEmpty }

    var body: some View {
        KitSheet(heading: sidecarText("burner_category_rotate_address")) {
            if isDone {
                KitSection(note: sidecarText("burner_rotate_update_sites")) {
                    KitGroup {
                        KitRow(title: burnerAddress(rotation.address))
                        KitRow(
                            title: burnerAddress(rotation.previousAddress),
                            supporting: rotation.endsAt
                                .map { sidecarText("burner_address_receives_until", CategoryWords.date($0)) }
                                ?? sidecarText("burner_category_burned")
                        )
                        .kitSegment(.last)
                    }
                }
            } else {
                KitSection {
                    KitNote(text: sidecarText("burner_rotate_address_line"))
                }
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("burner_rotate_stop_now"),
                            end: .toggle(isOn: rotation.isStopNow) { controller?.setStopNow($0) },
                            isEnabled: !rotation.isModeLocked && !rotation.task.isRunning
                        )
                    }
                }
            }
        } foot: {
            if isDone {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: onClose),
                    weight: .primary,
                    isFullWidth: true
                )
            } else {
                BurnerSaid(words: rotation.task.words(unknown: sidecarText("burner_category_write_unknown")) { _ in
                    sidecarText("burner_unavailable")
                }) {
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                        primary: KitAction(
                            label: sidecarText("burner_category_rotate_address"),
                            isDanger: rotation.isStopNow,
                            isEnabled: rotation.canRotate
                        ) {
                            controller?.rotateAddress(of: label)
                        },
                        isBusy: rotation.task.isRunning
                    )
                }
            }
        }
    }
}

/// Rotate password (B7). The one drawn is copied only once the login has it.
private struct CategoryPasswordSheet: View {
    let rotation: CategoryScreen.PasswordRotation
    let controller: CategoryController?
    let onClose: () -> Void

    @State private var shows = false

    private enum Rule: Hashable {
        case capitals
        case digits
        case symbols
    }

    private var isDone: Bool { rotation.task.state == SdkSidecarMailTaskDone }

    var body: some View {
        KitSheet(heading: sidecarText("burner_category_rotate_password")) {
            KitSection(
                note: isDone
                    ? sidecarText("burner_rotate_password_update", rotation.name)
                    : sidecarText("burner_rotate_password_line", rotation.name)
            ) {
                CategoryPart(shown: rotation.drawn, onRetry: { controller?.redrawPassword() }) {
                    KitGroup {
                        KitRow(
                            title: String(localized: "Password"),
                            end: .act(KitAction(
                                label: shows ? String(localized: "Hide") : sidecarText("burner_category_show")
                            ) { shows.toggle() })
                        )
                        if let controller {
                            BurnerSecretText(
                                text: shows ? controller.newPassword() : BurnerSecretText.mask,
                                canCopy: false
                            )
                            .padding(.bottom, KitSpace.s)
                            if isDone {
                                KitRow(
                                    title: String(localized: "Copy"),
                                    action: { KitCopy.copy(controller.newPassword(), isSecret: true) }
                                )
                                .kitSegment(.last)
                            }
                        }
                        if rotation.canDraw {
                            KitRow(
                                title: sidecarText("burner_rotate_another"),
                                end: .go(),
                                action: { controller?.redrawPassword() }
                            )
                            .kitSegment(.last)
                        }
                    }
                }
            }
            if rotation.canDraw {
                KitSection {
                    rules
                }
            }
        } foot: {
            if isDone {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: onClose),
                    weight: .primary,
                    isFullWidth: true
                )
            } else {
                BurnerSaid(words: rotation.task.words(
                    unknown: sidecarText("burner_category_write_unknown"),
                    refused: CategoryWords.loginRefusal
                )) {
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                        primary: KitAction(
                            label: sidecarText("burner_category_rotate_password"),
                            isEnabled: rotation.canRotate
                        ) {
                            controller?.rotatePassword(
                                note: sidecarText("burner_rotate_password_note", CategoryWords.date(Date()))
                            )
                        },
                        isBusy: rotation.task.isRunning
                    )
                }
            }
        }
    }

    private var rules: some View {
        let on = Set([
            rotation.hasCapitals ? Rule.capitals : nil,
            rotation.hasDigits ? .digits : nil,
            rotation.hasSymbols ? .symbols : nil,
        ].compactMap { $0 })
        return KitFilters(
            options: [
                KitOption(id: Rule.capitals, label: sidecarText("burner_password_capitals")),
                KitOption(id: Rule.digits, label: sidecarText("burner_password_numbers")),
                KitOption(id: Rule.symbols, label: sidecarText("burner_password_symbols")),
            ],
            selected: on,
            onToggle: { rule in
                let next = on.symmetricDifference([rule])
                controller?.setPasswordRules(
                    length: rotation.length,
                    hasCapitals: next.contains(.capitals),
                    hasDigits: next.contains(.digits),
                    hasSymbols: next.contains(.symbols)
                )
            }
        )
    }
}

/// Where one login's address got mail from: a site that sold it shows here.
private struct CategoryUsesSheet: View {
    let shown: KitShown
    let domains: [String]
    let onClose: () -> Void
    let onRetry: () -> Void

    private struct Domain: Identifiable {
        let id: String
    }

    var body: some View {
        KitSheet(heading: sidecarText("burner_login_mail_from")) {
            KitSection {
                CategoryPart(shown: shown, empty: sidecarText("burner_no_mail"), onRetry: onRetry) {
                    KitRows(rows: domains.map(Domain.init)) { domain in
                        KitRow(title: burnerAddress(domain.id))
                    }
                }
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Done"), run: onClose),
                weight: .primary,
                isFullWidth: true
            )
        }
    }
}
