/// NextFreeGridCellCalculation.swift

import Cocoa

/// Places the window in the first grid cell on its display that no other window
/// sits in (see `GridAutoFill`). The grid is `autoFillGridColumns` by
/// `autoFillGridRows`, 4 by 2 unless changed. Used as the `newWindowAction`,
/// windows fill the display one after another as they open.
class NextFreeGridCellCalculation: WindowCalculation {

    struct OtherWindow {
        let id: CGWindowID
        /// AppKit coordinates.
        let frame: CGRect
    }

    /// How long a chosen cell stays claimed for its window. A window Rectangle
    /// has just placed can still be animating towards its cell, or the app can
    /// be slow to apply the frame, and the window list would report it at its
    /// old position; without the claim, windows opened together would all pick
    /// the same cell.
    static let reservationLifetime: TimeInterval = 1.5

    private struct Reservation {
        let windowId: CGWindowID?
        let frame: CGRect
        let expires: Date
    }

    private let otherWindows: (_ excluding: CGWindowID?) -> [OtherWindow]
    private let gridSize: () -> (columns: Int, rows: Int)
    private let now: () -> Date
    private var reservations = [Reservation]()

    init(otherWindows: @escaping (_ excluding: CGWindowID?) -> [OtherWindow] = NextFreeGridCellCalculation.onScreenWindows,
         gridSize: @escaping () -> (columns: Int, rows: Int) = {
             (Defaults.autoFillGridColumns.value, Defaults.autoFillGridRows.value)
         },
         now: @escaping () -> Date = Date.init) {
        self.otherWindows = otherWindows
        self.gridSize = gridSize
        self.now = now
    }

    override func calculate(_ params: WindowCalculationParameters) -> WindowCalculationResult? {
        guard let placement = placement(params.asRectParams()) else { return nil }

        let date = now()
        reservations.removeAll { $0.expires <= date || ($0.windowId != nil && $0.windowId == params.window.id) }
        reservations.append(Reservation(windowId: params.window.id, frame: placement.rect,
                                        expires: date.addingTimeInterval(Self.reservationLifetime)))

        var result = WindowCalculationResult(rect: placement.rect, screen: params.usableScreens.currentScreen,
                                             resultingAction: params.action)
        result.gapSharedEdges = placement.sharedEdges
        return result
    }

    override func calculateRect(_ params: RectCalculationParameters) -> RectResult {
        RectResult(placement(params)?.rect ?? .null)
    }

    private func placement(_ params: RectCalculationParameters) -> (rect: CGRect, sharedEdges: Edge)? {
        let visibleFrame = params.visibleFrameOfScreen
        guard !visibleFrame.isNull, !visibleFrame.isEmpty else { return nil }

        let size = gridSize()
        let grid = GridAutoFill.Grid(columns: size.columns, rows: size.rows, visibleFrame: visibleFrame)

        let date = now()
        let liveReservations = reservations.filter { $0.expires > date && $0.windowId != params.window.id }
        let reservedIds = Set(liveReservations.compactMap(\.windowId))
        let listed = otherWindows(params.window.id)
            .filter { !reservedIds.contains($0.id) }
            .map(\.frame)

        let index = GridAutoFill.chooseCell(otherWindowFrames: listed + liveReservations.map(\.frame),
                                            grid: grid, visibleFrame: visibleFrame)
        let sides = GridAutoFill.neighbouringSides(of: index, grid: grid)
        var sharedEdges: Edge = .none
        if sides.left { sharedEdges.insert(.left) }
        if sides.right { sharedEdges.insert(.right) }
        if sides.top { sharedEdges.insert(.top) }
        if sides.bottom { sharedEdges.insert(.bottom) }

        return (GridAutoFill.cellRect(index, grid: grid, visibleFrame: visibleFrame), sharedEdges)
    }

    /// Ordinary windows of other apps on the current Spaces, from the window
    /// server's list: one call, with no Accessibility round trip to each app.
    static func onScreenWindows(excluding windowId: CGWindowID?) -> [OtherWindow] {
        let ownPid = ProcessInfo.processInfo.processIdentifier
        return WindowUtil.getWindowList(forceRefresh: true).compactMap { info in
            guard info.level == 0,
                  info.alpha > 0,
                  info.pid != ownPid,
                  info.id != windowId,
                  info.frame.width >= 40, info.frame.height >= 40
            else { return nil }
            return OtherWindow(id: info.id, frame: info.frame.screenFlipped)
        }
    }
}
