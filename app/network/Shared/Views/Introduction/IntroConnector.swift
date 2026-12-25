//
//  IntroConnector.swift
//  URnetwork
//
//  The connector mark of the onboarding flow: large in page 1's route line,
//  small next to the step bubbles on every later page, so the pages after
//  the first give the icon's vertical room back to their content. The two
//  slots report their frames here. At rest the slot that holds the mark
//  draws it, so it moves with its page; the host draws it only while it
//  flies between the slots (IntroConnectorFlight.swift).
//

import SwiftUI

@MainActor
final class IntroConnectorState: ObservableObject {

    /// the coordinate space the slots and the overlay share
    static let coordinateSpace = "introduction"

    /// page 1's route slot
    @Published var heroFrame: CGRect? = nil
    /// the top bar's slot on later pages
    @Published var headerFrame: CGRect? = nil
    /// true once the flow has left page 1
    @Published var inHeader = false
    /// what draws the mark: the route slot, the header slot, or the host while it flies between them
    @Published var flight = IntroConnectorFlight()
}

private struct IntroConnectorKey: EnvironmentKey {
    static let defaultValue: IntroConnectorState? = nil
}

extension EnvironmentValues {
    var introConnector: IntroConnectorState? {
        get { self[IntroConnectorKey.self] }
        set { self[IntroConnectorKey.self] = newValue }
    }
}

private struct IntroConnectorSlotModifier: ViewModifier {

    let hero: Bool

    @Environment(\.introConnector) private var state

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { proxy in
                // window space on purpose: the step pages are pushed by a
                // NavigationStack, where the host's named coordinate space is not
                // reachable, so a named lookup silently fell back to the window
                // space while the overlay positioned in its own inset space —
                // the mark landed one safe-area inset too low. Both sides now
                // speak window coordinates.
                let frame = proxy.frame(in: .global)
                Color.clear
                    .onAppear { report(frame) }
                    .onChange(of: frame) { next in report(next) }
            }
        )
    }

    private func report(_ frame: CGRect) {
        guard let state, frame.width > 0 else { return }
        // onAppear re-reports the same frame after a rebuild; publish only a change
        if hero {
            if state.heroFrame != frame { state.heroFrame = frame }
        } else {
            if state.headerFrame != frame { state.headerFrame = frame }
        }
    }
}

extension View {
    /// Page 1's route slot: reports its frame to the host.
    func introConnectorHero() -> some View {
        modifier(IntroConnectorSlotModifier(hero: true))
    }

    /// The top bar's slot next to the step bubbles: reports its frame to the host.
    func introConnectorHeaderSlot() -> some View {
        modifier(IntroConnectorSlotModifier(hero: false))
    }
}

/// The connector mark on a black ground, which also masks the route line behind it.
struct IntroConnectorMark: View {
    var body: some View {
        Image("Icon")
            .resizable()
            .scaledToFit()
            .background(Color.urBlack)
            .accessibilityHidden(true)
    }
}

/// A slot's own mark, drawn while the slot holds it.
struct IntroConnectorSlotMark: View {

    @ObservedObject var state: IntroConnectorState
    let holder: IntroConnectorHolder

    var body: some View {
        if state.flight.holder == holder {
            IntroConnectorMark()
        }
    }
}

/**
 * The top bar's slot beside the step bubbles. It draws the mark itself
 * whenever the mark is not flying, so the mark is part of the bar: it moves
 * with the bar as the page slides in or out and as the page scrolls.
 */
struct IntroConnectorHeaderSlot: View {

    @Environment(\.introConnector) private var state

    var body: some View {
        ZStack {
            if let state {
                IntroConnectorSlotMark(state: state, holder: .header)
            } else {
                // outside the onboarding host nothing flies
                IntroConnectorMark()
            }
        }
        .frame(width: introductionHeaderConnectorSize, height: introductionHeaderConnectorSize)
        .introConnectorHeaderSlot()
    }
}

/// The host's mark at the flight's animated progress, between the two slots' latest frames.
private struct IntroConnectorFlightEffect: ViewModifier, Animatable {

    var progress: Double
    let route: CGRect
    let header: CGRect
    let origin: CGPoint

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let frame = introConnectorFlightFrame(route: route, header: header, progress: progress)
        return content
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX - origin.x, y: frame.minY - origin.y)
    }
}

/**
 * The flying mark, drawn over the intro pages by the host only while it
 * flies: from page 1's route up into the header on leaving page 1, and back
 * down on returning to it. At rest the slots draw the mark.
 */
struct FloatingIntroConnector: View {

    private static let flightSeconds: TimeInterval = 0.52

    @ObservedObject var state: IntroConnectorState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // the progress the mark is drawn at between the slots, which a flight
    // animates: 0 on the route slot, 1 on the header slot
    @State private var progress: Double = 0

    // the overlay's own window-space origin, subtracted from the window-space
    // slot frames so the mark lands on the slot whatever inset the host has
    @State private var origin: CGPoint = .zero

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                // always in the hierarchy, hidden at rest: a mark inserted in
                // the same update that animates it is drawn at the end of its
                // flight at once, with no flight
                IntroConnectorMark()
                    .modifier(IntroConnectorFlightEffect(
                        progress: progress,
                        route: state.heroFrame ?? .zero,
                        header: state.headerFrame ?? .zero,
                        origin: origin
                    ))
                    .opacity(state.flight.holder == .host ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear { origin = proxy.frame(in: .global).origin }
            .onChange(of: proxy.frame(in: .global).origin) { next in
                if origin != next { origin = next }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { show() }
        .onChange(of: state.inHeader) { _ in show() }
        .onChange(of: state.heroFrame != nil) { _ in show() }
        .onChange(of: state.headerFrame != nil) { _ in show() }
    }

    // A slot that moves at rest changes nothing here: its own mark moves with it.
    private func show() {
        var next = state.flight
        let started = next.show(
            inHeader: state.inHeader,
            routeKnown: state.heroFrame != nil,
            headerKnown: state.headerFrame != nil,
            animate: !reduceMotion
        )
        guard next != state.flight else { return }
        // who draws the mark changes at once; only the progress animates
        state.flight = next
        guard let started else {
            progress = next.progress
            return
        }
        withAnimation(.easeInOut(duration: Self.flightSeconds)) {
            progress = next.progress
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flightSeconds + 0.04) {
            // landed: the slot draws the mark again
            state.flight.land(started)
        }
    }
}
