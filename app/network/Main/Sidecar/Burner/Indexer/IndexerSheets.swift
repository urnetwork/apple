//
//  IndexerSheets.swift
//  URnetwork
//
//  What opens over the indexer: the computer that would hold the storage, the
//  choice of a keeper, and what the device says it would do, to confirm.
//

import SwiftUI
import URnetworkSdk

/// A sheet the person opened. A review is the controller's.
enum IndexerStep: Equatable {
    case store
    case keeper(enclaveId: String)
}

/// One sheet for all of them: a choice of keeper turns into its review in
/// place.
struct IndexerSheets: ViewModifier {
    /// What the sheet is of.
    private struct Open {
        let screen: IndexerScreen
        let step: IndexerStep?
    }

    let screen: IndexerScreen?
    let controller: IndexerController?
    @Binding var step: IndexerStep?

    func body(content: Content) -> some View {
        content
            .burnerSheet(open, onClose: close) { sheet($0.screen, $0.step) }
            .onChange(of: screen?.review != nil) { isReviewing in
                if isReviewing {
                    step = nil
                }
            }
            .onChange(of: screen?.review?.task.state) { state in
                // done: its machine shows the change
                if state == SdkSidecarMailTaskDone {
                    controller?.closeReview()
                }
            }
    }

    private var open: Open? {
        screen.flatMap { step != nil || $0.review != nil ? Open(screen: $0, step: step) : nil }
    }

    @ViewBuilder
    private func sheet(_ screen: IndexerScreen, _ step: IndexerStep?) -> some View {
        if let review = screen.review {
            IndexerReviewSheet(review: review, screen: screen, controller: controller, onClose: close)
        } else if step == .store, let store = screen.store {
            IndexerStoreSheet(store: store, controller: controller, onClose: close)
        } else if case .keeper(let enclaveId) = step,
                  let machine = screen.machines.first(where: { $0.id == enclaveId }) {
            IndexerKeeperSheet(machine: machine, searchers: screen.searchers, onClose: close) { sidecarId in
                controller?.reviewKeeper(machine.id, sidecarId)
            }
        } else {
            // what it was of is gone
            KitSheet(heading: sidecarText("burner_indexer")) {
                KitSection {
                    KitMessage(text: sidecarText("burner_records_changed"))
                }
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: close),
                    weight: .primary,
                    isFullWidth: true
                )
            }
        }
    }

    private func close() {
        step = nil
        if screen?.review != nil {
            controller?.closeReview()
        }
    }
}

/// The computer that would hold the network's storage and receive its mail,
/// and what that means.
private struct IndexerStoreSheet: View {
    let store: IndexerScreen.Store
    let controller: IndexerController?
    let onClose: () -> Void

    private var isDone: Bool { store.task.state == SdkSidecarMailTaskDone }

    var body: some View {
        KitSheet(heading: sidecarText("burner_provider_store_title")) {
            KitSection {
                KitNote(text: sidecarText("burner_provider_store_explain"))
            }
            KitSection {
                if isDone {
                    KitNote(text: sidecarText("burner_provider_store_done"))
                } else {
                    KitRead(
                        shown: store.shown,
                        words: burnerReadWords(
                            store.shown,
                            empty: sidecarText("burner_provider_store_unavailable")
                        ),
                        skeletonCount: 1,
                        isInCard: true,
                        onRetry: { controller?.retry() }
                    ) {
                        VStack(alignment: .leading, spacing: KitSpace.s) {
                            KitGroup {
                                KitRow(
                                    title: store.name.isEmpty ? store.sidecarId : store.name,
                                    supporting: sidecarText("burner_provider_store_free", burnerSize(store.freeBytes))
                                )
                            }
                            KitNote(text: sidecarText("burner_provider_store_warning"))
                        }
                    }
                }
            }
        } foot: {
            if isDone {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: onClose),
                    weight: .primary,
                    isFullWidth: true
                )
            } else {
                BurnerSaid(words: store.task.words(unknown: sidecarText("burner_group_write_unknown")) { _ in
                    sidecarText("burner_provider_store_refused")
                }) {
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                        // the id it was drawn with, so another computer is
                        // never confirmed in its place
                        primary: KitAction(
                            label: sidecarText("burner_provider_store_confirm"),
                            isEnabled: !store.sidecarId.isEmpty
                        ) {
                            controller?.setUpStore(store.sidecarId)
                        },
                        isBusy: store.task.isRunning
                    )
                }
            }
        }
    }
}

/// Which of the person's devices keeps the indexer. The device answers for the
/// one that is chosen.
private struct IndexerKeeperSheet: View {
    let machine: IndexerScreen.Machine
    let searchers: [IndexerScreen.Searcher]
    let onClose: () -> Void
    let onChoose: (_ sidecarId: String) -> Void

    private struct Keeper: Identifiable {
        /// its sidecar, "" for none
        let id: String
        let name: String
    }

    private var keepers: [Keeper] {
        [Keeper(id: "", name: String(localized: "None"))]
            + searchers.filter(\.isOwn).map { Keeper(id: $0.id, name: $0.name) }
    }

    var body: some View {
        KitSheet(heading: sidecarText("burner_indexer_keeper")) {
            KitSection(note: sidecarText("burner_indexer_keeper_line")) {
                KitRows(rows: keepers) { keeper in
                    KitRow(
                        title: keeper.name,
                        end: .choice(isChosen: keeper.id == machine.keeperId),
                        action: { keeper.id == machine.keeperId ? onClose() : onChoose(keeper.id) }
                    )
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Cancel"), run: onClose), isFullWidth: true)
        }
    }
}

/// What is to be confirmed, as the device said it, and what became of it.
private struct IndexerReviewSheet: View {
    let review: IndexerScreen.Review
    let screen: IndexerScreen
    let controller: IndexerController?
    let onClose: () -> Void

    private var isDanger: Bool {
        review.kind == SdkSidecarMailIndexerStop || review.kind == SdkSidecarMailIndexerDelete
    }

    /// The device hasn't said yet what it would do.
    private var isAsking: Bool { review.number == 0 && review.errorId.isEmpty }

    var body: some View {
        let words = IndexerReviewWords(review, in: screen)
        KitSheet(heading: words.title, request: review.number == 0 ? nil : AnyHashable(review.number)) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitNote(text: words.line)
                    if let readersId = words.readersId {
                        IndexerReadersWarning(readersId: readersId)
                            .padding(.horizontal, KitSpace.edge)
                    }
                    if let facts = KitRules.facts([review.name, review.shape, review.provider, review.label]) {
                        KitNote(text: facts)
                    }
                    if let tier {
                        KitPillLine(pill: tier)
                    }
                    if 0 < review.commitmentNanoUsd {
                        KitNote(text: sidecarText(
                            "burner_indexer_commitment",
                            KitMoney.text(nanoUsd: review.commitmentNanoUsd, form: .price)
                        ))
                    }
                }
            }
        } foot: {
            BurnerSaid(words: review.errorId.isEmpty
                ? IndexerWords.task(review.task) : IndexerWords.refusal(review.errorId)) {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                    primary: KitAction(
                        label: words.act, isDanger: isDanger, isEnabled: review.canConfirm, needsAll: true
                    ) {
                        controller?.confirm(review.number)
                    },
                    isBusy: review.task.isRunning || isAsking
                )
            }
        }
    }

    /// Whoever runs the machine could read the mail it is let into.
    private var tier: KitPill? {
        guard review.kind == SdkSidecarMailIndexerMailbox, review.isOn else { return nil }
        return screen.machines.first { $0.provider == review.provider }.flatMap { ModelTierWords.pill($0.tierId) }
    }
}

/// What is asked before the change.
struct IndexerReviewWords: Equatable {
    let title: String
    let line: String
    let act: String
    /// who else could read what the person lets it into, an SdkSidecarMailReaders*
    var readersId: String?

    init(_ review: IndexerScreen.Review, in screen: IndexerScreen) {
        switch review.kind {
        case SdkSidecarMailIndexerStop:
            title = sidecarText("burner_indexer_stop")
            line = sidecarText("burner_indexer_stop_line")
            act = title
        case SdkSidecarMailIndexerDelete:
            title = sidecarText("burner_indexer_delete")
            line = sidecarText("burner_indexer_delete_line")
            act = title
        case SdkSidecarMailIndexerKeeper:
            let keeper = screen.searchers.first { $0.id == review.keeperId }?.name
            title = sidecarText("burner_indexer_keeper")
            line = review.isOn
                ? sidecarText("burner_indexer_keeper_terms", sidecarName(keeper ?? sidecarText("remote_harnesses_unnamed")))
                : KitRules.facts([keeper ?? String(localized: "None"), review.terms]) ?? ""
            act = String(localized: "Change")
        default:
            title = sidecarText(review.isOn ? "burner_indexer_mail_allow" : "burner_indexer_mail_stop")
            line = sidecarText(review.isOn ? "burner_indexer_mail_allow_line" : "burner_indexer_mail_stop_line")
            act = review.isOn ? String(localized: "Allow") : title
            // the review's own: the notice can be missing
            readersId = review.isOn && !review.readersId.isEmpty ? review.readersId : nil
        }
    }
}
