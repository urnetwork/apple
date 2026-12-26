//
//  KitWindowList.swift
//  URnetwork
//
//  A list its controller holds a window of: a session's thread, a mailbox, a
//  log (SidecarRows). It asks for the next rows a little before the person
//  reaches an end, keeps the row being read where it is as rows come and go,
//  and follows the newest row only while the person is at it.
//
//  Where the rows lie is measured in the scroll view itself and handed to a
//  reference type nobody draws, so scrolling builds nothing again.
//

import SwiftUI

/// Which end of a list its newest row is at.
enum KitNewest {
    /// a thread
    case last
    /// a mailbox
    case first
}

/// A row the person asked for: `ask` counts, so the same one can be asked for
/// again.
struct KitWindowGoal: Equatable {
    let rowId: String
    let ask: Int
}

struct KitWindowList<Row: SidecarRow, Head: View, RowContent: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let rows: SidecarRows<Row>
    let newest: KitNewest
    /// at an end whose rows couldn't be read, with Retry; the rows already
    /// here stay
    let failed: String
    /// the rows lie on cards, a card to a group; a thread draws its own
    let isOnCard: Bool
    /// the group a row belongs to, such as its day, by its name: "" for none
    let group: (Row) -> String
    let onOlder: () -> Void
    let onNewer: () -> Void
    /// the person came to the newest row or left it: the controller then drops
    /// no row that is being read (the sdk's SetAtNewest)
    let onAtNewest: (Bool) -> Void
    /// the rows on the screen, each time one of them comes or goes (the sdk's
    /// SetVisible); nil where nobody asks
    let onInView: ((KitWindowInView) -> Void)?
    /// goes to the newest row each time it changes: the person asked for it
    let goToNewest: Int
    /// goes to one of the rows here each time it changes
    let goToRow: KitWindowGoal?
    /// said under the last row, once there are no more
    let notes: [String]
    /// what the page has under the rows, nil for nothing
    let tail: AnyView?
    let head: Head
    let content: (Row) -> RowContent

    @StateObject private var place = KitWindowPlace()

    init(
        rows: SidecarRows<Row>,
        newest: KitNewest,
        failed: String,
        isOnCard: Bool = true,
        group: @escaping (Row) -> String = { _ in "" },
        onOlder: @escaping () -> Void,
        onNewer: @escaping () -> Void,
        onAtNewest: @escaping (Bool) -> Void = { _ in },
        onInView: ((KitWindowInView) -> Void)? = nil,
        goToNewest: Int = 0,
        goToRow: KitWindowGoal? = nil,
        notes: [String] = [],
        tail: AnyView? = nil,
        @ViewBuilder content: @escaping (Row) -> RowContent,
        @ViewBuilder head: () -> Head
    ) {
        self.rows = rows
        self.newest = newest
        self.failed = failed
        self.isOnCard = isOnCard
        self.group = group
        self.onOlder = onOlder
        self.onNewer = onNewer
        self.onAtNewest = onAtNewest
        self.onInView = onInView
        self.goToNewest = goToNewest
        self.goToRow = goToRow
        self.notes = notes
        self.tail = tail
        self.content = content
        self.head = head()
    }

    /// One end of the window, as it is drawn.
    private struct End {
        let hasMore: Bool
        let state: SidecarEdgeState
        let ask: () -> Void
    }

    private var firstEnd: End {
        newest == .last
            ? End(hasMore: rows.edges.hasOlder, state: rows.edges.older, ask: onOlder)
            : End(hasMore: rows.edges.hasNewer, state: rows.edges.newer, ask: onNewer)
    }

    private var lastEnd: End {
        newest == .last
            ? End(hasMore: rows.edges.hasNewer, state: rows.edges.newer, ask: onNewer)
            : End(hasMore: rows.edges.hasOlder, state: rows.edges.older, ask: onOlder)
    }

    var body: some View {
        let groups = rows.rows.map(group)
        let places = KitRules.places(groups: groups)
        let _ = place.willDraw(top: KitWindowTop(firstId: rows.rows.first?.id, state: firstEnd.state))
        GeometryReader { viewport in
            ScrollViewReader { scroll in
                ScrollView {
                    column(minHeight: viewport.size.height) {
                        endLine(firstEnd)
                        ForEach(Array(rows.rows.enumerated()), id: \.element.id) { index, row in
                            VStack(alignment: .leading, spacing: 0) {
                                if places[index].startsCard {
                                    groupTitle(groups[index], isFirst: index == 0)
                                }
                                if isOnCard {
                                    content(row)
                                        .kitSegment(places[index])
                                } else {
                                    content(row)
                                }
                            }
                            .background(measure(row.id, viewportHeight: viewport.size.height))
                            .onAppear {
                                place.appeared(row.id)
                                askNearEnds()
                            }
                            .onDisappear {
                                place.disappeared(row.id)
                                look(viewportHeight: viewport.size.height)
                            }
                        }
                        endLine(lastEnd)
                        if !lastEnd.hasMore {
                            ForEach(notes, id: \.self) { KitPageNote($0) }
                        }
                        tail
                        KitRequestEnd(isLast: !lastEnd.hasMore)
                        mark(.last)
                    }
                    .padding(.horizontal, KitSpace.edge)
                    .tabletReadableColumn()
                    .background(position)
                }
                .coordinateSpace(name: KitWindowPlace.space)
                .onPreferenceChange(KitWindowPosition.self) { position in
                    moved(to: position, viewportHeight: viewport.size.height, scroll: scroll)
                }
                .onAppear {
                    if place.isFollowing {
                        scrollToNewest(scroll)
                    }
                }
                .kitOnChange(of: token) { _ in
                    keepPlace(viewportHeight: viewport.size.height, scroll: scroll)
                    askNearEnds()
                    look(viewportHeight: viewport.size.height)
                }
                .kitOnChange(of: goToNewest) { _ in
                    place.isFollowing = true
                    onAtNewest(true)
                    scrollToNewest(scroll)
                }
                .onChange(of: goToRow) { goal in
                    guard let goal else { return }
                    if place.isFollowing {
                        place.isFollowing = false
                        onAtNewest(false)
                    }
                    place.willScroll()
                    scroll.scrollTo(goal.rowId, anchor: .top)
                }
                .onChange(of: viewport.size.height) { height in
                    // the keyboard, a fold or a rotation moved the end, and
                    // the person didn't
                    if place.isFollowing {
                        scrollToNewest(scroll)
                    }
                    look(viewportHeight: height)
                }
            }
        }
    }

    /// What is over the rows, and the rows. A thread shorter than its view
    /// stands at the end, by the field it is written in, and what is over it
    /// stays at the top.
    @ViewBuilder
    private func column<Rows: View>(minHeight: CGFloat, @ViewBuilder rows: () -> Rows) -> some View {
        switch newest {
        case .first:
            LazyVStack(alignment: .leading, spacing: 0) {
                mark(.first)
                head
                rows()
            }
        case .last:
            VStack(alignment: .leading, spacing: 0) {
                mark(.first)
                head
                Spacer(minLength: 0)
                LazyVStack(alignment: .leading, spacing: 0) {
                    rows()
                }
            }
            .frame(minHeight: minHeight)
        }
    }

    // MARK: what stands between the rows

    @ViewBuilder
    private func groupTitle(_ title: String, isFirst: Bool) -> some View {
        if !title.isEmpty {
            KitSectionTitle(text: title)
                .padding(.top, KitSpace.gap(.section))
                .padding(.bottom, KitSpace.gap(.tight))
        } else if isFirst {
            Color.clear
                .frame(height: KitSpace.gap(.block))
        }
    }

    @ViewBuilder
    private func endLine(_ end: End) -> some View {
        switch end.state {
        case .loading where end.hasMore:
            KitSkeleton(count: 2)
                .padding(.vertical, KitSpace.gap(.tight))
        case .failed:
            KitMessage(
                text: failed,
                action: KitAction(label: String(localized: "Retry"), run: end.ask),
                isInCard: true
            )
            .padding(.vertical, KitSpace.gap(.tight))
        default:
            EmptyView()
        }
    }

    // MARK: following the newest row

    /// The two ends of the content, to scroll to. The mark at the last one has
    /// the page's bottom margin.
    private enum Mark: Hashable {
        case first
        case last
    }

    private func mark(_ mark: Mark) -> some View {
        Color.clear
            .frame(height: mark == .last ? KitSpace.l : 1)
            .id(mark)
            .accessibilityHidden(true)
    }

    private func scrollToNewest(_ scroll: ScrollViewProxy) {
        place.willScroll()
        switch newest {
        case .last:
            scroll.scrollTo(Mark.last, anchor: .bottom)
        case .first:
            scroll.scrollTo(Mark.first, anchor: .top)
        }
    }

    /// What changes when the rows do: their ends, their count and the text
    /// that grows in the newest.
    private var token: KitWindowToken {
        KitWindowToken(
            first: rows.rows.first?.id,
            last: rows.rows.last?.id,
            count: rows.rows.count,
            newestVersion: (newest == .last ? rows.rows.last : rows.rows.first)?.version ?? 0,
            newestTextCount: (newest == .last ? rows.rows.last : rows.rows.first)
                .flatMap { rows.texts[$0.id]?.utf8.count } ?? 0,
            edges: rows.edges
        )
    }

    private var position: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(KitWindowPlace.space))
            Color.clear.preference(
                key: KitWindowPosition.self,
                value: KitWindowPosition.Value(top: frame.minY, bottom: frame.maxY)
            )
        }
    }

    private func moved(to position: KitWindowPosition.Value, viewportHeight: CGFloat, scroll: ScrollViewProxy) {
        let distance = newest == .last ? position.bottom - viewportHeight : -position.top
        let isAway = KitSpace.xl < distance || (newest == .last ? lastEnd : firstEnd).hasMore
        let wasFollowing = place.isFollowing
        let personMoved = !place.isScrolling && (place.top.map { 1 < abs($0 - position.top) } ?? false)
        place.top = position.top
        place.isFollowing = KitRules.follows(following: wasFollowing, isAway: isAway, personMoved: personMoved)
        if place.isFollowing != wasFollowing {
            onAtNewest(place.isFollowing)
        }
        if place.isFollowing, !personMoved, 1 < distance {
            // a row that grew moved the end
            scrollToNewest(scroll)
        }
    }

    // MARK: keeping the row being read

    private func measure(_ id: Row.ID, viewportHeight: CGFloat) -> some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(KitWindowPlace.space))
            Color.clear
                .onAppear {
                    place.frames[id] = frame
                    look(viewportHeight: viewportHeight)
                }
                .onChange(of: frame) {
                    place.frames[id] = $0
                    look(viewportHeight: viewportHeight)
                }
        }
    }

    /// Tells which rows are on the screen, once all of them lie where this
    /// change puts them.
    private func look(viewportHeight: CGFloat) {
        guard let onInView else { return }
        place.willLook {
            let inView = KitWindowInView(
                rowIds: rows.rows.map(\.id), frames: place.frames, viewportHeight: viewportHeight
            )
            if place.inView != inView {
                place.inView = inView
                onInView(inView)
            }
        }
    }

    /// After the rows changed: at the newest row it stays there, and away from
    /// it the first row in view that is still here goes back to where it was.
    private func keepPlace(viewportHeight: CGFloat, scroll: ScrollViewProxy) {
        let before = place.takeFramesBefore()
        if place.isFollowing {
            scrollToNewest(scroll)
            return
        }
        let inView = rows.rows
            .compactMap { row in before[row.id].map { (id: row.id, frame: $0) } }
            .filter { 0 < $0.frame.maxY && $0.frame.minY < viewportHeight }
        guard let seen = inView.min(by: { $0.frame.minY < $1.frame.minY }) else { return }
        let anchor = KitRules.anchor(
            top: seen.frame.minY, height: seen.frame.height, viewportHeight: viewportHeight)
        scroll.scrollTo(seen.id, anchor: UnitPoint(x: 0, y: anchor))
    }

    // MARK: asking for more

    private func askNearEnds() {
        guard let firstId = rows.rows.first?.id, let lastId = rows.rows.last?.id else { return }
        let shown = rows.rows.indices.filter { place.shown.contains(rows.rows[$0].id) }
        guard let firstShown = shown.first, let lastShown = shown.last else { return }
        // once for each answer: a page that lands with the person still near
        // it has another row at the end, and asks for the next
        if place.askedFirst != firstId {
            place.askedFirst = nil
        }
        if place.askedLast != lastId {
            place.askedLast = nil
        }
        if firstEnd.hasMore, firstEnd.state == .idle, KitRules.isNearFirst(firstShown: firstShown),
           place.askedFirst == nil {
            place.askedFirst = firstId
            firstEnd.ask()
        }
        if lastEnd.hasMore, lastEnd.state == .idle,
           KitRules.isNearLast(lastShown: lastShown, count: rows.rows.count),
           place.askedLast == nil {
            place.askedLast = lastId
            lastEnd.ask()
        }
    }
}

extension KitWindowList where Head == EmptyView {
    init(
        rows: SidecarRows<Row>,
        newest: KitNewest,
        failed: String,
        isOnCard: Bool = true,
        group: @escaping (Row) -> String = { _ in "" },
        onOlder: @escaping () -> Void,
        onNewer: @escaping () -> Void,
        onAtNewest: @escaping (Bool) -> Void = { _ in },
        @ViewBuilder content: @escaping (Row) -> RowContent
    ) {
        self.init(
            rows: rows,
            newest: newest,
            failed: failed,
            isOnCard: isOnCard,
            group: group,
            onOlder: onOlder,
            onNewer: onNewer,
            onAtNewest: onAtNewest,
            content: content,
            head: { EmptyView() }
        )
    }
}

/// Where a windowed list stands. Nothing draws it, so it publishes nothing.
@MainActor
private final class KitWindowPlace: ObservableObject {
    static let space = "KitWindowList"

    var isFollowing = true
    /// the content's top in the scroll view when it was last measured
    var top: CGFloat?
    /// the rows the lazy stack holds, about the ones in view, and where each
    /// lies
    private(set) var shown: Set<String> = []
    var frames: [String: CGRect] = [:]
    /// the end rows the next ones were asked for at
    var askedFirst: String?
    var askedLast: String?

    /// the rows that were last told to be on the screen
    var inView = KitWindowInView()

    private var drawnTop: KitWindowTop?
    private var framesBefore: [String: CGRect] = [:]

    /// The list itself scrolls: what moves until the next turn of the main
    /// loop isn't the person's doing.
    private(set) var isScrolling = false

    func willScroll() {
        guard !isScrolling else { return }
        isScrolling = true
        DispatchQueue.main.async { [weak self] in
            self?.isScrolling = false
        }
    }

    private var look: (() -> Void)?

    /// Runs the last look of this turn of the main loop in the next one: a
    /// scroll moves each row by itself.
    func willLook(_ look: @escaping () -> Void) {
        let isWaiting = self.look != nil
        self.look = look
        guard !isWaiting else { return }
        DispatchQueue.main.async { [weak self] in
            let look = self?.look
            self?.look = nil
            look?()
        }
    }

    /// What stands over the rows is about to change: where they lie now is
    /// where they go back to.
    func willDraw(top: KitWindowTop) {
        guard drawnTop != top else { return }
        drawnTop = top
        framesBefore = frames
    }

    /// Where the rows lay before the last change over them; empty for none.
    func takeFramesBefore() -> [String: CGRect] {
        defer { framesBefore = [:] }
        return framesBefore
    }

    func appeared(_ id: String) {
        shown.insert(id)
    }

    func disappeared(_ id: String) {
        shown.remove(id)
        frames[id] = nil
    }
}

/// What stands over a windowed list's rows.
private struct KitWindowTop: Equatable {
    let firstId: String?
    let state: SidecarEdgeState
}

private struct KitWindowToken: Equatable {
    let first: String?
    let last: String?
    let count: Int
    let newestVersion: Int64
    let newestTextCount: Int
    let edges: SidecarListEdges
}

/// The content's top and bottom in the scroll view.
private struct KitWindowPosition: PreferenceKey {
    struct Value: Equatable {
        var top: CGFloat = 0
        var bottom: CGFloat = 0
    }

    static var defaultValue = Value()

    static func reduce(value: inout Value, nextValue: () -> Value) {
        value = nextValue()
    }
}
