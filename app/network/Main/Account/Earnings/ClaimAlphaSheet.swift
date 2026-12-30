//
//  ClaimAlphaSheet.swift
//  URnetwork
//
//  The claim dialog. The SDK on this device sends each finalized epoch's
//  claim straight to the settlement vault from the gas key; alpha lands on the
//  connected coldkey. Shows the unclaimed total, the gas key and its TAO
//  balance (with the funding hint when short), the epochs and their claim
//  states, and the failures.
//

import SwiftUI

struct ClaimAlphaSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var viewModel: EarningsViewModel
    let dismiss: () -> Void

    /// the claimable epochs, and during a claim the epochs it sends
    private var claimableCount: Int {
        viewModel.claimSheetClaimableCount
    }

    /// what is unclaimed, and during a claim what the claim moves
    private var amountText: String {
        viewModel.client.formatAlpha(rao: viewModel.claimFigureRao)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.l) {

                Text("Claim SN25α")
                    .font(themeManager.currentTheme.toolbarTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)

                VStack(alignment: .leading, spacing: 0) {
                    UrLabel(text: "Unclaimed")
                    Text(verbatim: amountText)
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text(SnClaimText.claimableEpochs(claimableCount))
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    // the newest claims read failed: the epochs are the last
                    // read's, and this says why
                    if let readFailure = viewModel.claimsReadFailure {
                        readFailure.text
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.dangerColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: KitSpace.s) {
                    Text("Each epoch's claims open after its payout list is finalized and stay open until they expire.")
                    Text("Your device sends the claim to the vault contract. Gas is paid in TAO from your gas key. Alpha lands on your coldkey.")
                }
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

                ClaimGasCard(
                    gasKey: viewModel.gasKey,
                    gasTao: viewModel.gasTao,
                    needsGas: viewModel.needsGas,
                    gasNeededTao: viewModel.gasNeededTao,
                    shortSs58: viewModel.client.shortSs58
                )

                // during a claim the epochs Claim listed, whatever a read since says
                if !viewModel.claimSheetClaims.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(viewModel.claimSheetClaims) { claim in
                            claimRow(claim)
                            if claim.id != viewModel.claimSheetClaims.last?.id {
                                Divider()
                            }
                        }
                    }
                    .padding(.horizontal, KitSpace.l)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .cornerRadius(KitRadius.group)
                }

                ForEach(viewModel.claimFailureMessages, id: \.epoch) { failure in
                    HStack(alignment: .top, spacing: KitSpace.s) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(themeManager.currentTheme.dangerColor)
                        failureText(epoch: failure.epoch, message: failure.message)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                }

                if viewModel.claimFinished {
                    UrButton(text: "Done", action: {
                        viewModel.resetClaimProgress()
                        dismiss()
                    })
                } else {
                    // waits for a claim of either kind in flight, which a
                    // sheet opened again shows
                    UrButton(
                        text: "Claim \(amountText)",
                        action: {
                            viewModel.claimAll()
                        },
                        enabled: viewModel.claimEnabled,
                        isProcessing: viewModel.isClaiming
                    )
                }
            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(themeManager.currentTheme.backgroundColor)
    }

    private func claimRow(_ claim: SnEpochClaimInfo) -> some View {
        HStack {
            Text("Epoch \(claim.epoch)")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Spacer()
            Text(verbatim: viewModel.client.formatAlpha(rao: claim.amountRao))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            ClaimStatusPill(status: claim.status, progress: viewModel.claimProgress[claim.epoch])
        }
        .padding(.vertical, KitSpace.m)
    }

    /// Failures start with a stable code, then ": " and the detail.
    private func failureText(epoch: Int64, message: String) -> Text {
        let code = message.components(separatedBy: ": ").first?.trimmingCharacters(in: .whitespaces) ?? message
        switch code {
        case "needs_gas":
            return Text("Add TAO for gas")
        case "claims_for_epoch_expired":
            return Text("Claims for epoch \(epoch) have expired.")
        case "already_claimed":
            return Text("Claimed")
        case "chain_rpc_unreachable", "artifact_unavailable", "chain_not_configured":
            return Text("The chain RPC is unreachable. Try again.")
        case "connect_wallet_first", "local_state_unavailable":
            return Text("Connect a Bittensor wallet first.")
        default:
            let lower = message.lowercased()
            if lower.contains("expired") {
                return Text("Claims for epoch \(epoch) have expired.")
            }
            if lower.contains("gas") {
                return Text("Add TAO for gas")
            }
            if lower.contains("rpc") || lower.contains("unreachable") {
                return Text("The chain RPC is unreachable. Try again.")
            }
            return Text(verbatim: message)
        }
    }
}

/// The gas key that pays claim gas, in both claim dialogs: its ss58 mirror
/// with copy and its TAO balance, and while it is short the top-up (send
/// about the needed TAO to the mirror).
struct ClaimGasCard: View {

    @EnvironmentObject var themeManager: ThemeManager

    let gasKey: SnGasKeyInfo?
    let gasTao: Double?
    let needsGas: Bool
    let gasNeededTao: Double
    let shortSs58: (String) -> String

    @State private var copiedMirror = false

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            UrLabel(text: "Gas key")
            if let gasKey {
                HStack {
                    Text(verbatim: shortSs58(gasKey.mirrorSs58))
                        .font(themeManager.currentTheme.kitCodeFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Button(action: {
                        EarningsClipboard.copy(gasKey.mirrorSs58)
                        copiedMirror = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            copiedMirror = false
                        }
                    }) {
                        Image(systemName: copiedMirror ? "checkmark" : "doc.on.doc")
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if let gasTao {
                        Text(verbatim: SnAlpha.formatTao(gasTao))
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(needsGas ? Color.urAmber : themeManager.currentTheme.textColor)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if needsGas {
                    Text("Add TAO for gas")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(.urAmber)
                    Text("Send about \(String(format: "%.4f", gasNeededTao)) TAO to \(gasKey.mirrorSs58) to cover gas.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            } else {
                Text("The chain RPC is unreachable. Try again.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }
}

/// The claim state of one epoch: the vault's status, overlaid by the live
/// claim progress while a claim runs.
struct ClaimStatusPill: View {

    @EnvironmentObject var themeManager: ThemeManager
    let status: SnClaimStatus
    var progress: EarningsViewModel.ClaimRowState? = nil

    private var label: Text {
        if let progress {
            switch progress {
            case .queued:
                return Text("Pending")
            case .sent:
                return Text("Sent")
            case .confirmed:
                return Text("Claimed")
            case .failed:
                return Text("Failed")
            }
        }
        return Text(SnClaimText.status(status))
    }

    private var color: Color {
        if let progress {
            switch progress {
            case .queued, .sent:
                return themeManager.currentTheme.textMutedColor
            case .confirmed:
                return themeManager.currentTheme.accentTextColor
            case .failed:
                return themeManager.currentTheme.dangerColor
            }
        }
        switch status {
        case .claimable:
            return ThemePalette.proGoldTextColor
        case .claimed:
            return themeManager.currentTheme.accentTextColor
        case .expired:
            return themeManager.currentTheme.dangerColor
        case .open, .notFinalized:
            return themeManager.currentTheme.textMutedColor
        }
    }

    var body: some View {
        label
            .font(themeManager.currentTheme.kitCaptionFont)
            .foregroundColor(color)
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
    }
}

#Preview {
    let themeManager = ThemeManager.shared
    let client = EarningsPreviewClient(
        wallet: SnWalletInfo(coldkeySs58: "5GrwvaEF5zXb26Fz9rcQpDWS57CtERHpNehXCPcNoHGKutQY", clientId: "", setAtMillis: 0),
        claims: [
            SnEpochClaimInfo(epoch: 42, shareBps: 71, amountRao: 3_241_000_000, status: .claimable, claimOpenBlock: 0, expiryBlock: 0, txHash: ""),
            SnEpochClaimInfo(epoch: 41, shareBps: 65, amountRao: 2_900_000_000, status: .claimed, claimOpenBlock: 0, expiryBlock: 0, txHash: "0x1"),
        ],
        gasTao: 0.002
    )
    ClaimAlphaSheet(viewModel: EarningsViewModel(client: client), dismiss: {})
        .environmentObject(themeManager)
}
