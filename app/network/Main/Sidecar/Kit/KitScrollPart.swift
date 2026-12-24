//
//  KitScrollPart.swift
//  URnetwork
//
//  A part of a page that takes no more than its share and scrolls in it, and a
//  card whose buttons stand while its words scroll.
//

import SwiftUI

/// As tall as what it holds, up to `most`, and scrolls from there. With a
/// `name` it has nothing in it to press: while something is out of sight it
/// takes the keyboard's focus then, and its arrow keys scroll it. With
/// `saysMore` its last lines fade under "More below" while it goes on below,
/// which takes no height: nothing moves as it goes. What `onSight` tells of
/// ends with what has `kitAsked`, where something in it has.
struct KitScrollPart<Content: View>: View {
    /// where it stands, for the keys alone: no scrolling draws anything again
    private final class Place {
        var top: CGFloat = 0
    }

    private struct Step: Hashable {
        let index: Int
    }

    private enum Edge: Hashable {
        case end
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @State private var height: CGFloat = 0
    @State private var moreHeight = KitSpace.target
    @State private var isAtEnd = false
    /// where what is asked ends, nil where all of it is asked
    @State private var askedHeight: CGFloat?
    @State private var askedSight = KitSight.unknown
    @State private var place = Place()
    /// two lines of what is read
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 48

    let most: CGFloat
    var name: String?
    var saysMore = false
    /// how much of it shows, each time that changes
    var onSight: ((KitSight) -> Void)?
    /// a screen reader came past its last line
    var onReached: (() -> Void)?
    @ViewBuilder let content: Content

    private var isOver: Bool { most < height }
    private var isCut: Bool { saysMore && isOver && !isAtEnd }

    private var sight: KitSight {
        guard 0 < height else { return .unknown }
        guard askedHeight == nil else { return askedSight }
        guard isOver else { return .whole }
        return isAtEnd ? .end : .cut
    }

    var body: some View {
        whole
            .onAppear { onSight?(sight) }
            .onChange(of: sight) { onSight?($0) }
    }

    @ViewBuilder
    private var whole: some View {
        if let name {
            ScrollViewReader { scroll in
                part
                    .modifier(KitKeyScroll(isOver: isOver) { move(by: $0, scroll) })
                    .overlay(alignment: .bottom) { more(scroll) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: name))
        } else if saysMore {
            ScrollViewReader { scroll in
                part
                    .overlay(alignment: .bottom) { more(scroll) }
            }
        } else {
            part
        }
    }

    @ViewBuilder
    private func more(_ scroll: ScrollViewProxy) -> some View {
        if isCut {
            KitMoreBelow(
                onPress: { withAnimation { scroll.scrollTo(Edge.end, anchor: .bottom) } },
                onReached: { onReached?() }
            )
            .background(
                GeometryReader { held in
                    Color.clear
                        .onAppear { moreHeight = held.size.height }
                        .onChange(of: held.size.height) { moreHeight = $0 }
                }
            )
        }
    }

    @ViewBuilder
    private var part: some View {
        if saysMore {
            scrolling.mask { shown }
        } else {
            scrolling
        }
    }

    /// Whole, or without the lines that "More below" lies over. They fade over
    /// its words: a line cut through its letters reads as the end.
    private var shown: some View {
        // any colour that hides nothing
        let all = themeManager.currentTheme.backgroundColor
        return VStack(spacing: 0) {
            all
            if isCut {
                VStack(spacing: 0) {
                    LinearGradient(colors: [all, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: KitSpace.m)
                    Color.clear
                }
                .frame(height: moreHeight)
            }
        }
    }

    private var scrolling: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(name: KitAskedEnd.space)
                .onPreferenceChange(KitAskedEnd.self) { askedHeight = $0 }
                .background(
                    GeometryReader { held in
                        let top = -held.frame(in: .named(Step(index: -1))).minY
                        let window = min(held.size.height, most)
                        let isAtEnd = KitSight.of(height: held.size.height, top: top, window: window) == .end
                        let askedSight = KitSight.of(
                            height: askedHeight ?? held.size.height, top: top, window: window
                        )
                        Color.clear
                            .onAppear { height = held.size.height }
                            .onChange(of: held.size.height) { height = $0 }
                            .onChange(of: top) { place.top = $0 }
                            .onChange(of: isAtEnd) { self.isAtEnd = $0 }
                            .onAppear { self.askedSight = askedSight }
                            .onChange(of: askedSight) { self.askedSight = $0 }
                    }
                )
                .background(alignment: .top) {
                    if isOver && name != nil {
                        VStack(spacing: 0) {
                            ForEach(0..<steps, id: \.self) { index in
                                Color.clear
                                    .frame(height: step)
                                    .id(Step(index: index))
                            }
                        }
                        .frame(height: height, alignment: .top)
                        .accessibilityHidden(true)
                    }
                }
                .background(alignment: .bottom) {
                    if isOver && saysMore {
                        Color.clear
                            .frame(height: 1)
                            .id(Edge.end)
                            .accessibilityHidden(true)
                    }
                }
        }
        // while all of it shows, a pull at it moves what it stands in
        .scrollDisabled(!isOver)
        .coordinateSpace(name: Step(index: -1))
        .frame(height: min(height, most))
    }

    private var steps: Int { Int((height / step).rounded(.up)) }

    private func move(by count: Int, _ scroll: ScrollViewProxy) {
        let index = Int((place.top / step).rounded()) + count
        scroll.scrollTo(Step(index: min(max(index, 0), steps - 1)), anchor: .top)
    }
}

private struct KitKeyScroll: ViewModifier {
    let isOver: Bool
    /// steps down, or up
    let move: (Int) -> Void

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .focusable(isOver)
            .onMoveCommand { direction in
                switch direction {
                case .down: move(1)
                case .up: move(-1)
                default: break
                }
            }
        #else
        if #available(iOS 17.0, *) {
            content
                .focusable(isOver)
                .onKeyPress(.downArrow) {
                    move(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    move(-1)
                    return .handled
                }
        } else {
            content
        }
        #endif
    }
}

private struct KitCardRoomKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// How high a card that waits on the person may be, where its page says so:
    /// its buttons always stand in it, and its words scroll over them.
    var kitCardRoom: CGFloat? {
        get { self[KitCardRoomKey.self] }
        set { self[KitCardRoomKey.self] = newValue }
    }
}

/// What the first card of a page takes at the least: its buttons, and two lines
/// of its words, or one and the line that says that they go on.
struct KitCardLeast: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        if value == 0 {
            value = nextValue()
        }
    }
}

/// Where what is asked ends, in words that go on with the answers to it.
private struct KitAskedEnd: PreferenceKey {
    static let space = "KitAskedEnd"
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        guard let next = nextValue() else { return }
        value = max(value ?? next, next)
    }
}

extension View {
    /// This ends what a KitPinned asks: what decides for the person waits for
    /// it, and not for the end of the answers under it.
    @ViewBuilder
    func kitAsked(_ isAsked: Bool = true) -> some View {
        if isAsked {
            background {
                GeometryReader { held in
                    Color.clear
                        .preference(key: KitAskedEnd.self, value: held.frame(in: .named(KitAskedEnd.space)).maxY)
                }
            }
        } else {
            self
        }
    }
}

/// What a person decides by, and under it what they decide with. `name` says
/// what the words are, and is nil where they have fields or rows of their own
/// to go to. Where the words are cut they say so, and an action with `needsAll`
/// waits until the end of `request` was on the screen (KitRequestSeen), or of
/// what has `kitAsked` in its words. A row among the words that decides reads
/// `kitIsEndSeen` itself.
struct KitPinned<Words: View, Acts: View>: View {
    @Environment(\.kitCardRoom) private var room
    @State private var actsHeight: CGFloat = 0
    @State private var seen = KitRequestSeen<AnyHashable>()
    @ScaledMetric(relativeTo: .body) private var twoLines: CGFloat = 48

    var name: String?
    /// what is asked, all of it: it is another request as this changes
    var request: AnyHashable = 0
    /// what its card has round it
    var around: CGFloat = 0
    @ViewBuilder let words: Words
    @ViewBuilder let acts: Acts

    var body: some View {
        if let room {
            let beside = around + (actsHeight == 0 ? 0 : KitSpace.s + actsHeight)
            // one line and the one that says that it goes on, at the least
            let least = max(twoLines, twoLines / 2 + KitSpace.target)
            VStack(alignment: .leading, spacing: 0) {
                KitScrollPart(
                    most: max(room - beside, least), name: name, saysMore: true,
                    onSight: { seen.see($0, of: request) },
                    onReached: { seen.reached(request) }
                ) {
                    VStack(alignment: .leading, spacing: KitSpace.s) { words }
                        .environment(\.kitIsEndSeen, seen.allows(request))
                }
                // another request begins at its top
                .id(request)
                VStack(alignment: .leading, spacing: KitSpace.s) { acts }
                    .environment(\.kitIsEndSeen, seen.allows(request))
                    .background(
                        GeometryReader { held in
                            Color.clear
                                .onAppear { actsHeight = held.size.height }
                                .onChange(of: held.size.height) { actsHeight = $0 }
                        }
                    )
                    .padding(.top, actsHeight == 0 ? 0 : KitSpace.s)
            }
            // a card in it is as high as it needs
            .environment(\.kitCardRoom, nil)
            .transformPreference(KitCardLeast.self) { $0 = beside + least }
            .kitCounts($seen, of: request)
        } else {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                words
                acts
            }
        }
    }
}
