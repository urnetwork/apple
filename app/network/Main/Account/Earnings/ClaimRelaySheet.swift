//
//  ClaimRelaySheet.swift
//  URnetwork
//
//  Claims through URnetwork's claim relay (apple/BTEASY.md, Claim relay, and
//  the approved mocks' flow 4). URnetwork claims every consented network's
//  settlement v2 balance and pays the gas: by itself once a balance is worth
//  the automatic threshold, and on Claim now, at most once in a period for
//  each coldkey. Small amounts wait and say why. The device's own claim with
//  its gas key stays as the fallback. The sdk decides all of it
//  (SnClaimStatus); these views only word it. The claim sheet lists each
//  account the relay reports, the capture the flag pool's beside the
//  operator pool's (sn/CAPTURETHEFLAG.md §10), as Android's and Linux's do,
//  and Claim now, which keeps its label, claims them all.
//

import SwiftUI
import URnetworkSdk

/// Who claims, why the balance is still pending, and on the tile Claim now
/// with its limit, or the device's own claim while the relay isn't claiming.
/// Once URnetwork has claimed it all (sdk ShowsClaimed), the tile says so, and
/// opens the claim sheet, which shows the claim's transaction.
struct SnClaimRelaySection: View {

    @EnvironmentObject var themeManager: ThemeManager

    let status: SnClaimStatusInfo
    /// opens the claim sheet
    let claimNow: () -> Void
    let selfClaim: () -> Void
    /// in the claim sheet, which has its own Claim now
    let inSheet: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if status.relayClaims {
                HStack(spacing: KitSpace.s) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundColor(.urLightBlue)
                        .accessibilityHidden(true)
                    Text("URnetwork claims this for you")
                        .font(themeManager.currentTheme.secondaryBodyBoldFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                .accessibilityIdentifier("earnings.claimRelay.forYou")
            }
            if 0 < status.claimableRao {
                HStack(alignment: .top, spacing: KitSpace.s) {
                    SnClaimRelayPill(text: "Pending")
                    SnClaimRelayReason(status: status)
                }
            }
            if !inSheet {
                if status.showsClaimed {
                    // nothing is left to claim: the claimed state, which opens the
                    // claim sheet with its transaction
                    Button(action: claimNow) {
                        HStack(alignment: .top, spacing: KitSpace.s) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.urGreen)
                                .accessibilityHidden(true)
                            SnClaimRelayClaimedText(status: status)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(themeManager.currentTheme.kitCaptionFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("earnings.claimRelay.claimed")
                    SnClaimRelayAgainOn(status: status)
                } else if status.relayClaims {
                    UrButton(
                        text: "Claim now",
                        action: claimNow,
                        style: .secondary,
                        enabled: status.claimNowAvailable,
                        accessibilityIdentifier: "earnings.claimRelay.claimNow"
                    )
                    SnClaimNowNote(status: status, eachColdkey: false)
                } else {
                    UrButton(text: "Claim now", action: claimNow, style: .secondary, enabled: false)
                    note("Claim now waits until claims are running again. To claim right away, pay the gas yourself:")
                    if status.selfClaimAvailable {
                        BittensorKeyCardLink(text: "Claim it yourself with your gas key", action: selfClaim, accessibilityIdentifier: "earnings.claimRelay.selfClaim")
                    }
                }
            }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Why a balance is still pending (sdk SnClaimReason*).
struct SnClaimRelayReason: View {

    @EnvironmentObject var themeManager: ThemeManager

    let status: SnClaimStatusInfo

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            switch status.reason {
            case SdkSnClaimReasonUnderThreshold:
                title("Below the automatic threshold.")
                if 0 < status.automaticThresholdTaoRao {
                    if 0 < status.automaticThresholdRao {
                        detail("It's claimed for you once it's worth about \(SnAlpha.formatTaoAmount(rao: status.automaticThresholdTaoRao)) TAO, about \(SnAlpha.formatApprox(rao: status.automaticThresholdRao)) SN25α at today's price. Waiting costs nothing: this credit never expires.")
                    } else {
                        detail("It's claimed for you once it's worth about \(SnAlpha.formatTaoAmount(rao: status.automaticThresholdTaoRao)) TAO. Waiting costs nothing: this credit never expires.")
                    }
                }
            case SdkSnClaimReasonQueued:
                title("URnetwork claims this soon.")
            case SdkSnClaimReasonCapReached:
                // the budget renews at 00:00 UTC, and a claim goes out once a
                // day's budget reaches it: no day is promised
                title("Today's claim budget is used up, so this waits. The budget renews each day at 00:00 UTC. Nothing is lost: this credit never expires.")
            case SdkSnClaimReasonRefused:
                title("The last claim didn't go through. URnetwork tries again later.")
            case SdkSnClaimReasonRelayNotRunning:
                title("Automatic claims aren't running right now.")
                detail("Your SN25α waits in the vault, and this credit never expires.")
            case SdkSnClaimReasonRelayPaused:
                title("URnetwork has paused claims for now.")
                detail("Your SN25α waits in the vault, and this credit never expires.")
            default:
                EmptyView()
            }
        }
    }

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyBoldFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func detail(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Under Claim now: who pays and how often, or why it can't be tapped now.
struct SnClaimNowNote: View {

    @EnvironmentObject var themeManager: ThemeManager

    let status: SnClaimStatusInfo
    /// the sheet's wording, per coldkey
    let eachColdkey: Bool

    var body: some View {
        Group {
            if status.claimNowAvailable {
                if 0 < status.claimNowPeriodDays {
                    if eachColdkey {
                        Text("Paid by URnetwork, once every \(status.claimNowPeriodDays) days for each coldkey.")
                    } else {
                        Text("Claim now is paid by URnetwork, once every \(status.claimNowPeriodDays) days.")
                    }
                }
            } else {
                switch status.claimNowReason {
                case SdkSnClaimNowReasonUnderFloor:
                    if 0 < status.transferFloorTaoRao {
                        Text("Claim now needs a balance worth at least \(SnAlpha.formatTaoAmount(rao: status.transferFloorTaoRao)) TAO.")
                    }
                case SdkSnClaimNowReasonRequested:
                    SnClaimNowQueuedText(status: status)
                case SdkSnClaimNowReasonLimit:
                    if 0 < status.claimNowNextAtMillis {
                        Text("Your next Claim now opens on \(SnClaimNowNote.date(status.claimNowNextAtMillis)).")
                    }
                default:
                    EmptyView()
                }
            }
        }
        .font(themeManager.currentTheme.secondaryBodyFont)
        .foregroundColor(themeManager.currentTheme.textMutedColor)
        .fixedSize(horizontal: false, vertical: true)
    }

    static func date(_ millis: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(millis) / 1000).formatted(date: .abbreviated, time: .omitted)
    }
}

/// Claim now queued (the mocks' 4c), as the relay runs it (owner, 2026-11-11;
/// BTEASY.md, Claim now and the daily cap): taps go out ahead of the automatic
/// claims, the oldest first, as each day's budget allows, so no day is
/// promised; and the coldkey's limit starts when URnetwork pays this claim,
/// not at the tap, so the next Claim now opens the relay's period after it
/// goes through. No period, no second line.
struct SnClaimNowQueuedText: View {

    let status: SnClaimStatusInfo

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text("Claim now is queued. It goes out ahead of automatic claims, in the order requests came in, as each day's budget allows.")
                .fixedSize(horizontal: false, vertical: true)
            if 0 < status.claimNowPeriodDays {
                Text("Your next Claim now opens \(status.claimNowPeriodDays) days after this claim goes through.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SnClaimRelayPill: View {

    @EnvironmentObject var themeManager: ThemeManager

    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyBoldFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs)
            .background(Capsule().fill(themeManager.currentTheme.textMutedColor.opacity(0.2)))
    }
}

/// The claimed state's sentence (the mocks' 4d): what URnetwork's claim paid
/// and the key it is on, or "Claimed" without an amount or a key to name.
struct SnClaimRelayClaimedText: View {

    @EnvironmentObject var themeManager: ThemeManager

    let status: SnClaimStatusInfo

    var body: some View {
        Group {
            if 0 < status.claimAmountRao, !status.coldkeySs58.isEmpty {
                Text("Claimed by URnetwork. \(SnAlpha.formatAmount(rao: status.claimAmountRao)) SN25α is on your key, \(SnAlpha.shortSs58(status.coldkeySs58)).")
            } else {
                Text("Claimed")
            }
        }
        .font(themeManager.currentTheme.secondaryBodyFont)
        .foregroundColor(themeManager.currentTheme.textColor)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The claimed state in the claim sheet: the sentence and the claim's
/// transaction on the explorer (sdk ClaimTxUrl).
struct SnClaimRelayClaimed: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

    let status: SnClaimStatusInfo
    /// the claim's transaction shows here, not under the pools' rows
    var linksTransaction = true

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            HStack(alignment: .top, spacing: KitSpace.s) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.urGreen)
                    .accessibilityHidden(true)
                SnClaimRelayClaimedText(status: status)
            }
            if linksTransaction, !status.claimTxUrl.isEmpty, let url = URL(string: status.claimTxUrl) {
                Button(action: {
                    openURL(url)
                }) {
                    HStack(spacing: KitSpace.xs) {
                        Text("Transaction")
                        Image(systemName: "arrow.up.right")
                            .font(themeManager.currentTheme.kitCaptionFont)
                    }
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.accentTextColor)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("earnings.claimRelay.transaction")
            }
        }
        .padding(KitSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.group)
                .stroke(Color.urGreen.opacity(0.6), lineWidth: 1)
        )
        .accessibilityIdentifier("earnings.claimRelay.claimed")
    }
}

/// The pool rows of the relay's answer: each account with what it holds to
/// claim, Pending, or Below the claim minimum under it, or what URnetwork's
/// claim paid, Claimed, with that claim's transaction under it; and each pool
/// that could not be read, unavailable right now in place of an amount. In
/// the claim sheet (SnClaimRelayRow.rows) they sit in a box of their own with
/// their pills; on the tile (SnClaimRelayRow.tileRows) they sit bare under its
/// total, whose relay section says Pending.
struct SnClaimRelayRows: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

    let rows: [SnClaimRelayRow]
    var inSheet = true

    var body: some View {
        if inSheet {
            list
                .padding(.horizontal, KitSpace.l)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(KitRadius.group)
                .accessibilityIdentifier("earnings.claimRelay.pools")
        } else {
            list
                .accessibilityIdentifier("earnings.claimRelay.tilePools")
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    HStack {
                        Text(verbatim: title(row))
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                        Spacer()
                        if row.status == .unavailable {
                            Text("Unavailable right now")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        } else {
                            Text(verbatim: SnAlpha.format(rao: row.amountRao))
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            if inSheet, let pill = pill(row.status) {
                                LedgerClaimStatusPill(status: pill)
                            }
                        }
                    }
                    // a line, not a pill: it is long in many languages
                    if row.status == .underFloor {
                        LedgerUnderFloorLine()
                    }
                    if let txUrl = row.txUrl {
                        Button(action: {
                            openURL(txUrl)
                        }) {
                            HStack(spacing: KitSpace.xs) {
                                Text("Transaction")
                                Image(systemName: "arrow.up.right")
                                    .font(themeManager.currentTheme.kitCaptionFont)
                            }
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.accentTextColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, inSheet ? KitSpace.m : KitSpace.xs)
                if inSheet, row.id != rows.last?.id {
                    Divider()
                }
            }
        }
    }

    /// the pool, and its coldkey where the rows span more than one
    private func title(_ row: SnClaimRelayRow) -> String {
        let name = row.name.text()
        return row.coldkeySs58.isEmpty ? name : "\(name) · \(SnAlpha.shortSs58(row.coldkeySs58))"
    }

    /// the pill beside the amount; the floor is a line under it instead
    private func pill(_ status: SnClaimRelayRow.Status) -> SnLedgerClaimStatus? {
        switch status {
        case .pending:
            return .pending
        case .claimed:
            return .claimed
        case .underFloor, .unavailable:
            return nil
        }
    }
}

/// When Claim now works again after URnetwork paid a tapped claim (sdk
/// ClaimNowNextAtMillis); nothing while no limit holds.
struct SnClaimRelayAgainOn: View {

    @EnvironmentObject var themeManager: ThemeManager

    let status: SnClaimStatusInfo

    var body: some View {
        if 0 < status.claimNowNextAtMillis {
            Text("Your next Claim now opens on \(SnClaimNowNote.date(status.claimNowNextAtMillis)).")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Claim now, from the settlement v2 tile: the balance, where it lands, why
/// it's still pending, and Claim now or why it can't act, with the device's own
/// claim as the fallback.
struct ClaimRelaySheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var viewModel: EarningsViewModel
    /// the disclaimer's last sentence: claims land on the coldkey, wherever its key is
    let fundsDisclaimer: String
    let selfClaim: () -> Void
    let dismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.l) {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    UrLabel(text: "Settlement v2")
                    Text("Claim SN25α")
                        .font(themeManager.currentTheme.toolbarTitleFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                if let status = viewModel.claimStatus, !status.unavailable {
                    content(status)
                } else {
                    Text("Unavailable")
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                BittensorFundsDisclaimerText(disclaimer: fundsDisclaimer, boxed: true)
                // the claimed state ends with its own Done
                if viewModel.claimStatus?.showsClaimed != true {
                    Button(action: dismiss) {
                        Text("Close")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("earnings.claimRelay.close")
                }
            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(themeManager.currentTheme.backgroundColor)
    }

    @ViewBuilder
    private func content(_ status: SnClaimStatusInfo) -> some View {
        // no total while none of the coldkey's pools could be read, never 0:
        // the rows say which could not
        if let claimableRao = status.knownClaimableRao {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                UrLabel(text: "Claimable")
                HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                    Text(verbatim: SnAlpha.formatAmount(rao: claimableRao))
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text(verbatim: SnAlpha.symbol)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    Spacer()
                }
            }
        }
        if !status.coldkeySs58.isEmpty {
            Text("URnetwork claims this for you. It pays the gas, and your SN25α lands on \(SnAlpha.shortSs58(status.coldkeySs58)).")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        // each account the relay reports: Claim now claims them all
        let rows = SnClaimRelayRow.rows(status)
        if !rows.isEmpty {
            SnClaimRelayRows(rows: rows)
        }
        SnClaimRelaySection(status: status, claimNow: {}, selfClaim: selfClaim, inSheet: true)

        if status.showsClaimed {
            // the claimed state (the mocks' 4d): URnetwork claimed it all and paid
            // the gas; a tap that queued it has landed. Its transaction is under
            // the rows when they link it
            SnClaimRelayClaimed(status: status, linksTransaction: !rows.contains { $0.txUrl != nil })
            UrButton(text: "Done", action: dismiss, accessibilityIdentifier: "earnings.claimRelay.done")
            SnClaimRelayAgainOn(status: status)
        } else {
            claimNowContent(status)
        }
        if status.selfClaimAvailable {
            BittensorKeyCardLink(text: "Claim it yourself with your gas key", action: selfClaim, accessibilityIdentifier: "earnings.claimRelay.sheetSelfClaim")
        }
    }

    /// Claim now, its answer, or why it waits.
    @ViewBuilder
    private func claimNowContent(_ status: SnClaimStatusInfo) -> some View {
        switch viewModel.claimNowOutcome {
        case .requested:
            SnClaimNowQueuedText(status: status)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            UrButton(text: "Queued", action: {}, enabled: false, accessibilityIdentifier: "earnings.claimRelay.queued")
        case .refused(let reason, let nextAtMillis):
            // a tap already queued reads as queued, with the relay's period
            SnClaimNowNote(
                status: SnClaimStatusInfo(claimNowReason: reason, claimNowNextAtMillis: nextAtMillis, transferFloorTaoRao: status.transferFloorTaoRao, claimNowPeriodDays: status.claimNowPeriodDays),
                eachColdkey: true
            )
        case .failed(let message):
            Text(verbatim: message)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.dangerColor)
                .fixedSize(horizontal: false, vertical: true)
        case nil:
            if status.relayClaims {
                UrButton(
                    text: "Claim now",
                    action: {
                        Task {
                            await viewModel.claimNow()
                        }
                    },
                    enabled: status.claimNowAvailable,
                    isProcessing: viewModel.isClaimingNow,
                    accessibilityIdentifier: "earnings.claimRelay.sheetClaimNow"
                )
                SnClaimNowNote(status: status, eachColdkey: true)
            } else {
                Text("Claim now waits until claims are running again. To claim right away, pay the gas yourself:")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
