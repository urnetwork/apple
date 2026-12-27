//
//  MailSpamView.swift
//  URnetwork
//
//  Spam (DESIGN-UI B18): what reads new mail to find it beside the person's
//  own filter, and who is told of what they marked.
//

import SwiftUI
import URnetworkSdk

struct MailSpamView: View {
    /// Settings, Models, where a model for this device is got
    let onModels: () -> Void

    var body: some View {
        SidecarScreen(open: MailSpamController.init) { screen, controller in
            MailSpamPage(screen: screen ?? MailSpamScreen(), controller: controller, onModels: onModels)
        }
    }
}

/// Its row in Mail tools. It says what looks for spam, and isn't there on a
/// device that can't say it.
struct MailSpamRow: View {
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(isPart: true, open: MailSpamController.init) { screen, controller in
            let shown = screen?.shown ?? .loading
            Group {
                if [.content, .skeleton, .failed].contains(shown.body) {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("burner_spam_title"),
                                end: .go(shown.body == .content
                                    ? MailSpamWords.chosen(screen?.chosenName ?? "") : nil),
                                action: { open(.spam) }
                            )
                        }
                    }
                } else {
                    Color.clear.frame(height: 0)
                }
            }
            // back from its page, where it was changed
            .onAppear { controller?.retry() }
        }
    }
}

private struct MailSpamPage: View {
    let screen: MailSpamScreen
    let controller: MailSpamController?
    let onModels: () -> Void

    /// the one that is asked about before it is chosen
    @State private var asked: MailSpamScreen.Choice?
    @State private var disclosure: Disclosure?

    /// What has to be accepted, and the choice that waits for it.
    private struct Disclosure: Identifiable {
        let id: String
        let choiceId: String
    }

    var body: some View {
        KitScreen(title: sidecarText("burner_spam_title")) {
            KitOutcome(
                MailSpamWords.error(screen.errorId),
                action: KitAction(label: String(localized: "Got it")) { controller?.clearError() }
            )
            KitRead(
                shown: screen.shown,
                words: burnerReadWords(screen.shown, empty: sidecarText("burner_unavailable")),
                skeletonCount: 3,
                onRetry: { controller?.retry() }
            ) {
                models
                if screen.hasReports {
                    reports
                }
            }
            .padding(.top, screen.shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .burnerSheet(asked, onClose: { asked = nil }) { choice in
            SidecarQuestion(
                title: sidecarText("burner_spam_model_ask_title", sidecarName(choice.modelName)),
                message: MailSpamWords.ask(choice),
                confirm: KitAction(label: sidecarText("burner_spam_model_use")) {
                    asked = nil
                    controller?.choose(choice.choiceId)
                },
                onCancel: { asked = nil }
            )
        }
        .burnerSheet(disclosure, onClose: {
            disclosure = nil
            controller?.clearError()
        }) { disclosure in
            DisclosuresSheet(disclosureId: disclosure.id) {
                self.disclosure = nil
                controller?.choose(disclosure.choiceId)
            }
        }
        .kitOnChange(of: screen.asksDisclosure) { asksDisclosure in
            if asksDisclosure {
                disclosure = .init(id: screen.disclosureId, choiceId: screen.refusedChoiceId)
            }
        }
    }

    private var models: some View {
        KitSection(title: sidecarText("burner_spam_model")) {
            KitGroup {
                ForEach(screen.choices) { choice in
                    KitRow(
                        title: MailSpamWords.name(choice),
                        supporting: MailSpamWords.supporting(
                            choice,
                            refusedId: choice.choiceId == screen.refusedChoiceId ? screen.refusedId : ""
                        ),
                        end: choice.isWorking ? .busy : .choice(isChosen: choice.isChosen),
                        isEnabled: controller != nil && (choice.canChoose || choice.isChosen),
                        isWhole: true,
                        pill: ModelTierWords.pill(choice.tierId),
                        action: { choose(choice) }
                    )
                    if choice.canGetModel {
                        KitRow(title: sidecarText("burner_rule_get_model"), end: .go(), action: onModels)
                    }
                }
            }
            KitNote(text: sidecarText("burner_spam_model_line"))
                .padding(.top, KitSpace.s)
        }
    }

    @ViewBuilder
    private var reports: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_spam_report"),
                    end: .toggle(isOn: screen.reports) { controller?.setReports($0) },
                    isEnabled: screen.canSetReports && controller != nil,
                    isWhole: true
                )
            }
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: sidecarText("burner_spam_report_notice"))
                if screen.isReportsWaiting {
                    KitNote(text: sidecarText("burner_spam_report_wait"), tone: .caution)
                    KitButton(
                        action: KitAction(
                            label: sidecarText("burner_spam_report_agree"),
                            isEnabled: screen.canSetReports && controller != nil
                        ) { controller?.setReports(true) }
                    )
                    .padding(.horizontal, KitSpace.edge)
                }
            }
            .padding(.top, KitSpace.s)
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_spam_report_provider"),
                    end: .toggle(isOn: screen.providerReports) { controller?.setProviderReports($0) },
                    isEnabled: screen.canSetReports && controller != nil,
                    isWhole: true
                )
            }
            KitNote(text: sidecarText("burner_spam_report_provider_line"))
                .padding(.top, KitSpace.s)
        }
        KitNote(text: sidecarText("burner_spam_report_tap"))
            .padding(.top, KitSpace.l)
    }

    private func choose(_ choice: MailSpamScreen.Choice) {
        guard choice.canChoose else { return }
        if MailSpamWords.asksFirst(choice) {
            asked = choice
        } else {
            controller?.choose(choice.choiceId)
        }
    }
}
