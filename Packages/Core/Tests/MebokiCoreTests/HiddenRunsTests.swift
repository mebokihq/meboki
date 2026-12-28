import Foundation
import Testing
@testable import MebokiCore

/// List labels taken out of Google Docs' hidden copy, as Chrome reports it (probed 2026-12-28).
@Suite struct HiddenRunsTests {
    static let real = "Intro 😀 line:\n1. The recorder\na. Start 😀 now.\nb. Upload.\n\n2. The meter."
    static let leaves: [HiddenRuns.Leaf] = [
        .init("Intro 😀 line:"), .init("1. ", isLabel: true), .init("The recorder"),
        .init("a. ", isLabel: true), .init("Start 😀 now."), .init("b. ", isLabel: true), .init("Upload."),
        .init("2. ", isLabel: true), .init("The meter."),
    ]

    static func map() throws -> HiddenRuns {
        HiddenRuns(real: real, runs: try #require(HiddenRuns.labelRanges(leaves: leaves, in: real)))
    }

    @Test func noRunsIsTheIdentity() {
        let m = HiddenRuns(real: "One 😀.\nTwo.", runs: [])
        #expect(m.text == m.real)
        for a in 0...12 {
            for l in 0...(12 - a) {
                let r = NSRange(location: a, length: l)
                #expect(m.toReal(r) == r)
                #expect(m.toText(r) == r)
                #expect(m.writable(r))
            }
        }
        #expect(m.toReal(NSRange(location: 5, length: 20)) == nil)
    }

    @Test func labelsLeaveTheText() throws {
        #expect(try Self.map().text == "Intro 😀 line:\nThe recorder\nStart 😀 now.\nUpload.\n\nThe meter.")
    }

    @Test func labelAtTheVeryStart() {
        let m = HiddenRuns(real: "1. Hello", runs: [NSRange(location: 0, length: 3)])
        #expect(m.text == "Hello")
        #expect(m.toReal(NSRange(location: 0, length: 5)) == NSRange(location: 3, length: 5))
        // An insertion at the item's start goes after its label.
        #expect(m.toReal(NSRange(location: 0, length: 0)) == NSRange(location: 3, length: 0))
        #expect(m.toText(NSRange(location: 1, length: 0)) == NSRange(location: 0, length: 0))
    }

    @Test func wordsMapToTheSameWords() throws {
        let m = try Self.map()
        let text = m.text as NSString, real = m.real as NSString
        for word in ["Intro", "😀 line", "recorder", "Start 😀", "now.", "Upload.", "meter"] {
            let r = try #require(m.toReal(text.range(of: word)))
            #expect(real.substring(with: r) == word)
            #expect(m.writable(text.range(of: word)))
        }
    }

    @Test func everyRangeComesBack() throws {
        let m = try Self.map()
        let n = (m.text as NSString).length
        for a in 0...n {
            for l in 0...(n - a) {
                let r = NSRange(location: a, length: l)
                #expect(m.toReal(r).flatMap(m.toText) == r)
            }
        }
    }

    @Test func aRangeOverALabelIsNotWritable() throws {
        let m = try Self.map()
        let text = m.text as NSString
        #expect(!m.writable(text.range(of: "recorder\nStart")))
        // Up to the line break before a label, or from an item's first character: fine.
        #expect(m.writable(text.range(of: "recorder\n")))
        #expect(m.writable(text.range(of: "Start")))
        // Two lines with no label between them.
        #expect(m.writable(text.range(of: "Upload.\n\n")))
        #expect(!m.writable(NSRange(location: 0, length: text.length + 1)))
    }

    @Test func aSelectionOverLabelsLosesOnlyThem() throws {
        let m = try Self.map()
        let whole = NSRange(location: 0, length: (m.real as NSString).length)
        #expect(m.toText(whole) == NSRange(location: 0, length: (m.text as NSString).length))
    }

    @Test func labelsWithoutASpaceAndEmptyItems() throws {
        // "1)" lists have no space after the label; an empty item is only its label and a line break.
        let real = "1)One\na)\n\nEnd"
        let runs = try #require(HiddenRuns.labelRanges(
            leaves: [.init("1)", isLabel: true), .init("One"), .init("a)", isLabel: true), .init("\n"), .init("End")],
            in: real))
        #expect(runs == [NSRange(location: 0, length: 2), NSRange(location: 6, length: 2)])
        #expect(HiddenRuns(real: real, runs: runs).text == "One\n\n\nEnd")
    }

    @Test func leavesThatDontLineUpGiveNothing() {
        let label = HiddenRuns.Leaf("1. ", isLabel: true)
        // Text no leaf covers, a label in the middle of a line, a missing leaf at the end.
        #expect(HiddenRuns.labelRanges(leaves: [label, .init("One")], in: "Zero 1. One") == nil)
        #expect(HiddenRuns.labelRanges(leaves: [.init("Zero "), label, .init("One")], in: "Zero 1. One") == nil)
        #expect(HiddenRuns.labelRanges(leaves: [label, .init("One")], in: "1. One\nTwo") == nil)
        // No labels: nothing to line up.
        #expect(HiddenRuns.labelRanges(leaves: [.init("x")], in: "Other") == [])
    }

    /// The strings Chrome gave for the test document's paragraphs, with an empty item and two blank lines.
    @Test func paragraphsLineUpAcrossListsAndBlankLines() throws {
        let strings = ["Roll Out", "In review:", "1. The recorder", "b. Upload.", "c. \n", "\n", "\n", "2. The meter."]
        let real = "Roll Out\nIn review:\n1. The recorder\nb. Upload.\nc. \n\n\n2. The meter."
        let ranges = try #require(HiddenRuns.paragraphRanges(strings, in: real))
        #expect(ranges.map { (real as NSString).substring(with: $0) } == strings)
        #expect(HiddenRuns.paragraphRanges(["A", "B"], in: "A\n\nB") == nil)
        #expect(HiddenRuns.paragraphRanges(["A"], in: "A\nB") == nil)
    }

    @Test func contentLeavesTheLabelOut() throws {
        let m = try Self.map()
        let p = (m.real as NSString).range(of: "b. Upload.")
        #expect((m.real as NSString).substring(with: m.content(of: p)) == "Upload.")
        let plain = NSRange(location: 0, length: 5)
        #expect(m.content(of: plain) == plain)
    }
}
