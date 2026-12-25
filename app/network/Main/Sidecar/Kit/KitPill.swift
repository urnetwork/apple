//
//  KitPill.swift
//  URnetwork
//
//  A class that a thing belongs to, as words in an outline: who can read what
//  a model is given. It stands after the name of what it is about, on a row,
//  on a line of words or beside a switch.
//

import SwiftUI

/// The words of a pill and how it is drawn. The words say all of it, so
/// nothing is told by color alone.
struct KitPill: Hashable {
    enum Tone {
        /// green
        case good
        /// a pale outline
        case plain
        /// a gray one
        case quiet
    }

    let words: String
    var tone = Tone.plain
}

/// The pill itself, whole and on one line in every language. Not a button:
/// what it stands on is.
struct KitPillMark: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let pill: KitPill

    var body: some View {
        Text(verbatim: pill.words)
            .font(themeManager.currentTheme.kitCaptionFont)
            .foregroundColor(textColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs / 2)
            .overlay(Capsule().strokeBorder(outlineColor, lineWidth: KitSpace.hairline))
    }

    private var textColor: Color {
        switch pill.tone {
        case .good: return KitColor.goodText
        case .plain: return themeManager.currentTheme.textColor
        case .quiet: return themeManager.currentTheme.textMutedColor
        }
    }

    private var outlineColor: Color {
        switch pill.tone {
        case .good: return KitColor.goodText
        case .plain: return themeManager.currentTheme.textMutedColor
        case .quiet: return themeManager.currentTheme.borderEmphasisColor
        }
    }
}

/// Words with the pill of what they name after them, and what follows it.
/// What doesn't fit goes on under them, and a pill is never broken.
struct KitPillLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    var words: String?
    let pill: KitPill?
    var after: String?

    var body: some View {
        KitFlow(gap: KitSpace.s) {
            if let words, !words.isEmpty {
                text(words)
            }
            if let pill {
                KitPillMark(pill: pill)
            }
            if let after, !after.isEmpty {
                text(after)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func text(_ words: String) -> some View {
        Text(verbatim: words)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }
}

/// A title with its pill after it, or under it where the two don't fit on one
/// line: neither is cut for the other.
struct KitPillTitleLayout: Layout {
    private struct Arrangement {
        var isBeside: Bool
        var title: CGSize
        var pill: CGSize
    }

    private func arrange(_ subviews: Subviews, width: CGFloat?) -> Arrangement {
        let pill = subviews[1].sizeThatFits(.unspecified)
        let ideal = subviews[0].sizeThatFits(.unspecified)
        guard let width, width.isFinite, width < ideal.width + KitSpace.s + pill.width else {
            return Arrangement(isBeside: true, title: ideal, pill: pill)
        }
        let title = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        return Arrangement(isBeside: false, title: title, pill: pill)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let arrangement = arrange(subviews, width: proposal.width)
        guard arrangement.isBeside else {
            return CGSize(
                width: max(arrangement.title.width, arrangement.pill.width),
                height: arrangement.title.height + KitSpace.xs / 2 + arrangement.pill.height
            )
        }
        return CGSize(
            width: arrangement.title.width + KitSpace.s + arrangement.pill.width,
            height: max(arrangement.title.height, arrangement.pill.height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let arrangement = arrange(subviews, width: proposal.width ?? bounds.width)
        guard arrangement.isBeside else {
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(arrangement.title))
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + arrangement.title.height + KitSpace.xs / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(arrangement.pill)
            )
            return
        }
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(arrangement.title)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + arrangement.title.width + KitSpace.s, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(arrangement.pill)
        )
    }
}

/// A pill whose switch says whether what it names may be used. The switch
/// goes under the pill where the text is large. `label` is the switch's name
/// to a screen reader.
struct KitPillSwitch: View {
    let pill: KitPill
    let label: String
    let isOn: Bool
    let isEnabled: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            KitSplitLayout(gap: KitSpace.m) {
                KitPillMark(pill: pill)
                // it only shows what the line is: the line is what is pressed
                Toggle(isOn: .constant(isOn)) { EmptyView() }
                    .toggleStyle(UrSwitchToggleStyle())
                    .labelsHidden()
                    .fixedSize()
                    .allowsHitTesting(false)
            }
            .frame(minHeight: KitSpace.target)
            .contentShape(Rectangle())
        }
        // what is off keeps the contrast of its words
        .buttonStyle(KitStillButtonStyle())
        .disabled(!isEnabled)
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { isOn }, set: onChange)) {
                Text(verbatim: label)
            }
            .disabled(!isEnabled)
        }
    }
}

/// A button that looks the same pressed, or off: what it holds says that.
private struct KitStillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

/// One name of a line of names. `mark` stands after it, such as New.
struct KitName: Identifiable {
    let id: String
    let text: String
    var mark: String?
    /// nil for one that opens nothing
    var action: (() -> Void)?
}

/// Names with " · " between them, which wrap, each a touch target of its own.
struct KitNames: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let names: [KitName]

    var body: some View {
        KitFlow(gap: 0) {
            ForEach(Array(names.enumerated()), id: \.element.id) { index, name in
                HStack(spacing: 0) {
                    if let action = name.action {
                        Button(action: action) {
                            words(name)
                        }
                        .buttonStyle(.plain)
                    } else {
                        words(name)
                            .accessibilityElement(children: .combine)
                    }
                    if index < names.count - 1 {
                        text(" · ")
                            .fixedSize()
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func words(_ name: KitName) -> some View {
        HStack(spacing: KitSpace.xs) {
            text(name.text)
                .multilineTextAlignment(.leading)
            if let mark = name.mark {
                KitPillMark(pill: KitPill(words: mark, tone: .quiet))
            }
        }
        .frame(minHeight: KitSpace.target)
        .contentShape(Rectangle())
    }

    private func text(_ words: String) -> some View {
        Text(verbatim: words)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }
}
