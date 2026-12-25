//
//  BotReview.swift
//  URnetwork
//
//  Where an act that is reviewed first stands (sdk, sidecar_review.go): a
//  program's schedule, export, share or import, a template, a skill, a
//  reviewer. Its version goes with every step after the review, so what is
//  confirmed is what was shown.
//

import SwiftUI
import URnetworkSdk

struct BotReview {
    /// Something the person accepts by itself before the act, with the whole
    /// text of it.
    struct Ask: Identifiable {
        let id: String
        /// an SdkSidecarReviewAsk*
        let kindId: String
        let agents: [String]
        /// nil for one with none, and while its text could not be read
        let disclosure: DisclosureText?
        let isUnread: Bool
        let isAccepted: Bool
    }

    var version: Int64 = 0
    /// an SdkSidecarReviewStage*
    var stageId = SdkSidecarReviewStageForm
    /// an SdkSidecarReviewProblem*, "" for none
    var problemId = ""
    /// the device that it is about, "" for none
    var problemDeviceName = ""
    var isReviewing = false
    var isActing = false
    var canReview = false
    var canAct = false
    var asks: [Ask] = []
    var areTextsUnread = false

    /// What its act decides on, for `kitFoot(request:)` and a KitRequestEnd under
    /// all that is reviewed: the act waits until that end was on the screen
    /// (decision 1156). Another review starts again, and so does one whose texts
    /// came later. Nil once there is no act any more. A form that is reviewed in
    /// its place has a value too, so that the page stays one page.
    var asked: AnyHashable? {
        guard !isPending, !isDone else { return nil }
        return isReviewed ? AnyHashable([String(version)] + asks.filter { !$0.isUnread }.map(\.id)) : AnyHashable(0)
    }

    var isForm: Bool { stageId == SdkSidecarReviewStageForm }
    var isReviewed: Bool { stageId == SdkSidecarReviewStageReview }
    var isPending: Bool { stageId == SdkSidecarReviewStagePending }
    var isDone: Bool { stageId == SdkSidecarReviewStageDone }
    /// Nobody can do it yet, on any device: no act is offered.
    var isNotYet: Bool { problemId == SdkSidecarReviewProblemNotYet }
}

extension BotReview {
    init(_ review: SdkSidecarReview?) {
        guard let review else { return }
        version = review.version
        stageId = review.stage
        problemId = review.problem
        problemDeviceName = review.problemDeviceName
        isReviewing = review.reviewing
        isActing = review.acting
        canReview = review.canReview
        canAct = review.canAct
        asks = sidecarValues(review.asks?.len(), { review.asks?.get($0) }) {
            Ask(
                id: $0.key, kindId: $0.kind, agents: $0.agents.map(sidecarStrings) ?? [],
                disclosure: $0.disclosure.map(DisclosureText.init), isUnread: $0.unread, isAccepted: $0.accepted
            )
        }
        areTextsUnread = review.textsUnread
    }
}

/// What the person accepts before the act: the whole text of each first, and
/// its switch under it. A text that could not be read has no switch, since
/// nobody can accept what they were not shown.
struct BotReviewAsks: View {
    let review: BotReview
    let onRetry: () -> Void
    let onAccept: (_ ask: BotReview.Ask, _ isAccepted: Bool) -> Void

    var body: some View {
        ForEach(review.asks) { ask in
            let title = BotReviewWords.ask(ask)
            if let disclosure = ask.disclosure {
                KitSection {
                    KitGroup { KitCardText(text: title, isMuted: true) }
                }
                DisclosureSections(text: disclosure)
            }
            if ask.disclosure == nil || !ask.isUnread {
                KitSection {
                    KitGroup {
                        if ask.disclosure == nil {
                            KitCardText(text: title, isLarge: true)
                        }
                        if !ask.isUnread {
                            KitRow(
                                title: sidecarText("programs_accept"),
                                end: .toggle(isOn: ask.isAccepted) { onAccept(ask, $0) },
                                isEnabled: !review.isActing,
                                isWhole: true
                            )
                            // several of them have the same words
                            .accessibilityHint(Text(verbatim: title))
                        }
                    }
                }
            }
        }
        if review.areTextsUnread {
            KitSection {
                KitMessage(
                    text: sidecarText("review_text_unread"),
                    action: KitAction(label: String(localized: "Retry"), run: onRetry),
                    isInCard: true
                )
            }
        }
    }
}

/// An act that waits for an approval on another device, over what was
/// reviewed.
struct BotReviewPending: View {
    let review: BotReview

    var body: some View {
        if review.isPending {
            KitSection {
                KitAttention(
                    title: sidecarText("bot_run_approval_title"),
                    message: sidecarText("bot_run_approval_elsewhere"),
                    actions: []
                )
            }
        }
    }
}

/// In place of what nobody can do yet on any device, with no button, form or
/// price beside it (D-UI-131).
struct BotNotYet: View {
    var body: some View {
        BotReviewProblem(text: BotReviewWords.notYet)
    }
}

/// The foot of a page that is reviewed first: why the last step didn't go
/// through, then the one button. It reviews the form, then does the act, once
/// the end of the review was on the screen.
struct BotReviewFoot: View {
    let review: BotReview
    /// names the act: "Trust", never "OK"
    let act: String
    /// back from the review to what is reviewed, where that is on this page;
    /// nil for none
    var onChange: (() -> Void)?
    let onReview: () -> Void
    let onAct: (_ reviewVersion: Int64) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let problem = BotReviewWords.problem(review.problemId, deviceName: review.problemDeviceName) {
                BotReviewProblem(text: problem)
            }
            if !review.isPending, !review.isDone, !review.isNotYet {
                let isBusy = review.isReviewing || review.isActing
                let primary = KitAction(
                    label: review.isReviewed ? act : sidecarText("bot_thr_review"),
                    isEnabled: review.isReviewed ? review.canAct : review.canReview,
                    needsAll: review.isReviewed
                ) {
                    if review.isReviewed {
                        onAct(review.version)
                    } else {
                        onReview()
                    }
                }
                if let onChange, review.isReviewed {
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Change"), isEnabled: !isBusy, run: onChange),
                        primary: primary,
                        isBusy: isBusy
                    )
                } else {
                    KitButton(action: primary, weight: .primary, isFullWidth: true, isBusy: isBusy)
                }
            }
        }
    }
}

/// Why a step didn't go through, over its button, said at once.
struct BotReviewProblem: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { KitAnnouncement.say(text) }
            .onChange(of: text) { KitAnnouncement.say($0) }
    }
}

enum BotReviewWords {
    static var notYet: String { sidecarText("not_available_yet") }
    static var loadFailed: String { String(localized: "Couldn't load. Check your connection and try again.") }

    /// What is accepted, and for which agents.
    static func ask(_ ask: BotReview.Ask) -> String {
        let title: String
        switch ask.kindId {
        case SdkSidecarReviewAskReviewer: title = sidecarText("delivery_review_title")
        case SdkSidecarReviewAskDrafts: title = sidecarText("templates_drafts")
        case SdkSidecarReviewAskEditor: title = sidecarText("programs_propose")
        case SdkSidecarReviewAskFinish: title = sidecarText("programs_allow_finish")
        case SdkSidecarReviewAskMentor: title = sidecarText("amp_mentor")
        case SdkSidecarReviewAskImport: title = sidecarText("skills_reach")
        case SdkSidecarReviewAskProvider: title = String(localized: "Provider")
        case SdkSidecarReviewAskLicence: title = sidecarText("skills_licence")
        default: title = sidecarText("bot_run_models_title")
        }
        return KitRules.facts([title, ask.agents.isEmpty ? nil : ask.agents.formatted(.list(type: .and))]) ?? title
    }

    /// Why a review or its act stopped; nil for nothing.
    static func problem(_ problemId: String, deviceName: String = "") -> String? {
        switch problemId {
        case "": return nil
        case SdkSidecarReviewProblemRefused: return sidecarText("review_refused")
        case SdkSidecarReviewProblemExpired: return sidecarText("review_expired")
        case SdkSidecarReviewProblemOffline:
            return loadFailed
        case SdkSidecarReviewProblemNotYet: return notYet
        case SdkSidecarReviewProblemUnavailable: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarReviewProblemNotAllowed: return sidecarText("models_not_allowed")
        default:
            return StorageWords.notReady(problemId, deviceName: deviceName) ?? sidecarText("connected_apps_unconfirmed")
        }
    }
}
