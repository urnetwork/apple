//
//  BotRoute.swift
//  URnetwork
//
//  The Bot tab's screens over the run (DESIGN-UI T1 to T72).
//

import Foundation
import URnetworkSdk

enum BotRoute: SidecarRoute {
    /// the sessions, with what is looked for in them (T9)
    case sessions(query: String)
    /// one that another device or an enclave has open (T9, T2)
    case remoteSession(BotRemoteSession)
    /// where agents run (T2), with one harness's agents open, "" for none
    case harnesses(openId: String = "")
    /// every agent's messages, and what they ask of the person (T5)
    case agents
    /// one agent (T8), and what it has
    case agent(name: String)
    case agentPart(name: String, part: BotAgentPart)
    /// the model picker (T4), and the model for where the next session's own
    /// fails
    case models
    case fallback
    case programs
    case skills
    case templates
    /// what an agent has beside its model, "" for the default (T31)
    case amplifiers(agentId: String)
    /// the plan of a run that this device's harness holds (T25)
    case plan(agentId: String, runId: String)
    /// what is left open (T35), of every run and at its top where these are ""
    case leftOpen(agentId: String, runId: String, itemId: String)
    /// the folders of sessions whose work is on this device alone (T85)
    case unsavedWork
    /// what removed devices erased of the conversations, for the person to say
    case hiddenTexts

    /// a page of Account that the Bot's pages lead to, over them: the models'
    /// settings, the plans and the compute balance
    case account(SidecarAccountRoute)
    /// the runs in sessions of other harnesses (T19), at one of them, "" for
    /// the list
    case attachedRuns(runId: String)
    /// a file that an answer, a session or a draft names (T43 to T46)
    case file(FileEditorTarget)
    /// a page of the programs, the templates and the skills over their lists
    case programPage(BotProgramPage)

    static let everythingLeftOpen = BotRoute.leftOpen(agentId: "", runId: "", itemId: "")

    init?(screenId: String) {
        switch screenId {
        case SdkSidecarShellScreenNeedsYou:
            // what waits on the person, of every agent on every device
            self = .agents
        default:
            return nil
        }
    }
}
