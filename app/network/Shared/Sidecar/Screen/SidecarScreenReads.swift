//
//  SidecarScreenReads.swift
//  URnetwork
//
//  What every controller's adapter does alike: reading a snapshot after the
//  one held, and the sdk's lists as plain ones.
//

import Foundation

/// One read of a controller whose snapshot has a list's changes. `apply` is
/// false for changes that don't fit what is held, and then everything is read
/// again.
func sidecarRead<Screen: SidecarScreenValue, Snapshot>(
    after held: Screen?,
    from empty: Screen,
    since: (Int64) -> Snapshot?,
    apply: (inout Screen, Snapshot) -> Bool
) -> Screen? {
    guard let snapshot = since(held?.version ?? 0) else { return nil }
    var next = held ?? empty
    if apply(&next, snapshot) {
        return next
    }
    guard let whole = since(0) else { return nil }
    next = empty
    return apply(&next, whole) ? next : nil
}

/// The values of one of the sdk's lists, which have no common type.
func sidecarValues<Item, Value>(_ count: Int?, _ at: (Int) -> Item?, _ value: (Item) -> Value) -> [Value] {
    (0..<(count ?? 0)).compactMap { at($0).map(value) }
}
