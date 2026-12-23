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
/// takes the keyboard's focus then, and its arrow keys scroll it.
struct KitScrollPart<Content: View>: View {
    /// where it stands, for the keys alone: no scrolling draws anything again
    private final class Place {
        var top: CGFloat = 0
    }

    private struct Step: Hashable {
        let index: Int
    }

    @State private var height: CGFloat = 0
    @State private var place = Place()
    /// two lines of what is read
    @ScaledMetric(relativeTo: .body) private var step: CGFloat = 48

    let most: CGFloat
    var name: String?
    @ViewBuilder let content: Content

    private var isOver: Bool { most < height }

    var body: some View {
        if let name {
            ScrollViewReader { scroll in
                part
                    .modifier(KitKeyScroll(isOver: isOver) { move(by: $0, scroll) })
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: name))
        } else {
            part
        }
    }

    private var part: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { held in
                        let top = -held.frame(in: .named(Step(index: -1))).minY
                        Color.clear
                            .onAppear { height = held.size.height }
                            .onChange(of: held.size.height) { height = $0 }
                            .onChange(of: top) { place.top = $0 }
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
/// of its words.
struct KitCardLeast: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        if value == 0 {
            value = nextValue()
        }
    }
}

/// What a person decides by, and under it what they decide with. `name` says
/// what the words are, and is nil where they have fields or rows of their own
/// to go to.
struct KitPinned<Words: View, Acts: View>: View {
    @Environment(\.kitCardRoom) private var room
    @State private var actsHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var twoLines: CGFloat = 48

    var name: String?
    /// what its card has round it
    var around: CGFloat = 0
    @ViewBuilder let words: Words
    @ViewBuilder let acts: Acts

    var body: some View {
        if let room {
            let beside = around + (actsHeight == 0 ? 0 : KitSpace.s + actsHeight)
            VStack(alignment: .leading, spacing: 0) {
                KitScrollPart(most: max(room - beside, twoLines), name: name) {
                    VStack(alignment: .leading, spacing: KitSpace.s) { words }
                }
                VStack(alignment: .leading, spacing: KitSpace.s) { acts }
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
            .transformPreference(KitCardLeast.self) { $0 = beside + twoLines }
        } else {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                words
                acts
            }
        }
    }
}
