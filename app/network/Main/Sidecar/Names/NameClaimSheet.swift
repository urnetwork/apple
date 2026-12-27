//
//  NameClaimSheet.swift
//  URnetwork
//
//  Claim with X (DESIGN-UI N2, N3): what X learns, what is kept and what
//  happens to a name; then X in the browser; then what a claim would do, which
//  is claimed only by the button here.
//

import SwiftUI
import URnetworkSdk

struct NameClaimSheet: View {
    let screen: NamePageScreen
    let controller: NamePageController?
    let openRights: () -> Void

    private var isBusy: Bool {
        screen.stepId == SdkSidecarNameStepOpening || screen.stepId == SdkSidecarNameStepClaiming
    }

    var body: some View {
        KitSheet(heading: heading) {
            switch screen.stepId {
            case SdkSidecarNameStepBrowser:
                KitPlainText(text: sidecarText("name_x_browser_line"))
                    .padding(.top, KitSpace.gap(.block))
            case SdkSidecarNameStepChecking:
                KitSkeleton(count: 2)
                    .padding(.top, KitSpace.gap(.block))
            case SdkSidecarNameStepOffer, SdkSidecarNameStepClaiming:
                offer
            default:
                consent
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let error = NameWords.error(screen.errorId, retryAt: screen.retryAt) {
                    KitNote(text: error, tone: .caution)
                        .onAppear { KitAnnouncement.say(error) }
                        .kitOnChange(of: error) { KitAnnouncement.say($0) }
                }
                foot
            }
        }
    }

    private var heading: String {
        switch screen.stepId {
        case SdkSidecarNameStepBrowser: return sidecarText("name_x_browser")
        case SdkSidecarNameStepChecking: return sidecarText("name_x_checking")
        case SdkSidecarNameStepOffer, SdkSidecarNameStepClaiming: return sidecarAddress(screen.offer?.handle ?? "")
        default: return sidecarText("name_x_title")
        }
    }

    @ViewBuilder
    private var consent: some View {
        KitSection(title: sidecarText("name_x_learns_title")) {
            KitPlainText(text: sidecarText("name_x_learns"))
        }
        KitSection(title: sidecarText("name_x_kept_title")) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitPlainText(text: sidecarText("name_x_kept"))
                KitPlainText(text: sidecarText("name_x_posts"))
            }
        }
        KitSection(title: sidecarText("name_x_moves_title")) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitPlainText(text: sidecarText("name_x_moves"))
                KitPlainText(text: sidecarText("name_x_not_yet"))
            }
        }
    }

    @ViewBuilder
    private var offer: some View {
        if let offer = screen.offer {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                ForEach(NameWords.offer(offer), id: \.self) { KitPlainText(text: $0) }
            }
            .padding(.top, KitSpace.gap(.block))
        }
    }

    // MARK: the buttons

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel")) { controller?.closeClaim() }
    }

    @ViewBuilder
    private var foot: some View {
        if let primary {
            KitButtonPair(secondary: cancel, primary: primary, isBusy: isBusy)
        } else {
            KitButton(action: cancel, isFullWidth: true)
        }
    }

    private var primary: KitAction? {
        switch screen.stepId {
        case SdkSidecarNameStepBrowser:
            return KitAction(label: sidecarText("name_x_open_again"), isEnabled: controller != nil) {
                controller?.browser.open(screen, controller)
            }
        case SdkSidecarNameStepChecking:
            return nil
        case SdkSidecarNameStepOffer, SdkSidecarNameStepClaiming:
            guard let offer = screen.offer else { return nil }
            if offer.canClaim {
                return KitAction(
                    label: NameWords.claimLabel(offer), isEnabled: !screen.isWorking && controller != nil
                ) { controller?.claim(offer) }
            }
            return offer.canClaimByRights
                ? KitAction(label: sidecarText("name_claim_rights"), run: openRights) : nil
        default:
            return KitAction(
                label: sidecarText("name_x_continue"), isEnabled: !screen.isWorking && controller != nil
            ) { controller?.continueToX() }
        }
    }
}
