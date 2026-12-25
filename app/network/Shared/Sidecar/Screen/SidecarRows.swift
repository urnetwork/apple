//
//  SidecarRows.swift
//  URnetwork
//
//  A long list of a sidecar screen as the app holds it. The sdk keeps the
//  window, its order and its paging (plan VC-BASE.md); a read gives what
//  changed since the last one, and this applies it. Nothing here sorts,
//  filters or pages.
//

import Foundation

/// A row an sdk list keeps. The sdk never gives other content under the same
/// key and version.
protocol SidecarRow: Identifiable where ID == String {
    var version: Int64 { get }
}

/// One change of a list: `added` rows in the place of `removed` ones at `start`.
struct SidecarRowEdit: Equatable {
    let start: Int
    let removed: Int
    let added: Int
}

/// Where an edge of a list's window stands.
enum SidecarEdgeState: Equatable {
    case idle
    case loading
    case failed

    /// A name the app doesn't know is idle: nothing loads and nothing failed.
    init(name: String) {
        switch name {
        case "loading":
            self = .loading
        case "failed":
            self = .failed
        default:
            self = .idle
        }
    }
}

/// What a read says of the window beside its rows.
struct SidecarListEdges: Equatable {
    /// in the whole list, nil where the sdk doesn't know
    var totalCount: Int?
    var hasOlder = false
    var hasNewer = false
    var older = SidecarEdgeState.idle
    var newer = SidecarEdgeState.idle
}

/// One change of a row's streamed text.
struct SidecarTextEdit: Equatable {
    enum Kind: Equatable {
        case append
        case replace
        case drop
    }

    let key: String
    let kind: Kind
    var text = ""
}

struct SidecarRows<Row: SidecarRow> {
    private(set) var rows: [Row] = []
    private(set) var texts: [String: String] = [:]
    private(set) var edges = SidecarListEdges()

    /// Applies one read. `added` is the row at an index of the read's own
    /// rows, which holds only the rows the edits add. False when the read
    /// doesn't fit what is held, which then stays as it was: the caller reads
    /// the whole window again.
    mutating func apply(
        reset: Bool,
        edits: [SidecarRowEdit],
        count: Int,
        edges: SidecarListEdges,
        added: (Int) -> Row?
    ) -> Bool {
        var next = reset ? [] : rows
        var addedIndex = 0
        for edit in edits {
            guard 0 <= edit.start, 0 <= edit.removed, 0 <= edit.added, edit.added <= count,
                  edit.start <= next.count, edit.removed <= next.count - edit.start else {
                return false
            }
            var replacement: [Row] = []
            replacement.reserveCapacity(edit.added)
            for index in addedIndex..<(addedIndex + edit.added) {
                guard let row = added(index) else { return false }
                replacement.append(row)
            }
            addedIndex += edit.added
            next.replaceSubrange(edit.start..<(edit.start + edit.removed), with: replacement)
        }
        guard next.count == count else { return false }
        rows = next
        if reset {
            texts = [:]
        }
        self.edges = edges
        return true
    }

    mutating func apply(texts edits: [SidecarTextEdit]) {
        for edit in edits {
            switch edit.kind {
            case .append:
                texts[edit.key, default: ""] += edit.text
            case .replace:
                texts[edit.key] = edit.text
            case .drop:
                texts[edit.key] = nil
            }
        }
    }
}

extension SidecarRows {
    /// The same window without the rows that the app can't draw, such as a kind
    /// that a newer sdk names. For the drawing alone: the next read's edits
    /// count from every row.
    func showing(_ isShown: (Row) -> Bool) -> SidecarRows {
        var next = self
        next.rows = rows.filter(isShown)
        return next
    }
}

extension SidecarRows: Equatable {
    /// By the rows' keys and versions, never their content.
    static func == (left: SidecarRows, right: SidecarRows) -> Bool {
        left.edges == right.edges && left.texts == right.texts
            && left.rows.elementsEqual(right.rows) { $0.id == $1.id && $0.version == $1.version }
    }
}
