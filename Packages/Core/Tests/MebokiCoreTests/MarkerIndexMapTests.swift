import Foundation
import Testing
@testable import MebokiCore

/// WebKit's count as probed on macOS 27.3: labels are in the text, not in the indexes.
private struct FakeWebArea {
    var text = ""
    /// Text offset of every index (the start of an item is before its label), nil inside an emoji.
    var prefixes: [Int?] = []

    /// Lines as (label, content).
    init(_ lines: [(String, String)]) {
        for (n, line) in lines.enumerated() {
            if n > 0 { prefixes.append(text.utf16.count); text += "\n" }
            var before: Int? = text.utf16.count
            text += line.0
            for c in line.1 {
                for u in 0..<c.utf16.count { prefixes.append(u == 0 ? before ?? text.utf16.count : nil); before = nil }
                text += String(c)
            }
        }
        prefixes.append(text.utf16.count)
    }

    var end: Int { prefixes.count - 1 }
    var map: MarkerIndexMap? { MarkerIndexMap(length: text.utf16.count, end: end) }
    func prefix(_ i: Int) -> Int? { prefixes.indices.contains(i) ? prefixes[i] : nil }
    /// The content WebKit has at `r`, without labels.
    func content(_ r: NSRange, _ lines: [(String, String)]) -> String {
        (lines.map(\.1).joined(separator: "\n") as NSString).substring(with: r)
    }
}

/// The map behind a reference: the test macros can't call its mutating functions.
private final class Lookup {
    var map: MarkerIndexMap
    init(_ map: MarkerIndexMap) { self.map = map }
    func index(at o: Int, prefix: MarkerIndexMap.Prefix) -> Int? { map.index(at: o, prefix: prefix) }
    func indexes(of r: NSRange, prefix: MarkerIndexMap.Prefix) -> NSRange? { map.indexes(of: r, prefix: prefix) }
    func measurable(_ r: NSRange, prefix: MarkerIndexMap.Prefix) -> NSRange? { map.measurable(r, prefix: prefix) }
    func labelLength(before o: Int, prefix: MarkerIndexMap.Prefix) -> Int { map.labelLength(before: o, prefix: prefix) }
    func offset(of i: Int, afterLabel: Bool, prefix: MarkerIndexMap.Prefix) -> Int? {
        map.offset(of: i, afterLabel: afterLabel, prefix: prefix)
    }
}

@Suite struct MarkerIndexMapTests {
    static let mail: [(String, String)] = [
        ("", "Hi All,"), ("", ""), ("", "you:"), ("1. ", "Click on the wheel"), ("2. ", "Go to Password"), ("10. ", "Fill 😀 it"),
        ("", ""), ("", "forwarded to their gmail or whatever"), ("• ", "😀 first"), ("◦ ", "b"), ("iv. ", "last one"), ("", "1. typed"),
    ]

    @Test func everyWordIsFoundWhereItIs() throws {
        let area = FakeWebArea(Self.mail)
        let map = Lookup(try #require(area.map))
        let ns = area.text as NSString
        for word in ["Hi", "you", "Click", "wheel", "Go", "Password", "Fill", "😀 it", "gmail", "whatever", "😀 first", "b", "last", "one", "1. typed"] {
            let r = ns.range(of: word, options: word == "b" ? .backwards : [])
            let got = try #require(map.indexes(of: r, prefix: area.prefix), "\(word)")
            #expect(area.content(got, Self.mail) == word)
        }
    }

    @Test func aLabelCantBeSelectedOnlyMeasured() throws {
        let area = FakeWebArea(Self.mail)
        let map = Lookup(try #require(area.map))
        let ns = area.text as NSString
        let label = ns.range(of: "10. ")
        #expect(map.indexes(of: label, prefix: area.prefix) == nil)
        #expect(map.indexes(of: ns.range(of: "10. Fill"), prefix: area.prefix) == nil)
        #expect(map.indexes(of: ns.range(of: "wheel\n2. Go"), prefix: area.prefix) == nil)
        #expect(map.index(at: label.location + 1, prefix: area.prefix) == nil)
        let m = try #require(map.measurable(NSRange(location: label.location, length: 1), prefix: area.prefix))
        #expect(area.content(m, Self.mail) == "F")
    }

    @Test func caretAtAnItemStartIsAfterTheLabel() throws {
        let area = FakeWebArea(Self.mail)
        let map = Lookup(try #require(area.map))
        let ns = area.text as NSString
        let go = ns.range(of: "Go to").location
        let i = try #require(map.index(at: go, prefix: area.prefix))
        #expect(map.offset(of: i, afterLabel: true, prefix: area.prefix) == go)
        #expect(map.offset(of: i, afterLabel: false, prefix: area.prefix) == go - 3)
        #expect(map.offset(of: area.end, afterLabel: true, prefix: area.prefix) == ns.length)
    }

    @Test func noListNeedsNoMap() {
        #expect(FakeWebArea([("", "Hi"), ("", "1. typed")]).map == nil)
    }

    /// A long thread: a few questions for the first word, none for its neighbours after the last list.
    @Test func asksLittle() throws {
        let lines = [("1. ", "one"), ("2. ", "two")] + (0..<600).map { ("", "Line \($0) of the thread.") }
        let area = FakeWebArea(lines)
        let map = Lookup(try #require(area.map))
        var asked = 0
        let prefix: MarkerIndexMap.Prefix = { asked += 1; return area.prefix($0) }
        let ns = area.text as NSString
        #expect(map.indexes(of: ns.range(of: "Line 7 "), prefix: prefix) != nil)
        #expect(asked <= 12)
        asked = 0
        #expect(map.indexes(of: ns.range(of: "Line 500"), prefix: prefix) != nil)
        #expect(asked == 0)
    }

    @Test func labelsAreKnownByTheCountNotTheLook() throws {
        let area = FakeWebArea(Self.mail)
        let map = Lookup(try #require(area.map))
        let ns = area.text as NSString
        func label(_ word: String) -> Int { map.labelLength(before: ns.range(of: word).location, prefix: area.prefix) }
        #expect(label("Click") == 3)
        #expect(label("Fill") == 4)
        #expect(label("😀 first") == 2)
        #expect(label("last") == 4)
        #expect(label("typed") == 0)
        #expect(label("whatever") == 0)
        #expect(label("Hi") == 0)
    }

    @Test func noAnswerIsNoIndex() throws {
        let map = Lookup(try #require(MarkerIndexMap(length: 50, end: 40)))
        #expect(map.index(at: 20, prefix: { _ in nil }) == nil)
    }
}
