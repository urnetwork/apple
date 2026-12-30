//
//  CalendarAddSheet.swift
//  URnetwork
//
//  Adding a calendar, one sheet for all of its steps: what kind it is, how to
//  reach it, whose key that is, and which one under what name. The sdk says
//  which step comes next. Leaving the sheet lets go of the password, and
//  nothing is written before the last button.
//

import SwiftUI
import URnetworkSdk

struct CalendarAddSheet: View {
    /// for as long as the sheet is open, so that a step back finds what was
    /// typed
    @StateObject private var entry = SecretEntry()
    @State private var address: String
    @State private var username: String
    @State private var name = ""

    let add: CalendarsScreen.Add
    let isSaving: Bool
    let controller: CalendarsController?
    let openConnectedServices: () -> Void

    init(
        add: CalendarsScreen.Add,
        isSaving: Bool,
        controller: CalendarsController?,
        openConnectedServices: @escaping () -> Void
    ) {
        self.add = add
        self.isSaving = isSaving
        self.controller = controller
        self.openConnectedServices = openConnectedServices
        _address = State(initialValue: add.address)
        _username = State(initialValue: add.username)
    }

    private var heading: String {
        add.isSetAgain ? sidecarText("calendar_row_set_again") : sidecarText("calendar_add")
    }

    var body: some View {
        step
            .secretForm()
            // the password went with the page's stop
            .onChange(of: add.hasSecret) { hasSecret in
                if !hasSecret {
                    entry.clear()
                }
            }
            .kitOnChange(of: add.formId) { _ in
                address = add.address
                username = add.username
                entry.clear()
            }
            .onDisappear { entry.clear() }
            .sheetWaits(isSaving)
    }

    @ViewBuilder
    private var step: some View {
        switch add.stepId {
        case SdkSidecarCalendarStepForm:
            forms
        case SdkSidecarCalendarStepKey:
            key
        case SdkSidecarCalendarStepReview:
            review
        default:
            if add.formId == SdkSidecarCalendarFormGoogle || add.formId == SdkSidecarCalendarFormMicrosoft {
                accounts
            } else {
                details
            }
        }
    }

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel")) { controller?.closeAdd() }
    }

    private var back: KitAction {
        KitAction(label: String(localized: "Back"), isEnabled: !isSaving) { controller?.back() }
    }

    // MARK: what kind it is

    private var forms: some View {
        KitSheet(heading: heading) {
            KitSection(title: sidecarText("calendar_add_form_title")) {
                KitGroup {
                    ForEach(add.formIds, id: \.self) { id in
                        KitRow(
                            title: CalendarsWords.form(id),
                            supporting: CalendarsWords.formNote(id),
                            end: .go(),
                            isWhole: true,
                            action: { controller?.chooseForm(id) }
                        )
                    }
                }
            }
        } foot: {
            KitButton(action: cancel, isFullWidth: true)
        }
    }

    // MARK: how to reach it

    private var isIcs: Bool { add.formId == SdkSidecarCalendarFormIcs }

    private var canCheck: Bool {
        guard controller != nil, !add.isChecking, add.hasSecret || !entry.isEmpty else { return false }
        return isIcs || (!Self.isBlank(address) && !Self.isBlank(username))
    }

    private static func isBlank(_ text: String) -> Bool { !text.contains { !$0.isWhitespace } }

    private var details: some View {
        KitSheet(heading: heading) {
            CalendarAddError(add: add)
            if !isIcs {
                BotFormField(
                    label: sidecarText("calendar_add_server"), value: address, kind: .name,
                    note: sidecarText("calendar_add_server_note"), isEnabled: !add.isChecking
                ) { address = $0 }
                    .padding(.top, KitSpace.gap(.block))
                BotFormField(
                    label: String(localized: "Username"), value: username, kind: .name, isEnabled: !add.isChecking
                ) { username = $0 }
                    .padding(.top, KitSpace.gap(.block))
            }
            SecretField(
                label: isIcs ? sidecarText("calendar_add_address") : sidecarText("calendar_add_password"),
                entry: entry,
                note: isIcs ? sidecarText("calendar_add_address_note") : sidecarText("calendar_add_password_note"),
                isEnabled: !add.isChecking,
                hasEye: true
            )
            .padding(.top, KitSpace.gap(.block))
            connection
            checking
        } foot: {
            KitButtonPair(
                secondary: add.isSetAgain ? cancel : back,
                primary: KitAction(label: String(localized: "Continue"), isEnabled: canCheck) {
                    controller?.check(
                        address: address, username: username, secret: entry.isEmpty ? nil : entry.bytes()
                    )
                },
                isBusy: add.isChecking
            )
        }
    }

    /// Through the network unless the person says otherwise: it is never
    /// chosen for them.
    @ViewBuilder
    private var connection: some View {
        if add.canChooseConnection {
            KitSection(title: sidecarText("calendar_add_over_title")) {
                KitGroup {
                    way(
                        sidecarText("calendar_add_over_network"),
                        note: sidecarText("calendar_add_over_network_note"), isOwn: false
                    )
                    way(
                        sidecarText("calendar_add_over_device"),
                        note: sidecarText("calendar_add_over_device_note"), isOwn: true
                    )
                }
            }
        }
    }

    private func way(_ title: String, note: String, isOwn: Bool) -> some View {
        KitRow(
            title: title,
            supporting: note,
            end: .choice(isChosen: add.isOwnConnection == isOwn),
            isEnabled: !add.isChecking,
            isWhole: true,
            action: { controller?.setOwnConnection(isOwn) }
        )
    }

    @ViewBuilder
    private var checking: some View {
        if add.isChecking {
            KitPageNote(sidecarText("calendar_add_checking"))
                .onAppear { KitAnnouncement.say(sidecarText("calendar_add_checking")) }
        }
    }

    private var accounts: some View {
        KitSheet(heading: CalendarsWords.form(add.formId)) {
            CalendarAddError(add: add)
            KitSection(title: add.accounts.isEmpty ? nil : sidecarText("calendar_add_account_title")) {
                KitRead(
                    shown: add.accountsShown,
                    words: .page(
                        empty: sidecarText("calendar_add_account_none"), failed: sidecarText("connections_failed")
                    ),
                    skeletonCount: 1,
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {
                    if add.accounts.isEmpty {
                        KitMessage(text: sidecarText("calendar_add_account_none"), isInCard: true)
                    } else {
                        KitRows(rows: add.accounts) { account in
                            KitRow(
                                title: account.label,
                                supporting: account.accountName.isEmpty ? nil : sidecarAddress(account.accountName),
                                end: .choice(isChosen: account.id == add.accountId),
                                isEnabled: !add.isChecking,
                                action: { controller?.choose(account) }
                            )
                        }
                    }
                }
            }
            checking
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("settings_connected_services"), end: .go(), action: openConnectedServices
                    )
                }
            }
        } foot: {
            KitButtonPair(
                secondary: back,
                primary: KitAction(label: String(localized: "Continue"), isEnabled: add.canCheck) {
                    controller?.check()
                },
                isBusy: add.isChecking
            )
        }
    }

    // MARK: whose key that is

    private var key: some View {
        KitSheet(heading: sidecarText("calendar_add_key_title"), request: AnyHashable(add.key)) {
            KitPageNote(sidecarText("calendar_add_key_note", sidecarName(add.host)))
            KitSection {
                KitCode(text: CalendarsWords.key(add.key))
            }
            checking
        } foot: {
            KitButtonPair(
                secondary: back,
                primary: KitAction(label: sidecarText("calendar_add_key_confirm"), needsAll: true) {
                    controller?.confirm(key: add.key)
                },
                isBusy: add.isChecking
            )
        }
    }

    // MARK: which one, and under what name

    private var review: some View {
        KitSheet(heading: heading) {
            CalendarAddError(add: add)
            KitSection(title: sidecarText("calendar_add_found_title")) {
                KitRows(rows: add.found) { found in
                    KitRow(
                        title: found.name.isEmpty ? add.host : found.name,
                        supporting: CalendarsWords.found(found),
                        end: .choice(isChosen: found.id == add.foundId),
                        isEnabled: !isSaving,
                        isWhole: true,
                        action: { controller?.choose(found) }
                    )
                }
            }
            if add.isSetAgain {
                KitSection {
                    KitGroup {
                        KitFacts(facts: [KitFact(label: String(localized: "Name"), value: add.label)])
                    }
                }
            } else if !add.foundId.isEmpty {
                BotFormField(
                    label: String(localized: "Name"), value: name, kind: .name,
                    note: CalendarsWords.labelNote(add, typed: name), hint: add.label, isEnabled: !isSaving
                ) {
                    name = $0
                    controller?.setName($0)
                }
                .padding(.top, KitSpace.gap(.block))
            }
            if add.canBeDefault {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("calendar_add_default"),
                            end: .toggle(isOn: add.isDefault) { controller?.setAddDefault($0) },
                            isEnabled: !isSaving
                        )
                    }
                }
            }
            KitPageNote(CalendarsWords.reach(add.reachId))
            if let over = CalendarsWords.over(add.overId, isOwn: add.isOwnConnection) {
                KitPageNote(over)
            }
            if !add.hosts.isEmpty {
                KitPageNote(sidecarText(
                    "calendar_add_hosts", add.hosts.map(sidecarName).formatted(.list(type: .and))
                ))
            }
        } foot: {
            KitButtonPair(
                secondary: back,
                primary: KitAction(
                    label: add.isSetAgain ? String(localized: "Save") : sidecarText("add"), isEnabled: add.canSave
                ) { controller?.save() },
                isBusy: isSaving
            )
        }
    }
}

/// Why the last try was refused.
private struct CalendarAddError: View {
    let add: CalendarsScreen.Add

    var body: some View {
        if let words = CalendarsWords.error(add.errorId, formId: add.formId) {
            KitNote(text: words, tone: .danger)
                .padding(.top, KitSpace.gap(.block))
                .onAppear { KitAnnouncement.say(words) }
                .onChange(of: words) { KitAnnouncement.say($0) }
        }
    }
}
