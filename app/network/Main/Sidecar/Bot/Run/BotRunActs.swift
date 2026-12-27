//
//  BotRunActs.swift
//  URnetwork
//
//  What the person does to one thing inside a run that goes on (DESIGN-UI
//  T25): stop one job of it, and take back a message that the agent hasn't
//  been given. The bot's own session and a session elsewhere show it the same.
//

import SwiftUI
import URnetworkSdk

/// What became of them.
struct BotRunActs: Equatable {
    var stoppingJobIds: Set<String> = []
    var takingBackIds: Set<String> = []
    /// how many messages came back, and the text of the last
    var returnedCount: Int64 = 0
    var returnedText = ""
    /// the last act that did nothing, an SdkSidecarRunAct*, "" for none, and why
    var failedActId = ""
    var failedId = ""
}

extension BotRunActs {
    init(_ acts: SdkSidecarRunActs) {
        self.init(
            stoppingJobIds: Set(acts.stoppingJobIds.map(sidecarStrings) ?? []),
            takingBackIds: Set(acts.takingBackIds.map(sidecarStrings) ?? []),
            returnedCount: acts.returnedCount, returnedText: acts.returnedText,
            failedActId: acts.failed, failedId: acts.failedId
        )
    }
}

/// A message that the agent hasn't been given. The person's own words, or an
/// agent's or somebody else's.
struct BotQueuedMessage: Identifiable, Equatable {
    let id: String
    /// an SdkSidecarThreadSay*: for its next step, or once it has no other work
    let howId: String
    let text: String
    let canTakeBack: Bool
}

/// What stands at a job's row in place of nothing.
enum BotJobStop: Equatable {
    case offered
    /// the person told it to stop
    case running

    /// Nil for a row that is no job, or one that has begun to answer or ended.
    init?(_ row: BotThreadRow, _ acts: BotRunActs?) {
        guard let acts, case .tool(let tool) = row.part, !tool.jobId.isEmpty,
              [SdkSidecarThreadToolQueued, SdkSidecarThreadToolBackground].contains(tool.stateId) else { return nil }
        self = acts.stoppingJobIds.contains(tool.jobId) ? .running : .offered
    }
}

enum BotRunActWords {
    /// Why the last one did nothing, nil for nothing to say.
    static func failed(_ acts: BotRunActs) -> String? {
        guard !acts.failedActId.isEmpty else { return nil }
        switch acts.failedId {
        case SdkSidecarRunActTaken: return sidecarText("run_act_failed_taken")
        case SdkSidecarRunActOlder: return sidecarText("run_act_failed_older")
        case SdkSidecarRunActNotSent: return sidecarText("run_act_failed_not_sent")
        case SdkSidecarRunActRefused:
            return sidecarText(
                acts.failedActId == SdkSidecarRunActStopJob
                    ? "run_act_failed_refused_job" : "run_act_failed_refused_message"
            )
        default: return sidecarText("run_act_failed_unsure")
        }
    }

    static func how(_ message: BotQueuedMessage) -> String {
        sidecarText(
            message.howId == SdkSidecarThreadSaySteer ? "run_act_queued_steer" : "run_act_queued_follow_up"
        )
    }
}

/// What waits until the agent reads it, over the composer. One that the person
/// didn't write has no button and no reason.
struct BotQueuedMessages: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let messages: [BotQueuedMessage]
    /// of a device from before the acts: the texts alone
    let texts: [String]
    let takingBackIds: Set<String>
    /// nil where none can be taken back here
    let onTakeBack: ((BotQueuedMessage) -> Void)?

    var body: some View {
        if messages.isEmpty {
            ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                Text(verbatim: sidecarText("bot_run_waiting_to_go", text))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
                    .lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: sidecarText("run_act_queued"))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityAddTraits(.isHeader)
                ForEach(messages) { message in
                    HStack(alignment: .center, spacing: KitSpace.s) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: sidecarName(message.text))
                                .font(themeManager.currentTheme.kitDetailFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                                .lineLimit(3)
                            Text(verbatim: BotRunActWords.how(message))
                                .font(themeManager.currentTheme.kitDetailFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if message.canTakeBack, let onTakeBack {
                            KitButton(
                                action: KitAction(label: sidecarText("run_act_take_back")) { onTakeBack(message) },
                                weight: .text, isBusy: takingBackIds.contains(message.id)
                            )
                        }
                    }
                }
            }
        }
    }
}

/// Something the person said or did that didn't arrive, or may not have.
struct BotFailedLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.dangerColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .onAppear { KitAnnouncement.say(text) }
            .onChange(of: text) { KitAnnouncement.say($0) }
    }
}
