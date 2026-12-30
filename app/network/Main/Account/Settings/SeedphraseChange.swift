//
//  SeedphraseChange.swift
//  URnetwork
//

import Foundation

/// The making of a network's recovery phrase (SeedphraseChanges keeps it, one
/// a network). The request goes on when Settings closes, and it may have ended
/// the phrase that the person has written down, so its answer waits here for
/// the page that opens next (owner decision 8). It was lost with the page
/// before: the old phrase was dead, and nobody saw the new one.
@MainActor
final class SeedphraseChange: ObservableObject, Identifiable {

    enum Kind {
        case generate
        case regenerate
    }

    @Published private(set) var running: Kind?
    /// the new phrase, until the person says that it is saved
    @Published private(set) var phrase: String?
    /// why none came, until a page has said it
    @Published private(set) var line: String?

    private weak var changes: SeedphraseChanges?

    init(changes: SeedphraseChanges? = nil) {
        self.changes = changes
    }

    /// False while one is being made or waits to be saved: of two that run at
    /// once, nobody could tell which phrase counts.
    func begin(_ kind: Kind) -> Bool {
        guard running == nil, phrase == nil else {
            return false
        }
        running = kind
        line = nil
        return true
    }

    func made(_ phrase: String) {
        running = nil
        self.phrase = phrase
        changes?.made(self)
    }

    /// `line` is nil where a page has said it.
    func failed(_ line: String?) {
        running = nil
        self.line = line
    }

    /// Says that it changed only where there is one: the page asks at every
    /// change, and would be told of its own asking without end.
    func takeLine() -> String? {
        guard let line else {
            return nil
        }
        self.line = nil
        return line
    }

    func saved() {
        phrase = nil
        changes?.saved(self)
    }
}

/// The recovery phrases that were asked for since the app started, by their
/// networks. A sign-out ends its network's screens and not the request, whose
/// answer may be the only way back in: the sign-in page shows a phrase that
/// nobody has saved (UnsavedSeedphraseSheet), as on Windows and Linux, and so
/// does Settings of the same network. Another network's never does, and from
/// another one's sign-in on the sign-in page doesn't either: whoever signs out
/// of that one, or sees its sign-in fail, may be another person.
@MainActor
final class SeedphraseChanges: ObservableObject {
    static let shared = SeedphraseChanges()

    /// whose new phrase nobody has saved yet, the oldest first
    @Published private(set) var unsaved: [SeedphraseChange] = []

    /// The one that the sign-in page shows: of the network that signed in last.
    var onSignInPage: SeedphraseChange? {
        unsaved.first { $0 === last }
    }

    private var networks: [String: SeedphraseChange] = [:]
    private var last: SeedphraseChange?

    /// The server let the account of this token in. That counts before the
    /// main screens ask for its change: the sign-in may still fail, or end
    /// before they show, and leaves its person on the sign-in page. A token
    /// that doesn't say whose it is counts as another network's.
    func signedIn(byJwt: String) {
        objectWillChange.send()
        _ = change(networkId: TeamSecret(byJwt).flatMap { TeamInvitationHeld.SignIn(byJwt: $0) }?.networkId)
    }

    /// The network's own, at each of its sign-ins; without an id a new one,
    /// which no other sign-in gets.
    func change(networkId: String?) -> SeedphraseChange {
        if let networkId, let change = networks[networkId] {
            last = change
            return change
        }
        let change = SeedphraseChange(changes: self)
        last = change
        if let networkId {
            networks[networkId] = change
        }
        return change
    }

    fileprivate func made(_ change: SeedphraseChange) {
        if !unsaved.contains(where: { $0 === change }) {
            unsaved.append(change)
        }
    }

    fileprivate func saved(_ change: SeedphraseChange) {
        unsaved.removeAll { $0 === change }
    }
}
