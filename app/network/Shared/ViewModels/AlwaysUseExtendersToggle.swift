//
//  AlwaysUseExtendersToggle.swift
//  URnetwork
//

/**
 * The always use extenders switch of the extender panel (sdk
 * EXTENDER-ALWAYS.md, owner 2026-12-04). While it is on the device connects
 * only through extenders, never directly.
 *
 * The switch reads the device when the panel attaches, then each extender
 * status, which carries the setting in force. A status can be older than what
 * the switch already knows: one computed before a tap landed, or the last one
 * a remote knew before a queued write reached the extension. So the device's
 * answer and a tap are held until a status agrees with them, and a status
 * that disagrees meanwhile is the older value and is not shown.
 *
 * Pure Swift with no imports, so the unit tests exercise it without a device
 * and test-always-use-extenders_test.go compiles it on its own.
 */
struct AlwaysUseExtendersToggle: Equatable {

    /// what the switch shows
    var on: Bool = false
    /// the device's answer or the tap that no status has agreed with yet
    var held: Bool? = nil

    /// The device's answer, read when the panel attaches.
    func seeded(_ deviceValue: Bool) -> AlwaysUseExtendersToggle {
        AlwaysUseExtendersToggle(on: deviceValue, held: deviceValue)
    }

    /// A tap, which the device is told.
    func tapped(_ value: Bool) -> AlwaysUseExtendersToggle {
        AlwaysUseExtendersToggle(on: value, held: value)
    }

    /// One extender status, with the setting the device has in force.
    func withStatus(_ statusValue: Bool) -> AlwaysUseExtendersToggle {
        guard let held else {
            return AlwaysUseExtendersToggle(on: statusValue, held: nil)
        }
        if held == statusValue {
            return AlwaysUseExtendersToggle(on: statusValue, held: nil)
        }
        return self
    }

    /// Whether "No extender reachable" shows: the status says so and the
    /// switch is on. A switch just turned off drops the line at once, before
    /// the next status.
    func noExtenderReachableShown(_ statusNoExtenderReachable: Bool) -> Bool {
        on && statusNoExtenderReachable
    }
}
