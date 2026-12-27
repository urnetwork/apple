//
//  NamePageView.swift
//  URnetwork
//
//  Account › Profile › Network name (DESIGN-UI N1): the name, what ties it to
//  the network, a claim of another one with X, and the claim of somebody on it.
//

import SwiftUI
import URnetworkSdk

struct NamePageView: View {
    let api: SdkApi
    let isNameGiven: Bool
    let open: (NamesRoute) -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .signIn { NamePageController($0, isPage: true) }) { screen, controller in
            NamePage(
                screen: screen ?? NamePageScreen(), controller: controller, api: api, isNameGiven: isNameGiven,
                open: open
            )
        }
    }
}

private struct NamePage: View {
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: NamePageScreen
    let controller: NamePageController?
    let api: SdkApi
    let isNameGiven: Bool
    let open: (NamesRoute) -> Void

    @State private var confirmation: KitConfirmation?
    @State private var isEditing = false

    private var isIdle: Bool { !screen.isWorking && controller != nil }

    var body: some View {
        KitScreen(title: sidecarText("name_title")) {
            KitRead(
                shown: screen.shown, words: NameWords.read, skeletonCount: 4, onRetry: { controller?.refresh() }
            ) {
                if !screen.hasSheet {
                    KitOutcome(
                        NameWords.error(screen.errorId, retryAt: screen.retryAt),
                        action: KitAction(label: sidecarText("dismiss")) { controller?.dismissError() }
                    )
                }
                if let notice = screen.notice {
                    NameNoticeSection(notice: notice, controller: controller, isIdle: isIdle, open: open)
                } else if let moved = screen.moved {
                    movedAway(moved)
                }
                name
                if !screen.labelHost.isEmpty {
                    KitSection(
                        title: sidecarText("name_label_title"),
                        action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(screen.labelHost) },
                        note: sidecarText("name_label_line")
                    ) {
                        KitGroup { KitCardText(text: screen.labelHost, isExact: true) }
                    }
                }
                claims
                if let address = screen.address {
                    addresses(address)
                }
                cases
            }
        }
        .kitConfirmation($confirmation)
        .sidecarSheet(
            screen.isClaiming ? screen : nil, id: { _ in "claim" }, onClose: { controller?.closeClaim() }
        ) { screen in
            NameClaimSheet(screen: screen, controller: controller, openRights: openRights)
        }
        .sidecarSheet(
            screen.handOver, id: { $0.name }, onClose: { controller?.closeHandOver() }
        ) { handOver in
            NameHandOverSheet(
                handOver: handOver, error: NameWords.error(screen.errorId, retryAt: screen.retryAt),
                isSending: screen.isWorking, controller: controller
            )
        }
        .sidecarSheet(
            screen.objection, id: { $0.name }, onClose: { controller?.closeObjection() }
        ) { objection in
            NameObjectionSheet(
                objection: objection, error: NameWords.error(screen.errorId, retryAt: screen.retryAt),
                isSending: screen.isWorking, controller: controller
            )
        }
        .signedInSheet(isPresented: $isEditing) {
            NetworkNameEditSheet(api: api, networkName: screen.name, isNameGiven: isNameGiven) {
                isEditing = false
                controller?.refresh()
            }
        }
        .onAppear(perform: settle)
        .kitOnChange(of: controller.map { ObjectIdentifier($0) }) { _ in settle() }
        .kitOnChange(of: screen.version) { _ in controller?.browser.follow(screen, controller) }
        // the default browser came back, in the build whose browser that is
        .onReceive(deepLinkRouter.$pendingNameReturn) { returned in
            if returned != nil {
                takeReturn()
            }
        }
    }

    private func settle() {
        controller?.whenRenamed { [weak deviceManager] in deviceManager?.takeNetworkName() }
        controller?.browser.follow(screen, controller)
        takeReturn()
    }

    /// It waits in the router until there is a controller to read it.
    private func takeReturn() {
        guard let controller, let returned = deepLinkRouter.consumeNameReturn() else { return }
        controller.take(returned: returned)
    }

    private func openRights() {
        controller?.closeClaim()
        open(.rights)
    }

    // MARK: the name

    private func movedAway(_ moved: NamePageScreen.Moved) -> some View {
        KitSection(title: sidecarText("name_moved_title", NameWords.name(moved.name), NameWords.day(moved.at))) {
            KitGroup {
                if moved.isRenameFree {
                    KitCardText(text: sidecarText("name_moved_free"))
                }
                if !screen.movedCaseId.isEmpty {
                    KitRow(
                        title: sidecarText("name_open_case"), supporting: sidecarText("name_moved_appeal"), end: .go(),
                        isWhole: true, action: { open(.nameCase(id: screen.movedCaseId)) }
                    )
                }
            }
        }
    }

    private var name: some View {
        KitSection {
            KitGroup {
                KitCardText(text: NameWords.name(screen.name), isLarge: true)
                if let binding = NameWords.binding(screen) {
                    KitRow(
                        title: binding, supporting: screen.handle.isEmpty ? nil : sidecarAddress(screen.handle),
                        isWhole: true
                    )
                }
                if screen.canAct {
                    KitRow(title: sidecarText("programs_edit"), end: .go(), isEnabled: isIdle) { isEditing = true }
                        .accessibilityIdentifier("acceptance.name.edit")
                }
            }
        }
    }

    // MARK: claiming one

    @ViewBuilder
    private var claims: some View {
        if let claim = screen.claim, let words = NameWords.claim(claim) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: words, supporting: NameWords.reason(claim.reasonId),
                        end: claim.canCancel
                            ? .act(KitAction(
                                label: sidecarText("name_claim_cancel"), isDanger: true, isEnabled: isIdle
                            ) { ask(cancelling: claim) })
                            : .none,
                        isWhole: true
                    )
                    if !claim.caseId.isEmpty {
                        KitRow(title: sidecarText("name_open_case"), end: .go()) {
                            open(.nameCase(id: claim.caseId))
                        }
                    }
                }
            }
        }
        if screen.canAct {
            if screen.canClaim {
                KitSection(note: sidecarText("name_claim_x_line")) {
                    KitButton(
                        action: KitAction(label: sidecarText("name_claim_x"), isEnabled: isIdle) {
                            controller?.openClaim()
                        },
                        isFullWidth: true
                    )
                    .accessibilityIdentifier("acceptance.name.claimWithX")
                }
            }
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("name_claim_rights"), supporting: sidecarText("name_claim_rights_line"),
                        end: .go(), isWhole: true, action: { open(.rights) }
                    )
                }
            }
        } else {
            KitPageNote(sidecarText("name_owner_only"))
        }
        if screen.canShowHandle {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("name_show_handle", sidecarAddress(screen.handle)),
                        supporting: sidecarText("name_show_handle_line"),
                        end: .toggle(isOn: screen.showsHandle) { controller?.setShowsHandle($0) },
                        isEnabled: isIdle, isWhole: true
                    )
                }
            }
        }
    }

    private func ask(cancelling claim: NamePageScreen.Claim) {
        confirmation = KitConfirmation(
            title: sidecarText("name_claim_cancel_title", NameWords.name(claim.name)),
            message: sidecarText("name_claim_cancel_line"),
            action: KitAction(label: sidecarText("name_claim_cancel"), isDanger: true) { controller?.cancel(claim) }
        )
    }

    // MARK: the public address

    private func addresses(_ address: NamePageScreen.Address) -> some View {
        KitSection(title: sidecarText("name_address_title")) {
            KitGroup {
                KitRow(
                    title: sidecarAddress(address.host), supporting: NameWords.address(address), end: act(on: address),
                    isWhole: true, titleLines: 2
                )
                ForEach(screen.retiring) { old in
                    KitRow(
                        title: sidecarAddress(old.host),
                        supporting: sidecarText("name_address_retiring", NameWords.day(old.until)), isWhole: true,
                        titleLines: 2
                    )
                    NameAddressesRow(host: old.host, open: open)
                }
            }
        }
    }

    /// Publishing and ending are asked first: neither can be taken back.
    private func act(on address: NamePageScreen.Address) -> KitEnd {
        if address.canPublish {
            return .act(KitAction(label: sidecarText("name_address_publish"), isEnabled: isIdle) {
                confirmation = KitConfirmation(
                    title: sidecarText("name_address_publish_title", sidecarAddress(address.host)),
                    message: sidecarText("name_address_publish_line"),
                    action: KitAction(label: sidecarText("name_address_publish")) { controller?.publish(address) }
                )
            })
        }
        if address.canEnd {
            return .act(KitAction(label: sidecarText("name_address_end"), isDanger: true, isEnabled: isIdle) {
                confirmation = KitConfirmation(
                    title: sidecarText("name_address_end_title", sidecarAddress(address.host)),
                    message: sidecarText("name_address_end_line"),
                    action: KitAction(label: sidecarText("name_address_end"), isDanger: true) {
                        controller?.end(address)
                    }
                )
            })
        }
        return .none
    }

    // MARK: cases

    @ViewBuilder
    private var cases: some View {
        if !screen.cases.isEmpty {
            KitSection(title: sidecarText("name_cases")) {
                KitRows(rows: screen.cases) { row in
                    KitRow(
                        title: NameWords.name(row.name), supporting: NameWords.row(row),
                        end: row.isWaiting
                            ? .goStatus(.caution, sidecarText("name_case_waits", NameWords.day(row.answerBy))) : .go(),
                        isWhole: true, action: { open(.nameCase(id: row.id)) }
                    )
                }
            }
        }
    }
}
