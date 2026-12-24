//
//  KitRequestSeen.swift
//  URnetwork
//
//  Whether a person saw all of what they are asked to decide (decisions 1155
//  and 1156, UI-KIT.md). An agent could put the harmful part at the end, where
//  a request that is longer than its place is cut: what decides for the person
//  (Approve, Yes, Allow, Send anyway, Use the recommended answer) waits until
//  that end was on the screen. Deny, No and Don't send never wait.
//

import Foundation

/// How much of a request is on the screen.
enum KitSight: Equatable {
    /// it isn't measured yet
    case unknown
    /// all of it
    case whole
    /// it goes on below
    case cut
    /// its end, and it begins above
    case end

    /// `top` is how far it was scrolled in a part that is `window` high.
    static func of(height: Double, top: Double, window: Double) -> KitSight {
        guard 0 < height, 0 < window else { return .unknown }
        guard window < height else { return .whole }
        // a scroll ends at a fraction of a point
        return height <= top + window + 1 ? .end : .cut
    }

    var hasEnd: Bool { self == .whole || self == .end }
}

/// What was seen of one request. Another one, or the same one changed, starts
/// again: nothing that was seen of the last one counts for it.
struct KitRequestSeen<Request: Hashable> {
    private var request: Request?
    private var sight = KitSight.unknown
    private var isEndSeen = false
    private var wasCut = false

    mutating func see(_ sight: KitSight, of request: Request) {
        start(request)
        self.sight = sight
    }

    /// What shows of it has stood for a moment. A page measures itself in a
    /// few steps, and an end that was only there between two of them was seen
    /// by nobody.
    mutating func stood(_ request: Request) {
        start(request)
        isEndSeen = isEndSeen || sight.hasEnd
        wasCut = wasCut || sight == .cut
    }

    /// A screen reader came past its last line.
    mutating func reached(_ request: Request) {
        start(request)
        isEndSeen = true
    }

    /// What decides for the person works.
    func allows(_ request: Request) -> Bool {
        self.request == request && (isEndSeen || sight.hasEnd)
    }

    func sight(of request: Request) -> KitSight {
        self.request == request ? sight : .unknown
    }

    /// It is longer than its place, wherever it was scrolled to since.
    func isLong(_ request: Request) -> Bool {
        self.request == request && wasCut
    }

    private mutating func start(_ request: Request) {
        guard self.request != request else { return }
        self = Self()
        self.request = request
    }
}
