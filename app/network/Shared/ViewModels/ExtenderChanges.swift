//
//  ExtenderChanges.swift
//  URnetwork
//

import Combine
import Foundation

/// A change the user makes to the space's extenders.
enum ExtenderChange {
    case save
    case importShare
    case reset
}

/**
 * The changes of the space's extenders, one at a time for the whole app
 * (DeviceManager holds the app's). For each, the sdk stops the space's
 * extender network and waits for all of it to end, which can take seconds, so
 * a change runs off the main actor. It runs to its end also when the screen
 * that made it has closed, and that screen's next one finds it here.
 */
@MainActor
final class ExtenderChanges: ObservableObject {

    /// the change that runs now, nil between changes; the screens offer no
    /// other meanwhile
    @Published private(set) var running: ExtenderChange? = nil

    /// Runs `work` off the main actor and returns what it answered. While
    /// another change runs it runs nothing and returns nil.
    func run<Answer: Sendable>(
        _ change: ExtenderChange,
        _ work: @escaping @Sendable () -> Answer
    ) async -> Answer? {
        guard running == nil else {
            return nil
        }
        running = change
        defer {
            running = nil
        }
        return await Task.detached(priority: .userInitiated) {
            work()
        }.value
    }
}
