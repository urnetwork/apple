//
//  DeviceLinkReading.swift
//  URnetwork
//

/**
 * What the device last said of one thing (its client limit hold), kept only
 * while its link to the extension is up. With the link down the device answers
 * from its cache, which may have stopped being true, and the sync that brings
 * the link back replays the current value. A report is newer than a read made
 * before it. Windows has the same rule (RemoteFeed.h), and so does Linux.
 */
struct DeviceLinkReading<Value> {

    private(set) var value: Value?

    /// Moved by every report and every change of the link: a read made before
    /// one of them is older than it.
    private(set) var revision = 0

    /// The device's report, which only the link brings.
    mutating func report(_ value: Value?) {
        revision += 1
        self.value = value
    }

    /// The link came or went. True as it comes: the owner reads again.
    mutating func noteLink(connected: Bool) -> Bool {
        revision += 1
        if !connected {
            value = nil
        }
        return connected
    }

    /// The answer of a read made at `revision`, nil for one made with the link
    /// down. False when something newer came since.
    mutating func noteRead(_ value: Value?, at revision: Int) -> Bool {
        guard revision == self.revision else {
            return false
        }
        self.value = value
        return true
    }

    /// The device is gone, or another account's.
    mutating func forget() {
        revision += 1
        value = nil
    }
}
