//
//  BetaCard.swift
//  URnetwork
//
//  What Account › Beta shows in the beta's TestFlight build, state by state
//  (mmm/SIDECAR-BETA.md §4, the "Beta build" column; the mockup's
//  ?state=out|requested|admitted|paused|guest, design/sidecar-beta/index.html):
//
//  - not on the list: Join the beta and Request beta, one tap;
//  - on the waitlist: the place in line and the number waiting, with the bar
//    from the front of the line to the newest request and its note (SB-3);
//    paused, the same with the pause's reason line;
//  - in the beta: the links for the account's other devices, Send feedback
//    and Leave the beta;
//  - a guest: the guest line and Create an account (Q18).
//
//  The App Store build, and a test build the store does not run in the
//  sandbox, show none of it (BetaChannel; Q15).
//

import Foundation

/// The place in line, as the server counts it (handoff §5).
struct BetaPlace: Equatable {
    let position: Int
    let waiting: Int

    /// Where the marker sits on the bar from the front of the line (0) to the
    /// newest request (1). Place 1 is the front; the last place is the
    /// newest. The two counts are read on their own (the number waiting is
    /// cached for a minute), so a place past the count sits at the end.
    var barFraction: Double {
        guard waiting > 1 else { return 0 }
        let fraction = Double(position - 1) / Double(waiting - 1)
        return min(max(fraction, 0), 1)
    }
}

struct BetaWaiting: Equatable {
    let requestTime: Date?
    /// Absent when the plan read carried no counts: then no figure shows.
    let place: BetaPlace?
    /// Adding is paused for a reason this build can name; a pause with an
    /// unknown reason shows as waiting, since no approved line covers it.
    var paused = false
    let pause: EarlyAccessPauseReason?
    let dailyAdmit: Int?

    /// Preserve the place and the pause at zero, with no daily selection claim.
    var dailySelections: Bool { dailyAdmit != 0 }
}

/// A member's row for another device: its name, its how-to and its button
/// (the mockup's member state).
enum BetaLinkPlatform: Equatable, CaseIterable {
    /// TestFlight: iPhone, iPad and Mac.
    case ios
    /// Google Play testing.
    case android
    /// ur.io/app's beta mode, which members on the desktop apps and the
    /// direct-download Mac use (Q12). Not a beta build: nothing to install.
    case web

    /// The link_tapped event's platform; ur.io/app is no beta link, so it
    /// sends none. The schema's `desktop` is a desktop beta build's link,
    /// which no build has (Q12).
    var eventPlatform: String? {
        switch self {
        case .ios: return "ios"
        case .android: return "android"
        case .web: return nil
        }
    }
}

struct BetaLink: Equatable {
    let platform: BetaLinkPlatform
    let url: URL
}

struct BetaMember: Equatable {
    let links: [BetaLink]
}

enum BetaCard: Equatable {
    /// Nothing about the beta: the App Store build, a test build outside the
    /// sandbox, a plan not read yet, or a program the server has not opened.
    case hidden
    case guest
    case request(dailyAdmit: Int?)
    case waiting(BetaWaiting)
    case member(BetaMember)

    /// ur.io/app, where beta mode turns on for members on every platform
    /// without a beta build (the desktop apps, direct-download Mac). The page
    /// suggests the desktop app on a computer, but not to who comes from an
    /// app: `from=app` says so, and people read "ur.io/app".
    static let webAppURL = URL(string: "https://ur.io/app?from=app")!

    /**
     * The card for this build and account. `showsBeta` is the build's answer
     * (BetaChannelGate); `isGuest` the account's (GuestAccount.isGuest);
     * `state` the plan read's `early_access.sidecar`, nil while it is absent.
     */
    static func card(showsBeta: Bool, isGuest: Bool, state: EarlyAccessState?) -> BetaCard {
        guard showsBeta, let state else { return .hidden }
        if isGuest || state.guest {
            return .guest
        }
        switch state.membership {
        case .notRequested:
            return .request(dailyAdmit: state.dailyAdmit)
        case .waitlisted:
            var place: BetaPlace? = nil
            if let position = state.position, let waiting = state.waiting, position >= 1, position <= waiting {
                place = BetaPlace(position: position, waiting: waiting)
            }
            return .waiting(BetaWaiting(
                requestTime: state.requestTime,
                place: place,
                paused: state.paused,
                pause: state.paused ? state.pauseReason : nil,
                dailyAdmit: state.dailyAdmit
            ))
        case .admitted:
            return .member(BetaMember(links: memberLinks(state.links)))
        }
    }

    /// The rows for the account's other devices: TestFlight and Play when the
    /// server sent their links, and ur.io/app always. A desktop link gets no
    /// row: there is no desktop beta build (Q12), and its row ("Windows and
    /// Linux") is shown only if one ships.
    static func memberLinks(_ links: EarlyAccessLinks) -> [BetaLink] {
        var rows: [BetaLink] = []
        if let testflight = links.testflight {
            rows.append(BetaLink(platform: .ios, url: testflight))
        }
        if let play = links.play {
            rows.append(BetaLink(platform: .android, url: play))
        }
        rows.append(BetaLink(platform: .web, url: webAppURL))
        return rows
    }

    /// A positive count is required for the daily admissions sentence.
    var ruleCount: Int? {
        guard case .request(let count) = self, let count, count > 0 else { return nil }
        return count
    }

    /// Whether Account › Beta's row shows.
    var shows: Bool {
        self != .hidden
    }
}

/**
 * The beta's four closed-schema events, with surface `build` (spec §10;
 * G11): no identifier and no free text. The server refuses a name or a prop
 * key it does not know.
 */
enum BetaEvents {

    static let surface = "build"

    enum LeftFrom: String {
        case waitlist
        case beta
    }

    struct Event: Equatable {
        let name: String
        let props: [String: String]
    }

    static func cardShown() -> Event {
        Event(name: "early_access.card_shown", props: ["program": EarlyAccessProgram.sidecar, "surface": surface])
    }

    static func requested() -> Event {
        Event(name: "early_access.requested", props: ["program": EarlyAccessProgram.sidecar, "surface": surface])
    }

    static func left(from: LeftFrom) -> Event {
        Event(name: "early_access.left", props: ["program": EarlyAccessProgram.sidecar, "from": from.rawValue])
    }

    /// A beta link was opened; nil for ur.io/app, which is no beta link.
    static func linkTapped(_ platform: BetaLinkPlatform) -> Event? {
        guard let eventPlatform = platform.eventPlatform else { return nil }
        return Event(name: "early_access.link_tapped", props: ["program": EarlyAccessProgram.sidecar, "platform": eventPlatform])
    }
}
