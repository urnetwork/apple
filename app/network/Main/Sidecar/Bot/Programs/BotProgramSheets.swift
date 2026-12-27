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
    @Environment(\.computePlansOverSheet) private var plans

    let programId: String
    let screen: BotProgramScreen?
    let controller: BotProgramController?
    let links: BotProgramLinks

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
                            refusal: screen.failedId == SdkSidecarProgramActRun ? screen.refusal : nil,
                            controller: controller,
                            onWay: { go($0, importName: screen.page?.importName ?? "") }
                        )
                        .hasComputePlans(overSheet: plans)
                    }
                case SdkSidecarProgramSheetTrust:
                    BotProgramTrustSheet(told: screen.told, review: screen.review, controller: controller)
                default:
                    BotProgramRefineSheet(refine: screen.refine, review: screen.review, controller: controller)
                }
            }
    }

    /// A page beside the program's takes the form's place. A sheet of its own
    /// opens over the form, which then still stands.
    private func go(_ way: BotRunRefusalWords.Way, importName: String) {
        let route: BotRoute
        switch way {
        case .enclave:
            plans?.plans.openEnclave(isIndexer: false)
            return
        case .model: route = .programPage(.model(programId: programId))
        case .models: route = .account(.models(.models))
        case .budget: route = .account(.approvals(.lasting))
        case .skillImport: route = .programPage(.skillImport(importName))
        }
        controller?.closeSheet()
        links.open(route)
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
    @State private var isReadingDisclosure = false

    let form: BotProgramScreen.Form
    let isStarting: Bool
    let hasFailed: Bool
    /// why the last start was refused, and what helps, nil for no such reason
    let refusal: BotProgramScreen.Refusal?
    let controller: BotProgramController?
    /// opens what helps
    let onWay: (BotRunRefusalWords.Way) -> Void

    /// The field that has to be changed first, by the id that it has here.
    private var markedId: String? { refusal.flatMap(BotRunRefusalWords.field) }

    var body: some View {
        ScrollViewReader { reader in
            sheet
                .kitOnChange(of: markedId) { id in
                    if let id {
                        withAnimation { reader.scrollTo(id, anchor: .center) }
                    }
                }
        }
        .interactiveDismissDisabled(isStarting)
        .signedInSheet(isPresented: $isChoosingDue) {
            BotDueSheet(dueAt: form.dueAt) {
                isChoosingDue = false
                controller?.setDue($0)
            }
        }
        .signedInSheet(isPresented: $isReadingDisclosure) {
            DisclosuresSheet(disclosureId: refusal?.disclosureId ?? "")
        }
    }

    private var sheet: some View {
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
                    if !input.isFit, !input.value.isEmpty || BotRunRefusalWords.inputId(input.name) == markedId {
                        KitNote(
                            text: input.kindId == SdkSidecarProgramInputDate
                                ? sidecarText("programs_input_date") : sidecarText("programs_input_unfit")
                        )
                        .padding(.top, KitSpace.gap(.tight))
                    }
                }
                .id(BotRunRefusalWords.inputId(input.name))
            }
            if !form.places.isEmpty {
                places
                    .id(BotRunRefusalWords.placeId)
            }
            if form.hasDue {
                due
                    .id(BotRunRefusalWords.dueId)
            }
        } foot: {
            foot
        }
    }

    /// This device, or one of the person's enclaves.
    private var places: some View {
        KitSection(title: sidecarText("programs_run_where")) {
            KitGroup {
                ForEach(form.places) { place in
                    KitRow(
                        title: place.isThisDevice ? sidecarText("programs_place_this_device") : sidecarName(place.name),
                        end: .choice(isChosen: place.id == form.placeId),
                        isEnabled: !isStarting,
                        isWhole: true,
                        action: { controller?.pickPlace(place) }
                    )
                }
            }
        }
    }

    private var due: some View {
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
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let refusal {
                BotReviewProblem(text: BotRunRefusalWords.text(refusal))
                if refusal.wayId == BotRunRefusalWords.disclosureWayId {
                    KitButton(
                        action: KitAction(label: sidecarText("programs_run_way_disclosure"), isEnabled: !isStarting) {
                            isReadingDisclosure = true
                        },
                        isFullWidth: true
                    )
                } else if let way = BotRunRefusalWords.Way(refusal.wayId) {
                    KitButton(
                        action: KitAction(label: way.label, isEnabled: !isStarting) { onWay(way) }, isFullWidth: true
                    )
                }
            } else if hasFailed {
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
