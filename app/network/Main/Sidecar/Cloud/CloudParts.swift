//
//  CloudParts.swift
//  URnetwork
//
//  What a machine consists of in the person's cloud and what its delete left
//  there, and the way back from AWS's console (decision 1593).
//

import SwiftUI
import URnetworkSdk

struct CloudPart: Identifiable {
    /// its place in the list
    var id = 0
    /// an SdkSidecarCloudPart* kind
    let kindId: String
    /// the cloud's name for it, "" for none
    var name = ""
    /// SdkSidecarCloudPartThere, Gone or Maybe
    var stateId = SdkSidecarCloudPartThere
    /// the cloud bills for it while it is there
    var costs = false
    /// the cloud's own page of it, nil for none
    var console: URL?

    static func all(_ parts: SdkSidecarCloudPartList?) -> [CloudPart] {
        sidecarValues(parts?.len(), { parts?.get($0) }) {
            CloudPart(
                kindId: $0.kindId, name: $0.name, stateId: $0.stateId, costs: $0.costs,
                console: CloudMachine.Unchecked.page($0.consoleUrl)
            )
        }.enumerated().map { at, part in
            var part = part
            part.id = at
            return part
        }
    }
}

/// What a delete left in the person's cloud. A part of it may go on costing
/// money, so this stands until the person does something else.
struct CloudLeft {
    var parts: [CloudPart] = []
    var cloudId = ""
    /// the network still names the deleted machine as its indexer
    var isIndexerLeft = false

    var isEmpty: Bool { parts.isEmpty && !isIndexerLeft }
}

/// The parts of a machine that stands.
struct CloudPartsGroup: View {
    @Environment(\.openURL) private var openURL

    let parts: [CloudPart]
    let cloudId: String

    var body: some View {
        if !parts.isEmpty {
            KitSection(title: sidecarText("cloud_parts_title", CloudWords.name(cloudId))) {
                KitRows(rows: parts) { part in
                    let costs = CloudWords.costs(part)
                    KitRow(
                        title: CloudWords.part(part.kindId),
                        supporting: part.name.isEmpty ? nil : sidecarAddress(part.name),
                        end: part.console == nil ? costs.map { .value($0) } ?? .none : .go(costs),
                        isWhole: true,
                        action: part.console.map { console in { openURL(console) } }
                    )
                }
            }
        }
    }
}

struct CloudLeftGroup: View {
    @Environment(\.openURL) private var openURL

    let left: CloudLeft

    var body: some View {
        if !left.parts.isEmpty {
            KitSection(title: sidecarText("cloud_left_title", CloudWords.name(left.cloudId))) {
                KitRows(rows: left.parts) { part in
                    VStack(alignment: .leading, spacing: 0) {
                        KitRow(
                            title: CloudWords.part(part.kindId),
                            supporting: CloudWords.leftFacts(part),
                            isWhole: true
                        )
                        if part.costs {
                            KitNote(text: CloudWords.left(part), tone: .caution)
                                .padding(.horizontal, KitSpace.m)
                                .padding(.bottom, KitSpace.s)
                        }
                        if let console = part.console {
                            KitButton(
                                action: KitAction(
                                    label: sidecarText("cloud_left_open", CloudWords.name(left.cloudId))
                                ) { openURL(console) },
                                weight: .text
                            )
                            .padding(.horizontal, KitSpace.m)
                            .padding(.bottom, KitSpace.s)
                        }
                    }
                }
            }
        }
        if left.isIndexerLeft {
            KitSection {
                KitNote(text: sidecarText("cloud_left_indexer"), tone: .caution)
            }
        }
    }
}

/// AWS's console waits for the person. They come back by its link, which the
/// browser or the system hands to the app, or the person does.
struct CloudConsoleWait: View {
    @State private var isHandingIn = false
    @State private var typed = ""

    let canHandIn: Bool
    /// an SdkSidecarCloudError* of the link that was handed in, "" for none
    let errorId: String
    let actions: [KitAction]
    let onLink: (String) -> Void

    var body: some View {
        KitSection {
            KitAttention(
                title: sidecarText("cloud_waits_console"), message: sidecarText("cloud_waits_console_line"),
                actions: actions
            )
            if canHandIn {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    if isHandingIn {
                        // no code to fill in, and nothing to remember: the link is
                        // a secret of a few minutes
                        BotFormField(
                            label: sidecarText("cloud_link_field"), value: typed, kind: .name, note: error
                        ) { typed = $0 }
                            .privacySensitive()
                            .onSubmit(handIn)
                        KitButton(
                            action: KitAction(
                                label: String(localized: "Continue"), isEnabled: !isEmpty, run: handIn
                            ),
                            weight: .secondary
                        )
                    } else {
                        KitButton(
                            action: KitAction(label: sidecarText("cloud_link_hand_in")) { isHandingIn = true },
                            weight: .text
                        )
                    }
                }
                .padding(.top, KitSpace.gap(.tight))
            }
        }
        .kitOnChange(of: errorId) { _ in
            if let error { KitAnnouncement.say(error) }
        }
    }

    private var isEmpty: Bool { typed.allSatisfy(\.isWhitespace) }
    private var error: String? {
        errorId.isEmpty ? nil : CloudWords.error(errorId, text: "", cloudId: SdkSidecarCloudAmazon)
    }

    private func handIn() {
        if !isEmpty { onLink(typed) }
    }
}

/// The link of AWS's console, as the system hands it to the app.
enum CloudConsoleLink {
    /// Whether a sign-in here waited for it. `handIn` is asked of such a link
    /// alone, once. The address has a secret in it, and is never kept, shown or
    /// logged.
    static func take(_ url: URL, handIn: (String) -> Bool) -> Bool {
        guard url.scheme?.lowercased() == "ur", url.host?.lowercased() == "cloud" else { return false }
        return handIn(url.absoluteString)
    }
}
