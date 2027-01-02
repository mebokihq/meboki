import Foundation

/// Where to click in a selected table cell to open its text (`PagesSelection`, app target).
public enum SelectedCell {
    /// Just inside the bottom right corner: away from a link or a control in the middle of the cell. Nil for a
    /// cell too small to hit without touching its neighbour.
    public static func clickPoint(in cell: CGRect) -> CGPoint? {
        guard cell.minX.isFinite, cell.minY.isFinite, cell.width.isFinite, cell.height.isFinite,
              cell.width >= 16, cell.height >= 12 else { return nil }
        return CGPoint(x: cell.maxX - 6, y: cell.maxY - 5)
    }
}
