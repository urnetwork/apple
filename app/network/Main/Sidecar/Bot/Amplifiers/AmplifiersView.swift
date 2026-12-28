//
//  AmplifiersView.swift
//  URnetwork
//
//  What gets more from a model (DESIGN-UI T31): the mentor beside it (T28) and
//  the memory first, which the person sets where they stand, then what always
//  runs. A program's are on its own page (T14).
//

import SwiftUI
import URnetworkSdk

struct AmplifiersView: View {
    /// "" for the default of them all
    let agentId: String
    let onMemory: () -> Void

    var body: some View {
        SidecarScreen(open: { MentorController($0, agentId: agentId) }) { screen, controller in
            AmplifiersPage(screen: screen, controller: controller, onMemory: onMemory)
        }
    }
}

private struct AmplifiersPage: View {
    /// what the page showed as the list of models opened
    private struct Picking: Identifiable {
        let revision: Int64
        let mentor: String

        var id: String { String(revision) }
    }

    @State private var picking: Picking?

    let screen: MentorScreen?
    let controller: MentorController?
    let onMemory: () -> Void

    var body: some View {
        KitScreen(title: sidecarText("amp_title")) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(empty: BotReviewWords.loadFailed, failed: BotReviewWords.loadFailed),
                skeletonCount: 3,
                onRetry: { controller?.refresh() }
            ) {
                if let screen {
                    if let terms = screen.terms {
                        accepted(terms, screen)
                    } else {
                        KitPageNote(BotReviewWords.problem(
                            screen.review.problemId, deviceName: screen.review.problemDeviceName
                        ))
                        mentor(screen)
                        AmplifiersMemory(onOpen: onMemory)
                        AmplifiersAlwaysOn()
                    }
                }
            }
            KitRequestEnd()
        }
        .kitFoot(isShown: screen?.terms != nil, request: screen?.terms == nil ? nil : screen?.review.asked) {
            if let screen, let terms = screen.terms {
                BotReviewFoot(
                    review: screen.review,
                    act: sidecarText("amp_add"),
                    onChange: { controller?.back() },
                    onReview: { controller?.choose(terms.model, revision: screen.revision) },
                    onAct: { controller?.save($0) }
                )
            }
        }
        // Back leaves the choice that waits, not the page
        .navigationBarBackButtonHidden(screen?.terms != nil)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if screen?.terms != nil {
                    Button {
                        controller?.back()
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                }
            }
        }
        .sidecarSheet(picking, id: \.id, onClose: { picking = nil }) { asked in
            BotModelChoiceSheet(pick: asked.mentor, onCancel: { picking = nil }) {
                picking = nil
                controller?.choose($0, revision: asked.revision)
            }
        }
    }

    /// Another provider sees the work: its price and who can read it, before
    /// it is added.
    @ViewBuilder
    private func accepted(_ terms: MentorScreen.Terms, _ screen: MentorScreen) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: terms.model, supporting: MentorWords.terms(terms), isWhole: true,
                    pill: ModelTierWords.pill(terms.tierId)
                )
                if !terms.workerLabel.isEmpty || !terms.workerTierId.isEmpty {
                    KitRow(
                        title: screen.worker, supporting: terms.workerTierId.isEmpty ? terms.workerLabel : nil,
                        isWhole: true, pill: ModelTierWords.pill(terms.workerTierId)
                    )
                }
            }
        }
        BotReviewAsks(review: screen.review, onRetry: { controller?.refresh() }) {
            controller?.accept(screen.review, $0, $1)
        }
    }

    private func mentor(_ screen: MentorScreen) -> some View {
        let isActing = screen.review.isActing || screen.review.isReviewing
        return KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("amp_mentor"),
                    supporting: MentorWords.line(screen),
                    end: isActing
                        ? .busy : .go(screen.shownMentor.isEmpty ? String(localized: "None") : screen.shownMentor),
                    isEnabled: !isActing,
                    isWhole: true
                ) { picking = Picking(revision: screen.revision, mentor: screen.shownMentor) }
                if let suggestion = screen.suggestion {
                    KitRow(
                        title: suggestion.model,
                        supporting: MentorWords.suggestion(suggestion),
                        end: .act(KitAction(label: sidecarText("amp_add"), isEnabled: !isActing) {
                            controller?.choose(suggestion.model, revision: screen.revision)
                        }),
                        isWhole: true,
                        pill: ModelTierWords.pill(suggestion.tierId)
                    )
                }
                if !screen.shownMentor.isEmpty {
                    KitRow(title: sidecarText("amp_no_mentor"), isEnabled: !isActing) {
                        controller?.choose(SdkSidecarMentorNone, revision: screen.revision)
                    }
                }
            }
        }
    }
}

enum MentorWords {
    static func line(_ screen: MentorScreen) -> String {
        [
            sidecarText("amp_mentor_line"),
            screen.followsDefault ? sidecarText("programs_follows_default") : nil,
            screen.mentorNote.isEmpty ? nil : screen.mentorNote,
        ]
            .compactMap { $0 }.joined(separator: "\n")
    }

    static func terms(_ terms: MentorScreen.Terms) -> String? {
        KitRules.facts([terms.tierId.isEmpty ? terms.label : nil, terms.price])
    }

    /// A figure that nobody measured says so.
    static func suggestion(_ suggestion: MentorScreen.Suggestion) -> String? {
        KitRules.facts([
            suggestion.isProjected && !suggestion.tag.isEmpty
                ? sidecarText("amp_projected", suggestion.tag) : suggestion.tag,
            suggestion.reason, suggestion.tests, suggestion.price,
        ])
    }
}

/// Memory, on or off for every agent, and what it holds (T30).
struct AmplifiersMemory: View {
    let onOpen: () -> Void

    var body: some View {
        SidecarScreen(open: { MemoryController($0) }) { screen, controller in
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("amp_memory"),
                        supporting: sidecarText("amp_memory_line"),
                        end: end(screen) { controller?.setOn($0) },
                        isEnabled: screen?.canAct ?? false,
                        isWhole: true
                    )
                    KitRow(title: sidecarText("amp_what_it_remembers"), end: .go(), action: onOpen)
                }
            }
        }
    }

    /// The switch only where it is known how it stands.
    private func end(_ screen: MemoryScreen?, _ set: @escaping (Bool) -> Void) -> KitEnd {
        switch screen?.shown.body ?? .skeleton {
        case .content, .empty: return .toggle(isOn: screen?.isOn ?? false, onChange: set)
        case .skeleton: return .busy
        default: return .value(sidecarText("templates_unavailable"))
        }
    }
}

/// What no one turns off, each in its own words.
struct AmplifiersAlwaysOn: View {
    var body: some View {
        KitSection(title: sidecarText("amp_always")) {
            KitGroup {
                KitCardText(text: sidecarText("amp_goal"))
                KitCardText(text: sidecarText("amp_checks"))
                KitCardText(text: sidecarText("amp_retries"))
                KitCardText(text: sidecarText("amp_guardrails"))
                KitCardText(text: sidecarText("amp_tuned"))
            }
        }
    }
}
