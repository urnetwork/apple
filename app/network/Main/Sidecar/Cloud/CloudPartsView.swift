//
//  CloudPartsView.swift
//  URnetwork
//
//  What a machine consists of in the person's own cloud, what a delete left
//  there, and the link that AWS's console shows, handed in by hand
//  (sdk, sidecar_cloud_part_rules.go and sidecar_cloud_console_link.go).
//

import SwiftUI
import URnetworkSdk

struct CloudPart: Equatable {
    /// an SdkSidecarCloudPart*
    let kindId: String
    /// its name in the cloud, "" for none
    let name: String
    /// there, gone, or nobody here can tell
    let stateId: String
    /// the cloud bills for it while it is there
    let costs: Bool
    /// the cloud's own page of it, nil for none
    var console: URL?
}

extension CloudPart {
    init(_ part: SdkSidecarCloudPart) {
        self.init(
            kindId: part.kindId, name: part.name, stateId: part.stateId, costs: part.costs,
            console: CloudMachine.Unchecked.page(part.consoleUrl)
        )
    }

    static func values(_ list: SdkSidecarCloudPartList?) -> [CloudPart] {
        sidecarValues(list?.len(), { list?.get($0) }, CloudPart.init)
    }
}

/// What a delete left in the person's cloud. The machine is in no list any
/// more, so the page keeps this until the person leaves it or goes on.
struct CloudLeft: Equatable {
    var parts: [CloudPart] = []
    /// the network still names the deleted machine as its mail computer
    var hasIndexer = false
    /// the cloud that this is about, "" for none
    var cloudId = ""
}

enum CloudPartWords {
    /// A kind that this build doesn't know goes by its name in the cloud.
    static func title(_ part: CloudPart) -> String {
        switch part.kindId {
        case SdkSidecarCloudPartVm: return sidecarText("cloud_part_vm")
        case SdkSidecarCloudPartDisk: return sidecarText("cloud_part_disk")
        case SdkSidecarCloudPartBootDisk: return sidecarText("cloud_part_boot_disk")
        case SdkSidecarCloudPartAddress: return sidecarText("cloud_part_address")
        case SdkSidecarCloudPartNetwork: return sidecarText("cloud_part_network")
        case SdkSidecarCloudPartAccess: return sidecarText("cloud_part_access")
        case SdkSidecarCloudPartStack: return sidecarText("cloud_part_stack")
        default: return sidecarAddress(part.name)
        }
    }

    /// At the end of a part of a machine that stands.
    static func costs(_ part: CloudPart) -> String? {
        part.costs && part.stateId != SdkSidecarCloudPartGone ? sidecarText("cloud_part_costs") : nil
    }

    /// Under a part that a delete left.
    static func left(_ part: CloudPart) -> String {
        if part.costs { return sidecarText("cloud_left_costs") }
        return part.stateId == SdkSidecarCloudPartMaybe
            ? sidecarText("cloud_left_maybe") : sidecarText("cloud_left_free")
    }
}

/// What a machine that stands has at its cloud, nothing where that isn't
/// known.
struct CloudPartsGroup: View {
    @Environment(\.openURL) private var openURL

    let parts: [CloudPart]
    let cloudId: String

    var body: some View {
        if !parts.isEmpty {
            KitSection(title: sidecarText("cloud_parts_title", CloudWords.name(cloudId))) {
                KitGroup {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        let costs = CloudPartWords.costs(part)
                        KitRow(
                            title: CloudPartWords.title(part),
                            supporting: part.name.isEmpty ? nil : sidecarAddress(part.name),
                            end: part.console == nil ? costs.map(KitEnd.value) ?? .none : .go(costs),
                            action: part.console.map { console in { openURL(console) } }
                        )
                    }
                }
            }
        }
    }
}

/// What a delete left, by the part: one that may go on costing money is said in
/// the tone of a warning, and its page is to be opened.
struct CloudLeftGroup: View {
    @Environment(\.openURL) private var openURL

    let left: CloudLeft

    var body: some View {
        if !left.parts.isEmpty {
            KitSection(title: sidecarText("cloud_left_title", CloudWords.name(left.cloudId))) {
                KitGroup {
                    ForEach(Array(left.parts.enumerated()), id: \.offset) { _, part in
                        KitRow(title: CloudPartWords.title(part), end: end(part), isWhole: true)
                        KitNote(text: CloudPartWords.left(part), tone: part.costs ? .caution : nil)
                            .padding(.bottom, KitSpace.s)
                    }
                }
            }
        }
        if left.hasIndexer {
            KitSection {
                BurnerLine(text: sidecarText("cloud_left_indexer"), tone: .caution)
            }
        }
    }

    private func end(_ part: CloudPart) -> KitEnd {
        guard let console = part.console else { return .none }
        return .act(KitAction(label: sidecarText("cloud_left_open", CloudWords.name(left.cloudId))) { openURL(console) })
    }
}

/// Where the browser didn't open the app with the link that AWS's console
/// shows, the person hands it in. It is a secret of a few minutes, and nothing
/// but this field holds it.
struct CloudLinkHandIn: View {
    @State private var isOpen = false
    @State private var link = ""

    /// an SdkSidecarCloudError*, "" while the last one wasn't another link
    let errorId: String
    let onLink: (String) -> Void

    var body: some View {
        if isOpen {
            KitSection {
                TeamField(
                    label: sidecarText("cloud_link_field"), text: $link, kind: .address,
                    error: errorId == SdkSidecarCloudErrorConsoleLink ? sidecarText("cloud_error_console_link") : nil,
                    onSubmit: send
                )
                KitButton(
                    action: KitAction(label: String(localized: "Continue"), isEnabled: !typed.isEmpty, run: send),
                    weight: .secondary, isFullWidth: true
                )
            }
        } else {
            KitButton(action: KitAction(label: sidecarText("cloud_link_hand_in")) { isOpen = true }, weight: .text)
        }
    }

    private var typed: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() {
        guard !typed.isEmpty else { return }
        onLink(typed)
    }
}

/// The links that AWS's console comes back to the app by.
enum CloudLink {
    static func isOne(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "ur" && url.host?.lowercased() == "cloud"
    }
}
