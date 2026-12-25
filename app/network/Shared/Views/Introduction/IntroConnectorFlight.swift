//
//  IntroConnectorFlight.swift
//  URnetwork
//
//  Who draws the onboarding's connector mark, and where the host draws it
//  while it flies. No views here, so the rules run in a plain swiftc test
//  (test-onboarding-connector-smooth_test.go).
//
//  At rest the slot that holds the mark draws it, so the mark is part of
//  that slot's page: page 1's route line, and after page 1 the top bar,
//  beside the step bubbles. There it moves with the bar, frame for frame, as
//  the page slides in or out and as it scrolls. The host draws the mark only
//  while it flies between the two slots, at one animated progress between
//  the slots' latest frames, so it lands where the slot is and hands the
//  mark back to it.
//

import CoreGraphics

/// What draws the connector mark: one of the two slots, or the host while the mark flies between them.
enum IntroConnectorHolder: Equatable {
    /// page 1's route line
    case route
    /// the top bar of the pages after page 1
    case header
    /// the host's overlay, during a flight
    case host
}

struct IntroConnectorFlight: Equatable {

    /// true once the mark belongs to the header: the flow has left page 1
    private(set) var inHeader = false
    /// true while the host draws the mark between the two slots
    private(set) var flying = false
    /// counts flights and snaps, so the landing of a flight a newer one replaced changes nothing
    private(set) var flight = 0

    var holder: IntroConnectorHolder {
        if flying {
            return .host
        }
        return inHeader ? .header : .route
    }

    /// The progress the host's mark rests at or flies to: 0 on the route slot, 1 on the header slot.
    var progress: Double {
        inHeader ? 1 : 0
    }

    /**
     * The flow is past page 1 (`inHeader`) or on it, with each slot's frame
     * known or not yet. Returns the flight to animate the progress for, or
     * nil when there is nothing to animate.
     *
     * A slot that moves at rest changes nothing here: the slot draws the
     * mark, so the mark moves with it. Leaving page 1 waits for the header
     * slot's first frame, with the route still drawing the mark. Without
     * motion, or without the other slot's frame, the mark changes slots
     * without a flight.
     */
    mutating func show(inHeader next: Bool, routeKnown: Bool, headerKnown: Bool, animate: Bool) -> Int? {
        guard next != inHeader else {
            return nil
        }
        if next && !headerKnown {
            return nil
        }
        inHeader = next
        flight += 1
        if animate && routeKnown && headerKnown {
            flying = true
            return flight
        }
        flying = false
        return nil
    }

    /// The host's flight `landed`: the slot it flew to draws the mark again. A replaced flight's landing does nothing.
    mutating func land(_ landed: Int) {
        if landed == flight {
            flying = false
        }
    }
}

/**
 * The host's mark at `progress` of the flight (0 the route slot, 1 the header
 * slot): between the two slots' latest frames, so a slot that moves during
 * the flight (the page still sliding in) is still where the mark lands.
 */
func introConnectorFlightFrame(route: CGRect, header: CGRect, progress: Double) -> CGRect {
    let p = CGFloat(progress)
    return CGRect(
        x: route.minX + (header.minX - route.minX) * p,
        y: route.minY + (header.minY - route.minY) * p,
        width: route.width + (header.width - route.width) * p,
        height: route.height + (header.height - route.height) * p
    )
}
