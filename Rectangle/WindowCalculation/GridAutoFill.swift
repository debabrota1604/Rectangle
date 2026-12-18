/// GridAutoFill.swift

import CoreGraphics

/// Geometry for the "next free grid cell" action: divides a display's visible
/// frame into a grid of equal cells and picks the first cell no other window
/// sits in, so that opening windows one after another fills the display.
///
/// All frames use AppKit coordinates (origin at the bottom left), like the rest
/// of the window calculations. Cells are numbered row by row from the top left.
enum GridAutoFill {

    /// Largest grid dimension accepted from preferences.
    static let maximumDimension = 16

    /// A window counts as sitting in a cell only when it is not much larger than
    /// the cell, so a maximized or half-screen window behind the grid does not
    /// block every cell it covers.
    static let maximumOccupantAreaRatio: CGFloat = 2

    struct Grid: Equatable {
        let columns: Int
        let rows: Int

        var cellCount: Int { columns * rows }

        /// A grid from the preferred dimensions, clamped to 1...maximumDimension.
        /// On a portrait display a wide grid is turned on its side, as the
        /// built-in eighths are: 4 columns by 2 rows becomes 2 columns by 4 rows.
        init(columns: Int, rows: Int, visibleFrame: CGRect) {
            let columns = min(max(1, columns), GridAutoFill.maximumDimension)
            let rows = min(max(1, rows), GridAutoFill.maximumDimension)
            if visibleFrame.height > visibleFrame.width, columns > rows {
                self.columns = rows
                self.rows = columns
            } else {
                self.columns = columns
                self.rows = rows
            }
        }

        func column(of index: Int) -> Int { index % columns }
        func row(of index: Int) -> Int { index / columns }
    }

    /// The frame of a cell. Boundaries are floored, as in the fixed eighths, so
    /// neighbouring cells share edges exactly and never overlap.
    static func cellRect(_ index: Int, grid: Grid, visibleFrame: CGRect) -> CGRect {
        let column = CGFloat(grid.column(of: index))
        let row = CGFloat(grid.row(of: index))
        let columns = CGFloat(grid.columns)
        let rows = CGFloat(grid.rows)

        let left = floor(visibleFrame.width * column / columns)
        let right = floor(visibleFrame.width * (column + 1) / columns)
        let topOffset = floor(visibleFrame.height * row / rows)
        let bottomOffset = floor(visibleFrame.height * (row + 1) / rows)

        return CGRect(x: visibleFrame.minX + left,
                      y: visibleFrame.maxY - bottomOffset,
                      width: right - left,
                      height: bottomOffset - topOffset)
    }

    /// The cell a window sits in: the one holding the window's centre, provided
    /// the window is no more than `maximumOccupantAreaRatio` times a cell's area.
    static func occupiedCell(by windowFrame: CGRect, grid: Grid, visibleFrame: CGRect) -> Int? {
        guard !windowFrame.isNull, !windowFrame.isEmpty, grid.cellCount > 0 else { return nil }

        let cellArea = (visibleFrame.width / CGFloat(grid.columns)) * (visibleFrame.height / CGFloat(grid.rows))
        guard cellArea > 0,
              windowFrame.width * windowFrame.height <= cellArea * maximumOccupantAreaRatio
        else { return nil }

        let center = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
        return (0..<grid.cellCount).first { index in
            let cell = cellRect(index, grid: grid, visibleFrame: visibleFrame)
            // Half-open on the right and bottom so a centre on a shared edge
            // belongs to exactly one cell.
            return center.x >= cell.minX && center.x < cell.maxX
                && center.y > cell.minY && center.y <= cell.maxY
        }
    }

    /// The number of windows sitting in each cell.
    static func occupancy(of windowFrames: [CGRect], grid: Grid, visibleFrame: CGRect) -> [Int] {
        var counts = Array(repeating: 0, count: grid.cellCount)
        for frame in windowFrames {
            if let index = occupiedCell(by: frame, grid: grid, visibleFrame: visibleFrame) {
                counts[index] += 1
            }
        }
        return counts
    }

    /// The first empty cell, or, when every cell holds a window, the first of
    /// the cells holding the fewest, so extra windows spread out evenly.
    static func chooseCell(otherWindowFrames: [CGRect], grid: Grid, visibleFrame: CGRect) -> Int {
        let counts = occupancy(of: otherWindowFrames, grid: grid, visibleFrame: visibleFrame)
        guard let fewest = counts.min() else { return 0 }
        return counts.firstIndex(of: fewest) ?? 0
    }

    /// Which sides of a cell border another cell rather than the display edge.
    static func neighbouringSides(of index: Int, grid: Grid) -> (left: Bool, right: Bool, top: Bool, bottom: Bool) {
        let column = grid.column(of: index)
        let row = grid.row(of: index)
        return (left: column > 0,
                right: column < grid.columns - 1,
                top: row > 0,
                bottom: row < grid.rows - 1)
    }
}
