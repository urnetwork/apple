// Compares dates the ways the app does: at a deadline, inside a closure on an
// optional, and in a filter; and through Comparable, as max and a range do.
// Prints one line of answers, read by test-date-comparison_test.go.

import Foundation

@inline(never)
func reached(_ deadline: Date, _ now: Date) -> Bool {
    now >= deadline
}

@inline(never)
func keeps(_ existing: Date?, _ deadline: Date) -> Bool {
    if let existing, existing <= deadline { return true }
    return false
}

@inline(never)
func expired(_ expiresAt: Date?, _ now: Date) -> Bool {
    expiresAt.map { $0 <= now } ?? false
}

@inline(never)
func due(_ times: [Date], _ now: Date) -> Int {
    times.filter { $0 <= now }.count
}

@inline(never)
func later(_ a: Date, _ b: Date) -> Date {
    max(a, b)
}

@inline(never)
func within(_ start: Date, _ end: Date, _ time: Date) -> Bool {
    (start...end).contains(time)
}

let before = Date(timeIntervalSinceReferenceDate: 1_000)
let after = before.addingTimeInterval(1)

let answers: [(String, Bool)] = [
    ("reached at the deadline", reached(before, before)),
    ("reached after it", reached(before, after)),
    ("not reached before it", !reached(after, before)),
    ("keeps an earlier deadline", keeps(before, after)),
    ("keeps an equal deadline", keeps(before, before)),
    ("replaces a later deadline", !keeps(after, before)),
    ("no deadline to keep", !keeps(nil, before)),
    ("expired at its time", expired(before, before)),
    ("not expired before it", !expired(after, before)),
    ("two of three due", due([before, after, after.addingTimeInterval(1)], after) == 2),
    ("max is the later", later(before, after) == after),
    ("the range holds its end", within(before, after, after)),
]
let wrong = answers.filter { !$0.1 }.map(\.0)
print(wrong.isEmpty ? "ok" : "wrong: " + wrong.joined(separator: ", "))
