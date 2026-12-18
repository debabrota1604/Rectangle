/// GridAutoFillTests.swift

import AppKit
import XCTest
@testable import Rectangle

class GridAutoFillTests: XCTestCase {

    private let landscape = CGRect(x: 0, y: 40, width: 3840, height: 2000)

    private func grid(_ columns: Int, _ rows: Int, _ frame: CGRect? = nil) -> GridAutoFill.Grid {
        GridAutoFill.Grid(columns: columns, rows: rows, visibleFrame: frame ?? landscape)
    }

    private func cells(_ grid: GridAutoFill.Grid, _ frame: CGRect? = nil) -> [CGRect] {
        (0..<grid.cellCount).map { GridAutoFill.cellRect($0, grid: grid, visibleFrame: frame ?? landscape) }
    }

    // MARK: - Grid

    func testPortraitDisplaysTurnAWideGridOnItsSide() {
        let portrait = CGRect(x: 0, y: 0, width: 1000, height: 2000)
        XCTAssertEqual(grid(4, 2, portrait), grid(2, 4))
        XCTAssertEqual(grid(2, 4, portrait).columns, 2)
        XCTAssertEqual(grid(4, 2).columns, 4)
    }

    func testDimensionsAreClamped() {
        let clamped = grid(0, 99)
        XCTAssertEqual(clamped.columns, 1)
        XCTAssertEqual(clamped.rows, GridAutoFill.maximumDimension)
    }

    func testCellsAreNumberedRowByRowFromTheTopLeft() {
        let all = cells(grid(4, 2))
        XCTAssertEqual(all[0], CGRect(x: 0, y: 1040, width: 960, height: 1000))
        XCTAssertEqual(all[3], CGRect(x: 2880, y: 1040, width: 960, height: 1000))
        XCTAssertEqual(all[4], CGRect(x: 0, y: 40, width: 960, height: 1000))
        XCTAssertEqual(all[7], CGRect(x: 2880, y: 40, width: 960, height: 1000))
    }

    func testCellsTileNonDivisibleFramesWithoutGapsOrOverlap() {
        let frame = CGRect(x: 20, y: 40, width: 1003, height: 801)
        let sixths = grid(3, 2, frame)
        let all = cells(sixths, frame)
        XCTAssertEqual(all[0].maxX, all[1].minX)
        XCTAssertEqual(all[1].maxX, all[2].minX)
        XCTAssertEqual(all[0].minY, all[3].maxY)
        XCTAssertEqual(all.reduce(0) { $0 + $1.width * $1.height }, frame.width.rounded(.down) * frame.height.rounded(.down))
    }

    // MARK: - Choosing a cell

    func testWindowsOpenedOneAfterAnotherFillTheGridInOrder() {
        let eighths = grid(4, 2)
        let all = cells(eighths)
        var open = [CGRect]()
        var chosen = [Int]()
        for _ in 0..<8 {
            let index = GridAutoFill.chooseCell(otherWindowFrames: open, grid: eighths, visibleFrame: landscape)
            chosen.append(index)
            open.append(all[index].insetBy(dx: 8, dy: 8))
        }
        XCTAssertEqual(chosen, Array(0..<8))
        XCTAssertEqual(GridAutoFill.chooseCell(otherWindowFrames: open, grid: eighths, visibleFrame: landscape), 0,
                       "A full grid shares out the least used cell, starting from the first")
    }

    func testAnEmptiedCellIsFilledFirst() {
        let sixths = grid(3, 2)
        let all = cells(sixths)
        let open = [all[0], all[1], all[3], all[5]]
        XCTAssertEqual(GridAutoFill.chooseCell(otherWindowFrames: open, grid: sixths, visibleFrame: landscape), 2)
    }

    func testLargeWindowsDoNotBlockCells() {
        let eighths = grid(4, 2)
        let leftHalf = CGRect(x: 0, y: 40, width: 1920, height: 2000)
        XCTAssertEqual(GridAutoFill.chooseCell(otherWindowFrames: [landscape, leftHalf], grid: eighths, visibleFrame: landscape), 0)
    }

    func testAWindowLargerThanItsCellStillClaimsIt() {
        let eighths = grid(4, 2)
        let cell = cells(eighths)[1]
        let oversized = CGRect(x: cell.minX, y: cell.minY - 100, width: 1200, height: 1100)
        XCTAssertEqual(GridAutoFill.occupiedCell(by: oversized, grid: eighths, visibleFrame: landscape), 1)
    }

    func testWindowsOnAnotherDisplayAreIgnored() {
        let eighths = grid(4, 2)
        let elsewhere = CGRect(x: 4000, y: 1040, width: 960, height: 1000)
        XCTAssertNil(GridAutoFill.occupiedCell(by: elsewhere, grid: eighths, visibleFrame: landscape))
    }

    func testNeighbouringSides() {
        let eighths = grid(4, 2)
        let topLeft = GridAutoFill.neighbouringSides(of: 0, grid: eighths)
        XCTAssertEqual([topLeft.left, topLeft.right, topLeft.top, topLeft.bottom], [false, true, false, true])
        let bottomInner = GridAutoFill.neighbouringSides(of: 5, grid: eighths)
        XCTAssertEqual([bottomInner.left, bottomInner.right, bottomInner.top, bottomInner.bottom], [true, true, true, false])
    }
}

class NextFreeGridCellCalculationTests: XCTestCase {

    private let screen = NSScreen.screens[0]
    private var visibleFrame: CGRect { screen.adjustedVisibleFrame(false) }
    private var savedGapSize: Float = 0
    private var savedSkipGapTopEdge = false

    override func setUp() {
        super.setUp()
        savedGapSize = Defaults.gapSize.value
        savedSkipGapTopEdge = Defaults.skipGapTopEdge.enabled
        Defaults.skipGapTopEdge.enabled = false
    }

    override func tearDown() {
        Defaults.gapSize.value = savedGapSize
        Defaults.skipGapTopEdge.enabled = savedSkipGapTopEdge
        super.tearDown()
    }

    private func params(windowId: CGWindowID) -> WindowCalculationParameters {
        WindowCalculationParameters(window: Window(id: windowId, rect: CGRect(x: 0, y: 0, width: 300, height: 300)),
                                    usableScreens: UsableScreens(currentScreen: screen, numScreens: 1),
                                    action: .nextFreeGridCell,
                                    lastAction: nil,
                                    ignoreTodo: false)
    }

    private func cell(_ index: Int, columns: Int = 4, rows: Int = 2) -> CGRect {
        let grid = GridAutoFill.Grid(columns: columns, rows: rows, visibleFrame: visibleFrame)
        return GridAutoFill.cellRect(index, grid: grid, visibleFrame: visibleFrame)
    }

    func testTheActionHasAStableIdentifierAndCanRunOnNewWindows() {
        XCTAssertEqual(WindowAction.nextFreeGridCell.rawValue, 147)
        XCTAssertEqual(WindowAction.nextFreeGridCell.name, "nextFreeGridCell")
        XCTAssertTrue(WindowAction.active.contains(.nextFreeGridCell))
        XCTAssertTrue(WindowCalculationFactory.calculationsByAction[.nextFreeGridCell] is NextFreeGridCellCalculation)
        XCTAssertEqual(NewWindowActionPolicy.action(named: "next-free-grid-cell"), .nextFreeGridCell)
        XCTAssertEqual(NewWindowActionPolicy.action(named: "nextFreeGridCell"), .nextFreeGridCell)
        XCTAssertEqual(BehaviorSettingsViewModel.gridAutoFillNewWindowAction, "next-free-grid-cell")
        let keys = Defaults.array.map(\.key)
        XCTAssertTrue(keys.contains("autoFillGridColumns"), "Grid size must be part of exported config")
        XCTAssertTrue(keys.contains("autoFillGridRows"), "Grid size must be part of exported config")
    }

    func testSkipsCellsHeldByOtherWindows() {
        let taken = [cell(0), cell(1)].enumerated().map {
            NextFreeGridCellCalculation.OtherWindow(id: CGWindowID(100 + $0.offset), frame: $0.element)
        }
        let calculation = NextFreeGridCellCalculation(otherWindows: { _ in taken }, gridSize: { (4, 2) })
        XCTAssertEqual(calculation.calculate(params(windowId: 1))?.rect, cell(2))
    }

    func testUsesTheConfiguredGrid() {
        let calculation = NextFreeGridCellCalculation(otherWindows: { _ in [] }, gridSize: { (3, 2) })
        XCTAssertEqual(calculation.calculate(params(windowId: 1))?.rect, cell(0, columns: 3, rows: 2))
    }

    func testWindowsPlacedInQuickSuccessionGetDifferentCellsBeforeTheyHaveMoved() {
        // The window list still shows nothing in the grid, as when placements are in flight.
        var date = Date(timeIntervalSinceReferenceDate: 0)
        let calculation = NextFreeGridCellCalculation(otherWindows: { _ in [] }, gridSize: { (4, 2) }, now: { date })
        let first = calculation.calculate(params(windowId: 1))?.rect
        let second = calculation.calculate(params(windowId: 2))?.rect
        let third = calculation.calculate(params(windowId: 3))?.rect
        XCTAssertEqual([first, second, third], [cell(0), cell(1), cell(2)])

        date = date.addingTimeInterval(NextFreeGridCellCalculation.reservationLifetime + 0.1)
        XCTAssertEqual(calculation.calculate(params(windowId: 4))?.rect, cell(0), "Claims lapse once placements have settled")
    }

    func testRepeatingOnTheSameWindowDoesNotBlockItsOwnCell() {
        let calculation = NextFreeGridCellCalculation(otherWindows: { _ in [] }, gridSize: { (4, 2) })
        XCTAssertEqual(calculation.calculate(params(windowId: 1))?.rect, cell(0))
        XCTAssertEqual(calculation.calculate(params(windowId: 1))?.rect, cell(0))
    }

    func testAListedWindowWithALiveClaimIsCountedOnce() {
        var listed = [NextFreeGridCellCalculation.OtherWindow]()
        let calculation = NextFreeGridCellCalculation(otherWindows: { _ in listed }, gridSize: { (2, 1) })
        XCTAssertEqual(calculation.calculate(params(windowId: 1))?.rect, cell(0, columns: 2, rows: 1))
        // Window 1 is still listed at its old position, inside cell 1.
        listed = [.init(id: 1, frame: cell(1, columns: 2, rows: 1).insetBy(dx: 20, dy: 20))]
        XCTAssertEqual(calculation.calculate(params(windowId: 2))?.rect, cell(1, columns: 2, rows: 1))
    }

    func testGapsAreHalvedOnlyBetweenNeighbouringCells() {
        Defaults.gapSize.value = 10
        let calculation = NextFreeGridCellCalculation(otherWindows: { _ in [] }, gridSize: { (4, 2) })
        guard var result = calculation.calculate(params(windowId: 1)) else { return XCTFail("No result") }
        XCTAssertEqual(result.gapSharedEdges, [.right, .bottom])

        GapTargetAdjuster().adjust(&result, action: .nextFreeGridCell, windowId: 1)
        let target = cell(0)
        XCTAssertEqual(result.rect.minX, target.minX + 10, "Full gap at the display edge")
        XCTAssertEqual(result.rect.maxY, target.maxY - 10, "Full gap at the display edge")
        XCTAssertEqual(result.rect.maxX, target.maxX - 5, "Half gap next to the neighbouring cell")
        XCTAssertEqual(result.rect.minY, target.minY + 5, "Half gap next to the neighbouring cell")
    }
}
