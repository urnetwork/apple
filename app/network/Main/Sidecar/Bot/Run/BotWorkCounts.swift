//
//  BotWorkCounts.swift
//  URnetwork
//
//  What a run did so far, in plain numbers that its Harness counts (DESIGN-UI
//  "What a run did"): shown where a run reports no plan. They are no progress.
//

import Foundation

struct BotWorkCounts: Equatable {
    /// What a part of the line counts. `written` and `open` mean files too,
    /// after a part that says so.
    enum Part: Equatable {
        case filesRead, filesWritten, written, filesOpen, open, toolCalls
        case approvalsWaiting, approvalsGiven, approvalsRefused

        /// a later count of files on the line; nil for what counts no files
        fileprivate var later: Part? {
            switch self {
            case .filesRead: return .filesRead
            case .filesWritten: return .written
            case .filesOpen: return .open
            default: return nil
            }
        }
    }

    struct Counted: Equatable {
        let part: Part
        let count: Int64
    }

    /// false where nobody could count the run's files, which aren't zero then
    var hasFiles = false
    var filesRead: Int64 = 0
    var filesWritten: Int64 = 0
    var filesOpen: Int64 = 0
    var toolCalls: Int64 = 0
    var approvalsWaiting: Int64 = 0
    var approvalsGiven: Int64 = 0
    var approvalsRefused: Int64 = 0

    /// The parts of the line in their order: "12 files read", "3 written", "41
    /// tool calls". A count of zero is left out, and the first count of files
    /// says that it counts files. `isPage` is the run's own page, which adds
    /// the approvals that were given and refused. `isNarrow` is the order for a
    /// line that is cut from its end: what waits for the person, then what was
    /// written.
    func parts(isPage: Bool = false, isNarrow: Bool = false) -> [Counted] {
        let read = Counted(part: .filesRead, count: filesRead)
        let written = Counted(part: .filesWritten, count: filesWritten)
        let open = Counted(part: .filesOpen, count: filesOpen)
        let calls = Counted(part: .toolCalls, count: toolCalls)
        let waiting = Counted(part: .approvalsWaiting, count: approvalsWaiting)
        var order = isNarrow ? [waiting, written, read, open, calls] : [read, written, open, calls, waiting]
        if isPage {
            order += [
                Counted(part: .approvalsGiven, count: approvalsGiven),
                Counted(part: .approvalsRefused, count: approvalsRefused),
            ]
        }
        let shown = order.filter { 0 < $0.count && (hasFiles || $0.part.later == nil) }
        let first = shown.first { $0.part.later != nil }?.part
        return shown.map { $0.part == first ? $0 : Counted(part: $0.part.later ?? $0.part, count: $0.count) }
    }
}
