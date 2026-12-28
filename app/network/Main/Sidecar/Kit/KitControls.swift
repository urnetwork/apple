//
//  KitControls.swift
//  URnetwork
//
//  What a person does: buttons, menus, a search, a choice, filters and copy.
//

import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One thing a person can do: what it says, and what it does.
struct KitAction: Identifiable {
    /// the label, in the person's language
    let label: String
    /// an SF Symbol, shown in place of the label in a page's bar, and beside it
    /// in a menu and on a text button
    var systemImage: String?
    /// it deletes, stops or signs out: drawn in the danger color
    var isDanger = false
    var isEnabled = true
    /// it approves what an agent asks, and waits until the end of that was on
    /// the screen (KitRequestSeen)
    var needsAll = false
    /// a setting in a menu, with a check while it is on: `run` changes it.
    /// Nil for an act
    var isOn: Bool?
    let run: () -> Void

    var id: String { label }
}

/// How much a button asks for.
enum KitWeight {
    /// the one action that moves the page forward: filled. At most one on a
    /// page, a sheet or a dialog
    case primary
    /// another action of the same place: outlined
    case secondary
    /// the least: blue words
    case text
}

/// The one button, in three weights. Primary and secondary are the shipped
/// app's (UrButton), as wide as the label or, with `isFullWidth`, as the
/// column. `isBusy` keeps the button's size and place while its change is on
/// its way, and takes no second tap.
struct KitButton: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.kitIsEndSeen) private var isEndSeen

    let action: KitAction
    var weight: KitWeight = .secondary
    var isFullWidth = false
    var isBusy = false

    private var isWaiting: Bool { action.needsAll && !isEndSeen }
    private var isEnabled: Bool { action.isEnabled && !isWaiting }

    var body: some View {
        button
            // why it is dimmed
            .accessibilityHint(Text(verbatim: isWaiting ? sidecarText("approval_more_below") : ""))
    }

    @ViewBuilder
    private var button: some View {
        switch weight {
        case .primary:
            UrButton(
                text: "",
                action: action.run,
                style: action.isDanger ? .danger : .primary,
                enabled: isEnabled,
                isFullWidth: isFullWidth,
                isProcessing: isBusy,
                words: action.label,
                height: KitSpace.button,
                look: look(words: action.isDanger ? ThemePalette.onAccentTextColor : ThemePalette.onBlueFillTextColor, washes: action.isDanger)
            )
        case .secondary:
            UrButton(
                text: "",
                action: action.run,
                style: action.isDanger ? .outlineDanger : .outlineSecondary,
                enabled: isEnabled,
                isFullWidth: isFullWidth,
                isProcessing: isBusy,
                words: action.label,
                height: KitSpace.button,
                look: look(
                    words: action.isDanger ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.textColor,
                    edge: themeManager.currentTheme.borderEmphasisColor,
                    surface: true
                )
            )
        case .text:
            Button(role: action.isDanger ? .destructive : nil, action: action.run) {
                HStack(spacing: KitSpace.s) {
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                    } else if let systemImage = action.systemImage {
                        Image(systemName: systemImage)
                            .font(themeManager.currentTheme.kitBodyFont)
                            .foregroundColor(textColor)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: action.label)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(textColor)
                }
                .padding(.horizontal, KitSpace.s)
                .frame(minWidth: KitSpace.target, minHeight: KitSpace.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(KitMinimalStyle())
            .disabled(!isEnabled || isBusy)
        }
    }

    private func look(words: Color, edge: Color = .clear, washes: Bool = false, surface: Bool = false) -> UrButtonLook {
        UrButtonLook(
            font: themeManager.currentTheme.kitBodyFont.weight(KitType.strong),
            words: words,
            edge: edge,
            radius: KitRadius.group,
            sides: KitSpace.l,
            washes: washes,
            surface: surface
        )
    }

    private var textColor: Color {
        if !isEnabled || isBusy {
            return themeManager.currentTheme.textMutedColor
        }
        return action.isDanger ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.accentTextColor
    }
}

/// The minimal button: no fill and no edge until it is under the pointer or
/// pressed.
private struct KitMinimalStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KitMinimalPress(isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct KitMinimalPress<Label: View>: View {
    @State private var isHovered = false

    let isPressed: Bool
    @ViewBuilder let label: Label

    var body: some View {
        label
            .background(
                isPressed ? ThemePalette.pressedSurfaceColor : isHovered ? KitColor.selected : .clear,
                in: RoundedRectangle(cornerRadius: KitRadius.group)
            )
            .onHover { isHovered = $0 }
    }
}

/// The two buttons of a sheet or a dialog: side by side in equal halves, the
/// secondary first, or the primary over it where a label doesn't fit its half.
struct KitButtonPair: View {
    let secondary: KitAction
    let primary: KitAction
    var isBusy = false
    /// the secondary's change is the one on its way
    var isSecondaryBusy = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            KitEqualColumns(gap: KitSpace.s) {
                KitButton(action: secondary, weight: .secondary, isFullWidth: true, isBusy: isSecondaryBusy)
                KitButton(action: primary, weight: .primary, isFullWidth: true, isBusy: isBusy)
            }
            VStack(spacing: KitSpace.s) {
                KitButton(action: primary, weight: .primary, isFullWidth: true, isBusy: isBusy)
                KitButton(action: secondary, weight: .secondary, isFullWidth: true, isBusy: isSecondaryBusy)
            }
        }
    }
}

/// Equal columns, as wide together as they are given. Its ideal width is the
/// widest child's times the count, so ViewThatFits drops it as soon as one
/// child would be cut.
struct KitEqualColumns: Layout {
    var gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let gaps = gap * CGFloat(max(0, subviews.count - 1))
        let width = max(proposal.width ?? 0, ideal * CGFloat(subviews.count) + gaps)
        let column = (width - gaps) / CGFloat(max(1, subviews.count))
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let column = (bounds.width - gap * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + (column + gap) * CGFloat(index), y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: column, height: bounds.height)
            )
        }
    }
}

/// A question's no and yes on a card, as two outlined buttons of one weight:
/// neither is pushed on the person. The `refuse` stands first, and on top
/// where the two don't fit on one line and each takes the card's width.
struct KitDecision: View {
    let refuse: KitAction
    let accept: KitAction

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: KitSpace.s) {
                KitButton(action: refuse)
                KitButton(action: accept)
            }
            VStack(spacing: KitSpace.s) {
                KitButton(action: refuse, isFullWidth: true)
                KitButton(action: accept, isFullWidth: true)
            }
        }
    }
}

/// A card's or a page part's actions: the first two in view, the first as a
/// `lead` button and the second as words, and the rest in a menu
/// (KitRules.actionsShown). They stand at the start, under each other rather
/// than leave the card's edge, and the menu at the end of the row, as a page's
/// does. `menuLabel` names the menu to a screen reader.
struct KitActions: View {
    let actions: [KitAction]
    let menuLabel: String
    var lead: KitWeight = .secondary

    var body: some View {
        let shown = KitRules.actionsShown(actions.count)
        if shown < actions.count {
            HStack(spacing: KitSpace.s) {
                buttons(shown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                KitMenuButton(actions: Array(actions.dropFirst(shown)), label: menuLabel)
            }
        } else {
            buttons(shown)
        }
    }

    private func buttons(_ shown: Int) -> some View {
        KitFlow(gap: KitSpace.s) {
            ForEach(Array(actions.prefix(shown).enumerated()), id: \.element.id) { index, action in
                KitButton(action: action, weight: index == 0 ? lead : .text)
            }
        }
    }
}

/// The menu of what has no place in view: three dots, and the actions under
/// them.
struct KitMenuButton: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.kitIsEndSeen) private var isEndSeen

    let actions: [KitAction]
    let label: String

    var body: some View {
        Menu {
            ForEach(actions) { action in
                item(action)
                    .disabled(!action.isEnabled || (action.needsAll && !isEndSeen))
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .frame(width: KitSpace.target, height: KitSpace.target)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(verbatim: label))
    }

    @ViewBuilder
    private func item(_ action: KitAction) -> some View {
        if let isOn = action.isOn {
            Toggle(isOn: Binding(get: { isOn }, set: { _ in action.run() })) {
                Text(verbatim: action.label)
            }
        } else {
            Button(role: action.isDanger ? .destructive : nil, action: action.run) {
                if let systemImage = action.systemImage {
                    Label {
                        Text(verbatim: action.label)
                    } icon: {
                        Image(systemName: systemImage)
                    }
                } else {
                    Text(verbatim: action.label)
                }
            }
        }
    }
}

/// Children one after another, on as many lines as they need.
struct KitFlow: Layout {
    var gap: CGFloat

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(width: CGFloat, sizes: [CGSize]) -> [Line] {
        var lines: [Line] = []
        for (index, size) in sizes.enumerated() {
            if let last = lines.last, last.width + gap + size.width <= width {
                lines[lines.count - 1].width += gap + size.width
                lines[lines.count - 1].height = max(last.height, size.height)
                lines[lines.count - 1].indices.append(index)
            } else {
                lines.append(Line(indices: [index], width: size.width, height: size.height))
            }
        }
        return lines
    }

    private func sizes(_ subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { subview in
            let ideal = subview.sizeThatFits(.unspecified)
            // one that is wider than a line wraps in it
            return ideal.width <= width ? ideal : subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let lines = lines(width: width, sizes: sizes(subviews, width: width))
        return CGSize(
            width: lines.map(\.width).max() ?? 0,
            height: lines.map(\.height).reduce(0, +) + gap * CGFloat(max(0, lines.count - 1))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(subviews, width: bounds.width)
        var y = bounds.minY
        for line in lines(width: bounds.width, sizes: sizes) {
            var x = bounds.minX
            for index in line.indices {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - sizes[index].height) / 2),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(sizes[index])
                )
                x += sizes[index].width + gap
            }
            y += line.height + gap
        }
    }
}

/// The search over a list, in the list's own column, named by what it
/// searches ("Search sessions"). The text goes to the controller, which
/// debounces and filters.
struct KitSearch: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @Binding var text: String
    let label: String

    var body: some View {
        HStack(spacing: KitSpace.s) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            TextField(
                "",
                text: $text,
                prompt: Text(verbatim: label).foregroundColor(themeManager.currentTheme.textFaintColor)
            )
            .textFieldStyle(.plain)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(ThemePalette.textColor)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            #endif
            .accessibilityLabel(Text(verbatim: label))
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .frame(width: KitSpace.target, height: KitSpace.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, KitSpace.m)
        .padding(.trailing, text.isEmpty ? KitSpace.m : 0)
        .frame(minHeight: KitSpace.target)
        .background(themeManager.currentTheme.tintedBackgroundBase, in: Capsule())
        .overlay(Capsule().strokeBorder(themeManager.currentTheme.borderEmphasisColor, lineWidth: KitSpace.hairline))
    }
}

/// One of a choice: its `id`, its words and, in a list, a line on what it
/// means.
struct KitOption<ID: Hashable>: Identifiable {
    let id: ID
    let label: String
    var detail: String?
    var isEnabled = true
}

/// A choice of one, changed at once: the system's segmented control where
/// each label fits on one line and none needs a `detail`, else a card of rows
/// with a check. Two to four options; more, or a choice from the person's own
/// things, is a list on its own page or sheet.
struct KitChoice<ID: Hashable>: View {
    /// names the choice to a screen reader
    let label: String
    let options: [KitOption<ID>]
    let selected: ID
    let onSelect: (ID) -> Void

    /// Always rows, which answer each press, one on the chosen row too: the
    /// segmented control says nothing of that.
    var isRows: Bool {
        options.contains { $0.detail != nil || !$0.isEnabled }
    }

    var body: some View {
        if isRows {
            rows
        } else {
            ViewThatFits(in: .horizontal) {
                segments
                rows
            }
        }
    }

    // the control cuts a long label rather than ask for more room, so the
    // labels ask for it, unseen, under the control (KitRules.choiceFits)
    private var segments: some View {
        KitEqualColumns(gap: 0) {
            ForEach(options) { option in
                Text(verbatim: option.label)
                    .font(.subheadline)
                    .fixedSize()
                    .padding(.horizontal, KitSpace.m)
                    .padding(.vertical, KitSpace.s)
            }
        }
        .hidden()
        .overlay {
            Picker(selection: Binding(get: { selected }, set: { next in
                if next != selected {
                    onSelect(next)
                }
            })) {
                ForEach(options) { option in
                    Text(verbatim: option.label)
                        .tag(option.id)
                }
            } label: {
                Text(verbatim: label)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private var rows: some View {
        KitGroup {
            ForEach(options) { option in
                KitRow(
                    title: option.label,
                    supporting: option.detail,
                    end: .choice(isChosen: option.id == selected),
                    isEnabled: option.isEnabled,
                    isWhole: true,
                    action: { onSelect(option.id) }
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: label))
    }
}

/// Filters over a list, any number of them on: chips that wrap.
struct KitFilters<ID: Hashable>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let options: [KitOption<ID>]
    let selected: Set<ID>
    let onToggle: (ID) -> Void

    var body: some View {
        KitFlow(gap: KitSpace.s) {
            ForEach(options) { option in
                let isOn = selected.contains(option.id)
                Button {
                    onToggle(option.id)
                } label: {
                    HStack(spacing: KitSpace.xs) {
                        if isOn {
                            Image(systemName: "checkmark")
                                .imageScale(.small)
                        }
                        Text(verbatim: option.label)
                    }
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(isOn ? KitTone.info.textColor : themeManager.currentTheme.textMutedColor)
                    .padding(.horizontal, KitSpace.m)
                    .padding(.vertical, KitSpace.s)
                    .background(isOn ? KitTone.info.tint : .clear, in: RoundedRectangle(cornerRadius: KitRadius.small))
                    .overlay(
                        RoundedRectangle(cornerRadius: KitRadius.small)
                            .strokeBorder(
                                isOn ? .clear : themeManager.currentTheme.borderEmphasisColor,
                                lineWidth: KitSpace.hairline
                            )
                    )
                    .frame(minHeight: KitSpace.target)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!option.isEnabled)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// The one copy. A secret stays on this device, leaves the pasteboard by
/// itself and is hidden from clipboard managers (SensitivePasteboard).
@MainActor
enum KitCopy {
    #if os(iOS)
    typealias Pasteboard = UIPasteboard
    #elseif os(macOS)
    typealias Pasteboard = NSPasteboard
    #endif

    /// Whether the pasteboard took it: say "copied" only then. iOS gives no
    /// answer, which counts as yes.
    @discardableResult
    static func copy(_ text: String, isSecret: Bool = false, to pasteboard: Pasteboard = .general) -> Bool {
        if isSecret {
            return SensitivePasteboard.copy(text, to: pasteboard)
        }
        #if os(iOS)
        pasteboard.string = text
        return true
        #elseif os(macOS)
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
        #endif
    }
}
