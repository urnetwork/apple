//
//  BotRunSheets.swift
//  URnetwork
//
//  What opens over a run (DESIGN-UI T1): compacting it (T11), what another
//  model costs it, a notice to accept (T22), another deadline (T33), a tool's
//  whole output, and what the next session starts with.
//

import SwiftUI
import URnetworkSdk

/// How much of the context is in use, what the summary is to keep, and
/// Compact.
struct BotCompactSheet: View {
    @State private var focus: String

    let compact: BotRunScreen.Compact
    let onCompact: (String) -> Void

    init(compact: BotRunScreen.Compact, onCompact: @escaping (String) -> Void) {
        self.compact = compact
        self.onCompact = onCompact
        _focus = State(initialValue: compact.focus)
    }

    var body: some View {
        let isBusy = compact.stateId == SdkSidecarBotCompactCompacting
        KitSheet(heading: sidecarText("bot_run_compact_title")) {
            KitPageNote(context)
            BotAnswerField(label: sidecarText("bot_run_compact_focus"), held: compact.focus, isEnabled: !isBusy) {
                focus = $0
            }
            .padding(.top, KitSpace.gap(.block))
            KitPageNote(sidecarText("bot_run_compact_kept"))
            if compact.isOffline {
                KitPageNote(sidecarText("sidecar_state_offline"))
            }
            if compact.hasFailed {
                KitOutcome(BotRunWords.notCompacted(compact.failedId))
            }
        } foot: {
            KitButton(
                action: KitAction(
                    label: sidecarText("bot_run_compact"),
                    isEnabled: compact.stateId == SdkSidecarBotCompactReady && !compact.isOffline
                ) { onCompact(focus) },
                weight: .primary, isFullWidth: true, isBusy: isBusy
            )
        }
    }

    private var context: String? {
        switch compact.stateId {
        case SdkSidecarBotCompactEmpty: return sidecarText("bot_run_compact_nothing")
        case SdkSidecarBotCompactBusy: return sidecarText("bot_work_working")
        default:
            guard 0 < compact.contextWindow else { return nil }
            return sidecarText(
                "bot_run_compact_context", compact.contextTokens.formatted(), compact.contextWindow.formatted()
            )
        }
    }
}

/// What another model costs a session that is under way: it reads the whole
/// context once at full price.
struct BotModelChangeSheet: View {
    let change: BotRunScreen.ModelChange
    let onConfirm: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("bot_run_models_title")) {
            KitSection {
                KitGroup {
                    KitRow(title: change.toModelName, supporting: change.fromModelName, isWhole: true)
                }
            }
            switch change.stateId {
            case SdkSidecarBotModelChangeReading:
                KitSkeleton(count: 1)
                    .padding(.top, KitSpace.gap(.tight))
            case SdkSidecarBotModelChangeReady, SdkSidecarBotModelChangeChanging:
                // every digit of what is charged: the person agrees to it here
                KitNote(text: sidecarText(
                    "compute_tier_switch",
                    change.contextTokens.formatted(),
                    KitMoney.text(nanoUsd: change.writeNanoUsd, form: .exact),
                    KitMoney.text(nanoUsd: change.readNanoUsd, form: .exact),
                    BotRunWords.share(percent: change.cachedPercent)
                ))
                .padding(.top, KitSpace.gap(.tight))
            default:
                KitOutcome(BotRunWords.withReason(
                    KitRules.facts([
                        sidecarText("bot_run_model_failed"),
                        change.isOffline ? sidecarText("bot_agent_status_offline") : nil,
                    ]) ?? "",
                    BotRunWords.notTakenReason(change.failedId)
                ))
            }
        } foot: {
            KitButton(
                action: KitAction(
                    label: String(localized: "Continue"),
                    isEnabled: change.stateId == SdkSidecarBotModelChangeReady,
                    run: onConfirm
                ),
                weight: .primary, isFullWidth: true, isBusy: change.stateId == SdkSidecarBotModelChangeChanging
            )
        }
    }
}

/// The whole of what is accepted, at the edition that the acknowledgment
/// names. It isn't offered before it is read.
struct BotDisclosureSheet: View {
    let request: BotRequestsScreen.Request
    let controller: BotRequestsController?

    var body: some View {
        let text = request.disclosure
        KitSheet(
            heading: text.flatMap { DisclosureText.subject(ofId: $0.id) } ?? sidecarText("bot_run_request_title"),
            request: text?.asked
        ) {
            if let text {
                DisclosureSections(text: text)
            } else if request.disclosureShown.body == .skeleton {
                KitSkeleton(count: 3)
                    .padding(.top, KitSpace.gap(.block))
            } else {
                KitMessage(
                    text: sidecarText("bot_run_notice_unread"),
                    action: KitAction(label: String(localized: "Retry")) { controller?.retry() }
                )
            }
            BotNotTaken(reasonId: request.failedReasonId)
                .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButtonPair(
                secondary: KitAction(
                    label: sidecarText("bot_run_not_now"), isEnabled: request.canCancel && !request.isSending
                ) { controller?.cancel(request.id) },
                primary: KitAction(
                    label: sidecarText("bot_run_understand"),
                    isEnabled: request.disclosure != nil && request.canAnswer && controller != nil,
                    needsAll: true
                ) {
                    if let text {
                        controller?.acknowledge(request.id, text)
                    }
                },
                isBusy: request.isSending
            )
        }
    }
}

/// Another time for a deadline. The controller refuses one that is past.
struct BotDueSheet: View {
    @State private var due: Date

    let onSet: (Date) -> Void

    init(dueAt: Date?, now: Date = Date(), onSet: @escaping (Date) -> Void) {
        self.onSet = onSet
        _due = State(initialValue: max(dueAt ?? now, now))
    }

    var body: some View {
        let title = sidecarText("bot_deadline_datetime", TimeZone.current.identifier)
        KitSheet(heading: title) {
            DatePicker(selection: $due, displayedComponents: [.date, .hourAndMinute]) {
                Text(verbatim: title)
            }
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Save")) { onSet(due) }, weight: .primary, isFullWidth: true
            )
        }
    }
}

/// A tool's whole output, a part at a time.
struct BotOutputSheet: View {
    let output: BotThreadScreen.Output
    let onPart: (Int64) -> Void

    var body: some View {
        KitSheet(heading: sidecarText("bot_run_output")) {
            KitSection {
                switch output.shown.body {
                case .skeleton: KitSkeleton(count: 4)
                case .content: BotCodeText(text: output.text)
                default: KitMessage(text: sidecarText("bot_run_gone_invalid"))
                }
            }
        } foot: {
            if 0 < output.offset || output.nextOffset < output.byteCount {
                KitButtonPair(
                    secondary: KitAction(label: sidecarText("bot_run_output_start"), isEnabled: 0 < output.offset) {
                        onPart(0)
                    },
                    primary: KitAction(label: String(localized: "Next"), isEnabled: output.nextOffset < output.byteCount) {
                        onPart(output.nextOffset)
                    }
                )
            }
        }
    }
}

/// What the next session starts with: whether it tries several ways at once,
/// and the model that goes on where its own fails.
struct BotNextSessionSheet: View {
    let next: BotRunScreen.Next
    let controller: BotRunController?
    let onFallback: () -> Void
    let onAmplifiers: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("bot_run_new_session")) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("amp_parallel"),
                        supporting: sidecarText("amp_parallel_line"),
                        end: .toggle(isOn: !next.isSingleAttempt) { controller?.setSingleAttempt(!$0) }
                    )
                    KitRow(
                        title: sidecarText("amp_fallback"),
                        supporting: next.fallback.isEmpty ? String(localized: "None") : next.fallback,
                        end: next.fallback.isEmpty
                            ? .go() : .act(KitAction(label: String(localized: "None")) { controller?.setFallback("") }),
                        action: onFallback
                    )
                    KitRow(title: sidecarText("amp_title"), end: .go(), action: onAmplifiers)
                }
            }
        } foot: {}
    }
}
