//
//  BridgeLive.swift
//  URnetwork
//
//  Over the Bridge's devices while its list doesn't follow the network, and
//  what this device asks before it shares its own list.
//

import SwiftUI
import URnetworkSdk

/// Nothing while the list follows the network, which is how it should be.
struct BridgeLiveCard: View {
    let live: BridgeScreen.Live
    let controller: BridgeController?

    @State private var isReviewing = false

    var body: some View {
        card
            .sidecarSheet(asked, id: { "\($0.version)" }, onClose: { isReviewing = false }) { text in
                BridgeDisclosureSheet(live: live, text: text, controller: controller) { isReviewing = false }
            }
            .onChange(of: live.stateId) { stateId in
                if stateId != SdkSidecarBridgeLiveReview {
                    isReviewing = false
                }
            }
    }

    private var asked: DisclosureText? {
        isReviewing && live.stateId == SdkSidecarBridgeLiveReview ? live.text : nil
    }

    @ViewBuilder
    private var card: some View {
        switch live.stateId {
        case SdkSidecarBridgeLiveReview:
            KitSection {
                KitAttention(
                    title: sidecarText("bridge_not_live"),
                    message: sidecarText("bridge_not_live_you"),
                    actions: [
                        KitAction(label: sidecarText("other_device_review"), isEnabled: live.text != nil) {
                            isReviewing = true
                        },
                    ]
                )
            }
        case SdkSidecarBridgeLiveNetwork:
            row(sidecarText("bridge_not_live_admin"), end: .none)
        case SdkSidecarBridgeLiveUnknown:
            row(sidecarText("bridge_publish_unavailable"), end: .act(KitAction(label: String(localized: "Retry")) {
                controller?.refresh()
            }))
        default:
            EmptyView()
        }
    }

    private func row(_ words: String, end: KitEnd) -> some View {
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("bridge_not_live"), supporting: words, end: end, isWhole: true)
            }
        }
    }
}

/// The whole text, which the acknowledgment rests on.
private struct BridgeDisclosureSheet: View {
    let live: BridgeScreen.Live
    let text: DisclosureText
    let controller: BridgeController?
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("bridge_share_list"), request: text.asked) {
            DisclosureSections(text: text)
            KitOutcome(live.isFailed ? sidecarText("bridge_publish_unavailable") : nil)
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: KitAction(
                    label: sidecarText("bot_run_understand"), isEnabled: live.canAcknowledge, needsAll: true
                ) { controller?.acknowledge(text) },
                isBusy: live.isWorking
            )
        }
        .onAppear { controller?.openWhole(text) }
        .kitOnChange(of: text.version) { _ in controller?.openWhole(text) }
    }
}
