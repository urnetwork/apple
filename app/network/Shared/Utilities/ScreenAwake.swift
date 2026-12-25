//
//  ScreenAwake.swift
//  URnetwork
//
//  The screen stays on for as long as anything asks for it: the system has one
//  switch for the whole app, and whoever is done must not turn it off for the
//  others. On a Mac it is the computer that doesn't go to sleep.
//

import SwiftUI

@MainActor
enum ScreenAwake {
    enum Reason: Hashable {
        case tunnel
        /// a storage is written from an export, which stops with the app
        case restore
        /// a storage moves from this device, which stops with the app
        case move
    }

    private static var reasons: Set<Reason> = []
    #if os(macOS)
    private static var activity: NSObjectProtocol?
    #endif

    static func hold(_ reason: Reason, _ isHeld: Bool) {
        if isHeld {
            reasons.insert(reason)
        } else {
            reasons.remove(reason)
        }
        #if os(iOS)
        // see https://developer.apple.com/documentation/uikit/uiapplication/isidletimerdisabled
        UIApplication.shared.isIdleTimerDisabled = !reasons.isEmpty
        #elseif os(macOS)
        if !reasons.isEmpty, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Moving or restoring storage")
        } else if reasons.isEmpty, let held = activity {
            ProcessInfo.processInfo.endActivity(held)
            activity = nil
        }
        #endif
    }
}

extension View {
    /// Holds it while this is on the screen and `isHeld`.
    func keepsAwake(_ reason: ScreenAwake.Reason, _ isHeld: Bool) -> some View {
        onAppear { ScreenAwake.hold(reason, isHeld) }
            .onChange(of: isHeld) { ScreenAwake.hold(reason, $0) }
            .onDisappear { ScreenAwake.hold(reason, false) }
    }
}
