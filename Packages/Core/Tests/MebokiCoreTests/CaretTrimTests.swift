import Foundation
import Testing
@testable import MebokiCore

/// Numbers measured in Pages 12.1 (2027-01-02), written with y up as the app uses them.
@Suite struct CaretTrimTests {
    private func caret(_ y: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: 10, y: y, width: 1, height: h) }
    private func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minY - b.minY) < 0.01 && abs(a.height - b.height) < 0.01 && a.minX == b.minX && a.width == b.width
    }
    private let word = CGRect(x: 10, y: 100, width: 40, height: 20)

    @Test func dropsTheSpaceAfterAParagraph() {
        #expect(CaretTrim.trim(word, to: [caret(106, 14)]) == CGRect(x: 10, y: 106, width: 40, height: 14))
    }

    @Test func dropsSpaceAboveAndBelow() {
        let heading = CGRect(x: 10, y: 100, width: 220, height: 43)
        #expect(CaretTrim.trim(heading, to: [caret(106, 24)]) == CGRect(x: 10, y: 106, width: 220, height: 24))
    }

    @Test func coversTheBiggestFontInTheWord() {
        // The caret before the word is still in the small font of the text before it.
        let line = CGRect(x: 10, y: 100, width: 60, height: 35)
        #expect(near(CaretTrim.trim(line, to: [caret(109.7, 11), caret(106.7, 29)]), CGRect(x: 10, y: 106.7, width: 60, height: 28.3)))
    }

    @Test func neverGrowsALine() {
        let line = CGRect(x: 10, y: 100, width: 40, height: 13.7)
        #expect(near(CaretTrim.trim(line, to: [caret(99.7, 14)]), line))
    }

    @Test func ignoresCaretsOnOtherLines() {
        #expect(CaretTrim.trim(word, to: [caret(80, 14), caret(126, 14)]) == word)
        #expect(CaretTrim.trim(word, to: [caret(80, 14), caret(106, 14)]).minY == 106)
        #expect(CaretTrim.trim(word, to: []) == word)
    }

    @Test func knowsAWholePageFromACharacter() {
        let page = CGRect(x: 886, y: 20, width: 602, height: 910)
        #expect(CaretTrim.fills(page, page))
        #expect(!CaretTrim.fills(CGRect(x: 886, y: 20, width: 9, height: 20), page))
        // A table cell or a small box that one letter nearly fills.
        #expect(!CaretTrim.fills(CGRect(x: 0, y: 0, width: 18, height: 20), CGRect(x: 0, y: 0, width: 18, height: 20)))
    }
}
