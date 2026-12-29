//
//  KitRow.swift
//  URnetwork
//
//  The one list element, the card its rows lie on, and what stands around it:
//  a section's title, a note, and facts.
//

import SwiftUI

/// What a row ends with: one thing.
enum KitEnd {
    case none
    /// the row opens a page: a chevron, after what the page holds in short
    /// where that helps to decide
    case go(String? = nil)
    /// an amount, a count, or when: the last thing on the row
    case value(String)
    /// the row's state, its dot and its words
    case status(KitDot, String)
    /// the row opens a page, and its state stands before the chevron
    case goStatus(KitDot, String)
    /// the row's state as a chip, where it needs the person or marks the one
    /// in use
    case chip(String, KitTone = .neutral)
    /// the row is a switch: a tap anywhere on it changes it
    case toggle(isOn: Bool, onChange: (Bool) -> Void)
    /// the row will be a switch, once it is known whether it is on: its room
    case unreadToggle
    /// the row is one of a choice of one: a check on the chosen
    case choice(isChosen: Bool)
    /// one text action. On a row with no tap of its own the whole row does it
    case act(KitAction)
    /// the row's actions, in a menu. The label names the menu to a screen reader
    case menu([KitAction], label: String)
    /// a change to the row is on its way
    case busy

    var isToggle: Bool {
        if case .toggle = self {
            return true
        }
        return false
    }
}

/// The one list element: an optional leading icon or avatar, a title on one
/// line, at most one supporting line whose facts KitRules.facts joins
/// (KitRules.facts), and one thing at its end. The whole row is the touch
/// target.
///
/// It draws no card: put it in a KitGroup, or list it with KitRows, which
/// gives a long list one card without building it whole. A value, a state or
/// an action too long to stand beside the title goes under it (KitRules.split). The
/// supporting line wraps and is never cut, since a permission, a price or a
/// warning may be in it; pass `supportingLines` for text someone else wrote,
/// such as a message's first line. Where the line leaves something out before
/// it wraps, `supportingShort` is what is left; a screen reader hears all of it.
/// A title that a person decides by, such as
/// an answer to choose or a price, is `isWhole`: it takes the lines it needs.
/// So does the title of a switch, which the person agrees to with it. A `pill`
/// says after the title who can read what the row's thing is given.
struct KitRow<Leading: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    /// 100 at the person's own text size, for KitRules.titleLines
    @ScaledMetric(relativeTo: .body) private var fontPercent: Double = 100

    let title: String
    let supporting: String?
    let supportingShort: String?
    let end: KitEnd
    /// the row whose detail is open beside the list
    let isSelected: Bool
    let isEnabled: Bool
    let supportingLines: Int?
    let isWhole: Bool
    /// the row is an act that can't be undone, such as a deletion
    let isDanger: Bool
    /// more than one for a sentence that the row stands for, such as a question
    let titleLines: Int
    let pill: KitPill?
    let action: (() -> Void)?
    let leading: Leading

    init(
        title: String,
        supporting: String? = nil,
        supportingShort: String? = nil,
        end: KitEnd = .none,
        isSelected: Bool = false,
        isEnabled: Bool = true,
        supportingLines: Int? = nil,
        isWhole: Bool = false,
        isDanger: Bool = false,
        titleLines: Int = 1,
        pill: KitPill? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading
    ) {
        self.title = title
        self.supporting = supporting
        self.supportingShort = supportingShort
        self.end = end
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.supportingLines = supportingLines
        self.isWhole = isWhole
        self.isDanger = isDanger
        self.titleLines = titleLines
        self.pill = pill
        self.action = action
        self.leading = leading()
    }

    var body: some View {
        touch
            .disabled(!isEnabled)
            .background(isSelected ? KitColor.selected : .clear)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // the row's one touch: its own tap, or what its end is for
    @ViewBuilder
    private var touch: some View {
        switch end {
        case .toggle(let isOn, let onChange):
            Toggle(isOn: Binding(get: { isOn }, set: onChange)) {
                content
            }
            .toggleStyle(KitRowToggleStyle())
        case .unreadToggle:
            HStack(spacing: 0) {
                content
                KitRowSwitch(isOn: .constant(false))
                    .hidden()
            }
        case .act(let act) where action == nil:
            Button(action: act.run) {
                content
            }
            .buttonStyle(KitRowButtonStyle())
            .disabled(!act.isEnabled)
        case .menu(let actions, let label):
            // the menu is a control of its own beside the row's tap
            HStack(spacing: 0) {
                tappable
                KitMenuButton(actions: actions, label: label)
                    .padding(.trailing, KitSpace.xs)
            }
        case .act(let act):
            // a control of its own too, under the words where it is long
            KitSplitLayout(gap: 0) {
                tappable
                KitButton(action: act, weight: .text)
                    .padding(.leading, KitSpace.edge - KitSpace.s)
                    .padding(.trailing, KitSpace.s)
            }
        case .choice(let isChosen):
            tappable
                .accessibilityAddTraits(isChosen ? .isSelected : [])
        case .none, .go, .value, .status, .goStatus, .chip, .busy:
            tappable
        }
    }

    @ViewBuilder
    private var tappable: some View {
        if let action {
            Button(action: action) {
                content
            }
            .buttonStyle(KitRowButtonStyle())
        } else {
            // a row that only says something is one thing to a screen reader too
            content
                .accessibilityElement(children: .combine)
        }
    }

    private var content: some View {
        HStack(spacing: 0) {
            if Leading.self != EmptyView.self {
                leading
                    .frame(maxWidth: KitSpace.avatar, maxHeight: KitSpace.avatar)
                    .padding(.trailing, KitSpace.l)
                    .accessibilityHidden(true)
            }
            KitSplitLayout(gap: KitSpace.m) {
                words
                endWords
            }
            endMark
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
        .frame(minHeight: KitSpace.row)
        .contentShape(Rectangle())
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let pill {
                KitPillTitleLayout {
                    titleText
                    KitPillMark(pill: pill)
                }
            } else {
                titleText
            }
            if let supporting {
                if let supportingShort {
                    ViewThatFits(in: .horizontal) {
                        supportingText(supporting)
                            .lineLimit(1)
                        supportingText(supportingShort)
                            .lineLimit(supportingLines)
                            .accessibilityLabel(Text(verbatim: supporting))
                    }
                } else {
                    supportingText(supporting)
                        .lineLimit(supportingLines)
                }
            }
        }
        .multilineTextAlignment(.leading)
    }

    private var titleColor: Color {
        guard isEnabled else { return themeManager.currentTheme.textMutedColor }
        return isDanger ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.textColor
    }

    private var titleText: some View {
        Text(verbatim: title)
            .font(themeManager.currentTheme.kitBodyFont)
            // the supporting line, which says why, keeps its contrast
            .foregroundColor(titleColor)
            .lineLimit(
                isWhole || end.isToggle ? nil : max(titleLines, KitRules.titleLines(fontScale: fontPercent / 100))
            )
    }

    private func supportingText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }

    // an end made of words, which stands beside the title or goes under it
    @ViewBuilder
    private var endWords: some View {
        switch end {
        case .go(let value?), .value(let value):
            Text(verbatim: value)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        case .status(let dot, let words), .goStatus(let dot, let words):
            KitStatus(dot: dot, words: words)
        case .chip(let text, let tone):
            KitChip(text: text, tone: tone)
        case .act(let act) where action == nil:
            Text(verbatim: act.label)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(actColor(act))
        default:
            EmptyView()
        }
    }

    // an end that is a mark, always at the row's end
    @ViewBuilder
    private var endMark: some View {
        switch end {
        case .go, .goStatus:
            Image(systemName: "chevron.forward")
                .font(themeManager.currentTheme.kitChevronFont)
                .foregroundColor(themeManager.currentTheme.textFaintColor)
                .padding(.leading, KitSpace.s)
                .accessibilityHidden(true)
        case .choice(let isChosen):
            Image(systemName: "checkmark")
                .foregroundColor(ThemePalette.accentMarkColor)
                .opacity(isChosen ? 1 : 0)
                .frame(width: KitSpace.icon)
                .padding(.leading, KitSpace.m)
                .accessibilityHidden(true)
        case .busy:
            ProgressView()
                .controlSize(.small)
                .padding(.leading, KitSpace.m)
        default:
            EmptyView()
        }
    }

    private func actColor(_ act: KitAction) -> Color {
        if !isEnabled || !act.isEnabled {
            return themeManager.currentTheme.textMutedColor
        }
        return act.isDanger ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.accentTextColor
    }
}

extension KitRow where Leading == EmptyView {
    init(
        title: String,
        supporting: String? = nil,
        supportingShort: String? = nil,
        end: KitEnd = .none,
        isSelected: Bool = false,
        isEnabled: Bool = true,
        supportingLines: Int? = nil,
        isWhole: Bool = false,
        isDanger: Bool = false,
        titleLines: Int = 1,
        pill: KitPill? = nil,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            supporting: supporting,
            supportingShort: supportingShort,
            end: end,
            isSelected: isSelected,
            isEnabled: isEnabled,
            supportingLines: supportingLines,
            isWhole: isWhole,
            isDanger: isDanger,
            titleLines: titleLines,
            pill: pill,
            action: action,
            leading: { EmptyView() }
        )
    }
}

/// A row's icon, in the quiet color. The row's title says what it means.
struct KitRowIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .foregroundColor(ThemePalette.textMutedColor)
            .frame(width: KitSpace.icon, height: KitSpace.icon)
    }
}

/// A row that is pressed or under the pointer steps up from its card.
private struct KitRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KitRowPress(isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct KitRowPress<Label: View>: View {
    @State private var isHovered = false

    let isPressed: Bool
    @ViewBuilder let label: Label

    var body: some View {
        label
            .background(isPressed || isHovered ? KitColor.selected : .clear)
            .onHover { isHovered = $0 }
    }
}

/// The whole row is the switch, which stands at its end.
private struct KitRowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 0) {
                configuration.label
                KitRowSwitch(isOn: configuration.$isOn)
            }
        }
        .buttonStyle(KitRowButtonStyle())
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
        }
    }
}

/// It only shows what the row is: the row is what is pressed.
private struct KitRowSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { EmptyView() }
            .toggleStyle(UrSwitchToggleStyle())
            .labelsHidden()
            .fixedSize()
            .allowsHitTesting(false)
            .padding(.trailing, KitSpace.edge)
    }
}

/// A start and an end beside each other, or the end under the start where it
/// doesn't fit (KitRules.split). An absent end takes no room.
struct KitSplitLayout: Layout {
    var gap: CGFloat

    private struct Arrangement {
        var split: KitSplit
        var start: CGSize
        var end: CGSize
    }

    private func arrange(_ subviews: Subviews, width: CGFloat?) -> Arrangement {
        let start = subviews[0]
        guard 1 < subviews.count else {
            return Arrangement(
                split: .beside,
                start: start.sizeThatFits(ProposedViewSize(width: width, height: nil)),
                end: .zero
            )
        }
        let end = subviews[1]
        let idealStart = start.sizeThatFits(.unspecified)
        let idealEnd = end.sizeThatFits(.unspecified)
        guard let width, width.isFinite else {
            return Arrangement(split: .beside, start: idealStart, end: idealEnd)
        }
        let split = KitRules.split(
            start: idealStart.width, end: idealEnd.width, gap: gap, width: width)
        switch split {
        case .beside:
            let startWidth = max(0, width - gap - idealEnd.width)
            return Arrangement(
                split: split,
                start: start.sizeThatFits(ProposedViewSize(width: startWidth, height: nil)),
                end: idealEnd
            )
        case .under:
            let whole = ProposedViewSize(width: width, height: nil)
            return Arrangement(split: split, start: start.sizeThatFits(whole), end: end.sizeThatFits(whole))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let arrangement = arrange(subviews, width: proposal.width)
        let hasEnd = 0 < arrangement.end.width
        let ideal = arrangement.start.width + (hasEnd ? gap + arrangement.end.width : 0)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal
        let height = arrangement.split == .beside
            ? max(arrangement.start.height, arrangement.end.height)
            : arrangement.start.height + KitSpace.xs + arrangement.end.height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let arrangement = arrange(subviews, width: bounds.width)
        guard arrangement.split == .beside else {
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(arrangement.start))
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + arrangement.start.height + KitSpace.xs),
                anchor: .topLeading,
                proposal: ProposedViewSize(arrangement.end)
            )
            return
        }
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(arrangement.start)
        )
        if 1 < subviews.count {
            subviews[1].place(
                at: CGPoint(x: bounds.maxX, y: bounds.midY),
                anchor: .trailing,
                proposal: ProposedViewSize(arrangement.end)
            )
        }
    }
}

/// Rows on one card, with a hairline between each two of its children: what is
/// to stand without one goes in a stack of its own.
struct KitGroup<Content: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            // on several views a modifier is on each of them, however many
            // show. The first one's line lies past the card's edge, where the
            // card clips it
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) {
                    KitHairline()
                        .offset(y: -KitSpace.hairline)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .clipShape(RoundedRectangle(cornerRadius: KitRadius.group))
    }
}

/// The rows of a list as one card, each drawn on its own part of it, so a
/// long list is never built whole. Put it in a KitColumn.
struct KitRows<Row: Identifiable, Content: View>: View {
    let rows: [Row]
    @ViewBuilder let content: (Row) -> Content

    var body: some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            content(row)
                .kitSegment(KitRules.place(index: index, count: rows.count))
        }
    }
}

extension View {
    /// This row's part of its card, for rows that aren't in a KitGroup: the
    /// fill, the corners that are the card's, and the hairline from the row
    /// above.
    func kitSegment(_ place: KitPlace) -> some View {
        modifier(KitSegment(place: place))
    }
}

/// What parts two rows of a card.
struct KitHairline: View {
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        Rectangle()
            .fill(themeManager.currentTheme.borderBaseColor)
            .frame(height: KitSpace.hairline)
            .padding(.leading, KitSpace.edge)
            .accessibilityHidden(true)
    }
}

private struct KitSegment: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager

    let place: KitPlace

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                if !place.startsCard {
                    KitHairline()
                }
            }
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .clipShape(UnevenRoundedRectangle(
                topLeadingRadius: place.startsCard ? KitRadius.group : 0,
                bottomLeadingRadius: place.endsCard ? KitRadius.group : 0,
                bottomTrailingRadius: place.endsCard ? KitRadius.group : 0,
                topTrailingRadius: place.startsCard ? KitRadius.group : 0
            ))
    }
}

/// A section's name, a heading to a screen reader, and at most one text
/// action on all it names.
struct KitSectionTitle: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var action: KitAction?

    var body: some View {
        HStack(spacing: KitSpace.s) {
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let action {
                KitButton(action: action, weight: .text)
            }
        }
        .padding(.horizontal, KitSpace.edge)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Quiet words under a card, in full.
struct KitNote: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    /// nil for a plain one
    var tone: KitTone?

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(tone?.textColor ?? themeManager.currentTheme.textMutedColor)
            .padding(.horizontal, KitSpace.edge)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One labeled value.
struct KitFact {
    let label: String
    let value: String
    /// what the value says by its color too, beside its words
    var tone: KitTone?
    /// after the value
    var pill: KitPill?
}

/// Labels in the secondary text and values in the primary, the values at the
/// far edge; a long value goes whole under its label.
struct KitFacts: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let facts: [KitFact]

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                KitSplitLayout(gap: KitSpace.m) {
                    Text(verbatim: fact.label)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    if let pill = fact.pill {
                        KitPillTitleLayout {
                            value(fact)
                            KitPillMark(pill: pill)
                        }
                    } else {
                        value(fact)
                    }
                }
                .font(themeManager.currentTheme.kitDetailFont)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func value(_ fact: KitFact) -> some View {
        Text(verbatim: fact.value)
            .foregroundColor(fact.tone?.textColor ?? themeManager.currentTheme.textColor)
            .textSelection(.enabled)
    }
}
