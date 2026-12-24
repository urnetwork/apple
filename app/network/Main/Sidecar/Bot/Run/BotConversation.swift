//
//  BotConversation.swift
//  URnetwork
//
//  The shape of T1, which a session joined from another device takes too
//  (DESIGN-UI T9): what names it, its transcript, and under that what is
//  typed.
//

import SwiftUI
import URnetworkSdk

extension BotRoom {
    var isWide: Bool { Double(KitSpace.widePane) <= width }
}

/// `head` over the transcript, and under it `cards`, what waits on the person,
/// and `foot`, where they write. The head and the foot take what they need. Two
/// lines of the transcript stay in view whatever waits, unless the buttons of a
/// card had no room then.
struct BotConversation<Head: View, Transcript: View, Cards: View, Foot: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ScaledMetric(relativeTo: .body) private var textScale: Double = 1
    @State private var headHeight: CGFloat = 0
    @State private var footHeight: CGFloat = 0
    @State private var leastCard: CGFloat = 0

    @ViewBuilder let head: (BotRoom) -> Head
    @ViewBuilder let transcript: Transcript
    @ViewBuilder let cards: (BotRoom) -> Cards
    @ViewBuilder let foot: (BotRoom) -> Foot

    private static var lineHeight: Double { 24 }

    var body: some View {
        GeometryReader { window in
            let whole = BotRoom(width: window.size.width, height: window.size.height, textScale: textScale)
            let room = whole.sharing(
                head: headHeight,
                foot: footHeight + KitSpace.s,
                lines: 2 * Self.lineHeight * whole.textScale,
                // and the edge of what stands under the card
                least: leastCard + KitSpace.l
            )
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    head(room)
                }
                .padding(.horizontal, KitSpace.edge)
                .tabletReadableColumn()
                .frame(maxWidth: .infinity)
                .background(themeManager.currentTheme.backgroundColor)
                .modifier(BotHeight { headHeight = $0 })
                // over the transcript: a row that scrolls under it takes
                // nothing of what it has to touch
                .zIndex(1)
                transcript
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .contentShape(Rectangle())
                VStack(alignment: .leading, spacing: 0) {
                    cards(room)
                    VStack(alignment: .leading, spacing: KitSpace.s) {
                        foot(room)
                    }
                    .padding(.top, KitSpace.s)
                    .padding(.bottom, KitSpace.m)
                    .modifier(BotHeight { footHeight = $0 })
                }
                .padding(.horizontal, KitSpace.edge)
                .tabletReadableColumn()
                .frame(maxWidth: .infinity)
                .background(themeManager.currentTheme.backgroundColor)
                .onPreferenceChange(KitCardLeast.self) { leastCard = $0 }
            }
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }
}

extension BotConversation where Cards == EmptyView {
    init(
        @ViewBuilder head: @escaping (BotRoom) -> Head,
        @ViewBuilder transcript: () -> Transcript,
        @ViewBuilder foot: @escaping (BotRoom) -> Foot
    ) {
        self.init(head: head, transcript: transcript, cards: { _ in EmptyView() }, foot: foot)
    }
}

/// Says how high a part is that takes what it needs.
struct BotHeight: ViewModifier {
    let say: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { part in
                Color.clear
                    .onAppear { say(part.size.height) }
                    .onChange(of: part.size.height) { say($0) }
            }
        )
    }
}

/// A transcript's rows, and over them the way back to the newest while the
/// person reads above it.
struct BotTranscript<Head: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var isAtNewest = true
    @State private var newestAsks = 0
    @State private var goal: KitWindowGoal?

    let rows: SidecarRows<BotThreadRow>
    let disclosures: [String: String]
    let links: BotThreadLinks
    let hasNewest: Bool
    let onOlder: () -> Void
    let onNewer: () -> Void
    let onNewest: () -> Void
    let onAtNewest: (Bool) -> Void
    @ViewBuilder let head: Head

    var body: some View {
        KitWindowList(
            rows: rows,
            newest: .last,
            failed: sidecarText("something_went_wrong"),
            isOnCard: false,
            onOlder: onOlder,
            onNewer: onNewer,
            onAtNewest: {
                isAtNewest = $0
                onAtNewest($0)
            },
            goToNewest: newestAsks,
            goToRow: goal
        ) { row in
            BotThreadRowView(
                row: row,
                text: rows.texts[row.id] ?? "",
                disclosure: row.disclosureId.flatMap { disclosures[$0] },
                callRowId: row.waitedCallId.flatMap(rowId(ofCall:)),
                links: links,
                onRow: { goal = KitWindowGoal(rowId: $0, ask: (goal?.ask ?? 0) + 1) }
            )
            .equatable()
        } head: {
            head
        }
        .overlay(alignment: .bottom) {
            if hasNewest && !isAtNewest {
                newestButton
            }
        }
    }

    /// The card of a call, where it is still among the rows here.
    private func rowId(ofCall callId: String) -> String? {
        rows.rows.last { row in
            guard case .tool(let tool) = row.part else { return false }
            return tool.callId == callId
        }?.id
    }

    private var newestButton: some View {
        // where the window leaves less than its height it would stand over
        // the head
        ViewThatFits(in: .vertical) {
            Button {
                newestAsks += 1
                onNewest()
            } label: {
                Image(systemName: "arrow.down")
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .frame(width: KitSpace.target, height: KitSpace.target)
                    .background(themeManager.currentTheme.backgroundColor, in: Circle())
                    .overlay(
                        Circle().strokeBorder(themeManager.currentTheme.borderBaseColor, lineWidth: KitSpace.hairline)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: sidecarText("bot_run_newest")))
            .help(Text(verbatim: sidecarText("bot_run_newest")))
            .padding(.vertical, KitSpace.xs)
            Color.clear
                .frame(width: 0, height: 0)
        }
    }
}

private extension BotThreadRow {
    /// what a search among the rows was accepted with
    var disclosureId: String? {
        guard case .tool(let tool) = part else { return nil }
        return tool.search?.disclosureId
    }

    /// the call that a line about a long wait is of
    var waitedCallId: String? {
        guard case .line(let line) = part, line.whatId == SdkSidecarThreadLineWaited, !line.detail.isEmpty
        else { return nil }
        return line.detail
    }
}

/// Cards one under another, up to `most`, which scroll from there.
struct BotCards<Content: View>: View {
    let most: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        KitScrollPart(most: most) {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                content
            }
        }
    }
}

/// No wider than a width, and as wide as its words need under that.
struct BotAtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let most = min(width, proposal.width ?? width)
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= most ? ideal : view.sizeThatFits(ProposedViewSize(width: most, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}
