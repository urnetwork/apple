//
//  SidecarSdkValues.swift
//  URnetwork
//
//  The parts every sidecar controller's snapshot has (plan VC-BASE.md), read
//  into the plain values the kit draws: a read's state, a list's window and a
//  row's streamed text. An area's controller adapter calls these and converts
//  only its own rows and fields.
//

import Foundation
import URnetworkSdk

func sidecarStrings(_ list: SdkStringList) -> [String] {
    (0..<list.len()).map { list.get($0) }
}

func sidecarNumbers(_ list: SdkInt64List?) -> [Int64] {
    guard let list else { return [] }
    return (0..<list.len()).map { list.get($0) }
}

/// Nil for the sdk's 0, which is no time.
func sidecarDate(millis: Int64) -> Date? {
    millis == 0 ? nil : Date(timeIntervalSince1970: Double(millis) / 1000)
}

extension KitShown {
    /// Nil is a controller that has not said: what the screen waits for.
    init(_ read: SdkSidecarReadState?) {
        guard let read else {
            self.init(body: .skeleton)
            return
        }
        self.init(
            body: KitBody(readState: read.state),
            stale: KitStale(rawValue: read.stale) ?? .none,
            canRetry: read.canRetry,
            isRefreshing: read.refreshing,
            updatedAt: sidecarDate(millis: read.updatedAtMillis),
            errorId: read.errorId,
            errorDeviceName: read.errorDeviceName
        )
    }
}

extension SidecarRows {
    /// Applies the list part of a snapshot. `row` is the area's own row at an
    /// index of the snapshot's rows, which hold only the ones it adds. False
    /// when it doesn't fit what is held: read again after 0.
    mutating func apply(
        _ window: SdkSidecarListWindow?,
        texts: SdkSidecarTextEditList? = nil,
        row: (Int) -> Row?
    ) -> Bool {
        guard let window else { return false }
        var edits: [SidecarRowEdit] = []
        if let list = window.edits {
            for index in 0..<list.len() {
                guard let edit = list.get(index) else { return false }
                edits.append(SidecarRowEdit(start: edit.start, removed: edit.removed, added: edit.added))
            }
        }
        let applied = apply(
            reset: window.reset,
            edits: edits,
            count: window.count,
            edges: SidecarListEdges(
                totalCount: window.totalCount < 0 ? nil : window.totalCount,
                hasOlder: window.hasOlder,
                hasNewer: window.hasNewer,
                older: SidecarEdgeState(name: window.older),
                newer: SidecarEdgeState(name: window.newer)
            ),
            added: row
        )
        if applied, let texts {
            apply(texts: (0..<texts.len()).compactMap { index in
                texts.get(index).map(SidecarTextEdit.init)
            })
        }
        return applied
    }
}

extension SidecarTextEdit {
    init(_ edit: SdkSidecarTextEdit) {
        self.init(key: edit.key, kind: edit.drop ? .drop : edit.append ? .append : .replace, text: edit.text)
    }
}
