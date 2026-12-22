//
//  SidecarSession.swift
//  URnetwork
//
//  What the host needs of an open Sidecar, with no type of the sdk in it, so
//  the lifecycle is tested over a fake one. SdkSidecarRuntime is the app's.
//

import Foundation

/// A network signed in on this device. A sign-in is one device client, since
/// each sign-in mints a new one.
struct SidecarAccount<Device: AnyObject> {
    /// as the sdk prints an Id
    let networkId: String
    let deviceClientId: String
    /// the app's device, which the sidecar enrolls as a child of
    let device: Device

    func isSameSignIn(_ other: SidecarAccount<Device>) -> Bool {
        networkId == other.networkId && deviceClientId == other.deviceClientId
    }
}

/// Whose child the sidecar is enrolled as (the sdk's EnrollmentUnder).
enum SidecarEnrollmentRelation: Equatable {
    case notEnrolled
    /// this sign-in's
    case thisSignIn
    /// an earlier sign-in's, which may have been another person of the
    /// network, or on a Mac another network's
    case other
    /// it can't be read: a daemon that doesn't answer
    case unknown
}

/// Everything the host reads of the core, in one read.
struct SidecarCoreReading: Equatable {
    var state: String
    var reason = ""
    /// "" before this sidecar has an id
    var sidecarId = ""
    var enrollment: SidecarEnrollmentRelation
}

/// Why the sdk did not do a thing, in its own words.
struct SidecarRefusal: Error, Equatable {
    /// "" where the sdk gave none
    var code = ""
    var message = ""
}

/// One open Sidecar. Every call returns at once and does its work off the
/// main thread; the answers come on any thread.
protocol SidecarSession: AnyObject {
    associatedtype Device: AnyObject

    func readCore(_ answer: @escaping (SidecarCoreReading) -> Void)

    /// Answers nil once it is enrolled.
    func enroll(_ device: Device, answer: @escaping (SidecarRefusal?) -> Void)

    func setForwardingDevice(_ device: Device)

    /// Opens the keychain with the key store's own key. Answers nil once it
    /// is open.
    func unlock(answer: @escaping (SidecarRefusal?) -> Void)

    /// Whether the app is in front. A phone's sidecar stops work without it.
    func setForeground(_ on: Bool)

    func checkClock()

    /// Ends the Sidecar, keeping its state on the device, and calls `closed`
    /// once another of the same instance may open.
    func close(_ closed: @escaping () -> Void)
}

/// What a session tells the host, on any thread.
struct SidecarSessionListener {
    let onStateChanged: () -> Void
    /// the clock was set while the session is open
    let onClockChanged: () -> Void
}

/// Opens one network's Sidecar.
protocol SidecarRuntime {
    associatedtype Session: SidecarSession

    /// Answers once, on any thread: the session, or why it did not open. The
    /// listener hears the session from the first it can.
    func open(
        account: SidecarAccount<Session.Device>,
        instance: String,
        listener: SidecarSessionListener,
        answer: @escaping (Result<Session, SidecarRefusal>) -> Void
    )
}

/// The instance a network's Sidecar runs as: the network id's 32 hex digits,
/// so a sign-in to another network never opens this one's state. Nil for an
/// id that is not a UUID as the sdk prints one.
func sidecarInstance(networkId: String) -> String? {
    let groups = networkId.split(separator: "-", omittingEmptySubsequences: false)
    guard groups.map(\.count) == [8, 4, 4, 4, 12] else { return nil }
    let digits = groups.joined().lowercased()
    guard digits.utf8.count == 32, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    return digits
}
