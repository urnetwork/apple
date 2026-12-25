//
//  KitFolds.swift
//  URnetwork
//
//  A grouped list in the form its size asks for (DESIGN-UI "Size-adaptive
//  display"): every row of a short one; named groups with their counts, which
//  a narrow pane folds; and over a large one the strip of its states. Which
//  groups there are, their order, which wait on the person and how many rows
//  there are in all is the controller's. The order never changes with the
//  form.
//

import SwiftUI

/// One group of a list.
struct KitFoldGroup<Row: Identifiable>: Identifiable {
    /// stays with it while its rows change
    let id: String
    /// four words or fewer; its count is drawn after it
    let title: String
    let rows: [Row]
    /// something in it waits on the person or failed
    var isUrgent = false
}

/// Put it in a KitColumn, as KitRows.
struct KitFolds<Row: Identifiable, Content: View>: View {
    @Environment(\.kitIsWidePane) private var isWidePane
    /// what the person opened or closed, until they leave the page
    @State private var chosen: [String: Bool] = [:]

    private let groups: [KitFoldGroup<Row>]
    private let totalCount: Int
    private let selectedId: Row.ID?
    private let isPlainWhenSmall: Bool
    private let content: (Row) -> Content

    /// `totalCount` is of the whole list, across pages and before a search.
    /// The group of `selectedId`, the row whose detail is open, stays open.
    /// `isPlainWhenSmall` drops the names of a short list's groups, where they
    /// only say when.
    init(
        groups: [KitFoldGroup<Row>],
        totalCount: Int,
        selectedId: Row.ID? = nil,
        isPlainWhenSmall: Bool = false,
        @ViewBuilder content: @escaping (Row) -> Content
    ) {
        self.groups = groups.filter { !$0.rows.isEmpty }
        self.totalCount = totalCount
        self.selectedId = selectedId
        self.isPlainWhenSmall = isPlainWhenSmall
        self.content = content
    }

    var body: some View {
        let tier = KitRules.tier(count: totalCount)
        if isPlainWhenSmall, tier == .small {
            KitRows(rows: groups.flatMap(\.rows), content: content)
        } else {
            let folds = KitRules.groupsFold(tier: tier, isWide: isWidePane)
            let open = KitRules.openGroups(
                groups.map { group in
                    KitGroupInfo(
                        key: group.id,
                        count: group.rows.count,
                        isUrgent: group.isUrgent,
                        isSelected: selectedId != nil && group.rows.contains { $0.id == selectedId }
                    )
                },
                tier: tier,
                isWide: isWidePane,
                chosen: chosen
            )
            ForEach(groups) { group in
                let isOpen = open.contains(group.id)
                KitFoldHead(
                    title: group.title,
                    count: group.rows.count,
                    isOpen: isOpen,
                    onToggle: folds ? { chosen[group.id] = !isOpen } : nil
                )
                .padding(.top, KitSpace.gap(folds ? .tight : .section))
                .padding(.bottom, folds ? 0 : KitSpace.gap(.tight))
                if isOpen {
                    KitRows(rows: group.rows, content: content)
                }
            }
        }
    }
}

/// One group under a list that is folded away until the person opens it, at
/// every size: what was deleted, say. Put it in a KitColumn, as KitRows.
struct KitFold<Content: View>: View {
    private let title: String
    private let count: Int?
    @Binding private var isOpen: Bool
    private let content: Content

    /// No `count` where the title says it.
    init(title: String, count: Int? = nil, isOpen: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        _isOpen = isOpen
        self.content = content()
    }

    var body: some View {
        KitFoldHead(title: title, count: count, isOpen: isOpen, onToggle: { isOpen.toggle() })
            .padding(.top, KitSpace.gap(.tight))
        if isOpen {
            content
        }
    }
}

/// A group's name and count, and in a narrow pane what opens and closes it.
private struct KitFoldHead: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let title: String
    /// nil where the title says it
    let count: Int?
    let isOpen: Bool
    /// nil where the group is always open
    let onToggle: (() -> Void)?

    var body: some View {
        if let onToggle {
            Button(action: onToggle) {
                HStack(spacing: KitSpace.s) {
                    words
                    Image(systemName: "chevron.down")
                        .font(themeManager.currentTheme.kitCaptionFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                        .flipsForRightToLeftLayoutDirection(true)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, KitSpace.edge)
                .frame(minHeight: KitSpace.row)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(Text(verbatim: sidecarText(isOpen ? "expanded" : "collapsed")))
        } else {
            words
                .padding(.horizontal, KitSpace.edge)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var words: some View {
        HStack(spacing: KitSpace.s) {
            Text(verbatim: title)
            Spacer(minLength: 0)
            if let count {
                Text(verbatim: count.formatted())
                    .monospacedDigit()
            }
        }
        .font(themeManager.currentTheme.kitDetailFont)
        .foregroundColor(themeManager.currentTheme.textMutedColor)
    }
}

/// One state of a large list, with how many are in it.
struct KitCount<ID: Hashable>: Identifiable {
    let id: ID
    let label: String
    let count: Int
    var tone = KitTone.neutral
}

/// The states of a large list: a strip of the whole, and each with its count,
/// which filters the list by it.
struct KitCounts<ID: Hashable>: View {
    @Environment(\.layoutDirection) private var layoutDirection

    let counts: [KitCount<ID>]
    let selected: Set<ID>
    let onToggle: (ID) -> Void

    var body: some View {
        let held = counts.filter { 0 < $0.count }
        let shares = KitRules.stripShares(held.map(\.count))
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Canvas { context, size in
                // a canvas draws left to right whatever the language reads
                if layoutDirection == .rightToLeft {
                    context.translateBy(x: size.width, y: 0)
                    context.scaleBy(x: -1, y: 1)
                }
                var x: CGFloat = 0
                for (index, part) in held.enumerated() {
                    let width = size.width * shares[index]
                    context.fill(
                        Path(CGRect(x: x, y: 0, width: width, height: size.height)),
                        with: .color(part.tone.markColor)
                    )
                    x += width
                }
            }
            .frame(height: KitSpace.track)
            .clipShape(Capsule())
            // the filters under it say the same in words
            .accessibilityHidden(true)
            KitFilters(
                options: held.map { KitOption(id: $0.id, label: $0.label + " " + $0.count.formatted()) },
                selected: selected,
                onToggle: onToggle
            )
        }
    }
}

private struct KitWidePaneKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The page's pane is wide enough to open every group of a list. KitColumn
    /// measures it.
    var kitIsWidePane: Bool {
        get { self[KitWidePaneKey.self] }
        set { self[KitWidePaneKey.self] = newValue }
    }
}
