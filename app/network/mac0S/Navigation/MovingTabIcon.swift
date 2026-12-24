//
//  MovingTabIcon.swift
//  URnetwork
//

#if os(macOS)
import SwiftUI

/// Bot's or Burner's icon in the sidebar. It turns while there is work, and
/// comes to rest where it always does (DESIGN-ICON.md 2, 3 and 6).
struct MovingTabIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    /// .bot or .burner
    let tab: MainNavigationTab
    let isWorking: Bool
    let width: CGFloat

    @State private var bot = BotSpin()
    @State private var burner = BurnerSpin()
    /// also while it runs on to its resting place
    @State private var isMoving = false

    private var turns: Bool { isWorking && !reduceMotion }
    private var isTiny: Bool { MainNavigationTabIcon.isTiny(width: width, scale: displayScale) }
    /// the drawings reach past the icon's box of 32 units
    private var area: CGFloat { width * 40 / 32 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isMoving)) { context in
            let seconds = context.date.timeIntervalSinceReferenceDate
            if tab == .bot {
                spiral(isMoving ? bot.now(at: seconds) : BotSpin.Now(busy: isWorking ? 1 : 0))
            } else {
                wheel(isMoving ? burner.turn(at: seconds) : burner.rest)
            }
        }
        .frame(width: width, height: width)
        .accessibilityHidden(true)
        .task(id: turns) {
            let now = Date().timeIntervalSinceReferenceDate
            bot.set(isWorking: turns, at: now)
            burner.set(isWorking: turns, at: now)
            guard !turns else {
                isMoving = true
                return
            }
            guard isMoving else { return }
            let rest = tab == .bot ? bot.secondsToRest : burner.secondsToRest
            try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000))
            if !Task.isCancelled {
                isMoving = false
            }
        }
    }

    private func spiral(_ now: BotSpin.Now) -> some View {
        ZStack {
            Image(MainNavigationTabIcon.name(.bot, width: width, scale: displayScale))
                .resizable()
                .renderingMode(.template)
                .frame(width: width, height: width)
                .opacity(now.stillOpacity)
            Image(MainNavigationTabIcon.busyBot(width: width, scale: displayScale))
                .resizable()
                .renderingMode(.template)
                .frame(width: area, height: area)
                .opacity(now.busyOpacity)
        }
        .rotationEffect(.degrees(now.degrees))
    }

    private func wheel(_ turn: Double) -> some View {
        Canvas { context, size in
            let unit = size.width / 40
            let place = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: unit, y: unit)
            for (path, opacity) in BurnerWheel.shapes(turn: turn, isTiny: isTiny) {
                context.opacity = opacity
                context.fill(Path(path).applying(place), with: .foreground, style: FillStyle(eoFill: true))
            }
        }
        .frame(width: area, height: area)
    }
}
#endif
