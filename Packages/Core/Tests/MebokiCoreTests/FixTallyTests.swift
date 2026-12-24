import Foundation
import Testing
@testable import MebokiCore

@Suite struct FixTallyTests {
    @Test func addsAndTotals() {
        let t = FixTally().adding([.grammar, .spelling, .grammar]).adding([.punctuation])
        #expect(t.total == 4)
        #expect(t.count(.grammar) == 2)
        #expect(t.count(.clarity) == 0)
        #expect(FixTally().isEmpty)
        #expect(FixTally().adding([]).isEmpty)
    }

    @Test func dropsZeroCounts() {
        let t = FixTally([.grammar: 0, .spelling: 3])
        #expect(t.counts == [.spelling: 3])
        #expect(t == FixTally([.spelling: 3]))
    }

    @Test func topLargestFirstTiesInCategoryOrder() {
        let t = FixTally([.grammar: 61, .spelling: 52, .punctuation: 30, .clarity: 2])
        #expect(t.top(3).map(\.category) == [.grammar, .spelling, .punctuation])
        #expect(t.top(3).map(\.count) == [61, 52, 30])
        // Ties keep FixCategory order: spelling, grammar, clarity, punctuation, rewrite.
        let tie = FixTally([.punctuation: 5, .grammar: 5, .spelling: 5, .rewrite: 9])
        #expect(tie.top(3).map(\.category) == [.rewrite, .spelling, .grammar])
        #expect(FixTally([.grammar: 1]).top(3).count == 1)
        #expect(FixTally().top(3).isEmpty)
    }

    @Test func jsonRoundTrip() {
        let t = FixTally([.grammar: 61, .spelling: 52, .rewrite: 1])
        #expect(t.json == #"{"grammar":61,"rewrite":1,"spelling":52}"#)
        #expect(FixTally(json: t.json) == t)
        #expect(FixTally(json: "{}") == FixTally())
    }

    @Test func jsonKeepsWhatItKnows() {
        let t = FixTally(json: #"{"grammar":4,"style":9,"spelling":-2,"clarity":"x","punctuation":3}"#)
        #expect(t == FixTally([.grammar: 4, .punctuation: 3]))
        #expect(FixTally(json: "not json") == nil)
        #expect(FixTally(json: "[1,2]") == nil)
    }

    @Test func threshold() {
        #expect(!ValueCount.shows(nil))
        #expect(!ValueCount.shows(FixTally([.grammar: 9])))
        #expect(ValueCount.shows(FixTally([.grammar: 9, .spelling: 1])))
        #expect(ValueCount.shows(FixTally([.grammar: 143])))
    }
}
