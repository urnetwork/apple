//
//  SidecarOnceGiven.swift
//  URnetwork
//
//  A page with a secret that is given once, such as an invitation or a key,
//  while nobody sees the page. The secret goes with the page's stop
//  (SidecarScreenHolder), so when that comes matters more here than elsewhere.
//

/// What becomes of such a page while it isn't in front.
enum SidecarOnceGiven {
    /// it stops as every page does: a phone, where the person leaves the app
    /// for another and Copy was on the page
    case stops
    /// it goes on: on the Mac the copy goes into another window, which may
    /// cover this one, or this one is put in the Dock
    case stays
    /// it stops though its window may still be drawn: the Mac is locked, or
    /// the window is closed
    case ends

    /// The Mac's.
    static func ofWindow(isOpen: Bool, isLocked: Bool) -> SidecarOnceGiven {
        isOpen && !isLocked ? .stays : .ends
    }

    /// Whether a page that is on the screen runs now. `isActive` is the app's
    /// presentation, `holdsOne` the page's (SidecarScreenValue).
    func runs(isActive: Bool, holdsOne: Bool) -> Bool {
        guard holdsOne else { return isActive }
        switch self {
        case .stops: return isActive
        case .stays: return true
        case .ends: return false
        }
    }
}
