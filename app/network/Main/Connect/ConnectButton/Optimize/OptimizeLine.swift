//
//  OptimizeLine.swift
//  URnetwork
//
//  The Optimize line of the connect screen, right under "Connected to N
//  providers" (owner, 2026-12-26): one tap tests the connected providers and
//  replaces the slow ones, and after a location change the sdk does it by
//  itself. All of it is the sdk's (OptimizeViewController,
//  optimize_view_controller.go): when the line shows, when it can be tapped,
//  the run with its overall progress, the result and how long it stays. This
//  is the sdk's snapshot as plain values, with this app's words and mark for
//  each state, and what a screen reader is told. OptimizeStore reads it,
//  OptimizeLineView draws it.
//

import Foundation
import URnetworkSdk

/// The mark before the words.
enum OptimizeMark: Equatable {
    case gauge
    /// The run's overall progress, 0 to 1.
    case ring(Double)
    case check
    case notice
}

/// The sdk's snapshot (OptimizeSnapshot), value for value.
struct OptimizeLine: Equatable {
    var version: Int64 = 0
    /// Off, nothing is drawn and nothing is read out; the line keeps its place.
    var shown = false
    /// An OptimizeState* value.
    var state: String = SdkOptimizeStateHidden
    var canTap = false
    var progress: Double = 0
    /// The run started by itself: only for the screen reader.
    var automatic = false
    /// An OptimizeResult* value, "" unless done.
    var result = ""
    var removedCount = 0
    /// The localizations' key of the words, "" for none.
    var textKey = ""

    /// The line's words, or nil while it says nothing.
    var words: String? {
        shown ? Self.words(textKey: textKey, removedCount: removedCount) : nil
    }

    var mark: OptimizeMark {
        switch state {
        case SdkOptimizeStateRunning:
            return .ring(progress)
        case SdkOptimizeStateDone:
            return result == SdkOptimizeResultFailed ? .notice : .check
        default:
            return .gauge
        }
    }

    static func words(textKey: String, removedCount: Int) -> String? {
        switch textKey {
        case "connect_optimize": return String(localized: "Optimize")
        case "connect_optimizing": return String(localized: "Optimizing…")
        // real plural rules live in Localizable.xcstrings
        case "connect_optimize_removed": return String(localized: "Removed \(removedCount) slow providers")
        case "connect_optimize_none": return String(localized: "No slow providers to remove")
        case "connect_optimize_failed": return String(localized: "Couldn't test the providers")
        default: return nil
        }
    }

    /// Every text the line can show. The line is laid out for all of them at
    /// once, so its box is the same in every state, also where a large text
    /// size or a long language wraps one of them.
    static func everyText() -> [String] {
        [
            "connect_optimize", "connect_optimizing", "connect_optimize_removed",
            "connect_optimize_none", "connect_optimize_failed",
        ].compactMap { words(textKey: $0, removedCount: 12) }
    }

    /// What a screen reader is told as the line changes, nil for nothing: the
    /// start of a run asked for here (one that starts by itself, or in the
    /// Advanced panel, starts silently), and each run's result once.
    static func announcement(from before: OptimizeLine?, to line: OptimizeLine?, tapped: Bool) -> String? {
        guard let line, let words = line.words, line.state != before?.state else {
            return nil
        }
        switch line.state {
        case SdkOptimizeStateRunning:
            return tapped && !line.automatic ? words : nil
        case SdkOptimizeStateDone:
            return before?.state == SdkOptimizeStateRunning ? words : nil
        default:
            return nil
        }
    }
}
