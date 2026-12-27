//
//  FileGridLayout.swift
//  URnetwork
//
//  Where the rows and columns of a sheet stand on the screen: the names above,
//  the numbers at the left, the frozen ones after them, and the rest as far as
//  it was scrolled. Only places are worked out here, never what is in a cell.
//

import Foundation

enum FileGridStep: Equatable {
    case up, down, left, right
}

struct FileGridLayout: Equatable {
    /// of a row, and of the names above
    let rowHeight: CGFloat
    /// of the row numbers
    let headWidth: CGFloat
    /// where each column begins, and the end of the last. Hidden ones have no width
    let lefts: [CGFloat]
    let rowCount: Int
    let frozenRowCount: Int
    let frozenColumnCount: Int

    var columnCount: Int { lefts.count - 1 }

    /// `letter` is how wide a letter is; a column has at least 48 and at most
    /// 60 % of `width`.
    init(_ grid: FileDocument.Grid, rowHeight: CGFloat, letter: CGFloat, size: CGSize) {
        self.rowHeight = rowHeight
        rowCount = max(grid.rowCount, 0)
        headWidth = max(48, CGFloat(String(rowCount).count) * letter + 2 * KitSpace.s)
        let widest = max(48, size.width * 0.6)
        var lefts: [CGFloat] = [0]
        lefts.reserveCapacity(grid.columnCount + 1)
        for index in 0..<max(grid.columnCount, 0) {
            let column = grid.columns.indices.contains(index) ? grid.columns[index] : nil
            let width = column?.isHidden == true
                ? 0 : min(max(CGFloat(column?.width ?? 10) * letter + 2 * KitSpace.s, 48), widest)
            lefts.append((lefts.last ?? 0) + width)
        }
        self.lefts = lefts
        // frozen parts that would fill the screen would hide the rest for good
        let rows = min(max(grid.frozenRowCount, 0), rowCount)
        frozenRowCount = CGFloat(rows + 1) * rowHeight <= size.height * 0.6 ? rows : 0
        let columns = min(max(grid.frozenColumnCount, 0), lefts.count - 1)
        frozenColumnCount = headWidth + lefts[columns] <= size.width * 0.75 ? columns : 0
    }

    /// Of everything, with the names and the numbers.
    var size: CGSize {
        CGSize(width: headWidth + (lefts.last ?? 0), height: CGFloat(rowCount + 1) * rowHeight)
    }

    /// Where the part that scrolls begins.
    var corner: CGPoint {
        CGPoint(x: headWidth + lefts[frozenColumnCount], y: CGFloat(frozenRowCount + 1) * rowHeight)
    }

    /// The place of cells on the screen, once `offset` was scrolled.
    func box(row: Int, column: Int, rowCount: Int = 1, columnCount: Int = 1, offset: CGPoint) -> CGRect {
        let column = min(max(column, 0), self.columnCount)
        let end = min(column + max(columnCount, 1), self.columnCount)
        let left = headWidth + lefts[column] - (column < frozenColumnCount ? 0 : offset.x)
        let top = CGFloat(row + 1) * rowHeight - (row < frozenRowCount ? 0 : offset.y)
        return CGRect(
            x: left, y: top, width: lefts[end] - lefts[column], height: CGFloat(max(rowCount, 1)) * rowHeight
        )
    }

    /// The cell under a point of the screen, nil on the names and the numbers.
    func place(at point: CGPoint, offset: CGPoint) -> FileGridPlace? {
        guard headWidth <= point.x, rowHeight <= point.y else { return nil }
        let y = point.y - rowHeight + (point.y < corner.y ? 0 : offset.y)
        let x = point.x - headWidth + (point.x < corner.x ? 0 : offset.x)
        let row = Int(y / rowHeight)
        guard row < rowCount, let column = column(at: x) else { return nil }
        return FileGridPlace(row: row, column: column)
    }

    /// The last column that begins at or before `x`, by halves: a sheet can have
    /// thousands.
    private func column(at x: CGFloat) -> Int? {
        guard 0 <= x, x < lefts.last ?? 0 else { return nil }
        var low = 0
        var high = columnCount
        while 1 < high - low {
            let middle = (low + high) / 2
            if lefts[middle] <= x { low = middle } else { high = middle }
        }
        return low
    }

    /// The rows and columns in sight that scroll.
    func seen(offset: CGPoint, size: CGSize) -> (rows: Range<Int>, columns: Range<Int>) {
        guard 0 < rowHeight, corner.y < size.height, corner.x < size.width else { return (0..<0, 0..<0) }
        let top = min(max(Int((corner.y - rowHeight + offset.y) / rowHeight), frozenRowCount), rowCount)
        let bottom = min(max(Int((size.height - rowHeight + offset.y) / rowHeight) + 1, top), rowCount)
        let right = lefts.last ?? 0
        let first = column(at: min(max(corner.x - headWidth + offset.x, 0), max(right - 1, 0))) ?? frozenColumnCount
        let left = min(max(first, frozenColumnCount), columnCount)
        let last = column(at: min(max(size.width - headWidth + offset.x, 0), max(right - 1, 0))) ?? columnCount - 1
        return (top..<bottom, left..<max(min(last + 1, columnCount), left))
    }

    /// The cell that a selection is drawn on to with the keys, and the same one at
    /// the edge. A hidden column is stepped over.
    func next(_ step: FileGridStep, from place: FileGridPlace) -> FileGridPlace {
        switch step {
        case .up: return FileGridPlace(row: max(place.row - 1, 0), column: place.column)
        case .down: return FileGridPlace(row: min(place.row + 1, max(rowCount - 1, 0)), column: place.column)
        case .left: return FileGridPlace(row: place.row, column: shown(from: place.column, by: -1) ?? place.column)
        case .right: return FileGridPlace(row: place.row, column: shown(from: place.column, by: 1) ?? place.column)
        }
    }

    private func shown(from column: Int, by step: Int) -> Int? {
        var next = column + step
        while 0 <= next, next < columnCount {
            if lefts[next] < lefts[next + 1] { return next }
            next += step
        }
        return nil
    }
}

/// From the chosen cell to where the selection was drawn.
struct FileGridSelection: Equatable {
    var from: FileGridPlace
    var to: FileGridPlace

    var row: Int { min(from.row, to.row) }
    var column: Int { min(from.column, to.column) }
    var rowCount: Int { abs(from.row - to.row) + 1 }
    var columnCount: Int { abs(from.column - to.column) + 1 }
}
