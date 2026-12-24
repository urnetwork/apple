//
//  MacLock.swift
//  URnetwork
//
//  Whether somebody has locked this Mac, or gone to another user's session on
//  it, for what must not stay on a page then (SidecarOnceGiven).
//

#if os(macOS)
import AppKit

@MainActor
final class MacLock: NSObject, ObservableObject {
    @Published private(set) var isLocked = false

    /// The system's own words for it. Its headers have none for the lock.
    private static let locked = Notification.Name("com.apple.screenIsLocked")
    private static let unlocked = Notification.Name("com.apple.screenIsUnlocked")

    override init() {
        super.init()
        // at once: an app that isn't in front gets the others only when it is
        // again, and the window that covers this one is another app's
        let screen = DistributedNotificationCenter.default()
        screen.addObserver(
            self, selector: #selector(lock), name: Self.locked, object: nil, suspensionBehavior: .deliverImmediately
        )
        screen.addObserver(
            self, selector: #selector(unlock), name: Self.unlocked, object: nil, suspensionBehavior: .deliverImmediately
        )
        let session = NSWorkspace.shared.notificationCenter
        session.addObserver(
            self, selector: #selector(lock), name: NSWorkspace.sessionDidResignActiveNotification, object: nil
        )
        session.addObserver(
            self, selector: #selector(unlock), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil
        )
    }

    @objc private func lock() {
        isLocked = true
    }

    @objc private func unlock() {
        isLocked = false
    }
}
#endif
