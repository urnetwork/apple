//
//  Top200TilePresentationTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * The Earnings Top 200 tile reads GET /sn/top/me (apple/LEADERTOP.md §8):
 * which tile, what it offers and whether the network is close to the line
 * are the sdk's (SnTopTile, with its rules tested in the sdk; owner,
 * 2026-12-08: "Fix now, through the SDK"), and the tile draws them with the
 * row's position, margin, label and fleet. The claimed detail sheet's facts
 * are here too, since the tile shows them as the sheet does.
 */
struct Top200TilePresentationTests {

    private static let enUS = Locale(identifier: "en_US")

    /// `claimPrompt` defaults to the server's rule: measurable, inside the
    /// top 200 and no active claimed fleet. `tile` is the sdk's answer.
    private static func top(
        position: Int,
        margin: Double = 0.12,
        label: SnTopLabel? = .estimate,
        measurable: Bool = true,
        claimPrompt: Bool? = nil,
        bindingOpen: Bool = false,
        fleets: [SnTopFleetInfo] = [],
        start: SnTopSpotStartInfo? = nil,
        tile: SnTopTileInfo = SnTopTileInfo()
    ) -> SnTopMeResultInfo {
        SnTopMeResultInfo(
            snapshot: SnTopSnapshotInfo(id: "s", bindingOpen: bindingOpen),
            me: SnTopMeInfo(row: SnTopRowInfo(
                position: position,
                margin: margin,
                label: label,
                measurable: measurable,
                claimPrompt: claimPrompt ?? (measurable && 1 <= position && position <= 200 && fleets.isEmpty),
                isMe: true,
                fleets: fleets,
                start: start
            )),
            tile: tile
        )
    }

    private static let fleet = SnTopFleetInfo(
        uid: 81,
        generation: 2,
        validToEpoch: 16,
        replicaScore: 312.4,
        validatorScore: 312.44,
        validatorRank: 1,
        validatorRankOf: 142,
        selected: true,
        incentive: 0.018,
        incentiveStale: true
    )

    @Test func whileBindingIsClosedTheTileSaysClaimingOpensSoon() {
        let tile = Top200TilePresentation.of(Self.top(position: 173, bindingOpen: false, tile: SnTopTileInfo(kind: .claim, action: .claimingSoon)))
        #expect(tile?.action == .claimingSoon)
        #expect(tile?.position == 173)
        #expect(tile?.label == .estimate)
        #expect(tile?.margin == 0.12)
        #expect(tile?.fleet == nil)
        #expect(tile?.closeToLine == false)
    }

    @Test func whenBindingOpensTheExistingClaimFlowShows() {
        let tile = Top200TilePresentation.of(Self.top(position: 173, bindingOpen: true, tile: SnTopTileInfo(kind: .claim, action: .claim)))
        #expect(tile?.action == .claim)
    }

    @Test func aNetworkWhoseFleetsLapsedIsPromptedAgain() {
        // the sdk puts a row the server prompts on the claim flow, not its fleet
        let tile = Top200TilePresentation.of(Self.top(position: 40, claimPrompt: true, bindingOpen: true, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claim, action: .claim)))
        #expect(tile?.action == .claim)
        #expect(tile?.fleet == nil)
    }

    @Test func onlyATileTheSdkGivesShows() {
        #expect(Top200TilePresentation.of(nil) == nil)
        // the sdk gives none: just outside the line, or not measurable
        #expect(Top200TilePresentation.of(Self.top(position: 201, margin: -0.01)) == nil)
        #expect(Top200TilePresentation.of(Self.top(position: 150, label: .notMeasurable, measurable: false)) == nil)
        // not ranked, whatever the tile says
        #expect(Top200TilePresentation.of(Self.top(position: 0, tile: SnTopTileInfo(kind: .claim, action: .claim))) == nil)
        let unranked = SnTopMeResultInfo(snapshot: SnTopSnapshotInfo(id: "s"), me: SnTopMeInfo(row: nil))
        #expect(Top200TilePresentation.of(unranked) == nil)
    }

    @Test func aClaimedNetworkSeesItsFleetAndSignsOnlyWhileBindingIsOpen() {
        let open = Top200TilePresentation.of(Self.top(position: 1, bindingOpen: true, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claimed, action: .sign)))
        #expect(open?.action == .claimed(signs: true))
        #expect(open?.fleet == Self.fleet)
        #expect(open?.validatorRank == "#1 of 142 claimed")
        let closed = Top200TilePresentation.of(Self.top(position: 1, bindingOpen: false, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claimed, action: .none)))
        #expect(closed?.action == .claimed(signs: false))
        // a claimed network keeps its tile outside the line, where it earns nothing
        let below = Top200TilePresentation.of(Self.top(position: 260, margin: -0.3, label: .unlikely, bindingOpen: true, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claimed, action: .sign)))
        #expect(below?.action == .claimed(signs: true))
    }

    /// The server ends the claim prompt once a binding is on record, so the
    /// tile was gone, and with it the claim it shows, from then until the
    /// spot's first epoch.
    @Test func aSpotThatHasNotStartedSaysWhenRankedOrNot() {
        let start = SnTopSpotStartInfo(epoch: 13, date: Date(timeIntervalSince1970: 1_798_828_800))
        let ranked = Top200TilePresentation.of(Self.top(position: 173, claimPrompt: false, bindingOpen: true, start: start, tile: SnTopTileInfo(kind: .starts, action: .sign)))
        #expect(ranked?.action == .starts(start, signs: true))
        #expect(ranked?.position == 173)
        #expect(ranked?.label == .estimate)
        let unranked = Top200TilePresentation.of(Self.top(position: 0, label: .notMeasurable, measurable: false, start: start, tile: SnTopTileInfo(kind: .starts, action: .none)))
        #expect(unranked?.action == .starts(start, signs: false))
        #expect(unranked?.position == nil)
        #expect(unranked?.label == nil)
    }

    @Test func theStartOfASpotReadsItsEpochAndDate() {
        let utc = TimeZone(identifier: "UTC")!
        #expect(ProtocolText.spotStart(SnTopSpotStartInfo(epoch: 13, date: Date(timeIntervalSince1970: 1_798_828_800)), locale: Self.enUS, timeZone: utc)
            == "Your spot starts with epoch 13, around Jan 1, 2027.")
        #expect(ProtocolText.spotStart(SnTopSpotStartInfo(epoch: 13), locale: Self.enUS, timeZone: utc)
            == "Your spot starts with epoch 13.")
    }

    @Test func closeToTheLineIsTheSdks() {
        // the claim flow's "close to the line" line
        let claim = Top200TilePresentation.of(Self.top(position: 196, bindingOpen: true, tile: SnTopTileInfo(kind: .claim, action: .claim, closeToLine: true)))
        #expect(claim?.closeToLine == true)
        #expect(claim?.demotionWarning == false)
    }

    /// A claimed tile warns its spot is at risk when the sdk says so
    /// (SnTopTile.demotionWarning: close to the line, or 20% or more below it;
    /// owner, 2026-12-08: "Show the warning"), never on closeness alone.
    @Test func theClaimedWarningIsTheSdks() {
        let near = Top200TilePresentation.of(Self.top(position: 205, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claimed, action: .none, closeToLine: true, demotionWarning: true)))
        #expect(near?.demotionWarning == true)
        let below = Top200TilePresentation.of(Self.top(position: 320, margin: -0.6, label: .unlikely, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claimed, action: .none, demotionWarning: true)))
        #expect(below?.demotionWarning == true)
        let unwarned = Top200TilePresentation.of(Self.top(position: 205, fleets: [Self.fleet], tile: SnTopTileInfo(kind: .claimed, action: .none, closeToLine: true)))
        #expect(unwarned?.demotionWarning == false)
    }

    /// GET /sn/top/me answers 404 until the server's routes deploy: the
    /// tile stays away rather than showing broken, and Earnings still loads.
    @MainActor
    @Test func aFailedStandingReadLeavesNoTile() async {
        let client = EarningsPreviewClient(
            top: nil,
            epochs: [AccountEpochInfo(epoch: 42, startMillis: 0, endMillis: 1, points: 10, shareBps: 5)]
        )
        let viewModel = EarningsViewModel(client: client)
        await viewModel.refresh()
        #expect(viewModel.top200Tile == nil)
        #expect(viewModel.epochs.count == 1)

        // once it reads, the tile shows; a later failed read keeps it
        client.topInfo = Self.top(position: 173, bindingOpen: false, tile: SnTopTileInfo(kind: .claim, action: .claimingSoon))
        await viewModel.refresh()
        #expect(viewModel.top200Tile?.action == .claimingSoon)
        client.topInfo = nil
        await viewModel.refresh()
        #expect(viewModel.top200Tile?.action == .claimingSoon)
    }

    @Test func aFleetTheValidatorHasNotRankedHasNoRankLine() {
        let unranked = SnTopFleetInfo(uid: 77)
        let tile = Top200TilePresentation.of(Self.top(position: 202, bindingOpen: true, fleets: [unranked], tile: SnTopTileInfo(kind: .claimed, action: .sign)))
        #expect(tile?.validatorRank == nil)
    }

    // MARK: the claimed detail sheet

    @Test func theSheetListsWhatIsKnownInOrder() {
        let row = SnTopRowInfo(position: 1, fleets: [Self.fleet])
        let facts = ProtocolClaimedDetail.facts(row: row, fleet: Self.fleet, locale: Self.enUS)
        #expect(facts.map(\.label) == [
            "Projected rank",
            "Validator rank",
            "Validator score",
            "Board replica score",
            "On-chain incentive",
            "Generation",
            "Claim valid until",
        ])
        #expect(facts.map(\.value) == [
            "#1",
            "#1 of 142 claimed",
            "312.4",
            "312.4",
            "1.8% · stale",
            "2",
            "Epoch 16",
        ])
    }

    @Test func theSheetLeavesOutWhatTheValidatorAndChainHaveNotSaid() {
        let bare = SnTopFleetInfo(uid: 77, generation: 1, validToEpoch: 9, replicaScore: 40.7)
        let row = SnTopRowInfo(position: 202, fleets: [bare])
        let facts = ProtocolClaimedDetail.facts(row: row, fleet: bare, locale: Self.enUS)
        #expect(facts.map(\.label) == ["Projected rank", "Board replica score", "Generation", "Claim valid until"])
        #expect(ProtocolClaimedDetail.selection(bare) == nil)
    }

    @Test func selectionReadsSelectedOrNot() {
        #expect(ProtocolClaimedDetail.selection(Self.fleet) == "Selected")
        var notSelected = Self.fleet
        notSelected.selected = false
        #expect(ProtocolClaimedDetail.selection(notSelected) == "Not selected")
    }

    @Test func incentiveIsAPercentOfTheSubnets() {
        #expect(ProtocolClaimedDetail.incentivePercent(0.018, locale: Self.enUS) == "1.8%")
        #expect(ProtocolClaimedDetail.incentivePercent(0, locale: Self.enUS) == "0.0%")
    }
}
