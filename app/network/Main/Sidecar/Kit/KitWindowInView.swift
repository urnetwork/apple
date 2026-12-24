//
//  KitWindowInView.swift
//  URnetwork
//
//  Which rows of a windowed list are on the screen. A lazy stack also makes
//  rows ready that nobody sees yet, so this goes by where each of them lies.
//

import Foundation

struct KitWindowInView: Equatable {
    /// in the list's order
    let ids: [String]

    var firstId: String { ids.first ?? "" }
    var lastId: String { ids.last ?? "" }

    /// `frames` are the rows' places in the scroll view, of the ones it holds.
    init(rowIds: [String] = [], frames: [String: CGRect] = [:], viewportHeight: CGFloat = 0) {
        ids = rowIds.filter { id in
            guard let frame = frames[id] else { return false }
            return 0 < frame.maxY && frame.minY < viewportHeight
        }
    }
}
