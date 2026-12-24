//
//  PlansTests.swift
//  networkTests
//
//  What is asked and said of the person's own AI plans (DESIGN-UI A6, T61).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct PlansTests {
    private func machine(
        name: String = "laptop", isEnclave: Bool = false, stateId: String = SdkSidecarPlanMachineSignedIn,
        canSignIn: Bool = false, canDisconnect: Bool = true, canSetSandbox: Bool = false, isSandboxed: Bool = false
    ) -> PlansScreen.Machine {
        .init(
            id: name, name: name, isEnclave: isEnclave, stateId: stateId, version: "1.2", account: "", plan: "",
            canSignIn: canSignIn, canSetUp: false, canDisconnect: canDisconnect, canSetSandbox: canSetSandbox,
            isSandboxed: isSandboxed, models: [], limits: [], hasCredits: false, isWorkspace: false
        )
    }

    private func step(_ kindId: String, actId: String = "", text: String = "") -> PlansScreen.Step {
        .init(
            revision: "1", kindId: kindId, actId: actId, planId: SdkSidecarPersonalPlanGrok, planName: "Grok",
            company: "xAI", machineName: "laptop", isChanged: false, text: text, exposed: [], privateLines: [],
            code: "", address: "", expireMillis: 0, account: "", newAccount: ""
        )
    }

    @Test func disconnectingSaysWhatItDoesOnThatMachine() throws {
        let asked = step(SdkSidecarPersonalPlanStepConfirm, actId: SdkSidecarPlanMachineDisconnect)
        var screen = PlansScreen()
        screen.machines = [machine()]
        let computer = try #require(PlansWords.question(asked, in: screen))
        #expect(computer.message == sidecarText("google_plan_disconnect"))
        #expect(computer.isDanger)
        screen.machines = [machine(isEnclave: true)]
        #expect(PlansWords.question(asked, in: screen)?.message == sidecarText("google_plan_enclave_disconnect"))
        // a computer and an enclave of one name: neither's words are said of both
        screen.machines = [machine(), machine(isEnclave: true)]
        #expect(PlansWords.question(asked, in: screen)?.message == sidecarText("google_plan_footer"))
    }

    @Test func theCompanysOwnWordsAreShownWhereThereAreSome() {
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepNotice, text: "xAI's words"), in: .init())?.message
            == "xAI's words")
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepNotice), in: .init())?.message
            == sidecarText("plans_grok_notice"))
    }

    @Test func aDisclosureIsNoQuestionOfTwoLines() {
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepDisclosure), in: .init()) == nil)
        #expect(PlansWords.question(step(SdkSidecarPersonalPlanStepCode), in: .init()) == nil)
    }

    @Test func aMachinesActsAreThoseItTakes() {
        let machine = machine(canSignIn: true, canSetSandbox: true, isSandboxed: true)
        #expect(PlansWords.acts(machine, isOfPlan: false)
            == [SdkSidecarPlanMachineSignIn, SdkSidecarPlanMachineSandboxOff, SdkSidecarPlanMachineDisconnect])
        // on the plans' own page the sandbox isn't among them
        #expect(PlansWords.acts(machine, isOfPlan: true)
            == [SdkSidecarPlanMachineSignIn, SdkSidecarPlanMachineDisconnect])
    }

    @Test func aStateThisVersionDoesNotKnowIsSaid() {
        #expect(PlansWords.state(machine(stateId: SdkSidecarPlanMachineSignedIn)) == nil)
        #expect(PlansWords.state(machine(stateId: "new state")) == sidecarText("sidecar_state_unavailable"))
    }
}
