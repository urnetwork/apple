//
//  CloudSetupView.swift
//  URnetwork
//
//  A machine in the person's own cloud, a step at a time (DESIGN-UI CL1 to
//  CL9): the cloud, the account, what to make, where and how big with its
//  price over the button, and the making.
//

import SwiftUI
import URnetworkSdk

/// Where the setup leads.
struct CloudSetupLinks {
    let approvals: () -> Void
    /// the machines (CL10), at one of them, "" for all
    let machines: (_ machineId: String) -> Void
    /// the machine holds the storage now, and what the network keeps moves
    /// there (ST7)
    let moveStorage: () -> Void
    let back: () -> Void
}

struct CloudSetupView: View {
    let links: CloudSetupLinks

    private let purposeId: String
    @StateObject private var made: CloudMade

    /// `purposeId` is an SdkSidecarCloudFor*, `machineId` a machine that is
    /// being made, "" for a new one.
    init(purposeId: String, machineId: String, links: CloudSetupLinks) {
        self.purposeId = purposeId
        self.links = links
        _made = StateObject(wrappedValue: CloudMade(machineId))
    }

    var body: some View {
        SidecarScreen(open: { [purposeId, made] source in
            CloudSetupController(source, purposeId: purposeId, machineId: made.machineId)
        }) { screen, controller in
            CloudSetupPage(screen: screen ?? CloudSetupScreen(), controller: controller, links: links)
                .modelTiersSheet(isNeeded: screen?.needsTiers == true) { controller?.cancelCreate() }
                .onChange(of: making(screen)) { made.machineId = $0 ?? made.machineId }
        }
    }

    /// The machine that is being made, "" for none, nil while that isn't
    /// known.
    private func making(_ screen: CloudSetupScreen?) -> String? {
        guard let screen else { return nil }
        return screen.stepId == SdkSidecarCloudSetupMaking ? screen.machine?.id ?? "" : ""
    }
}

/// The machine that a page makes, by which a new controller goes on with it.
/// It is read where a page opens, off the main actor.
private final class CloudMade: ObservableObject, @unchecked Sendable {
    private let lock = NSLock()
    private var id: String

    init(_ id: String) {
        self.id = id
    }

    var machineId: String {
        get { lock.withLock { id } }
        set { lock.withLock { id = newValue } }
    }
}

private struct CloudSetupPage: View {
    let screen: CloudSetupScreen
    let controller: CloudSetupController?
    let links: CloudSetupLinks

    private var isMade: Bool {
        screen.stepId == SdkSidecarCloudSetupMaking || screen.stepId == SdkSidecarCloudSetupDone
    }

    var body: some View {
        KitScreen(title: CloudWords.title(step: screen.stepId), menu: menu) {
            if let notice = screen.notice {
                KitSection {
                    KitMessage(
                        text: CloudWords.setupNotice(
                            notice, cloudId: screen.left.cloudId.isEmpty ? screen.choice.cloudId : screen.left.cloudId
                        ),
                        action: KitAction(label: sidecarText("dismiss")) { controller?.dismissNotice() },
                        isInCard: true
                    )
                }
            }
            CloudLeftGroup(left: screen.left)
            // a machine that is made is shown whatever became of the list of
            // clouds
            if isMade {
                CloudMaking(screen: screen, controller: controller, links: links)
            } else if screen.isTestVersion {
                KitSection {
                    KitMessage(text: sidecarText("cloud_setup_test_version"))
                }
            } else {
                KitRead(
                    shown: screen.shown,
                    words: .page(
                        empty: sidecarText("cloud_setup_unavailable"),
                        failed: sidecarText("cloud_setup_unavailable"),
                        notAllowed: sidecarText("cloud_setup_not_here")
                    ),
                    skeletonCount: 2,
                    onRetry: { controller?.refresh() }
                ) {}
                    .padding(.top, KitSpace.gap(.block))
                if screen.shown.body == .content {
                    step
                }
            }
            ForEach(Array(CloudWords.notes(screen).enumerated()), id: \.offset) { _, note in
                KitPageNote(note)
            }
        }
        .kitFoot(isShown: screen.foot != nil) {
            CloudSetupFoot(screen: screen, controller: controller, links: links)
        }
        // Back goes a step back until the first
        .navigationBarBackButtonHidden(screen.canGoBack)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if screen.canGoBack {
                    Button {
                        controller?.back()
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                }
            }
        }
    }

    private var menu: [KitAction] {
        screen.stepId == SdkSidecarCloudSetupCloud
            ? [KitAction(label: sidecarText("cloud_machines_title")) { links.machines("") }] : []
    }

    @ViewBuilder
    private var step: some View {
        switch screen.stepId {
        case SdkSidecarCloudSetupAccount: CloudAccountStep(screen: screen, controller: controller)
        case SdkSidecarCloudSetupKind: CloudKindStep(screen: screen, controller: controller)
        case SdkSidecarCloudSetupPlace: CloudPlaceStep(screen: screen, controller: controller)
        default:
            ForEach(screen.offers) { offer in
                KitSection(note: CloudWords.about(offer)) {
                    KitGroup {
                        KitRow(
                            title: CloudWords.name(offer.id),
                            supporting: KitRules.facts(offer.kindIds.map(CloudWords.kind)),
                            end: .go()
                        ) { controller?.choose(offer) }
                    }
                }
            }
        }
    }
}

/// CL2: what Google will ask for, then the projects of the account.
private struct CloudAccountStep: View {
    @State private var search = ""

    let screen: CloudSetupScreen
    let controller: CloudSetupController?

    /// from how many projects there is a search
    private static let searchCount = 13

    var body: some View {
        if let projects = screen.projects {
            if Self.searchCount <= screen.projectCount || !search.isEmpty {
                KitSearch(text: $search, label: sidecarText("cloud_project_search"))
                    .padding(.top, KitSpace.gap(.block))
                    .onChange(of: search) { controller?.searchProjects($0) }
            }
            if projects.isEmpty {
                KitSection {
                    KitMessage(
                        text: search.isEmpty ? sidecarText("cloud_projects_none") : sidecarText("cloud_projects_no_match")
                    )
                }
            } else {
                KitSection(note: projects.count < screen.projectCount ? sidecarText("cloud_projects_more") : nil) {
                    KitRows(rows: projects) { project in
                        KitRow(
                            title: project.name.isEmpty ? project.id : project.name,
                            supporting: about(project),
                            end: screen.actId.isEmpty ? .go() : .none,
                            isEnabled: !project.isBillingOff && screen.actId.isEmpty
                        ) { controller?.choose(project) }
                    }
                }
            }
        } else {
            if screen.accountName.isEmpty {
                KitPageNote(sidecarText("cloud_google_asks"))
                KitPageNote(sidecarText("cloud_key_keeps"))
            } else {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: screen.accountName,
                            supporting: sidecarText("cloud_project"),
                            end: .act(KitAction(label: String(localized: "Change")) { controller?.signIn() })
                        )
                    }
                }
            }
            if !screen.canSignIn {
                KitSection {
                    KitMessage(text: sidecarText("cloud_error_no_browser"), isInCard: true)
                }
            }
        }
    }

    private func about(_ project: CloudSetupScreen.Project) -> String? {
        if project.isBillingOff { return sidecarText("cloud_project_no_billing") }
        return project.name.isEmpty || project.name == project.id ? nil : sidecarAddress(project.id)
    }
}

/// CL4: the kinds, each with what its cloud can see of it, and whether it
/// holds the network's storage.
private struct CloudKindStep: View {
    let screen: CloudSetupScreen
    let controller: CloudSetupController?

    var body: some View {
        if let offer = screen.offer {
            KitSection {
                KitGroup {
                    ForEach(offer.kindIds, id: \.self) { kindId in
                        KitRow(
                            title: CloudWords.kind(kindId),
                            supporting: CloudWords.sees(kindId, cloudId: offer.id),
                            end: .choice(isChosen: kindId == screen.choice.kindId),
                            isWhole: true
                        ) { controller?.chooseKind(kindId) }
                    }
                }
            }
            if screen.canHoldStore, !screen.choice.kindId.isEmpty,
               screen.choice.kindId != SdkSidecarCloudKindAgentsEnclave {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("cloud_store_switch"),
                            supporting: sidecarText("cloud_store_line"),
                            end: .toggle(isOn: screen.choice.holdsStore) { controller?.setHoldsStore($0) },
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}

/// CL5: where and how big, a row each.
private struct CloudPlaceStep: View {
    private enum Pick: String {
        case region, size, disk
    }

    @State private var pick: Pick?

    let screen: CloudSetupScreen
    let controller: CloudSetupController?

    var body: some View {
        let isFree = screen.actId.isEmpty && controller != nil
        let region = screen.regions.first { $0.id == screen.choice.regionId }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("cloud_region"),
                    supporting: region.flatMap { CloudWords.facts($0) },
                    end: .go(
                        screen.choice.regionId.isEmpty
                            ? sidecarText("cloud_choose") : sidecarAddress(screen.choice.regionId)
                    ),
                    isEnabled: isFree
                ) { pick = .region }
                KitRow(
                    title: sidecarText("storage_move_size"),
                    end: .go(CloudWords.size(screen.choice.sizeId)),
                    isEnabled: isFree
                ) { pick = .size }
                KitRow(
                    title: sidecarText("cloud_disk"),
                    end: .go(CloudWords.disk(screen.choice.diskGib)),
                    isEnabled: isFree
                ) { pick = .disk }
            }
        }
        .sidecarSheet(pick, id: \.rawValue, onClose: { pick = nil }) { sheet($0) }
        if let price = screen.price {
            let parts = CloudWords.parts(of: price)
            if !parts.isEmpty {
                KitSection(title: sidecarText("cloud_cost")) {
                    KitGroup { KitFacts(facts: parts) }
                }
            }
        }
    }

    @ViewBuilder
    private func sheet(_ pick: Pick) -> some View {
        switch pick {
        case .region:
            CloudPickSheet(
                heading: sidecarText("cloud_region"),
                values: screen.regions.map(\.id),
                chosen: screen.choice.regionId,
                words: { sidecarAddress($0) },
                about: { regionId in
                    screen.regions.first { $0.id == regionId }.flatMap { CloudWords.facts($0) }
                },
                onPick: { controller?.chooseRegion($0) },
                onClose: { self.pick = nil }
            ) {
                if screen.canCompare, !screen.regions.contains(where: { $0.hourNanoUsd != 0 }) {
                    CloudCompareRegions(screen: screen, controller: controller)
                }
            }
        case .size:
            CloudPickSheet(
                heading: sidecarText("storage_move_size"),
                values: screen.offer?.sizeIds ?? [],
                chosen: screen.choice.sizeId,
                words: CloudWords.size,
                onPick: { controller?.chooseSize($0) },
                onClose: { self.pick = nil }
            )
        case .disk:
            CloudPickSheet(
                heading: sidecarText("cloud_disk"),
                values: CloudWords.disks(set: screen.choice.diskGib),
                chosen: screen.choice.diskGib,
                words: CloudWords.disk,
                onPick: { controller?.setDisk($0) },
                onClose: { self.pick = nil }
            )
        }
    }
}

/// The compare asks each region for its time, which the cloud sees: it says so
/// and waits for the tap.
private struct CloudCompareRegions: View {
    let screen: CloudSetupScreen
    let controller: CloudSetupController?

    var body: some View {
        let isFailed = !screen.regionsShown.errorId.isEmpty || screen.regionsShown.canRetry
        KitNote(text: isFailed ? sidecarText("cloud_region_unavailable") : sidecarText("cloud_region_connection"))
        KitButton(
            action: KitAction(label: sidecarText("cloud_region_compare"), isEnabled: controller != nil) {
                controller?.compareRegions()
            },
            weight: .secondary, isFullWidth: true, isBusy: screen.isComparing
        )
    }
}

/// CL3, CL6, CL7 and CL9: the making, what it waits for, and what was made.
private struct CloudMaking: View {
    let screen: CloudSetupScreen
    let controller: CloudSetupController?
    let links: CloudSetupLinks

    var body: some View {
        if let machine = screen.machine {
            if screen.isWaitingForConsole {
                KitSection {
                    KitAttention(
                        title: sidecarText("cloud_waits_console"), message: sidecarText("cloud_waits_console_line"),
                        actions: [KitAction(label: sidecarText("cloud_console_open_again"), isEnabled: controller != nil) {
                            controller?.openConsoleAgain()
                        }]
                    )
                }
                if screen.canPasteLink {
                    CloudLinkHandIn(errorId: screen.linkErrorId) { controller?.setConsoleLink($0) }
                }
            }
            if screen.isWaitingForApproval {
                KitSection {
                    KitAttention(
                        title: sidecarText("cloud_waits_approval"),
                        actions: [KitAction(label: sidecarText("other_device_review"), run: links.approvals)]
                    )
                }
            }
            if machine.stateId == SdkSidecarCloudMachineFailed {
                KitSection {
                    KitMessage(
                        text: CloudWords.error(machine.errorId, text: machine.errorText, cloudId: machine.cloudId),
                        isInCard: true
                    )
                }
            }
            if screen.stepId == SdkSidecarCloudSetupMaking {
                KitSection {
                    KitGroup {
                        ForEach(screen.makes) { make in
                            KitRow(title: CloudWords.make(make.id), end: CloudWords.makeState(make.stateId))
                        }
                    }
                }
            }
            KitSection {
                KitGroup { KitFacts(facts: CloudWords.facts(machine)) }
            }
            if screen.stepId == SdkSidecarCloudSetupDone {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("site_manage"), end: .go()) { links.machines(machine.id) }
                    }
                }
            }
        } else {
            KitSection {
                KitMessage(text: sidecarText("cloud_state_creating"))
            }
        }
    }
}

/// The one act of the step, with the price over the button that agrees to it.
private struct CloudSetupFoot: View {
    let screen: CloudSetupScreen
    let controller: CloudSetupController?
    let links: CloudSetupLinks

    var body: some View {
        switch screen.foot {
        case .waiting:
            KitButton(
                action: KitAction(label: String(localized: "Cancel")) { controller?.cancelSignIn() },
                weight: .secondary, isFullWidth: true
            )
        case .account: account
        case .kind:
            button(KitAction(
                label: String(localized: "Continue"), isEnabled: !screen.choice.kindId.isEmpty
            ) { controller?.next() })
        case .place: place
        case .failed(let canTryAgain): failed(canTryAgain: canTryAgain)
        case .done: done
        case nil: EmptyView()
        }
    }

    @ViewBuilder
    private var account: some View {
        if screen.accountName.isEmpty {
            button(KitAction(label: sidecarText("cloud_step_account"), isEnabled: screen.canSignIn) {
                controller?.signIn()
            })
        } else {
            button(KitAction(label: String(localized: "Continue")) { controller?.next() })
        }
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            KitNote(text: CloudWords.price(screen))
            if let price = screen.price {
                KitPageNote(CloudWords.pricesDate(price, cloudId: screen.choice.cloudId))
            }
            if screen.price == nil, screen.priceShown.canRetry {
                KitButton(
                    action: KitAction(label: String(localized: "Retry")) { controller?.refreshPrice() },
                    weight: .secondary, isFullWidth: true
                )
            } else {
                KitButton(
                    action: KitAction(
                        label: String(localized: "Create"), isEnabled: screen.price != nil && controller != nil
                    ) {
                        if let price = screen.price {
                            controller?.create(price)
                        }
                    },
                    weight: .primary, isFullWidth: true, isBusy: !screen.actId.isEmpty
                )
            }
        }
    }

    @ViewBuilder
    private func failed(canTryAgain: Bool) -> some View {
        let delete = KitAction(label: sidecarText("cloud_delete_made"), isDanger: true) { controller?.deleteMade() }
        let isDeleting = screen.actId == SdkSidecarCloudSetupActDelete
        if canTryAgain {
            KitButtonPair(
                secondary: delete,
                primary: KitAction(label: CloudWords.tryAgain(screen)) { controller?.tryAgain() },
                isSecondaryBusy: isDeleting
            )
        } else {
            KitButton(action: delete, weight: .secondary, isFullWidth: true, isBusy: isDeleting)
        }
    }

    @ViewBuilder
    private var done: some View {
        let done = KitAction(label: String(localized: "Done"), run: links.back)
        if screen.machine?.holdsStore == true || screen.choice.holdsStore {
            KitButtonPair(
                secondary: done,
                primary: KitAction(label: sidecarText("storage_move_title"), run: links.moveStorage)
            )
        } else {
            button(done)
        }
    }

    private func button(_ action: KitAction) -> some View {
        KitButton(action: action, weight: .primary, isFullWidth: true)
    }
}
