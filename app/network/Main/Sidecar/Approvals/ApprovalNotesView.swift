//
//  ApprovalNotesView.swift
//  URnetwork
//
//  A request's sentences and lines, on its page and on the card of a run
//  (DESIGN-UI T1, T5; Settings > Pending approvals).
//

import SwiftUI

/// Sentences of ours, each with the words of the request that it is about on
/// lines of their own: what approving does, what this device warns of, or why
/// it takes no approval.
struct ApprovalNotes: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let notes: [ApprovalNote]
    /// nil for what approving does, which a person reads first
    var tone: KitTone?

    var body: some View {
        ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: ApprovalNoteWords.sentence(note))
                    .font(tone == nil ? themeManager.currentTheme.kitBodyFont : themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(tone?.textColor ?? themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, KitSpace.edge)
                let quoted = ApprovalNoteWords.quoted(note)
                if !quoted.isEmpty {
                    KitFacts(facts: quoted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A request whole on the card of a run, where nothing of it can be changed.
/// Its card has the margin that each of these brings, so it is taken back.
struct ApprovalRequest: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let approval: PendingApproval
    /// the end of its text is missing
    var isCut = false
    /// what the menu of a selection offers besides
    var selectionAction: KitSelectionAction?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Text(verbatim: PendingApprovalWords.title(kindId: approval.kindId, actionId: approval.actionId))
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .padding(.horizontal, KitSpace.edge)
            ApprovalNotes(notes: approval.meanings)
            ApprovalNotes(notes: approval.warnings, tone: .caution)
            let about = PendingApprovalWords.about(approval)
            if !about.isEmpty {
                KitFacts(facts: about)
            }
            ApprovalLines(lines: approval.lines, selectionAction: selectionAction)
            ForEach(approval.events) { event in
                KitHairline()
                KitFacts(facts: [
                    KitFact(label: PendingApprovalWords.operation(event.operationId), value: PendingApprovalWords.title(of: event)),
                ])
                ApprovalNotes(notes: event.warnings, tone: .caution)
                ApprovalLines(lines: event.lines, selectionAction: selectionAction)
            }
            if !approval.text.isEmpty {
                KitCode(text: approval.text, selectionAction: selectionAction)
                    .padding(.horizontal, KitSpace.edge)
            }
            if isCut {
                KitNote(text: sidecarText("bot_run_approval_cut"))
            }
            if !approval.supportLines.isEmpty {
                KitNote(text: sidecarText("approval_for_support"))
                KitFacts(facts: approval.supportLines.map(PendingApprovalWords.fact))
            }
        }
        .padding(.horizontal, -KitSpace.edge)
    }
}

/// What the request holds, in its order: a value beside its label, and what
/// somebody wrote or what is long in a box of its own, exactly.
struct ApprovalLines: View {
    private enum Part {
        case facts([KitFact])
        case box(label: String, text: String)
        /// what the person compares with the other screen
        case code(label: String, text: String)
    }

    /// The core's name for the code of an assistant's sign-in.
    static let codeLineId = "assistant_code"

    let lines: [ApprovalLine]
    /// what the menu of a selection offers besides. The request's own words
    /// then all have a box, which is where a selection has that menu
    var selectionAction: KitSelectionAction?

    var body: some View {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
            switch part {
            case .facts(let facts):
                KitFacts(facts: facts)
            case .box(let label, let text):
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitNote(text: label)
                    KitCode(text: text, isWords: true, selectionAction: selectionAction)
                        .padding(.horizontal, KitSpace.edge)
                }
                .padding(.vertical, KitSpace.m)
            case .code(let label, let text):
                VStack(alignment: .leading, spacing: 0) {
                    KitNote(text: label)
                    KitCardText(text: text, isCode: true, isLarge: true)
                }
                .padding(.top, KitSpace.m)
            }
        }
    }

    private var parts: [Part] {
        var parts: [Part] = []
        for line in lines {
            if line.id == Self.codeLineId {
                let fact = PendingApprovalWords.fact(line)
                parts.append(.code(label: fact.label, text: fact.value))
            } else if PendingApprovalWords.isBoxed(line) || selectionAction != nil && line.values.contains(where: \.isContent) {
                let fact = PendingApprovalWords.fact(line)
                parts.append(.box(label: fact.label, text: fact.value))
            } else if case .facts(let facts)? = parts.last {
                parts[parts.count - 1] = .facts(facts + [PendingApprovalWords.fact(line)])
            } else {
                parts.append(.facts([PendingApprovalWords.fact(line)]))
            }
        }
        return parts
    }
}
