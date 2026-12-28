//
//  Top200ClaimView.swift
//  URnetwork
//
//  The Top 200 screen (Earnings › Top 200), on iOS and macOS: the one-tap claim
//  of a spot for the whole network, where it stands, and this device's own place
//  in it. It draws the sdk's snapshot (Top200ClaimInfo) and calls its actions;
//  no state, and no rule about one, is worked out here. The claim itself goes on
//  without this screen (Top200ClaimStore).
//

import SwiftUI
import URnetworkSdk

struct Top200ClaimView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var claimStore: Top200ClaimStore
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @Environment(\.openURL) private var openURL

    @StateObject private var walletFlow = Top200ClaimWalletFlow()
    @State private var presentWalletSheet = false
    @State private var confirmsLeave = false
    @State private var copied: CopiedItem? = nil
    // this view, among those that show the claim
    @State private var visibleView = UUID()

    private enum CopiedItem {
        case address
        case command
    }

    private var claim: Top200ClaimInfo {
        claimStore.info
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.l) {
                Group {
                    if claim.loaded {
                        state
                    } else {
                        Top200ClaimSkeleton()
                    }
                }
                .padding(KitSpace.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(KitRadius.group)

                if let deviceText = text(claim.deviceTextId) {
                    thisDevice(deviceText)
                }

                BittensorFundsDisclaimerText(disclaimer: claim.fundsDisclaimer, boxed: true)
            }
            .padding(.horizontal, KitSpace.l)
            .padding(.vertical, KitSpace.l)
            .tabletReadableColumn()
        }
        .background(themeManager.currentTheme.backgroundColor)
        .onAppear {
            claimStore.setVisible(true, view: visibleView)
            walletFlow.onSigned = { signature in
                presentWalletSheet = false
                claimStore.submitWalletSignature(signature)
            }
        }
        .onDisappear {
            claimStore.setVisible(false, view: visibleView)
            // it holds this view, and with it the flow: the next visit
            // installs it again
            walletFlow.onSigned = { _ in }
        }
        // the wallet page's hand-back, for the approval whose sheet is up
        .onOpenURL { url in
            guard presentWalletSheet, let deliver = walletFlow.connector.captureBridgeReturn(url) else {
                return
            }
            Task {
                await deliver()
            }
        }
        .sheetOffTheFold(isPresented: $presentWalletSheet, onDismiss: {
            walletFlow.cancel()
        }) {
            Top200ClaimWalletSheet(
                flow: walletFlow,
                claim: claim,
                dismiss: { presentWalletSheet = false }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialog, minHeight: 360)
            #endif
        }
        .alert(
            Text(verbatim: text("top200_claim_leave_title") ?? ""),
            isPresented: $confirmsLeave
        ) {
            Button(role: .destructive, action: claimStore.leave) {
                Text(verbatim: text("top200_claim_leave_confirm") ?? "")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: text("top200_claim_leave_body") ?? "")
        }
    }

    private func text(_ id: String) -> String? {
        Top200ClaimText.text(id, claim: claim)
    }

    // MARK: the claim

    @ViewBuilder
    private var state: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let title = text(claim.titleId) {
                Text(verbatim: title)
                    .font(themeManager.currentTheme.toolbarTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Top200ClaimParagraphs(claim: claim)
            if claim.showsProgress, 0 < claim.chosen {
                // the text above says the same count
                ProgressView(value: Double(min(claim.ready, claim.chosen)), total: Double(claim.chosen))
                    .tint(ThemePalette.accentMarkColor)
                    .accessibilityHidden(true)
            }
            if 0 < claim.stillToUpdate, let update = text("top200_claim_still_to_update") {
                paragraph(update, color: themeManager.currentTheme.textMutedColor)
            }
            if !claim.addressText.isEmpty {
                address
            }
            if !claim.walletCommand.isEmpty {
                command
            }
            if let url = URL(string: claim.guideUrl), !claim.guideUrl.isEmpty {
                link("Learn more", accessibilityIdentifier: "top200.claim.guide") {
                    openURL(url)
                }
            }
            if let label = actionLabel {
                UrButton(
                    text: LocalizedStringKey(label),
                    action: act,
                    enabled: claim.actionEnabled,
                    leadingSystemImage: claim.action == SdkSnFleetClaimActionCopyCommand ? "doc.on.doc" : nil,
                    isProcessing: claim.busy,
                    accessibilityIdentifier: "top200.claim.action"
                )
                .padding(.top, KitSpace.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The primary button's words, nil for no button.
    private var actionLabel: String? {
        guard claim.action != SdkSnFleetClaimActionNone else {
            return nil
        }
        if claim.action == SdkSnFleetClaimActionCopyCommand, copied == .command {
            return String(localized: "Copied!")
        }
        return text(claim.actionLabelId)
    }

    private func act() {
        switch claim.action {
        case SdkSnFleetClaimActionTap:
            claimStore.tap()
        case SdkSnFleetClaimActionSetUpPayouts:
            deepLinkRouter.openEarningsPayoutCard()
        case SdkSnFleetClaimActionSeeBoard:
            deepLinkRouter.openProtocolLeaderboard()
        case SdkSnFleetClaimActionSignInWallet:
            walletFlow.begin(message: claim.walletMessage, coldkeySs58: claim.walletAddress)
            presentWalletSheet = true
        case SdkSnFleetClaimActionCopyCommand:
            copy(claim.walletCommand, item: .command)
        default:
            break
        }
    }

    /// The address the text names, whole, with Copy address.
    private var address: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            monospaced(claim.addressText)
                .accessibilityIdentifier("top200.claim.address")
            UrButton(
                text: copied == .address ? "Copied!" : "Copy address",
                action: {
                    copy(claim.addressText, item: .address)
                },
                style: .secondary,
                leadingSystemImage: "doc.on.doc",
                accessibilityIdentifier: "top200.claim.copyAddress"
            )
        }
    }

    /// The btcli command, selectable; the primary button copies it.
    private var command: some View {
        monospaced(claim.walletCommand)
            .accessibilityIdentifier("top200.claim.command")
    }

    private func monospaced(_ value: String) -> some View {
        Text(verbatim: value)
            .font(themeManager.currentTheme.kitCodeFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(KitSpace.m)
            .background(themeManager.currentTheme.backgroundColor)
            .cornerRadius(KitRadius.small)
    }

    private func copy(_ value: String, item: CopiedItem) {
        EarningsClipboard.copy(value)
        copied = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copied == item {
                copied = nil
            }
        }
    }

    // MARK: this device

    /// This device's own place in the spot, and its way out of it or back in.
    private func thisDevice(_ deviceText: String) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            UrLabel(text: "This device")
            paragraph(deviceText, color: themeManager.currentTheme.textColor)
            if claim.deviceAction != SdkSnFleetClaimDeviceActionNone, let label = text(claim.deviceActionLabelId) {
                HStack(spacing: KitSpace.s) {
                    link(LocalizedStringKey(label), accessibilityIdentifier: "top200.claim.device", action: actOnDevice)
                        .disabled(claim.deviceBusy)
                    if claim.deviceBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    private func actOnDevice() {
        switch claim.deviceAction {
        case SdkSnFleetClaimDeviceActionLeave:
            confirmsLeave = true
        case SdkSnFleetClaimDeviceActionRejoin:
            claimStore.rejoin()
        default:
            break
        }
    }

    // MARK: pieces

    private func paragraph(_ value: String, color: Color) -> some View {
        Text(verbatim: value)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func link(
        _ label: LocalizedStringKey,
        accessibilityIdentifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .font(themeManager.currentTheme.secondaryBodyBoldFont)
                .foregroundColor(.urLightBlue)
                .padding(.vertical, KitSpace.s)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

/// The body, the detail and the warning a snapshot names, in that order: what
/// has to be read before the one tap, so the Earnings tile shows it too.
struct Top200ClaimParagraphs: View {

    @EnvironmentObject var themeManager: ThemeManager

    let claim: Top200ClaimInfo

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let bodyText = Top200ClaimText.text(claim.bodyId, claim: claim) {
                paragraph(bodyText, color: themeManager.currentTheme.textColor)
            }
            if let detail = Top200ClaimText.text(claim.detailId, claim: claim) {
                paragraph(detail, color: themeManager.currentTheme.textMutedColor)
            }
            if let warning = Top200ClaimText.text(claim.warningId, claim: claim) {
                paragraph(warning, color: .urAmber)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func paragraph(_ value: String, color: Color) -> some View {
        Text(verbatim: value)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The claim before its first answer, in the shape of the state most networks
/// see first: a title, two paragraphs and the button.
struct Top200ClaimSkeleton: View {

    /// with the title and the button, which the Earnings tile draws itself
    var framed = true

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if framed {
                Skeleton(width: 160, height: 20)
            }
            VStack(alignment: .leading, spacing: KitSpace.s) {
                Skeleton(height: 14)
                Skeleton(height: 14)
                Skeleton(width: 220, height: 14)
            }
            VStack(alignment: .leading, spacing: KitSpace.s) {
                Skeleton(height: 14)
                Skeleton(width: 180, height: 14)
            }
            if framed {
                Skeleton(height: 48, cornerRadius: KitRadius.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .skeletonGroup("Loading...")
    }
}

/// Which wallet signs, and its progress: the shared wallet screens, over the
/// claim's message. Signing moves no funds, and the sheet says so.
struct Top200ClaimWalletSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var flow: Top200ClaimWalletFlow
    /// the flow's connector, observed for the wallet's progress
    @ObservedObject private var connector: BittensorWalletConnector
    let claim: Top200ClaimInfo
    let dismiss: () -> Void

    init(flow: Top200ClaimWalletFlow, claim: Top200ClaimInfo, dismiss: @escaping () -> Void) {
        self.flow = flow
        self.connector = flow.connector
        self.claim = claim
        self.dismiss = dismiss
    }

    var body: some View {
        // the manual form shows the whole message
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.l) {
                if let title = Top200ClaimText.text("top200_claim_wallet_sign_title") {
                    Text(verbatim: title)
                        .font(themeManager.currentTheme.toolbarTitleFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if let bodyText = Top200ClaimText.text("top200_claim_wallet_sign_body") {
                    Text(verbatim: bodyText)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                BittensorWalletSignView(
                    connector: connector,
                    onChoose: flow.chooseWallet,
                    onCancel: dismiss,
                    // ur.io's Earnings page signs the payout consent, not this
                    signsOnSite: false
                )
                BittensorFundsDisclaimerText(disclaimer: claim.fundsDisclaimer, boxed: true)
            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(themeManager.currentTheme.backgroundColor)
    }
}

#Preview {
    let themeManager = ThemeManager.shared
    Top200ClaimView()
        .environmentObject(themeManager)
        .environmentObject(Top200ClaimStore())
        .environmentObject(DeepLinkRouter())
        .background(themeManager.currentTheme.backgroundColor)
}
