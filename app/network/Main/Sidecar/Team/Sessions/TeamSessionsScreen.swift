//
//  TeamSessionsScreen.swift
//  URnetwork
//
//  The sessions that the Team's people show each other: asking to use
//  one, using it, and who may use one of the person's own (sdk,
//  sidecar_team_agents_view_controller.go). What may be asked, by whom, for how
//  long and up to what limit is decided there. Names, reasons, tasks and answers
//  are other people's words: text, and never a link.
//

import Foundation
import URnetworkSdk

struct TeamSessionsScreen: SidecarScreenValue {
    struct Session: Identifiable, Equatable {
        let id: String
        var name = ""
        /// what stands together under one heading: a harness on a device
        var groupId = ""
        var harnessName = ""
        /// whose it is, "" where the network has no address of them
        var personName = ""
        var deviceName = ""
        /// an SdkSidecarTeamAgent*
        var stateId = SdkSidecarTeamAgentNone
        /// an SdkSidecarAgentWork*, "" where nothing is said of it
        var workId = ""
        /// an SdkSidecarAgentLevel*, until when, and up to what
        var levelId = ""
        var until: Date?
        var limitText = ""
        var answerUntil: Date?
        var isClosed = false
        var canAsk = false
        var canOpen = false
        var canTakeBack = false
        var isTakingBack = false
        /// it is of another maker's harness, so whose it is chose how tasks are
        /// worked on there
        var isOfOtherHarness = false

        var isOwn: Bool { stateId == SdkSidecarTeamAgentOwn }
    }

    /// How a teammate's tasks are worked on in a session of another maker's
    /// harness, and what bounds them.
    struct Way: Identifiable, Equatable {
        /// an SdkSidecarAgentWay*, "" for a session of our own harness
        let id: String
        /// an SdkSidecarAgentBound*
        var boundId = ""
        /// how many tasks one access has, and how long each may take, else 0
        var taskCount: Int64 = 0
        var taskMinutes: Int64 = 0
        var harnessName = ""
    }

    /// The sessions of one harness on one device, in the order given.
    struct Group: Identifiable, Equatable {
        let id: String
        var sessions: [Session]
    }

    /// The sheet that asks. `id` is this opening's own, which each of its calls
    /// names.
    struct Ask: Identifiable, Equatable {
        let id: Int64
        /// nil once it isn't shown any more
        var session: Session?
        /// an SdkSidecarTeamStep*
        var stateId = SdkSidecarTeamStepEdit
        var levelIds: [String] = []
        var levelId = ""
        var hourChoices: [Int64] = []
        var hours: Int64 = 0
        /// whole dollars, none where the level spends nothing
        var limitChoices: [Int64] = []
        var limitUsd: Int64 = 0
        var reason = ""
        var isReasonTooLong = false
        var canSend = false
        /// a yes takes the place of what they have there now
        var replaces = false
        var replacesUntil: Date?
        /// an SdkSidecarTeamAgentError* or SdkSidecarTeamProjectError*, "" for none
        var errorId = ""

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        /// it could be given tasks
        var isPrompt: Bool { levelId == SdkSidecarAgentLevelPrompt }
    }

    /// What came of the newest task.
    struct Answer: Equatable {
        /// an SdkSidecarAgentAnswer*
        let stateId: String
        var text = ""
    }

    /// A teammate's session, as the person uses it.
    struct Use: Identifiable, Equatable {
        let id: Int64
        let session: Session
        /// an SdkSidecarAgentUse*
        var stateId = SdkSidecarAgentUseLoading
        var canSend = false
        var isSending = false
        var canStop = false
        var isStopping = false
        /// it grows as a task was taken
        var sentCount: Int64 = 0
        /// why it did nothing more for the person, an SdkSidecarAgentHeld*,
        /// "" for nothing
        var heldId = ""
        /// nil until the session's device said it
        var way: Way?
        var answer: Answer?

        var isPrompt: Bool { session.levelId == SdkSidecarAgentLevelPrompt }
        /// it can be reached. What was typed comes back with it
        var takesTasks: Bool { stateId == SdkSidecarAgentUseWorks || stateId == SdkSidecarAgentUseWaits }
    }

    /// Whether the Team sees one of the person's own, and who may use it.
    struct Page: Equatable {
        var harnessName = ""
        /// an SdkSidecarRead*
        var readId = SdkSidecarReadLoading
        /// this device decides about it; else `answeredOnName` does
        var canManage = false
        var answeredOnName = ""
        var isShown = false
        var canShow = false
        /// why it can't be shown, an SdkSidecarAgentShow*, "" for nothing to say
        var showReasonId = ""
        var isChanging = false
        /// how a teammate's tasks can be worked on, the one that is picked, and
        /// whether another can be. None for a session of our own harness
        var ways: [Way] = []
        var wayId = ""
        var canChooseWay = false
        /// what the person agreed to holds no more, and no task runs until they
        /// show the session again
        var isWayChanged = false
        var access: [Access] = []

        var way: Way? { ways.first { $0.id == wayId } }
    }

    struct Access: Identifiable, Equatable {
        let id: String
        var personName = ""
        var deviceName = ""
        var levelId = ""
        var until: Date?
        var spentText = ""
        var limitText = ""
        /// an SdkSidecarAgentBound*, and what of so many tasks was used
        var boundId = ""
        var taskUsedCount: Int64 = 0
        var taskCount: Int64 = 0
        /// it works for them now
        var isWorking = false
        var isEnding = false
    }

    /// The question before an access ends: a teammate's, or the person's own to
    /// a teammate's session.
    struct End: Identifiable, Equatable {
        let id: Int64
        var isOwnAccess = false
        var personName = ""
        var deviceName = ""
    }

    /// An answer that goes to a teammate once the person says so.
    struct Outgoing: Identifiable, Equatable {
        /// of this very text: with an earlier one nothing is sent
        let id: String
        var sessionName = ""
        var personName = ""
        /// what they asked for
        var task = ""
        /// all of it, to the letter as it is sent
        var text = ""
        var until: Date?
        var canSend = false
        /// an SdkSidecarAgentBlocked*, "" for one that may go
        var blockedId = ""
        var isSending = false
        var isKeeping = false
    }

    /// What came of the last act: `errorId` "" where it was done.
    struct Notice: Equatable {
        /// an SdkSidecarTeamAgentAct*, and an error as the sheet that asks has it
        let actId: String
        var errorId = ""
        var personName = ""
        var answeredOnName = ""

        var isDone: Bool { errorId.isEmpty }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var sessions: [Session] = []
    var hasMore = false
    var offersSearch = false
    /// nothing is like what was searched
    var hasNoMatch = false
    /// the Team's rules don't let its people ask yet
    var isClosedByRules = false
    var canChangeRules = false
    var ask: Ask?
    var use: Use?
    var page: Page?
    var end: End?
    var outgoing: [Outgoing] = []
    var notice: Notice?

    var groups: [Group] {
        var groups: [Group] = []
        for session in sessions {
            if let last = groups.indices.last, groups[last].id == session.groupId {
                groups[last].sessions.append(session)
            } else {
                groups.append(Group(id: session.groupId, sessions: [session]))
            }
        }
        return groups
    }

    /// The Team has none of this any more, or the person isn't in it.
    var isGone: Bool { shown.body == .unavailable || shown.body == .notAllowed }
}
