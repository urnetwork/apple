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

/// The window's room over the keyboard.
struct BotRoom: Equatable {
    let size: CGSize

    /// under this the head, the deadline and the composer leave no room to
    /// read: a phone on its side, or with its keyboard open
    private static let lowHeight: CGFloat = 480

    var isLow: Bool { size.height < Self.lowHeight }
    var isWide: Bool { KitSpace.widePane <= size.width }
    /// what stands over the composer scrolls and takes no more, so what is
    /// typed and what it answers stay in view
    var mostForCards: CGFloat { size.height / 2 }
}

struct BotConversation<Head: View, Transcript: View, Foot: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @ViewBuilder let head: (BotRoom) -> Head
    @ViewBuilder let transcript: Transcript
    @ViewBuilder let foot: (BotRoom) -> Foot

    var body: some View {
        GeometryReader { window in
            let room = BotRoom(size: window.size)
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    head(room)
                }
                .padding(.horizontal, KitSpace.edge)
                .tabletReadableColumn()
                .frame(maxWidth: .infinity)
                .background(themeManager.currentTheme.backgroundColor)
                // over the transcript: a row that scrolls under it takes
                // nothing of what it has to touch
                .zIndex(1)
                transcript
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .contentShape(Rectangle())
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    foot(room)
                }
                .padding(.horizontal, KitSpace.edge)
                .padding(.top, KitSpace.s)
                .padding(.bottom, KitSpace.m)
                .tabletReadableColumn()
                .frame(maxWidth: .infinity)
                .background(themeManager.currentTheme.backgroundColor)
            }
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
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

/// As tall as what it holds, up to `most`, and scrolls from there.
struct BotCards<Content: View>: View {
    @State private var height: CGFloat = 0

    let most: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                GeometryReader { cards in
                    Color.clear
                        .onAppear { height = cards.size.height }
                        .onChange(of: cards.size.height) { height = $0 }
                }
            )
        }
        .frame(height: min(height, most))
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
