//
//  NameCaseView.swift
//  URnetwork
//
//  A case about a name (DESIGN-UI N5): where it is, what both sides see, what
//  was written, the decision, and the field to answer or appeal.
//

import SwiftUI
import URnetworkSdk

struct NameCaseView: View {
    let caseId: String

    var body: some View {
        SidecarScreen(pageId: caseId, on: .signIn { NameCaseController($0, caseId: caseId) }) { screen, controller in
            NameCasePage(screen: screen ?? NameCaseScreen(), controller: controller)
        }
        .id(caseId)
    }
}

private struct NameCasePage: View {
    let screen: NameCaseScreen
    let controller: NameCaseController?

    @State private var confirmation: KitConfirmation?
    @State private var query = ""

    private var isIdle: Bool { !screen.isWorking && controller != nil }
    private var isHolder: Bool { screen.roleId == SdkSidecarNameCaseRoleHolder }

    var body: some View {
        KitScreen(title: screen.name.isEmpty ? "" : sidecarText("name_case_title", NameWords.name(screen.name))) {
            KitRead(
                shown: screen.shown, words: words, skeletonCount: 4, onRetry: { controller?.refresh() }
            ) {
                KitOutcome(NameWords.error(screen.errorId))
                about
                if !screen.links.isEmpty {
                    KitSection(title: sidecarText("name_case_links")) {
                        KitGroup { NameLinkRows(links: screen.links) }
                    }
                }
                if !screen.profileToken.isEmpty {
                    KitSection(
                        title: sidecarText("name_case_token_title"),
                        action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(screen.profileToken) },
                        note: sidecarText("name_case_token_line")
                    ) {
                        KitGroup { KitCardText(text: screen.profileToken, isCode: true) }
                    }
                }
                entries
                if let decision = screen.decision {
                    NameDecisionSection(title: sidecarText("name_case_decision"), decision: decision)
                }
                if let appeal = screen.appeal {
                    appealed(appeal)
                }
                if screen.writesId != SdkSidecarNameWritesNone {
                    NameCaseWriting(screen: screen, controller: controller, isIdle: isIdle)
                }
                acts
            }
        }
        .kitConfirmation($confirmation)
        .kitOnChange(of: query) { controller?.search($0) }
    }

    private var words: KitReadWords {
        .page(
            empty: sidecarText("name_case_none"),
            failed: String(localized: "Couldn't load. Check your connection and try again."),
            unavailable: sidecarText("name_case_none"), notAllowed: sidecarText("name_case_none")
        )
    }

    private var about: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: NameWords.state(
                        screen.stateId, isHolder: isHolder, answerBy: screen.answerBy, decideBy: screen.decideBy
                    ) ?? NameWords.kind(screen.kindId) ?? "",
                    supporting: NameWords.ground(
                        screen.groundId, mark: screen.mark, office: screen.office, number: screen.number
                    ),
                    isWhole: true
                )
            }
        }
    }

    // MARK: what was written

    /// A long case stands under its stages, and a very long one can be searched.
    @ViewBuilder
    private var entries: some View {
        if screen.sizeId == SdkSidecarNameSizeLarge {
            KitSection {
                KitSearch(text: $query, label: sidecarText("name_case_search"))
            }
            if screen.entries.isEmpty {
                KitPageNote(sidecarText("repo_access_no_match"))
            }
        }
        ForEach(screen.entries) { entry in
            KitSection(title: NameWords.heading(entry, sizeId: screen.sizeId)) {
                NameEntryCard(entry: entry)
            }
        }
    }

    @ViewBuilder
    private func appealed(_ appeal: NameCaseScreen.Appeal) -> some View {
        KitSection(title: sidecarText("name_case_appeal")) {
            KitGroup {
                KitRow(title: NameWords.by(appeal.byId), supporting: appeal.at.map { sidecarWhen($0) })
                if !appeal.text.isEmpty {
                    KitCardText(text: NameWords.name(appeal.text), isExact: true)
                }
            }
        }
        if let decision = appeal.decision {
            NameDecisionSection(title: nil, decision: decision)
        }
    }

    // MARK: what the person can do beside writing

    @ViewBuilder
    private var acts: some View {
        if screen.canTake {
            KitSection {
                KitButton(
                    action: KitAction(
                        label: sidecarText("name_case_take", NameWords.name(screen.name)), isEnabled: isIdle, run: askTake
                    ),
                    weight: .primary, isFullWidth: true
                )
            }
        } else if let takeBy = screen.takeBy {
            KitPageNote(sidecarText("name_case_take_by", NameWords.name(screen.name), NameWords.day(takeBy)))
        }
        if screen.canExtend || screen.canWithdraw {
            KitSection {
                KitGroup {
                    if screen.canExtend {
                        KitRow(title: sidecarText("name_case_extend"), isEnabled: isIdle) { controller?.extend() }
                    }
                    if screen.canWithdraw {
                        KitRow(
                            title: sidecarText("name_case_withdraw"), isEnabled: isIdle, isDanger: true,
                            action: askWithdraw
                        )
                    }
                }
            }
        }
    }

    private func askTake() {
        confirmation = KitConfirmation(
            title: sidecarText("name_case_take_title", NameWords.name(screen.name)),
            message: sidecarText("name_case_take_line"),
            action: KitAction(label: sidecarText("name_case_take", NameWords.name(screen.name))) { controller?.take() }
        )
    }

    private func askWithdraw() {
        confirmation = KitConfirmation(
            title: sidecarText("name_case_withdraw_title", NameWords.name(screen.name)),
            message: sidecarText("name_case_withdraw_line"),
            action: KitAction(label: sidecarText("name_case_withdraw"), isDanger: true) { controller?.withdraw() }
        )
    }
}

/// Who wrote it, when, what it is, and its text, as text.
private struct NameEntryCard: View {
    let entry: NameCaseScreen.Entry

    var body: some View {
        KitGroup {
            KitRow(
                title: NameWords.by(entry.byId),
                supporting: KitRules.facts([NameWords.entry(entry.kindId), entry.at.map { sidecarWhen($0) }]),
                isWhole: true
            )
            if !entry.text.isEmpty {
                KitCardText(text: NameWords.name(entry.text), isExact: true)
            }
            NameLinkRows(links: entry.links)
        }
        .privacySensitive()
    }
}

private struct NameDecisionSection: View {
    let title: String?
    let decision: NameCaseScreen.Decision

    var body: some View {
        KitSection(title: title) {
            KitGroup {
                KitCardText(text: lines.joined(separator: "\n"), isLarge: true)
                if !decision.reason.isEmpty {
                    KitCardText(text: NameWords.name(decision.reason), isExact: true)
                }
            }
        }
    }

    private var lines: [String] {
        [
            NameWords.decision(decision.outcomeId),
            decision.moveAt.map { sidecarText("name_case_moves_on", NameWords.day($0)) },
        ].compactMap { $0 }
    }
}

/// The answer, or the appeal. It is emptied once it was sent, never at the press.
private struct NameCaseWriting: View {
    let screen: NameCaseScreen
    let controller: NameCaseController?
    let isIdle: Bool

    @State private var text = ""
    @State private var links = ""
    @State private var isAccepted = false

    private var isAppeal: Bool { screen.writesId == SdkSidecarNameWritesAppeal }

    var body: some View {
        // each part is one of the page's lazy stack, and what was typed is held
        // by them together
        VStack(alignment: .leading, spacing: 0) {
            KitSection(title: isAppeal ? sidecarText("name_case_appeal") : sidecarText("name_case_answer")) {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitPlainNote(
                        text: isAppeal
                            ? sidecarText("name_case_appeal_line", NameWords.day(screen.appealBy))
                            : sidecarText("name_case_answer_line")
                    )
                    NameField(
                        label: isAppeal ? sidecarText("name_case_appeal") : sidecarText("name_case_answer"),
                        text: $text, kind: .sentences, isEnabled: !screen.isWorking
                    )
                    NameLeftOver(count: screen.leftOver)
                    NameField(
                        label: sidecarText("name_links"), text: $links, kind: .links,
                        note: sidecarText("name_links_line"), error: NameWords.error(screen.textErrorId),
                        isEnabled: !screen.isWorking
                    )
                }
            }
            NameDisclosure(isAccepted: $isAccepted, isEnabled: !screen.isWorking)
            KitSection {
                KitButton(
                    action: KitAction(
                        label: isAppeal ? sidecarText("name_case_send_appeal") : sidecarText("name_case_send_answer"),
                        isEnabled: screen.canSend && isIdle
                    ) { controller?.send(screen.writesId) },
                    weight: .primary, isFullWidth: true, isBusy: screen.isWorking
                )
            }
        }
        .kitOnChange(of: text) { _ in changed() }
        .kitOnChange(of: links) { _ in changed() }
        .kitOnChange(of: isAccepted) { _ in changed() }
        .kitOnChange(of: screen.sentVersion) { _ in
            text = ""
            links = ""
            isAccepted = false
        }
    }

    private func changed() {
        controller?.set(text: text, links: links, isAccepted: isAccepted)
    }
}
