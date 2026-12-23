//
//  BotVerdictView.swift
//  URnetwork
//
//  What an independent reviewer found, and what it would not let go out
//  (DESIGN-UI T69 to T71): every word of it, since the person decides by it.
//

import SwiftUI
import URnetworkSdk

/// Each finding first, and under it what was checked and what it rests on.
struct BotFindings: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let reasons: [BotVerdict.Reason]

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            ForEach(Array(reasons.enumerated()), id: \.offset) { _, reason in
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    if !reason.finding.isEmpty {
                        Text(verbatim: reason.finding)
                            .font(themeManager.currentTheme.kitBodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                            .textSelection(.enabled)
                    }
                    BotLabeled(label: sidecarText("delivery_review_criterion"), value: reason.criterion)
                    BotLabeled(label: sidecarText("delivery_review_evidence"), value: reason.evidence)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A quiet label with its value beside it, or under it where that doesn't
/// fit; nothing at all without a value.
struct BotLabeled: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    let value: String

    var body: some View {
        if !value.isEmpty {
            KitSplitLayout(gap: KitSpace.m) {
                Text(verbatim: label)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                Text(verbatim: value)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .textSelection(.enabled)
            }
            .font(themeManager.currentTheme.kitDetailFont)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The reviewer's findings, then what would be sent, every value of it.
struct BotVerdictCard: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let verdict: BotVerdict

    var body: some View {
        KitGroup {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                if let severity = BotRunWords.severity(verdict.severityId) {
                    KitChip(
                        text: severity,
                        tone: verdict.severityId == SdkSidecarReviewSeverityMinor ? .caution : .danger
                    )
                }
                if !verdict.reasons.isEmpty {
                    BotFindings(reasons: verdict.reasons)
                }
                if verdict.actText.isEmpty {
                    ForEach(Array(verdict.acts.enumerated()), id: \.offset) { _, act in
                        self.act(act)
                    }
                } else {
                    KitCode(text: verdict.actText, isWords: true)
                }
                BotLabeled(label: sidecarText("programs_reviewer"), value: verdict.model)
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func act(_ act: BotVerdict.Act) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            ForEach(Array(act.fields.enumerated()), id: \.offset) { _, field in
                BotLabeled(label: field.name, value: field.value)
            }
            if !act.subject.isEmpty {
                words(act.subject)
            }
            ForEach(Array(act.text.enumerated()), id: \.offset) { _, text in
                words(text)
            }
            ForEach(Array(act.sections.enumerated()), id: \.offset) { _, section in
                Text(verbatim: section.title)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                    words(line)
                }
            }
        }
    }

    private func words(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
