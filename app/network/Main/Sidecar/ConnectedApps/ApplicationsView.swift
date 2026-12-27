//
//  ApplicationsView.swift
//  URnetwork
//
//  Account > Connected apps > Applications you allowed: what may use the
//  person's account or their network's Sidecar without asking each time, such
//  as an assistant, what each may do, and the end of one. A Team's Owners and
//  Admins see everybody's, each with who allowed it.
//

import SwiftUI
import URnetworkSdk

struct ApplicationsView: View {
    var body: some View {
        SidecarDetailScreen(
            on: .signIn(ApplicationsController.init),
            detailId: { $0.pageId },
            // the question goes first, and one that is being sent stays
            canClose: { $0.end?.isWorking != true },
            onCloseDetail: { $0.closeApplication() }
        ) { screen, controller in
            ApplicationsList(screen: screen ?? ApplicationsScreen(), controller: controller)
                // what the person typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        } detail: { screen, controller in
            ApplicationPage(application: screen.application, end: screen.end, controller: controller)
        }
    }
}

private struct ApplicationsList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ApplicationsScreen
    let controller: ApplicationsController?

    @State private var query = ""

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("applications_empty"), failed: sidecarText("applications_failed")
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { application in
            KitRow(
                title: ApplicationsWords.name(application.name),
                supporting: ApplicationsWords.facts(application),
                end: .go(),
                isSelected: application.id == besideId,
                isWhole: true,
                action: { controller?.open(application) }
            )
            .privacySensitive()
        } head: {
            if screen.hasSearch {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("applications_search"))
                }
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 3, onRetry: { controller?.refresh() }) {
                if screen.rows.rows.isEmpty, !screen.query.isEmpty {
                    KitPageNote(sidecarText("applications_no_matches"))
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("applications_title"))
        .onChange(of: query) { controller?.search($0) }
        // one that was ended takes its page with it
        .onChange(of: screen.isGone) { isGone in
            if isGone {
                controller?.closeApplication()
            }
        }
    }
}

/// One application: whose name it is, what it may do, and its end.
private struct ApplicationPage: View {
    /// nil once it was ended, while that is said over the page
    let application: ApplicationsScreen.Application?
    let end: ApplicationsScreen.End?
    let controller: ApplicationsController?

    /// Nothing is left to say of one that is over.
    private var shownEnd: ApplicationsScreen.End? { end?.isOver == true ? nil : end }

    var body: some View {
        KitScreen(title: ApplicationsWords.name(application?.name ?? end?.name ?? "")) {
            if let application {
                KitSection(note: application.isRegistered ? nil : sidecarText("applications_own_name")) {
                    KitGroup { KitFacts(facts: ApplicationsWords.page(application)) }
                }
                if !application.scopeIds.isEmpty {
                    KitSection(title: sidecarText("applications_may")) {
                        KitGroup {
                            ForEach(application.scopeIds, id: \.self) { scopeId in
                                KitRow(title: ApplicationsWords.may(scopeId), isWhole: true)
                            }
                        }
                    }
                }
                KitSection {
                    KitButton(
                        action: KitAction(
                            label: String(localized: "Disconnect"), isDanger: true,
                            isEnabled: end == nil && controller != nil
                        ) { controller?.askEnd() },
                        weight: .secondary,
                        isFullWidth: true
                    )
                }
            }
        }
        .privacySensitive()
        .sidecarSheet(
            shownEnd,
            // what became of it is said, also over a question that the person put
            // away while it was being sent
            id: { "\($0.id) \(ApplicationsWords.phase($0))" },
            onClose: { end.map { controller?.close($0) } }
        ) { end in
            ApplicationEndSheet(end: end, controller: controller)
        }
        .onAppear(perform: closeWhatIsOver)
        .kitOnChange(of: end?.isOver) { _ in closeWhatIsOver() }
    }

    private func closeWhatIsOver() {
        if let end, end.isOver {
            KitAnnouncement.say(String(localized: "Done"))
            controller?.close(end)
        }
    }
}

private struct ApplicationEndSheet: View {
    let end: ApplicationsScreen.End
    let controller: ApplicationsController?

    var body: some View {
        if end.isDone || end.isRefused {
            KitSheet(heading: ApplicationsWords.name(end.name)) {
                KitSection {
                    ForEach(ApplicationsWords.outcome(end), id: \.self) { KitPlainText(text: $0) }
                }
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Done")) { controller?.close(end) },
                    weight: .primary,
                    isFullWidth: true
                )
            }
            .presentationDetents([.medium, .large])
        } else {
            SidecarQuestion(
                title: sidecarText("connections_disconnect_title", ApplicationsWords.name(end.name)),
                message: ApplicationsWords.question(end),
                confirm: KitAction(
                    label: end.stateId == SdkSidecarApplicationEndUnconfirmed
                        ? String(localized: "Try again") : String(localized: "Disconnect"),
                    isDanger: true
                ) { controller?.confirm(end) },
                isBusy: end.isWorking,
                onCancel: { controller?.close(end) }
            )
            .interactiveDismissDisabled(end.isWorking)
        }
    }
}

enum ApplicationsWords {
    /// What it calls itself. Never said to be checked.
    static func name(_ name: String) -> String {
        name.isEmpty ? sidecarText("applications_unnamed") : sidecarName(name)
    }

    /// Where allowing it sent the person, which it can't choose freely as it can
    /// its name; nil where that isn't known.
    static func goes(_ application: ApplicationsScreen.Application) -> String? {
        if application.addressTypeId == SdkSidecarApplicationAddressLoopback {
            return sidecarText("applications_from_computer")
        }
        guard !application.address.isEmpty else { return nil }
        return sidecarText(
            application.addressTypeId == SdkSidecarApplicationAddressApp ? "applications_from_app" : "applications_from",
            sidecarAddress(application.address)
        )
    }

    /// Under its name in the list.
    static func facts(_ application: ApplicationsScreen.Application) -> String? {
        KitRules.facts([goes(application), somebodyElse(application)])
    }

    /// On its page, each only where it is known.
    static func page(_ application: ApplicationsScreen.Application) -> [KitFact] {
        let facts: [(String, String?)] = [
            (String(localized: "Name"), name(application.name)),
            (sidecarText("burner_address_label"), goes(application)),
            (sidecarText("applications_allowed_by"), somebodyElse(application)),
            (sidecarText("applications_allowed_when"), application.allowedAt.map(day)),
            (sidecarText("applications_renewed_when"), application.renewedAt.map(day)),
        ]
        return facts.compactMap { label, value in value.map { KitFact(label: label, value: $0) } }
    }

    /// What it may do, in the consent page's own words. One that this app has no
    /// words for stands by its name.
    static func may(_ scopeId: String) -> String {
        switch scopeId {
        case "openid": return sidecarText("site_consent_scope_openid")
        case "offline_access": return sidecarText("site_consent_scope_offline_access")
        case "mcp:read": return sidecarText("site_consent_scope_mcp_read")
        case "mcp:fetch": return sidecarText("site_consent_scope_mcp_fetch")
        case "mcp:enclave": return sidecarText("site_consent_scope_mcp_enclave")
        default: return sidecarAddress(scopeId)
        }
    }

    // MARK: its end

    /// Which sheet it is: another one opens for what became of a question.
    static func phase(_ end: ApplicationsScreen.End) -> String {
        end.isWorking || end.stateId == SdkSidecarApplicationEndConfirm ? "ask" : end.stateId
    }

    /// Before it is ended, and again where no answer came: which one it is, by more
    /// than its own name, and whose.
    static func question(_ end: ApplicationsScreen.End) -> String {
        [
            end.stateId == SdkSidecarApplicationEndUnconfirmed ? sidecarText("applications_end_unconfirmed") : nil,
            end.address.isEmpty ? nil : sidecarAddress(end.address),
            end.isOwn || end.email.isEmpty
                ? sidecarText("applications_end_body")
                : sidecarText("applications_end_body_other", sidecarAddress(end.email)),
        ].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// What the end doesn't reach, or that it was refused.
    static func outcome(_ end: ApplicationsScreen.End) -> [String] {
        guard !end.isRefused else { return [sidecarText("applications_end_not_allowed")] }
        return end.remaining.map {
            sidecarText(
                "applications_end_until", sidecarAddress($0.address),
                $0.until?.formatted(date: .abbreviated, time: .shortened) ?? ""
            )
        } + (end.leavesEnclave ? [sidecarText("applications_end_enclave")] : [])
    }

    private static func somebodyElse(_ application: ApplicationsScreen.Application) -> String? {
        application.isOwn || application.email.isEmpty ? nil : sidecarAddress(application.email)
    }

    private static func day(_ at: Date) -> String { at.formatted(date: .abbreviated, time: .omitted) }
}
