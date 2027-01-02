import Foundation
import Testing
@testable import MebokiCore

@Suite struct SelectedCellTests {
    @Test func clicksInsideTheBottomRightCorner() {
        let cell = CGRect(x: 332, y: 379, width: 196, height: 32)
        #expect(SelectedCell.clickPoint(in: cell) == CGPoint(x: 522, y: 406))
        // A display left of or above the main one has negative coordinates.
        let other = CGRect(x: -900, y: -461, width: 100, height: 22)
        #expect(SelectedCell.clickPoint(in: other) == CGPoint(x: -806, y: -444))
    }

    @Test func refusesTinyOrBrokenCells() {
        #expect(SelectedCell.clickPoint(in: CGRect(x: 0, y: 0, width: 10, height: 22)) == nil)
        #expect(SelectedCell.clickPoint(in: CGRect(x: 0, y: 0, width: 100, height: 8)) == nil)
        #expect(SelectedCell.clickPoint(in: CGRect(x: CGFloat.infinity, y: CGFloat.infinity, width: 0, height: 0)) == nil)
    }
}
