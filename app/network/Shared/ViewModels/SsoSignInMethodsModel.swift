//
//  SsoSignInMethodsModel.swift
//  URnetwork
//
//  The single sign-on buttons of the login screen. They follow the server
//  (owner, 2026-12-25: "Yes, all apps follow the server"), so that a service
//  with a security problem can be switched off for everyone at once.
//
//  Every rule is the sdk's (SignInMethodsViewController, sdk
//  sign_in_methods_view_controller.go). Its first snapshot waits for nothing:
//  the last answer the server gave this device, else every service the build
//  runs. Its start asks the server once, in the background. While the screen
//  shows no button moves, comes or goes: one that is switched off is greyed in
//  its place. Only the login screen opens the controller, so an app that is
//  signed in asks the api nothing (owner, 2026-12-07).
//

import Foundation
import URnetworkSdk

/// One button of the stack (sdk SignInMethodRow).
struct SsoSignInRow: Identifiable, Equatable {
    let provider: SsoProvider
    /// the server switched the service off for now: greyed, and a tap says
    /// what to do (SsoProvider.signInOffText)
    let off: Bool

    var id: String { provider.id }
}

@MainActor
final class SsoSignInMethodsModel: ObservableObject {

    /// The buttons, in the stack's order. Until the screen shows, every
    /// service the build runs.
    @Published private(set) var rows: [SsoSignInRow]

    private let buildProviders: [SsoProvider]
    private var controller: SdkSignInMethodsViewController?
    private var controllerSub: SdkSubProtocol?
    // the space the controller is on, by identity
    private var networkSpace: SdkNetworkSpace?
    // each close advances it, so a hop for a closed controller is dropped
    private var generation = 0

    /// `buildProviders` replaces this build's providers in tests.
    init(buildProviders: [SsoProvider] = SsoSignInStack.buildProviders) {
        self.buildProviders = buildProviders
        self.rows = SsoSignInStack.providers(buildProviders: buildProviders).map { SsoSignInRow(provider: $0, off: false) }
    }

    /// The screen shows, on this network space. Another space's screen opens
    /// anew.
    func show(networkSpace: SdkNetworkSpace?) {
        guard networkSpace !== self.networkSpace else {
            return
        }
        close()
        self.networkSpace = networkSpace
        // Swift splits the binding's names at "In": openSignInMethodsViewController,
        // addSignInMethodsListener and the listener's signInMethodsChanged
        guard let controller = networkSpace?.openSign(
            inMethodsViewController: SsoSignInStack.stringList(buildProviders.map { $0.rawValue })
        ) else {
            return
        }
        self.controller = controller
        let generation = self.generation
        controllerSub = controller.addSign(SignInMethodsListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.update(generation: generation)
                }
            }
        })
        update(generation: generation)
        controller.start()
    }

    /// The screen went. Its buttons stay as they were drawn.
    func close() {
        generation += 1
        networkSpace = nil
        controllerSub?.close()
        controllerSub = nil
        controller?.close()
        controller = nil
    }

    // Reads the controller's newest snapshot, so a late hop never brings an
    // older one back.
    private func update(generation: Int) {
        guard generation == self.generation, let list = controller?.getSnapshot()?.rows else {
            return
        }
        var rows: [SsoSignInRow] = []
        for i in 0..<list.len() {
            // the sdk lists only the services it knows, which are these
            if let row = list.get(i), let provider = SsoProvider(rawValue: row.method) {
                rows.append(SsoSignInRow(provider: provider, off: row.off))
            }
        }
        if rows != self.rows {
            self.rows = rows
        }
    }
}

/// The controller's listener, calling a closure on an sdk goroutine.
private final class SignInMethodsListener: NSObject, SdkSignInMethodsListenerProtocol {
    private let callback: @Sendable () -> Void

    init(_ callback: @escaping @Sendable () -> Void) {
        self.callback = callback
    }

    func sign(inMethodsChanged snapshot: SdkSignInMethodsSnapshot?) {
        callback()
    }
}
