//
//  StorageLinesView.swift
//  URnetwork
//
//  Draws the sentences and the buttons of a page of the storage in the order
//  that the sdk gives them, and the card of a plan that ended.
//

import SwiftUI
import URnetworkSdk

/// The sentences on a page. Those of one kind that follow each other stand
/// together.
struct StorageLinesView: View {
    let lines: [StorageLine]
    /// where the move that they are of comes from and goes
    var from: StorageMoveScreen.Place?
    var to: StorageMoveScreen.Place?
    /// the words that the page's bar says already
    var barWordId = ""
    /// false where the page has made room above them
    var startsSection = true

    /// One line with its text, and whether it goes on under the line before it.
    struct Part: Identifiable {
        let id: Int
        let line: StorageLine
        let text: String
        let goesOn: Bool
        let isFirst: Bool
    }

    /// Those that have words, in their order.
    static func parts(
        _ lines: [StorageLine], from: StorageMoveScreen.Place? = nil, to: StorageMoveScreen.Place? = nil,
        barWordId: String = ""
    ) -> [Part] {
        var parts: [Part] = []
        for (index, line) in lines.enumerated() {
            let isInBar = line.toneId == SdkSidecarStorageLineToneTitle && line.wordId == barWordId
            guard !isInBar, let text = StorageLineWords.text(line, from: from, to: to), !text.isEmpty else { continue }
            let goesOn = parts.last.map { isRunning($0.line) && isRunning(line) } ?? false
            parts.append(Part(id: index, line: line, text: text, goesOn: goesOn, isFirst: parts.isEmpty))
        }
        return parts
    }

    private static func isRunning(_ line: StorageLine) -> Bool {
        let apart = [
            SdkSidecarStorageLineToneTitle, SdkSidecarStorageLineToneGood, SdkSidecarStorageLineToneWaiting,
            SdkSidecarStorageLineToneProgress, SdkSidecarStorageLineToneCard,
        ]
        return !apart.contains(line.toneId)
    }

    var body: some View {
        ForEach(Self.parts(lines, from: from, to: to, barWordId: barWordId)) { part in
            if part.goesOn {
                StorageLineView(line: part.line, text: part.text)
                    .padding(.top, KitSpace.s)
            } else if part.isFirst, !startsSection {
                StorageLineView(line: part.line, text: part.text)
            } else {
                KitSection { StorageLineView(line: part.line, text: part.text) }
            }
        }
    }
}

/// One sentence by its tone. One of a tone that this build doesn't know is
/// text.
struct StorageLineView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let line: StorageLine
    let text: String

    var body: some View {
        switch line.toneId {
        case SdkSidecarStorageLineToneTitle: heading(nil)
        case SdkSidecarStorageLineToneGood: heading(.good)
        case SdkSidecarStorageLineToneWaiting: heading(.waiting)
        case SdkSidecarStorageLineToneQuiet: KitPlainNote(text: text)
        case SdkSidecarStorageLineToneCaution:
            HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                KitDotMark(dot: .caution)
                KitPlainText(text: text)
            }
            .accessibilityElement(children: .combine)
        case SdkSidecarStorageLineToneProgress:
            KitProgressLines(
                progress: KitRules.progress(done: line.byteCount, failed: 0, total: line.totalByteCount),
                dot: .working, words: text
            )
        case SdkSidecarStorageLineToneCard: KitMessage(text: text, isInCard: true)
        default: KitPlainText(text: text)
        }
    }

    /// In the page and not in its bar, which would cut it on a phone.
    private func heading(_ dot: KitDot?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            if let dot {
                KitDotMark(dot: dot)
            }
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The card of a plan that ended: how long the files stay with us, and what the
/// person can do with them until then. Its buttons only open pages.
struct StoragePlanEndCard: View {
    let planEnd: StoragePlanEnd
    /// a page has one filled button, which may be another
    var lead = KitWeight.primary
    /// nil where no page can open, which leaves the sentences
    let onOpen: ((StorageAct) -> Void)?

    var body: some View {
        let buttons = onOpen == nil ? [] : planEnd.buttons.filter { $0.act != nil }
        KitSection {
            KitGroup {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    ForEach(StorageLinesView.parts(planEnd.lines)) { part in
                        StorageLineView(line: part.line, text: part.text)
                    }
                    ForEach(buttons) { button in
                        if let act = button.act, let label = StorageLineWords.button(button.wordId) {
                            KitButton(
                                action: KitAction(label: label, isDanger: button.isDanger, isEnabled: button.isEnabled) {
                                    onOpen?(act)
                                },
                                weight: button.isPrimary ? lead : .text, isFullWidth: button.isPrimary
                            )
                        }
                    }
                }
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The same card on a page that reads something else.
struct StoragePlanEndPart: View {
    let onOpen: ((StorageAct) -> Void)?

    var body: some View {
        SidecarScreen(isPart: true, open: StorageController.init) { screen, _ in
            // always there: a part without a view never appears, and its
            // controller would not start
            VStack(alignment: .leading, spacing: 0) {
                if let planEnd = screen?.planEnd {
                    StoragePlanEndCard(planEnd: planEnd, lead: .secondary, onOpen: onOpen)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension SidecarAccountOpen {
    /// The page that a button of the card opens.
    @MainActor func planEnd(_ act: StorageAct, on router: DeepLinkRouter) {
        switch act {
        // Account's first page has the plan and its purchase
        case .plan: router.open(.place(.account([])))
        case .home: self(.storage(.moveTo(.home)))
        case .takeout: self(.storage(.takeout))
        case .press, .payment, .credit, .export, .support, .leave, .unlockEnclave, .devices, .copies: break
        }
    }
}
