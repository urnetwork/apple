//
//  RecordsDomainView.swift
//  URnetwork
//
//  The mail records of one domain (DESIGN-UI B21, B22): what it needs, its
//  records, and for the person's own domain its set up and its policy.
//

import SwiftUI
import URnetworkSdk

struct RecordsDomainView: View {
    let domain: String

    var body: some View {
        SidecarScreen(open: { RecordsController($0, domain: domain) }) { screen, controller in
            RecordsDomainPage(domain: domain, screen: screen, controller: controller)
        }
    }
}

private struct RecordsDomainPage: View {
    let domain: String
    let screen: RecordsScreen?
    let controller: RecordsController?

    @State private var confirmation: KitConfirmation?
    @State private var record: RecordsScreen.Record?
    @State private var query = ""

    private var shown: KitShown { screen?.shown ?? .loading }
    private var page: RecordsScreen.Page? { screen?.page }
    private var isBusy: Bool { screen?.isBusy == true }

    var body: some View {
        KitScreen(title: burnerAddress(domain)) {
            if let said = screen.flatMap({ RecordsWords.task($0.task) }) {
                KitNote(text: said)
                    .padding(.top, KitSpace.gap(.tight))
            }
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: sidecarText("burner_records_empty")),
                onRetry: { controller?.retry() }
            ) {
                if let screen, let page {
                    content(screen, page)
                } else {
                    KitSection {
                        KitMessage(text: sidecarText("burner_records_empty"))
                    }
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .burnerFoot(isShown: page?.canFix == true || screen?.canCheck == true) {
            foot
        }
        .kitConfirmation($confirmation)
        .modifier(RecordsSheets(screen: screen, controller: controller))
        .burnerSheet(record, onClose: { record = nil }) { RecordSheet(record: $0) }
        .sidecarSearch(query, in: controller) { controller?.searchRecords($0) }
    }

    @ViewBuilder
    private var foot: some View {
        if page?.canFix == true {
            KitButton(
                action: KitAction(label: sidecarText("burner_records_fix"), isEnabled: !isBusy) {
                    controller?.openFix()
                },
                weight: .primary,
                isFullWidth: true
            )
        } else {
            KitButton(
                action: KitAction(label: sidecarText("burner_records_check"), isEnabled: !isBusy) {
                    controller?.checkNow()
                },
                isFullWidth: true,
                isBusy: screen?.isChecking == true
            )
        }
    }

    @ViewBuilder
    private func content(_ screen: RecordsScreen, _ page: RecordsScreen.Page) -> some View {
        KitSection {
            KitNote(text: KitRules.facts([
                RecordsWords.prompt(page.domain),
                RecordsWords.checked(page.domain),
            ]) ?? "")
        }
        if let host = page.host, host.state != SdkSidecarMailHostStrict {
            KitSection {
                RecordsHostReview(host: host, isBusy: isBusy, controller: controller)
            }
        }
        if page.canChange, page.needsSetUp || page.canAddDelivery {
            KitSection {
                RecordsSetUp(page: page, isBusy: isBusy, controller: controller)
            }
        }
        if let policy = page.policy {
            KitSection {
                RecordsPolicyView(
                    policy: policy,
                    page: page,
                    screen: screen,
                    controller: controller,
                    confirmation: $confirmation
                )
            }
        }
        KitSection(title: sidecarText("burner_records_title")) {
            if page.canSearch {
                KitSearch(text: $query, label: sidecarText("burner_search_title"))
                    .padding(.bottom, KitSpace.gap(.tight))
            }
            if page.records.rows.isEmpty, !page.query.isEmpty {
                KitNote(text: sidecarText("burner_search_no_matches"))
            }
            KitRows(rows: page.records.rows) { record in
                row(record)
            }
            BurnerMore(edges: page.records.edges, count: page.records.rows.count) {
                controller?.loadMoreRecords()
            }
        }
        if !page.events.isEmpty {
            KitSection(title: sidecarText("burner_records_history")) {
                KitRows(rows: page.events) { event in
                    KitRow(
                        title: RecordsWords.purpose(event.purposeId).name,
                        supporting: RecordsWords.event(event),
                        end: event.happenedAt.map { .value(CategoryWords.date($0)) } ?? .none
                    )
                }
            }
        }
    }

    private func row(_ record: RecordsScreen.Record) -> some View {
        let purpose = RecordsWords.purpose(record.purposeId)
        let state = RecordsWords.state(record.stateId)
        let end: KitEnd
        switch record.stateId {
        case SdkSidecarMailRecordSet, SdkSidecarMailRecordNote:
            end = .go(state)
        case SdkSidecarMailRecordMissing, SdkSidecarMailRecordUnexpected:
            end = .chip(state, .caution)
        default:
            end = .chip(state)
        }
        return KitRow(title: purpose.name, supporting: purpose.does, end: end, action: { self.record = record })
    }
}

/// The mail host of the person's domain, to allow only after what that gives
/// is read whole.
private struct RecordsHostReview: View {
    let host: RecordsScreen.Host
    let isBusy: Bool
    let controller: RecordsController?

    var body: some View {
        switch host.state {
        case SdkSidecarMailHostLoading:
            KitSkeleton(count: 1)
        case SdkSidecarMailHostFailed:
            KitMessage(
                text: String(localized: "Couldn't load. Check your connection and try again."),
                action: KitAction(label: String(localized: "Retry")) { controller?.retry() },
                isInCard: true
            )
        case SdkSidecarMailHostReview:
            // words this build doesn't have are never agreed to
            let isKnown = host.disclosureId == SdkSidecarMailHostDisclosureWeak
            KitAttention(
                title: sidecarText("burner_records_policy_allow"),
                message: isKnown ? sidecarText("burner_records_policy_disclosure") : sidecarText("burner_unavailable"),
                command: host.name + "\n" + host.owner,
                actions: isKnown
                    ? [KitAction(label: String(localized: "Allow"), isEnabled: !isBusy) { controller?.allowHost(host.reviewId) }] : []
            )
        case SdkSidecarMailHostApproved:
            KitNote(text: sidecarText("burner_records_policy_allowed"))
        default:
            EmptyView()
        }
    }
}

private struct RecordsSetUp: View {
    let page: RecordsScreen.Page
    let isBusy: Bool
    let controller: RecordsController?

    @State private var withDelivery = false

    var body: some View {
        if page.needsSetUp {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: sidecarText("burner_records_delegate"))
                if page.canAddDelivery {
                    KitGroup {
                        KitRow(
                            title: sidecarText("burner_consent_mx"),
                            end: .toggle(isOn: withDelivery) { withDelivery = $0 }
                        )
                    }
                }
                KitButton(
                    action: KitAction(label: sidecarText("burner_records_setup"), isEnabled: !isBusy) {
                        controller?.setUp(page.domain.id, withDelivery: withDelivery && page.canAddDelivery)
                    },
                    weight: .primary,
                    isFullWidth: true
                )
            }
        } else {
            let purpose = RecordsWords.purpose(SdkSidecarMailRecordDelivery)
            KitGroup {
                KitRow(
                    title: purpose.name,
                    supporting: purpose.does,
                    end: .act(KitAction(label: String(localized: "Copy"), isEnabled: !isBusy) {
                        controller?.addDelivery(page.domain.id)
                    })
                )
            }
        }
    }
}

/// How the domain is protected from mail that fakes it: managed, or each step
/// approved.
private struct RecordsPolicyView: View {
    let policy: RecordsScreen.Policy
    let page: RecordsScreen.Page
    let screen: RecordsScreen
    let controller: RecordsController?
    @Binding var confirmation: KitConfirmation?

    @State private var isManaging = false
    /// Approve and copy was pressed, and its value hasn't come yet
    @State private var copiesStep = false
    /// the value that the pasteboard took
    @State private var copiedRecord = ""

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitNote(text: sidecarText("burner_records_policy"))
            if policy.isManaged || policy.isLeaving {
                managed
            } else if page.canChange {
                choice
            }
        }
        // once for each press. Not as a secret: it goes into public DNS, and the
        // way to the provider's page can take longer than a secret is kept
        .onChange(of: page.step?.record ?? "") { record in
            if copiesStep, !record.isEmpty {
                copiesStep = false
                copy(record)
            }
        }
    }

    private var managed: some View {
        KitGroup {
            KitRow(
                title: sidecarText("burner_records_managed", policy.stage),
                supporting: KitRules.facts([policy.since.map(burnerMoment), RecordsWords.hold(policy)])
            )
            if page.canStopManaging {
                let label = sidecarText("burner_records_stop")
                KitRow(
                    title: label,
                    end: .act(KitAction(label: label, isDanger: true, isEnabled: !screen.isBusy) {
                        confirmation = KitConfirmation(
                            title: label,
                            message: sidecarText("burner_records_replace_cname"),
                            action: KitAction(label: label, isDanger: true) {
                                controller?.stopManaging(page.domain.id)
                            }
                        )
                    })
                )
            }
        }
    }

    @ViewBuilder
    private var choice: some View {
        KitChoice(
            label: RecordsWords.purpose(SdkSidecarMailRecordPolicy).name,
            options: [
                KitOption(
                    id: false,
                    label: sidecarText("burner_records_approve"),
                    detail: sidecarText("burner_records_policy_note")
                ),
                KitOption(
                    id: true,
                    label: sidecarText("burner_records_manage"),
                    detail: sidecarText("burner_records_manage_note")
                ),
            ],
            selected: isManaging,
            onSelect: { isManaging = $0 }
        )
        KitButton(
            action: KitAction(label: String(localized: "Continue"), isEnabled: !screen.isBusy) {
                if isManaging {
                    controller?.manage(page.domain.id)
                } else {
                    controller?.protect(page.domain.id)
                }
            },
            isFullWidth: true
        )
        if !isManaging {
            step
        }
    }

    private func copy(_ record: String) {
        if KitCopy.copy(record) {
            copiedRecord = record
        }
    }

    /// The next step up of the policy, which the page finds by itself: exactly
    /// what changes, approved once, and its record copied. Nothing where there
    /// is none.
    @ViewBuilder
    private var step: some View {
        if let step = page.step {
            if step.isLoading {
                KitSkeleton(count: 1)
            } else if !step.record.isEmpty {
                KitAttention(
                    title: step.record == copiedRecord
                        ? sidecarText("burner_records_guided_done") : step.current + " → " + step.next,
                    command: step.owner + "\n" + step.record,
                    actions: [KitAction(label: String(localized: "Copy")) { copy(step.record) }]
                )
            } else if !step.id.isEmpty {
                KitAttention(
                    title: step.current + " → " + step.next,
                    message: step.next == "quarantine"
                        ? sidecarText("burner_records_guided_quarantine") : sidecarText("burner_records_guided_reject"),
                    command: step.owner,
                    actions: [
                        KitAction(
                            label: sidecarText("burner_records_guided_approve"),
                            isEnabled: !screen.isBusy && screen.act != SdkSidecarMailRecordsActStep
                        ) {
                            copiesStep = true
                            controller?.copyStep(step.id)
                        },
                        KitAction(label: String(localized: "Not now")) { controller?.closeStep() },
                    ]
                )
            }
        }
    }
}
