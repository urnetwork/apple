//
//  CantReachPromptState.swift
//  URnetwork
//

/**
 * Whether the "Can't reach URnetwork" prompt shows. It stayed up over a working
 * connection, and after a sign-in, until it was closed by hand.
 *
 * A prompt that the connect window's diagnosis raised goes when the diagnosis
 * turns to anything else, which the end of the connection does too (Android's
 * CantReachPrompt has the same rule). Any prompt goes once URnetwork was
 * reached: a sign-in landed, or a connection turned connected with its window's
 * diagnosis not the platform being unreachable (Windows: ConnectionRegion.h
 * PromptEnd).
 */
struct CantReachPromptState {

    private(set) var visible = false

    // the window's diagnosis alone raised the prompt
    private var raisedByDiagnosis = false

    private var reached = false

    /// An api call failed to reach URnetwork.
    mutating func callFailed() {
        raisedByDiagnosis = false
        visible = true
    }

    /// A report of the window's diagnosis: whether it just turned to the
    /// platform being unreachable, and whether it is that now.
    mutating func noteDiagnosis(turnedUnreachable: Bool, unreachable: Bool) {
        if turnedUnreachable {
            if !visible {
                raisedByDiagnosis = true
            }
            visible = true
        } else if raisedByDiagnosis && !unreachable {
            dismiss()
        }
    }

    /// The connection and its window's diagnosis, as they are now.
    mutating func noteConnection(connected: Bool, unreachable: Bool) {
        let wasReached = reached
        reached = connected && !unreachable
        if reached && !wasReached {
            dismiss()
        }
    }

    /// The user closed it, or a sign-in landed.
    mutating func dismiss() {
        raisedByDiagnosis = false
        visible = false
    }
}
