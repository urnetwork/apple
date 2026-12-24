//
//  BotRoom.swift
//  URnetwork
//
//  How T1 shares its window (DESIGN-UI T1). Pure, so that it is tested away
//  from a screen.
//

import Foundation

/// The window's room over the keyboard, by the size of the text in it too: at
/// twice the size a high window is a low one.
struct BotRoom: Equatable {
    let width: Double
    let height: Double
    /// how much larger the person's text is than the usual
    let textScale: Double
    /// what waits on the person takes no more, and scrolls
    var cards = 0.0

    init(width: Double, height: Double, textScale: Double = 1) {
        self.width = width
        self.height = height
        self.textScale = max(textScale, 1)
        cards = height / 2
    }

    /// Under this the deadline's actions have no room under it.
    private static let foldedHeight = 640.0
    /// Under this the head, the deadline and the composer leave no room to
    /// read: a phone on its side, or with its keyboard open.
    private static let lowHeight = 480.0
    /// On less a session's name would be two letters beside the pills.
    private static let oneLineWidth = 360.0

    var isFolded: Bool { height / textScale < Self.foldedHeight }
    var isLow: Bool { height / textScale < Self.lowHeight }
    var isOneLine: Bool { isLow && Self.oneLineWidth <= width / textScale }

    /// The same window with what its parts leave for the cards: `lines` of the
    /// transcript stay in view, unless a card had no room for its buttons then
    /// (`least`). A low window leaves them all the rest.
    func sharing(head: Double, foot: Double, lines: Double, least: Double) -> BotRoom {
        var room = self
        room.cards = max(min(isLow ? height : height / 2, height - head - foot - lines), least)
        return room
    }

    /// What the lines between the cards and the composer take at most: fewer
    /// while something waits.
    func mostForLines(isWaiting: Bool) -> Double {
        height * (isWaiting ? 0.2 : 0.4)
    }
}
