//
//  DisclosureText.swift
//  URnetwork
//
//  One disclosure whole, in the policy's own words and order, and last which
//  edition of it this is. Every page that asks a person to agree to one shows
//  this and nothing shorter.
//

import SwiftUI
import URnetworkSdk

/// One disclosure's text (sdk, sidecar_disclosure_text.go).
struct DisclosureText {
    /// which showing of its words this is
    let version: Int64
    let id: String
    let textVersion: Int64
    let textRevision: Int64
    let locale: String
    let label: String
    let summary: String
    let exposed: [String]
    let privateLines: [String]
    let asks: String
    let isAcknowledged: Bool
    /// since the person last opened it whole
    let isChanged: Bool

    /// What a person agrees to with it, all of it.
    var asked: AnyHashable {
        AnyHashable([id, summary, label, asks] + exposed + privateLines)
    }

    /// What the disclosure is about, for a title over it: never its summary,
    /// which it says first. Nil for one that this build has no words for.
    static func subject(ofId id: String) -> String? {
        switch id.prefix(while: { $0 != ":" }) {
        case "search": return sidecarText("compute_service_web_search")
        case "support": return sidecarText("support_urnetwork")
        case "approvals": return sidecarText("settings_auto_approval_title")
        default: return nil
        }
    }

    init(_ text: SdkSidecarDisclosureText) {
        version = text.version
        id = text.id_
        textVersion = text.textVersion
        textRevision = text.textRevision
        locale = text.locale
        label = text.labelText
        summary = text.summary
        exposed = text.exposed.map(sidecarStrings) ?? []
        privateLines = text.private.map(sidecarStrings) ?? []
        asks = text.asksText
        isAcknowledged = text.acknowledged
        isChanged = text.changed
    }
}

/// The sections of it, for a KitScreen or a KitSheet.
struct DisclosureSections: View {
    let text: DisclosureText
    /// the page has the summary over it already, whole
    var isSummaryOver = false

    var body: some View {
        let first = [isSummaryOver ? "" : text.summary, text.label, text.asks]
        if first.contains(where: { !$0.isEmpty }) {
            KitSection {
                lines(first)
            }
        }
        if !text.exposed.isEmpty {
            KitSection(title: sidecarText("bot_run_exposed")) {
                lines(text.exposed)
            }
        }
        if !text.privateLines.isEmpty {
            KitSection(title: sidecarText("bot_run_private")) {
                lines(text.privateLines)
            }
        }
        KitNote(text: KitRules.facts([
            sidecarText("support_notice_version", text.id, text.textVersion.formatted()),
            sidecarText("settings_auto_approval_revision", text.locale, text.textRevision.formatted()),
        ]) ?? "")
            .padding(.top, KitSpace.gap(.block))
    }

    private func lines(_ lines: [String]) -> some View {
        KitGroup {
            ForEach(Array(lines.filter { !$0.isEmpty }.enumerated()), id: \.offset) { _, line in
                KitCardText(text: line, isLarge: true)
            }
        }
    }
}
