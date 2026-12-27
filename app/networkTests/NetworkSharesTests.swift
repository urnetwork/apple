//
//  NetworkSharesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Sharing a device or a service with another network (owner decisions 1434
/// and 1438).
struct NetworkSharesTests {

    private static let target = NetworkSharesScreen.Target(
        id: "t", name: "Printer", deviceName: "Studio", kindId: SdkSidecarNetworkShareKindService,
        address: "10.1.0.4", protocolName: "tcp", ports: "443", hereAddress: "", isGone: false, isOn: false
    )

    private static let networkId = "0198c3e1-7f7a-7c11-9f63-2b1f2f0c9a10"

    private func share(
        _ stateId: String, sideId: String = SdkSidecarNetworkShareSideGiven, reasonId: String = "",
        networkName: String = "Harbor", keyDeviceName: String = "", dueAt: Date? = nil
    ) -> NetworkSharesScreen.Share {
        .init(
            id: "s", version: 1, sideId: sideId, stateId: stateId, reasonId: reasonId, networkName: networkName,
            networkId: Self.networkId, targets: [Self.target], endsAt: Date(timeIntervalSince1970: 1_800_000_000),
            inviteEndsAt: Date(timeIntervalSince1970: 1_700_000_000), checkNumber: "", keyDeviceName: keyDeviceName,
            dueAt: dueAt, actIds: [], isActing: false
        )
    }

    @Test func eachStateHasItsOwnWords() {
        let ids = [
            SdkSidecarNetworkShareStateInvited, SdkSidecarNetworkShareStateInvitedElsewhere,
            SdkSidecarNetworkShareStateAccepted, SdkSidecarNetworkShareStateRefused, SdkSidecarNetworkShareStateOn,
            SdkSidecarNetworkShareStateUnfinished, SdkSidecarNetworkShareStateWaiting,
            SdkSidecarNetworkShareStateReady, SdkSidecarNetworkShareStatePaused, SdkSidecarNetworkShareStateEnded,
        ]
        #expect(Set(ids.compactMap { NetworkSharesWords.state(share($0)) }).count == ids.count)
        // one that a newer sdk names stands in the list by its network
        #expect(NetworkSharesWords.state(share("newer")) == nil)
        #expect(NetworkSharesWords.title(share("newer")).contains("Harbor"))
        #expect(NetworkSharesWords.title(share("invited", networkName: "")) == sidecarText("netshare_other_network"))
    }

    /// Anybody can call their network Harbor: its id stands wherever it is
    /// listed, and in the question before it may reach something.
    @Test func aNetworkIsNamedWithItsId() throws {
        let accepted = share(SdkSidecarNetworkShareStateAccepted)
        #expect(try #require(NetworkSharesWords.row(accepted)).contains(Self.networkId))
        #expect(NetworkSharesWords.network("Harbor", id: Self.networkId).contains(Self.networkId))
        let question = NetworkSharesWords.question(.init(
            revision: 1, actId: SdkSidecarNetworkShareActTurnOn, share: accepted, lifetimeIds: [], lifetimeId: "",
            isReading: false
        ))
        #expect(try #require(question).contains(Self.networkId))
        #expect(NetworkSharesWords.network("Harbor", id: "") == NetworkSharesWords.network("Harbor"))
    }

    /// On for this device is not on for the network.
    @Test func oneThatWasTakenIsOnForThisDevice() {
        let taken = share(SdkSidecarNetworkShareStateOn, sideId: SdkSidecarNetworkShareSideTaken)
        #expect(NetworkSharesWords.state(taken) != NetworkSharesWords.state(share(SdkSidecarNetworkShareStateOn)))
    }

    @Test func itSaysWhenADeviceHasToComeOnline() throws {
        let due = Date(timeIntervalSince1970: 1_790_000_000)
        let on = share(SdkSidecarNetworkShareStateOn, keyDeviceName: "Laptop", dueAt: due)
        #expect(try #require(NetworkSharesWords.due(on)).contains("Laptop"))
        #expect(NetworkSharesWords.due(share(SdkSidecarNetworkShareStateOn)) == nil)
        #expect(NetworkSharesWords.due(share(SdkSidecarNetworkShareStateEnded, dueAt: due)) == nil)
    }

    /// One that waits for its admin isn't one that is over.
    @Test func aPauseForAnAdminSaysWhose() {
        let reasonId = SdkSidecarNetworkShareReasonMakerLeft
        let given = NetworkSharesWords.reason(share(SdkSidecarNetworkShareStatePaused, reasonId: reasonId))
        let taken = NetworkSharesWords.reason(share(
            SdkSidecarNetworkShareStatePaused, sideId: SdkSidecarNetworkShareSideTaken, reasonId: reasonId
        ))
        let ended = NetworkSharesWords.reason(share(SdkSidecarNetworkShareStateEnded, reasonId: reasonId))
        #expect(Set([given, taken, ended].compactMap { $0 }).count == 3)
    }

    /// The network keeps its storage on a device of its own that is offline: a
    /// refused act says so, and one that was ended says what it waits for.
    @Test func anEndWithoutTheStorageSaysWhichDeviceItWaitsFor() throws {
        let refused = NetworkSharesWords.notice(.init(outcomeId: SdkSidecarNetworkShareOutcomeStorageOffline))
        #expect(refused == sidecarText("unsent_error_holder_offline"))
        var ended = share(SdkSidecarNetworkShareStateEnded, reasonId: SdkSidecarNetworkShareReasonEndedHere)
        #expect(NetworkSharesWords.reason(ended) == sidecarText("netshare_reason_ended_here_unnamed"))
        ended.storageDeviceName = "Studio"
        #expect(try #require(NetworkSharesWords.reason(ended)).contains("Studio"))
        #expect(NetworkSharesWords.blocked("newer") == nil)
    }

    /// Only an act that tells our servers something new says so.
    @Test func theQuestionSaysWhatOurServersLearn() {
        let ids = [SdkSidecarNetworkShareServersLearnTurnOn, SdkSidecarNetworkShareServersLearnUse]
        #expect(Set(ids.compactMap(NetworkSharesWords.serversLearn)).count == ids.count)
        #expect(NetworkSharesWords.serversLearn("") == nil)
    }

    @Test func aTargetSaysHowItIsReached() throws {
        let facts = try #require(NetworkSharesWords.facts(Self.target))
        #expect(facts.contains("Studio"))
        #expect(facts.contains("10.1.0.4"))
        #expect(facts.contains("TCP 443"))
    }

    /// One without a name of its own goes by its device, said once.
    @Test func aTargetWithoutANameGoesByItsDevice() throws {
        let target = NetworkSharesScreen.Target(
            id: "t", name: "", deviceName: "Studio", kindId: SdkSidecarNetworkShareKindService,
            address: "10.1.0.4", protocolName: "tcp", ports: "443", hereAddress: "", isGone: false, isOn: false
        )
        #expect(NetworkSharesWords.name(target).contains("Studio"))
        let facts = try #require(NetworkSharesWords.facts(target))
        #expect(!facts.contains("Studio"))
        #expect(facts.contains("TCP 443"))
    }

    /// Ending and withdrawing are red, and only a yes that opens something
    /// asks for more.
    @Test func eachActIsAQuestionOfItsOwn() {
        let ids = [
            SdkSidecarNetworkShareActTurnOn, SdkSidecarNetworkShareActUse, SdkSidecarNetworkShareActEnd,
            SdkSidecarNetworkShareActWithdraw, SdkSidecarNetworkShareActRemove,
        ]
        let questions = ids.compactMap { id in
            NetworkSharesWords.question(.init(
                revision: 1, actId: id, share: share(SdkSidecarNetworkShareStateOn), lifetimeIds: [], lifetimeId: "",
                isReading: false
            ))
        }
        #expect(Set(questions).count == ids.count)
        #expect(Set(ids.compactMap(NetworkSharesWords.act)).count == ids.count)
        #expect(ids.filter(NetworkSharesWords.isDanger) == [
            SdkSidecarNetworkShareActEnd, SdkSidecarNetworkShareActWithdraw,
        ])
        #expect(NetworkSharesWords.act("newer") == nil)
    }

    @Test func aCodeThatCantBeTakenSaysWhy() {
        #expect(NetworkSharesWords.look(SdkSidecarNetworkShareLookReady) == nil)
        #expect(NetworkSharesWords.look(SdkSidecarNetworkShareLookReading) == nil)
        #expect(NetworkSharesWords.look(SdkSidecarNetworkShareLookOwn) == sidecarText("netshare_look_own"))
        #expect(NetworkSharesWords.look("newer") == sidecarText("netshare_no_code"))
    }

    /// One share's page says nothing of what became of another.
    @Test func whatCameOfAnActStandsAtItsOwnShare() {
        let open = share(SdkSidecarNetworkShareStateOn)
        var screen = NetworkSharesScreen()
        screen.selected = open
        screen.waitingId = open.id
        screen.notice = .init(outcomeId: SdkSidecarNetworkShareOutcomeEnded, shareId: "another")
        #expect(screen.about(open).waitingId == open.id)
        #expect(screen.about(open).notice == nil)
        #expect(screen.aboutOthers.waitingId == nil)
        #expect(screen.aboutOthers.notice == screen.notice)
        #expect(screen.codeNotice == nil)
        // the list alone has all of it
        screen.selected = nil
        #expect(screen.aboutOthers.waitingId == open.id)
        #expect(screen.aboutOthers.notice == screen.notice)
    }

    /// A code has no share yet, so its sheet says why the press did nothing.
    @Test func aCodeThatWasNotMadeSaysSoInItsSheet() {
        var screen = NetworkSharesScreen()
        screen.notice = .init(outcomeId: SdkSidecarNetworkShareOutcomeOffline)
        #expect(screen.codeNotice == screen.notice)
        #expect(screen.about(share(SdkSidecarNetworkShareStateOn)).notice == nil)
    }

    /// The code is shown once, and in no log.
    @Test func aCodeIsNeverPrinted() {
        let invite = NetworkSharesScreen.Invite(code: "SECRET-CODE", endsAt: nil, targets: [])
        #expect(!"\(invite)".contains("SECRET-CODE"))
        #expect(!String(reflecting: invite).contains("SECRET-CODE"))
        var screen = NetworkSharesScreen()
        #expect(!screen.holdsOnceGiven)
        screen.invite = invite
        #expect(screen.holdsOnceGiven)
        var dumped = ""
        dump(screen, to: &dumped)
        #expect(!dumped.contains("SECRET-CODE"))
    }
}
