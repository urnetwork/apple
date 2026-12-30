//
//  EarningsTiles.swift
//  URnetwork
//
//  The tiles of the Earnings screen: the Top 200
//  standing, the Bittensor wallet block, the unclaimed alpha tile, the
//  settlement v2 tile, the network payout consent card, the SN payout line of
//  the points card and the epoch history rows.
//

import SwiftUI
import URnetworkSdk

/// The network's Top 200 standing (apple/LEADERTOP.md §8), as the Protocol
/// leaderboard projects it: the position, the margin to the 200 line and
/// the label. While binding is closed a projected top-200 network sees that
/// claiming opens soon, with no button and no Sign fleet binding (Q16); once
/// it opens, the gold Claim your spot, the one tap that claims it from this
/// app, and Sign fleet binding, where this device signs the binding a fleet
/// operator who runs the fleet by hand builds on ur.io. A claimed network sees
/// its fleet's UID and the validator's rank and selection, and a link to its
/// spot; one whose spot hasn't started sees when it does. Every claim prompt
/// warns that a fleet ranked 201 or lower earns nothing.
struct Top200Tile: View {

    @EnvironmentObject var themeManager: ThemeManager

    let tile: Top200TilePresentation
    /// the one-tap claim's newest snapshot (Top200ClaimStore)
    let claim: Top200ClaimInfo
    /// the one tap
    let tapClaim: () -> Void
    /// opens the Top 200 screen
    let openClaim: () -> Void
    /// opens Sign fleet binding
    let sign: () -> Void
    /// the leaderboard's Protocol tab
    let seeBoard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            HStack(spacing: KitSpace.s) {
                UrLabel(text: "Top 200")
                Spacer(minLength: 0)
                if let label = tile.label {
                    ProtocolLabelChip(label: label)
                }
                if tile.fleet != nil {
                    Image(systemName: "crown.fill")
                        .foregroundColor(ThemePalette.proGoldTextColor)
                        .accessibilityHidden(true)
                }
            }

            if let position = tile.position {
                HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                    Text(verbatim: ProtocolFormat.rank(position))
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text(verbatim: ProtocolText.earningsProjected(margin: tile.margin))
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if case .starts(let start, _) = tile.action {
                ProtocolSpotStartLine(start: start)
                    .accessibilityIdentifier("earnings.top200.starts")
            }

            if let fleet = tile.fleet {
                fleetStatus(fleet)
            }

            Text(verbatim: ProtocolText.earningsBody)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)

            switch tile.action {
            case .claimingSoon:
                claimingSoon
            case .claim:
                claimFlow
            case .starts(_, let signs), .claimed(let signs):
                Text("Emission is paid to your coldkey directly. A binding lasts up to 12 epochs, then it has to be renewed.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                // the spot is at risk, the sdk's word: close to the line, or
                // 20% or more below it
                if tile.demotionWarning {
                    Text("Your score is close to the eviction floor. Add routable IPs to keep the spot.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(.urAmber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if signs {
                    UrButton(
                        text: "Sign fleet binding",
                        action: sign,
                        style: .secondary,
                        isFullWidth: false,
                        accessibilityIdentifier: "earnings.top200.sign"
                    )
                }
                if let open = Top200ClaimText.text("top200_claim_open") {
                    link(open, action: openClaim)
                        .accessibilityIdentifier("earnings.top200.open")
                }
            }

            link(ProtocolText.earningsSeeBoard, action: seeBoard)
                .accessibilityIdentifier("earnings.top200.board")
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.group)
                .stroke(ThemePalette.accentMarkColor.opacity(0.6), lineWidth: 1)
        )
        .accessibilityIdentifier("earnings.top200")
    }

    private func link(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: KitSpace.xs) {
                Text(verbatim: label)
                    .font(themeManager.currentTheme.secondaryBodyBoldFont)
                Image(systemName: "chevron.right")
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .accessibilityHidden(true)
            }
            .foregroundColor(.urLightBlue)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The claimed fleet: its UID, the validator's rank, and whether the
    /// validator selected it this tempo.
    private func fleetStatus(_ fleet: SnTopFleetInfo) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            ProtocolUidBadge(uid: fleet.uid)
            if let rank = tile.validatorRank {
                Text(verbatim: ProtocolText.detailValidatorRank + " " + rank)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let selection = ProtocolClaimedDetail.selection(fleet) {
                Text(verbatim: selection)
                    .font(themeManager.currentTheme.secondaryBodyBoldFont)
                    .foregroundColor(fleet.selected == true ? .urGreen : themeManager.currentTheme.textMutedColor)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Binding is closed: a note in place of the claim button.
    private var claimingSoon: some View {
        HStack(alignment: .top, spacing: KitSpace.s) {
            Image(systemName: "clock")
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(.urLightBlue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: ProtocolText.earningsClaimingSoon)
                    .font(themeManager.currentTheme.bodyBoldFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Text(verbatim: ProtocolText.earningsClaimingSoonBody)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(KitSpace.m)
        .background(
            RoundedRectangle(cornerRadius: KitRadius.group)
                .fill(themeManager.currentTheme.backgroundColor.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.group)
                .stroke(themeManager.currentTheme.borderBaseColor, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("earnings.top200.soon")
    }

    /// Binding is open: the one tap, with what it does and costs above it, as
    /// that has to be read first. The button claims while the sdk says it may
    /// (TileTaps), and always opens the Top 200 screen.
    private var claimFlow: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if claim.loaded {
                // the button says the title of a claim that waits for its tap
                if claim.titleId != claim.actionLabelId, let title = Top200ClaimText.text(claim.titleId, claim: claim) {
                    Text(verbatim: title)
                        .font(themeManager.currentTheme.bodyBoldFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if claim.fitsTile {
                    Top200ClaimParagraphs(claim: claim)
                }
            } else {
                Top200ClaimSkeleton(framed: false)
            }
            // close to the line, the sdk's rule, as the Protocol card's prompt says
            if tile.closeToLine {
                Text(verbatim: ProtocolText.claimBorderline)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(.urAmber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // the claim's own texts end with the same warning where they have it
            if claim.warningId.isEmpty || !claim.fitsTile {
                Text(verbatim: ProtocolText.claimWarning)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: {
                if claim.tileTaps {
                    tapClaim()
                }
                openClaim()
            }) {
                HStack(spacing: KitSpace.s) {
                    Text("Claim your spot")
                        .font(themeManager.currentTheme.bodyBoldFont)
                    Image(systemName: "chevron.right")
                        .font(themeManager.currentTheme.kitCaptionFont)
                        .accessibilityHidden(true)
                }
                .foregroundColor(.urReferralGoldInk)
                .padding(.horizontal, KitSpace.l)
                .padding(.vertical, KitSpace.s)
                .background(introProGold)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("earnings.top200.claim")
            Button(action: sign) {
                Text("Sign fleet binding")
                    .font(themeManager.currentTheme.bodyBoldFont)
                    .foregroundColor(ThemePalette.proGoldLightTextColor)
                    .padding(.horizontal, KitSpace.l)
                    .padding(.vertical, KitSpace.s)
                    .overlay(Capsule().stroke(ThemePalette.proGoldLightTextColor, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("earnings.top200.sign")
        }
    }
}

/// The Bittensor wallet block: the connect call when none is attached, the
/// coldkey and the settlement note once it is. While no wallet is read and the
/// payout key is on this device, the key's address takes the connect call's
/// place, so the one tap leaves no second wallet to connect. A wallet
/// connected without a signed payout consent can be disconnected
/// (WalletDisconnectSheet), and with no wallet at all the card says the
/// earnings can't be paid out.
struct BittensorWalletCard: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

    let wallet: SnWalletInfo?
    /// the payout key on this device, while no wallet is read: shown in place
    /// of the connect call, which would invite a second wallet
    var localKey: BittensorWalletCardLocalKey? = nil
    let shortAddress: (String) -> String
    let connect: () -> Void
    /// the wallet read failed with no cached wallet: whether one is connected
    /// is unknown, so no connect offer
    var loadFailed: Bool = false
    var retry: () -> Void = {}
    /// Disconnect wallet, while the wallet read says the owner can
    /// (SnGetWalletResult.Disconnectable); nil offers none
    var disconnect: (() -> Void)? = nil
    /// the wallet read found no wallet on the network (SnGetWalletResult.HasWallet false)
    var noPayoutWallet: Bool = false

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            UrLabel(text: "Bittensor wallet")
            if let wallet {
                HStack(spacing: KitSpace.s) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(ThemePalette.accentMarkColor)
                    Text(verbatim: shortAddress(wallet.coldkeySs58))
                        .font(themeManager.currentTheme.kitCodeFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Button(action: {
                        EarningsClipboard.copy(wallet.coldkeySs58)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            copied = false
                        }
                    }) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                Text("Connected to the UR protocol. Claims land here. Alpha accrues from the next epoch after connecting.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                if let disconnect {
                    Spacer().frame(height: KitSpace.xs)
                    BittensorKeyDestructiveButton(
                        text: "Disconnect wallet",
                        filled: false,
                        accessibilityIdentifier: "earnings.wallet.disconnect",
                        action: disconnect
                    )
                }
            } else if loadFailed {
                SectionLoadFailedView(retry: retry)
            } else if let localKey {
                HStack(spacing: KitSpace.s) {
                    Image(systemName: localKey.linked ? "checkmark.seal.fill" : "key.fill")
                        .foregroundColor(localKey.linked ? ThemePalette.accentMarkColor : themeManager.currentTheme.textMutedColor)
                        .accessibilityHidden(true)
                    Text(verbatim: shortAddress(localKey.address))
                        .font(themeManager.currentTheme.kitCodeFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Spacer()
                }
                .accessibilityIdentifier("earnings.wallet.localKey")
                if localKey.linked {
                    Text("Connected to the UR protocol. Claims land here. Alpha accrues from the next epoch after connecting.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                } else {
                    Text("Your key is on this device, but payouts aren't set up yet.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                if noPayoutWallet {
                    Text("No payout wallet. Your earnings can't be paid out until you connect one.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                WalletNotRetroactiveNote()
                Spacer().frame(height: KitSpace.xs)
                UrButton(text: "Connect Bittensor wallet", action: connect)
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }
}

/// The payout key on this device as the wallet card shows it: its address, and
/// whether the network's consent pays it yet. Nil without a stored key.
struct BittensorWalletCardLocalKey: Equatable {

    let address: String
    let linked: Bool

    init?(card: BittensorKeyCardInfo) {
        guard !card.storedAddress.isEmpty else {
            return nil
        }
        address = card.storedAddress
        linked = card.state == SdkBittensorLocalKeyStateSaveLaterLinked
    }
}

/// Alpha waiting in the vault. Only shown once a wallet is attached; alpha
/// is not retroactive.
struct UnclaimedAlphaTile: View {

    @EnvironmentObject var themeManager: ThemeManager

    /// unknown until a claims read answers: "-", never 0
    let total: SnClaimsTotalInfo
    let claimableEpochs: Int
    /// something claimable, or a claim in flight, which Claim opens
    /// (EarningsViewModel.claimTileEnabled)
    let claimEnabled: Bool
    let claim: () -> Void
    /// the claim card's disclaimer (sdk BittensorFundsDisclaimer*): Earnings
    /// shows it once, here only while the payout card has none
    var fundsDisclaimer: String = SdkBittensorFundsDisclaimerNone
    /// the newest claims read failed: the figure is the last read's, and
    /// this says why
    var readFailure: SnClaimsReadFailure? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            UrLabel(text: "Unclaimed")
            HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                Text(verbatim: total.known ? SnAlpha.formatAmount(rao: total.claimableRao) : "-")
                    .font(themeManager.currentTheme.titleCondensedFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                if total.known {
                    Text(verbatim: SnAlpha.symbol)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                Spacer()
            }
            Text(SnClaimText.claimableEpochs(claimableEpochs))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            if let readFailure {
                readFailure.text
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer().frame(height: KitSpace.s)
            UrButton(text: "Claim", action: claim, enabled: claimEnabled)
            BittensorFundsDisclaimerText(disclaimer: fundsDisclaimer)
                .padding(.top, KitSpace.xs)
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }
}

extension SnClaimsReadFailure {
    /// The line for its kind, in the store's words, or the error's own words
    /// for the other kind.
    var text: Text {
        switch kind {
        case SdkSnClaimsReadErrorKindUnreachable:
            return Text("The chain RPC is unreachable. Try again.")
        case SdkSnClaimsReadErrorKindConnectWallet:
            return Text("Connect a Bittensor wallet first.")
        default:
            return Text(verbatim: detail)
        }
    }
}

/// Settlement v2, beside the v1 unclaimed tile: the coldkey's balance in
/// each operator pool's STSettlementVault2, which never expires. Claimable
/// is the headline, then what was earned (the finalized cumulative) and
/// paid, and what a committed root adds while it awaits finalization. A
/// ledger that cannot be read says "Unavailable", never 0. Claim opens the
/// v2 claim dialog once v2 claims are configured. A capture the flag account
/// is a row of its own, named, under the provider pool's; a pool that could
/// not be read says so in its row; while both accounts are claimable the
/// device's claim is "Claim both"; and each slot the network's clients won
/// whose award is not claimed yet has a line, newest first.
struct SnLedgerTile: View {

    @EnvironmentObject var themeManager: ThemeManager

    let presentation: SnLedgerTilePresentation
    let claim: () -> Void
    /// what URnetwork's claim relay says, nil while it says nothing: the tile
    /// is then the device's own claim, as before the relay
    var relay: SnClaimStatusInfo? = nil
    /// Claim now's sheet
    var claimNow: () -> Void = {}
    /// the device's own claim, with its gas key
    var selfClaim: () -> Void = {}
    /// the claim card's disclaimer (sdk BittensorFundsDisclaimer*), when this
    /// is the first claim tile on Earnings
    var fundsDisclaimer: String = SdkBittensorFundsDisclaimerNone
    /// every capture the flag slot the network's clients won whose award is
    /// not claimed yet, newest first, a line each; none without one, or when
    /// the draw's answer could not be read
    var ctfWins: [SnCtfWinInfo] = []

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            UrLabel(text: "Settlement v2")
            switch presentation.balances {
            case .unavailable:
                Text("Unavailable")
                    .font(themeManager.currentTheme.titleCondensedFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            case .pools(let rows):
                ForEach(rows) { row in
                    poolBalances(row)
                }
            case .claimable(let rao, let rows, let underFloor):
                // no total while the relay could read no account, never 0
                if let rao {
                    amount(rao)
                    Text("Claimable")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    // one account's total that no claim can move yet
                    if underFloor {
                        LedgerUnderFloorLine()
                    }
                }
                // the pools the total adds up, and the ones it leaves out
                if !rows.isEmpty {
                    SnClaimRelayRows(rows: rows, inSheet: false)
                        .padding(.top, KitSpace.xs)
                }
            }
            if !ctfWins.isEmpty {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    ForEach(Array(ctfWins.enumerated()), id: \.offset) { _, win in
                        SnCtfWinLine(win: win)
                    }
                }
                .padding(.top, KitSpace.s)
            }
            // the relay's section while it has something to say: a balance it
            // claims or waits on, or a claim it paid in full (the claimed state)
            if let relay, !relay.unavailable, relay.action != SdkSnClaimActionNone || 0 < relay.claimableRao || relay.showsClaimed {
                Spacer().frame(height: KitSpace.s)
                SnClaimRelaySection(status: relay, claimNow: claimNow, selfClaim: selfClaim, inSheet: false)
            } else if presentation.showsClaim {
                Spacer().frame(height: KitSpace.s)
                UrButton(text: presentation.claimsBoth ? "Claim both" : "Claim", action: claim, enabled: presentation.claimEnabled)
            }
            BittensorFundsDisclaimerText(disclaimer: fundsDisclaimer)
                .padding(.top, KitSpace.xs)
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    private func amount(_ rao: Int64) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Text(verbatim: SnAlpha.formatAmount(rao: rao))
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Text(verbatim: SnAlpha.symbol)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            Spacer()
        }
    }

    /// One pool's row: its name where the tile names its pools, then the
    /// account's balances, or "Unavailable right now" in their place, never
    /// 0, for a pool that could not be read.
    @ViewBuilder
    private func poolBalances(_ row: SnLedgerPoolRow) -> some View {
        if presentation.showsPools {
            Text(verbatim: row.name.text())
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .padding(.top, KitSpace.s)
        }
        switch row.balance {
        case .account(let account):
            accountBalances(account, underFloor: row.underFloor)
        case .unavailable:
            Text("Unavailable right now")
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
    }

    @ViewBuilder
    private func accountBalances(_ account: SnLedgerAccountInfo, underFloor: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Text(verbatim: SnAlpha.formatAmount(rao: account.claimableRao))
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Text(verbatim: SnAlpha.symbol)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            Spacer()
        }
        Text("Claimable")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
        // no claim can move it yet: it waits in the vault until it is worth
        // the transfer floor
        if underFloor {
            LedgerUnderFloorLine()
        }
        Spacer().frame(height: KitSpace.s)
        HStack {
            column("Earned", account.finalizedRao)
            Spacer()
            column("Paid", account.paidRao)
            Spacer()
        }
        if let pendingRao = account.pendingIncreaseRao {
            Text("Pending: +\(SnAlpha.format(rao: pendingRao)), awaiting finalization")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .padding(.top, KitSpace.xs)
        }
    }

    private func column(_ label: LocalizedStringKey, _ rao: Int64) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            UrLabel(text: label)
            Text(verbatim: SnAlpha.formatAmount(rao: rao))
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(themeManager.currentTheme.textColor)
        }
    }
}

/// A capture the flag line under the Settlement v2 balances: one slot the
/// network's clients won whose award is not claimed yet (GET /sn/ctf/client).
struct SnCtfWinLine: View {

    @EnvironmentObject var themeManager: ThemeManager

    let win: SnCtfWinInfo

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Image(systemName: "flag.fill")
                .font(themeManager.currentTheme.kitCaptionFont)
                .foregroundColor(ThemePalette.accentMarkColor)
                .accessibilityHidden(true)
            Text(verbatim: win.text())
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("earnings.ctf.won")
    }
}

/// The network payout consent, above the wallet cards: the coldkey
/// every provider client of the network is paid to, or that there is none,
/// so earnings are not paid. Sign with wallet and Change wallet open the
/// consent sheet, and only a session with the network credential is offered
/// them: any other is told only the owner can. A consent, the first or a new
/// one, takes effect from the next epoch. A status that could not be read is
/// not "no consent". The SDK's payout key flow fills the card where it applies
/// (BittensorKeyCard.swift): the one tap with no consent in force, and where the
/// key is with one. A session that can't make a key keeps the wallet card.
struct NetworkConsentCard: View {

    @EnvironmentObject var themeManager: ThemeManager

    let status: NetworkConsentFlow.Status
    let hasNetworkCredential: Bool
    let shortAddress: (String) -> String
    let sign: () -> Void
    let retry: () -> Void
    var key: BittensorKeyCardInfo?
    var keyActions: BittensorKeyCardActions?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            UrLabel(text: "Payout consent")
            switch status {
            case .loading:
                ProgressView()
            case .unavailable:
                SectionLoadFailedView(retry: retry)
            case .noConsent:
                if let key, let keyActions, key.showsKeyPath {
                    BittensorKeyNoConsentBody(key: key, actions: keyActions)
                } else {
                    Text("No payout wallet yet. Earnings aren't paid until you sign.")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                    if hasNetworkCredential {
                        Text("Sign once with your Bittensor wallet so this network's earnings are paid to it.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer().frame(height: KitSpace.xs)
                        UrButton(text: "Sign with wallet", action: sign)
                    } else {
                        ownerOnly
                    }
                }
            case .active(let coldkeySs58):
                if let key, let keyActions, BittensorKeyActiveBody.draws(key) {
                    BittensorKeyActiveBody(
                        key: key,
                        coldkeySs58: coldkeySs58,
                        shortAddress: shortAddress,
                        changesWallet: hasNetworkCredential,
                        changeWallet: sign,
                        actions: keyActions
                    )
                    if !hasNetworkCredential {
                        ownerOnly
                    }
                } else {
                    Text("Earnings are paid to \(shortAddress(coldkeySs58))")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    if let key, let keyActions {
                        BittensorKeyActiveLines(key: key, actions: keyActions)
                    }
                    if hasNetworkCredential {
                        Spacer().frame(height: KitSpace.xs)
                        UrButton(text: "Change wallet", action: sign, style: .secondary)
                    } else {
                        ownerOnly
                    }
                    Text("A new wallet takes effect from the next epoch.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let key, let keyActions, key.offersConvert {
                BittensorKeyCardLink(
                    text: "Convert to TAO",
                    action: keyActions.convert,
                    accessibilityIdentifier: "earnings.key.convert"
                )
            }
            if let key {
                BittensorFundsDisclaimerText(disclaimer: key.fundsDisclaimer)
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    /// a session without the network credential cannot sign
    private var ownerOnly: some View {
        Text("Only the network owner can choose the payout wallet.")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// How and when the provider is paid on the UR subnet, at the foot of the
/// points card. With a coldkey: the explanation, the current epoch's times
/// when known, and Claim while something is claimable (the claim sheet; the
/// app never claims by itself). Without one: the prompt to set it, with the
/// action that opens the coldkey flow.
struct SnPayoutLineView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let line: SnPayoutLine
    let claim: () -> Void
    let setColdkey: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            switch line {
            case .setColdkey:
                Text("Set your Bittensor coldkey to get paid")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                Button(action: setColdkey) {
                    Text("Set coldkey")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.accentTextColor)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("acceptance.earnings.setColdkey")
            case .schedule(let times, let claimable):
                Text("Earnings settle every epoch and are paid in SN25α to your Bittensor coldkey when you claim them.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                if let times {
                    Text("This epoch ends \(times.epochEnd). Claim your share from \(times.claimOpen) until \(times.expiry).")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                if claimable {
                    Spacer().frame(height: KitSpace.xs)
                    UrButton(text: "Claim", action: claim)
                        .accessibilityIdentifier("acceptance.earnings.payoutClaim")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("acceptance.earnings.payoutLine")
    }
}

/// One finalized epoch: points and share of the block; the alpha column
/// only once a wallet is attached. The share always reads a figure: a paid
/// settlement v2 share under 0.01% reads "<0.01%" (the server rounds it to 0
/// basis points beside its amount), a true zero "0%". A v2 epoch has no v1
/// claim, so its alpha is the epoch's own amount.
struct EpochHistoryRow: View {

    @EnvironmentObject var themeManager: ThemeManager

    let epoch: AccountEpochInfo
    let claim: SnEpochClaimInfo?
    let showsAlpha: Bool
    let formatAlpha: (Int64) -> String
    let formatEpochShare: (Int64, Int64) -> String

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text("Epoch \(epoch.epoch)")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                let range = SnAlpha.epochRange(startMillis: epoch.startMillis, endMillis: epoch.endMillis)
                if !range.isEmpty {
                    Text(verbatim: range)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: KitSpace.xs) {
                Text("\(SnAlpha.formatPoints(epoch.points)) pts")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Text("\(formatEpochShare(epoch.shareBps, epoch.amountRao)) of block")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                if showsAlpha {
                    HStack(spacing: KitSpace.s) {
                        if let claim {
                            Text(verbatim: formatAlpha(claim.amountRao))
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            ClaimStatusPill(status: claim.status)
                        } else if 0 < epoch.amountRao {
                            // a settlement v2 epoch's amount: no v1 claim, claimed through the ledger
                            Text(verbatim: formatAlpha(epoch.amountRao))
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                        } else {
                            Text(verbatim: "—")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textFaintColor)
                        }
                    }
                    .padding(.top, KitSpace.xs)
                }
            }
        }
        .padding(.vertical, KitSpace.m)
    }
}

/// The not-retroactive sentence as plain body text (not tappable), followed by
/// a small "Learn more" link in the pink accent with an outward-arrow glyph
/// that opens the protocol site. The link rides inline after the sentence, so
/// it shares the line when it fits and wraps to the next otherwise.
struct WalletNotRetroactiveNote: View {
    @EnvironmentObject var themeManager: ThemeManager

    private var learnMore: Text {
        var link = AttributedString(String(localized: "Learn more"))
        link.link = URL(string: "https://ur.xyz")
        link.foregroundColor = .urPink
        return Text(link)
    }

    var body: some View {
        (
            Text("Connect a wallet to earn SN25α from the next epoch. Earlier epochs are not settled retroactively.")
                + Text(verbatim: "\u{00A0}")
                + learnMore
                + Text(verbatim: "\u{00A0}")
                + Text(Image(systemName: "arrow.up.right.square")).foregroundColor(.urPink)
        )
        .font(themeManager.currentTheme.secondaryBodyFont)
        .foregroundColor(themeManager.currentTheme.textMutedColor)
        .tint(.urPink)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
