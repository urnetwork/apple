//
//  SidecarRowsTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * How a read of an sdk list lands on the rows the app holds: splices in
 * order, a reset, streamed text, and a read that doesn't fit.
 */
struct SidecarRowsTests {

    private struct Row: SidecarRow, Equatable {
        let id: String
        var version: Int64 = 1
    }

    private func rows(_ ids: String) -> [Row] {
        ids.map { Row(id: String($0)) }
    }

    private func held(_ ids: String) -> SidecarRows<Row> {
        var held = SidecarRows<Row>()
        let added = rows(ids)
        let fits = held.apply(
            reset: true, edits: [SidecarRowEdit(start: 0, removed: 0, added: added.count)],
            count: added.count, edges: SidecarListEdges()
        ) { added[$0] }
        #expect(fits)
        return held
    }

    private func apply(_ held: inout SidecarRows<Row>, _ edits: [(Int, Int, Int)], _ ids: String, count: Int) -> Bool {
        let added = rows(ids)
        return held.apply(
            reset: false, edits: edits.map { SidecarRowEdit(start: $0.0, removed: $0.1, added: $0.2) },
            count: count, edges: SidecarListEdges()
        ) { $0 < added.count ? added[$0] : nil }
    }

    @Test func editsApplyInOrderEachOnWhatTheLastLeft() {
        var held = held("abcd")
        // older rows in front, one replaced, the newest at the end
        #expect(apply(&held, [(0, 0, 2), (3, 1, 1), (6, 0, 1)], "xyBe", count: 7))
        #expect(held.rows.map(\.id).joined() == "xyaBcde")
        #expect(apply(&held, [(0, 2, 0)], "", count: 5))
        #expect(held.rows.map(\.id).joined() == "aBcde")
    }

    @Test func aReadThatDoesNotFitChangesNothing() {
        for (edits, ids, count) in [
            ([(5, 0, 1)], "x", 4), ([(0, 4, 0)], "", 0), ([(0, -1, 0)], "", 3), ([(-1, 0, 1)], "x", 4),
            ([(0, 0, 2)], "x", 5), ([(0, 0, 1)], "x", 9), ([(1, Int.max, 0)], "", 3),
        ] {
            var held = held("abc")
            #expect(!apply(&held, edits, ids, count: count))
            #expect(held.rows.map(\.id).joined() == "abc")
        }
    }

    @Test func aResetReplacesTheWindowAndItsText() {
        var held = held("abc")
        held.apply(texts: [SidecarTextEdit(key: "a", kind: .append, text: "old")])
        let added = rows("z")
        let edges = SidecarListEdges(totalCount: 9, hasOlder: true, older: .failed)
        #expect(held.apply(reset: true, edits: [SidecarRowEdit(start: 0, removed: 0, added: 1)], count: 1, edges: edges) { added[$0] })
        #expect(held.rows.map(\.id) == ["z"])
        #expect(held.texts.isEmpty)
        #expect(held.edges == edges)
    }

    @Test func streamedTextGrowsIsReplacedAndGoes() {
        var held = held("ab")
        held.apply(texts: [
            SidecarTextEdit(key: "a", kind: .append, text: "Hel"), SidecarTextEdit(key: "a", kind: .append, text: "lo"),
            SidecarTextEdit(key: "b", kind: .replace, text: "one"), SidecarTextEdit(key: "b", kind: .replace, text: "two"),
        ])
        #expect(held.texts == ["a": "Hello", "b": "two"])
        held.apply(texts: [SidecarTextEdit(key: "a", kind: .drop)])
        #expect(held.texts == ["b": "two"])
    }

    @Test func listsAreEqualByKeyAndVersion() {
        let left = held("ab")
        var right = held("ab")
        #expect(left == right)
        let changed = [Row(id: "b", version: 2)]
        #expect(right.apply(reset: false, edits: [SidecarRowEdit(start: 1, removed: 1, added: 1)], count: 2, edges: SidecarListEdges()) { changed[$0] })
        #expect(left != right)
    }

    @Test func anEdgeTheAppDoesNotKnowIsIdle() {
        #expect(SidecarEdgeState(name: "loading") == .loading)
        #expect(SidecarEdgeState(name: "failed") == .failed)
        #expect(SidecarEdgeState(name: "later") == .idle)
    }
}
