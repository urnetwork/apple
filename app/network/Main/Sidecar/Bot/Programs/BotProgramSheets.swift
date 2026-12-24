//
//  BotProgramSheets.swift
//  URnetwork
//
//  What is open over a program's page (DESIGN-UI T14): what a run of it is
//  given, everything its agents are told before they are trusted, or what
//  refining its runs costs. The sdk holds which one it is.
//

import SwiftUI
import URnetworkSdk

struct BotProgramSheets: ViewModifier {
    let screen: BotProgramScreen?
    let controller: BotProgramController?

    func body(content: Content) -> some View {
        content
            .sidecarSheet(open, id: \.sheetId, onClose: { controller?.closeSheet() }) { screen in
                switch screen.sheetId {
                case SdkSidecarProgramSheetRun:
                    if let form = screen.form {
                        BotProgramRunSheet(
                            form: form,
                            isStarting: screen.makingId == SdkSidecarProgramActRun,
                            hasFailed: screen.failedId == SdkSidecarProgramActRun,
                            controller: controller
                        )
                    }
                case SdkSidecarProgramSheetTrust:
                    BotProgramTrustSheet(told: screen.told, review: screen.review, controller: controller)
                default:
                    BotProgramRefineSheet(refine: screen.refine, review: screen.review, controller: controller)
                }
            }
    }

    private var open: BotProgramScreen? {
        switch screen?.sheetId {
        case SdkSidecarProgramSheetRun, SdkSidecarProgramSheetTrust, SdkSidecarProgramSheetRefine: return screen
        default: return nil
        }
    }
}

/// What the program asks for, the time it is due, and Run.
struct BotProgramRunSheet: View {
    @State private var isChoosingDue = false

    let form: BotProgramScreen.Form
    let isStarting: Bool
    let hasFailed: Bool
    let controller: BotProgramController?

    var body: some View {
        KitSheet(heading: sidecarText("programs_run")) {
            // instructions nobody read yet: said where the run is started
            if form.isUntrusted {
                KitPageNote(sidecarText("programs_run_untrusted"))
            }
            ForEach(form.inputs) { input in
                KitSection {
                    BotAnswerField(
                        label: input.prompt.isEmpty ? input.name : input.prompt, held: input.value,
                        isEnabled: !isStarting
                    ) { controller?.setInput(input.name, $0) }
                    if !input.value.isEmpty, !input.isFit {
                        KitNote(
                            text: input.kindId == SdkSidecarProgramInputDate
                                ? sidecarText("programs_input_date") : sidecarText("programs_input_unfit")
                        )
                        .padding(.top, KitSpace.gap(.tight))
                    }
                }
            }
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("programs_deadline"),
                        supporting: form.isDueFit ? nil : sidecarText("programs_due_passed"),
                        end: .go(form.dueAt.map(BotProgramWords.time) ?? sidecarText("programs_due_own")),
                        isEnabled: !isStarting
                    ) { isChoosingDue = true }
                    if form.dueAt != nil {
                        KitRow(
                            title: sidecarText("programs_due_own"),
                            end: .act(KitAction(label: String(localized: "Clear"), isEnabled: !isStarting) {
                                controller?.setDue(nil)
                            })
                        )
                    }
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if hasFailed {
                    BotReviewProblem(text: sidecarText("connected_apps_unconfirmed"))
                }
                KitButton(
                    action: KitAction(label: sidecarText("programs_run"), isEnabled: form.canStart) {
                        controller?.startRun()
                    },
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: isStarting
                )
            }
        }
        .interactiveDismissDisabled(isStarting)
        .signedInSheet(isPresented: $isChoosingDue) {
            BotDueSheet(dueAt: form.dueAt) {
                isChoosingDue = false
                controller?.setDue($0)
            }
        }
    }
}

/// Everything each agent is told, whole, before its runs may act with the
/// person's permissions.
struct BotProgramTrustSheet: View {
    let told: [BotProgramScreen.Told]?
    let review: BotReview
    let controller: BotProgramController?

    var body: some View {
        KitSheet(heading: sidecarText("programs_trust"), request: review.isReviewed ? review.asked : nil) {
            KitSection {
                KitPlainText(text: sidecarText("programs_trust_warning"))
                    .padding(.horizontal, KitSpace.edge)
            }
            if let told {
                ForEach(told) { BotProgramTold(agent: $0) }
            } else if review.isReviewing {
                KitSection { KitSkeleton(count: 4, hasSupporting: false) }
            }
        } foot: {
            BotReviewFoot(
                review: review,
                act: sidecarText("programs_trust"),
                onReview: { controller?.reviewTrust() },
                onAct: { controller?.confirm($0) }
            )
        }
        .interactiveDismissDisabled(review.isActing)
    }
}

/// One agent and its instructions, which are someone's words.
struct BotProgramTold: View {
    let agent: BotProgramScreen.Told

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: agent.name,
                    supporting: KitRules.facts([
                        agent.role, agent.model,
                        agent.hiddenCount == 0 ? nil : sidecarText("programs_hidden_characters", agent.hiddenCount),
                    ]),
                    isWhole: true
                )
                KitCardText(text: agent.instructions)
            }
        }
    }
}

/// What refining each run costs and shows its provider, or that it stops; then
/// the change.
struct BotProgramRefineSheet: View {
    let refine: BotProgramScreen.Refine?
    let review: BotReview
    let controller: BotProgramController?

    private var isOff: Bool { refine?.isOn == false }

    var body: some View {
        KitSheet(
            heading: isOff ? sidecarText("programs_refine_off") : sidecarText("programs_refine_runs"),
            // turning it off costs nothing and shows nobody anything, so it doesn't wait
            request: review.isReviewed && !isOff ? review.asked : nil
        ) {
            if let refine {
                if isOff {
                    KitPageNote(sidecarText("programs_refine_plain"))
                } else {
                    terms(refine)
                }
            } else if review.isReviewing {
                KitSection { KitSkeleton(count: 3) }
            }
        } foot: {
            BotReviewFoot(
                review: review,
                act: isOff ? sidecarText("turn_off") : sidecarText("turn_on"),
                // another look at the same change
                onReview: {
                    if let refine {
                        controller?.reviewRefine(refine.isOn, model: refine.model)
                    }
                },
                onAct: { controller?.confirm($0) }
            )
        }
        .interactiveDismissDisabled(review.isActing)
    }

    @ViewBuilder
    private func terms(_ refine: BotProgramScreen.Refine) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: refine.model, supporting: BotRunWords.seen(label: refine.label, isAlone: true), isWhole: true
                )
            }
        }
        KitSection {
            KitGroup {
                ForEach(BotProgramWords.refine(refine), id: \.self) { KitCardText(text: $0, isLarge: true) }
            }
        }
    }
}
