//
//  StartAtSignIn.swift
//  URnetwork
//
//  "Launch URnetwork on system startup" on a Mac, the one switch for the app
//  in the background. The sidecar works in the app, so mail arrives and Bot
//  works only while the app runs. With the switch on, macOS opens the app when
//  the person signs in to the Mac, in the menu bar and without a window, and
//  the app goes back there when its window closes. Quit ends it. The same in
//  both Mac builds.
//

#if os(macOS)
import AppKit
import Foundation
import ServiceManagement

/// The app as macOS opens it at the sign-in, so a test can stand in.
protocol StartAtSignInItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: StartAtSignInItem {}

@MainActor
final class StartAtSignIn: ObservableObject {
    static let shared = StartAtSignIn()

    /// macOS keeps the setting, which the person can change in System Settings
    /// too.
    @Published private(set) var isOn: Bool
    /// It was asked for, and the person has to allow it in System Settings.
    @Published private(set) var isRefused: Bool
    /// macOS opened the app at the sign-in, and nobody has asked for its window
    /// since.
    @Published private(set) var startsHidden = false

    private let item: StartAtSignInItem
    /// the person's own choice: the app's provider changes the login item no
    /// more
    private let chose: @MainActor () -> Void

    init(
        item: StartAtSignInItem = SMAppService.mainApp,
        chose: @escaping @MainActor () -> Void = { AppProviderHost.userChoseLoginItem() }
    ) {
        self.item = item
        self.chose = chose
        isOn = item.status == .enabled
        isRefused = item.status == .requiresApproval
    }

    /// As the person pressed it.
    func set(_ on: Bool) {
        guard on != (item.status == .enabled) else {
            read()
            return
        }
        chose()
        do {
            if on {
                try item.register()
            } else {
                try item.unregister()
            }
        } catch {
            print("[StartAtSignIn]not changed: \(error.localizedDescription)")
        }
        read()
    }

    func read() {
        let status = item.status
        if isOn != (status == .enabled) {
            isOn = status == .enabled
        }
        if isRefused != (status == .requiresApproval) {
            isRefused = status == .requiresApproval
        }
    }

    /// As the app has launched.
    func launched(atSignIn: Bool) {
        read()
        startsHidden = atSignIn
    }

    func windowAskedFor() {
        if startsHidden {
            startsHidden = false
        }
    }

    /// Asked while the app launches: what macOS opened it with.
    static var isOpenedAtSignIn: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication)
        else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }
}
#endif
