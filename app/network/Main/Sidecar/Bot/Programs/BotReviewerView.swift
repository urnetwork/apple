//
//  BotReviewerView.swift
//  URnetwork
//
//  Who reviews what agents send (DESIGN-UI T69): on or off, which model, and
//  before a change its price and what the model's provider sees.
//

import SwiftUI
import URnetworkSdk

struct BotReviewerView: View {
    let of: BotReviewerOf
    /// what was accepted for a template
    var onAccepted: (_ model: String, _ quote: String) -> Void = { _, _ in }

    var body: some View {
        SidecarScreen(open: { BotReviewerController($0, of: of) }) { screen, controller in
            BotReviewerPage(screen: screen, controller: controller)
                .kitOnChange(of: screen?.acceptedQuote ?? "") { quote in
                    if let screen, !quote.isEmpty {
                        onAccepted(screen.acceptedModel, quote)
                    }
                }
        }
    }
}

/// The same over a template's plan, with a way out.
struct BotReviewerSheet: View {
    let onCancel: () -> Void
    let onAccepted: (_ model: String, _ quote: String) -> Void

    var body: some View {
        NavigationStack {
            BotReviewerView(of: .template, onAccepted: onAccepted)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: TabletLayout.contentWidth, minHeight: 560)
        #endif
    }
}

private struct BotReviewerPage: View {
    @State private var isPicking = false

    let screen: BotReviewerScreen?
    let controller: BotReviewerController?

    private var review: BotReview { screen?.review ?? BotReview() }

    var body: some View {
        KitScreen(title: sidecarText("programs_reviewer")) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(
                    empty: BotReviewWords.loadFailed, failed: BotReviewWords.loadFailed
                ),
                skeletonCount: 2,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    choice(screen)
                    KitPageNote(sidecarText("delivery_review_scope"))
                    if let terms = screen.terms {
                        self.terms(terms)
                        BotReviewAsks(review: review, onRetry: { controller?.retry() }) {
                            controller?.accept(review, $0, $1)
                        }
                    } else {
                        KitPageNote(BotReviewWords.problem(review.problemId))
                    }
                }
            }
            KitRequestEnd()
        }
        .kitFoot(isShown: screen?.terms != nil, request: review.asked) {
            BotReviewFoot(
                review: review,
                act: String(localized: "Save"),
                onChange: { controller?.back() },
                onReview: {
                    if let choice = screen?.terms?.choice {
                        controller?.choose(choice.isOn ? choice.model : SdkSidecarReviewerNone)
                    }
                },
                onAct: { controller?.save($0) }
            )
        }
        .signedInSheet(isPresented: $isPicking) {
            BotModelChoiceSheet(onCancel: { isPicking = false }) {
                isPicking = false
                controller?.choose($0)
            }
        }
    }

    /// The choice that is reviewed stands in for the one in force until it is
    /// saved or left.
    private func choice(_ screen: BotReviewerScreen) -> some View {
        let choice = screen.terms?.choice ?? screen.choice
        let isOn = choice?.isOn ?? false
        return KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("delivery_review_title"),
                    supporting: choice == nil ? sidecarText("programs_follows_default") : nil,
                    end: review.isReviewing ? .busy : .toggle(isOn: isOn) {
                        controller?.choose($0 ? SdkSidecarReviewerAuto : SdkSidecarReviewerNone)
                    },
                    isEnabled: !review.isActing,
                    isWhole: true
                )
                if let choice, isOn {
                    KitRow(
                        title: sidecarText("programs_reviewer"),
                        end: .go(
                            choice.model == SdkSidecarReviewerAuto
                                ? sidecarText("dev_ip_family_auto") : choice.model
                        ),
                        isEnabled: !review.isReviewing && !review.isActing
                    ) { isPicking = true }
                }
            }
        }
    }

    /// The core's words for the choice, and the most a check costs beside what
    /// a run holds for two.
    private func terms(_ terms: BotReviewerScreen.Terms) -> some View {
        KitSection {
            KitGroup {
                VStack(alignment: .leading, spacing: 0) {
                    KitCardText(text: terms.summary, isLarge: true)
                    if let pill = ModelTierWords.pill(terms.tierId) {
                        KitPillLine(pill: pill)
                            .padding(.horizontal, KitSpace.edge)
                            .padding(.bottom, KitSpace.m)
                    } else if !terms.label.isEmpty {
                        KitCardText(text: terms.label, isMuted: true)
                    }
                }
                if terms.checkNanoUsd != 0 {
                    KitRow(
                        title: sidecarText("delivery_review_check"),
                        supporting: sidecarText(
                            "programs_review_hold", KitMoney.text(nanoUsd: terms.checkNanoUsd * 2, form: .exact)
                        ),
                        end: .value(KitMoney.text(nanoUsd: terms.checkNanoUsd, form: .exact)),
                        isWhole: true
                    )
                }
            }
        }
    }
}
