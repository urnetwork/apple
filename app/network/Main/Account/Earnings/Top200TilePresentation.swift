//
//  Top200TilePresentation.swift
//  URnetwork
//
//  What the Earnings Top 200 tile shows (apple/LEADERTOP.md §8, owner
//  decision 2026-10-29), from GET /sn/top/me, so it shows the same projected
//  position, margin and label as the Protocol leaderboard. Pure, so the
//  states are tested without a view.
//

import Foundation

struct Top200TilePresentation: Equatable {

    /// What the tile offers.
    enum Action: Equatable {
        /// binding is closed: the "Claiming opens soon" note, no claim
        /// button and no Sign fleet binding (Q16)
        case claimingSoon
        /// binding is open: the existing claim flow, Claim your spot and
        /// Sign fleet binding, with the warning
        case claim
        /// the network claimed a spot that hasn't started: when it does, and
        /// Sign fleet binding while binding is open
        case starts(SnTopSpotStartInfo, signs: Bool)
        /// the network has claimed: its fleet, and Sign fleet binding while
        /// binding is open (bindings renew per epoch window)
        case claimed(signs: Bool)
    }

    /// nil for a starting spot of a network without a rank
    let position: Int?
    let label: SnTopLabel?
    let margin: Double
    /// the claimed fleet, as the Protocol board's detail sheet shows it
    let fleet: SnTopFleetInfo?
    let action: Action
    /// close to the Top 200 line, the sdk's one rule (SnTopTile.closeToLine):
    /// the claim flow says so
    let closeToLine: Bool
    /// a claimed tile warns its spot is at risk, the sdk's word
    /// (SnTopTile.demotionWarning): close to the line, or 20% or more below it
    let demotionWarning: Bool

    /**
     * The tile the sdk decides (SnTopTile; owner, 2026-12-08: "Fix now,
     * through the SDK"): the claim flow for a network the server prompts to
     * claim, whatever fleets it lists, its fleet for one that has claimed, when
     * the spot starts for one whose claim is on record before that, ranked or
     * not, and none for any other network, or a GET /sn/top/me that failed or is
     * not served yet; the Protocol tab shows where it ranks.
     */
    static func of(_ top: SnTopMeResultInfo?) -> Top200TilePresentation? {
        guard let top else {
            return nil
        }
        let tile = top.tile
        switch tile.kind {
        case .starts:
            guard let row = top.me.row, let start = row.start else {
                return nil
            }
            let ranked = top.me.rankedRow
            return Top200TilePresentation(
                position: ranked?.position,
                label: ranked?.label,
                margin: row.margin,
                fleet: nil,
                action: .starts(start, signs: tile.action == .sign),
                closeToLine: false,
                demotionWarning: false
            )
        case .claim:
            guard let row = top.me.rankedRow else {
                return nil
            }
            return Top200TilePresentation(
                position: row.position,
                label: row.label,
                margin: row.margin,
                fleet: nil,
                action: tile.action == .claim ? .claim : .claimingSoon,
                closeToLine: tile.closeToLine,
                demotionWarning: false
            )
        case .claimed:
            guard let row = top.me.rankedRow, let fleet = row.fleets.first else {
                return nil
            }
            return Top200TilePresentation(
                position: row.position,
                label: row.label,
                margin: row.margin,
                fleet: fleet,
                action: .claimed(signs: tile.action == .sign),
                closeToLine: tile.closeToLine,
                demotionWarning: tile.demotionWarning
            )
        case .none:
            return nil
        }
    }

    /// "#1 of 142 claimed", when the validator's summary ranks the fleet
    var validatorRank: String? {
        guard let fleet, let rank = fleet.validatorRank else {
            return nil
        }
        if let of = fleet.validatorRankOf {
            return ProtocolText.detailValidatorRankValue(rank: rank, of: of)
        }
        return ProtocolFormat.rank(rank)
    }
}
