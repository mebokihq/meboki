import Foundation
import Testing
@testable import MebokiCore

@Suite struct QuotedParagraphsTests {
    let reply = "Hi Ann, I has read it.\n\n\nOn 28 Dec, Ann wrote:\n\nThis are my old text.\nAn answer in between.\nDeeper quote."
    let quotes: Set<String> = ["On 28 Dec, Ann wrote:", "This are my old text.", "Deeper quote."]

    /// Asks `quotes`, counting the paragraphs asked about.
    private func run(_ q: inout QuotedParagraphs, _ text: String, near: NSRange? = nil, cursor: Int? = nil,
                     fresh: Bool = false, answers: Bool = true) -> (out: [String], asked: [String]) {
        let ns = text as NSString
        var asked: [String] = []
        let out = q.excluded(in: text, near: near, cursor: cursor, fresh: fresh) { r in
            let s = ns.substring(with: r)
            asked.append(s)
            return answers ? quotes.contains(s) : nil
        }
        return (out.map { ns.substring(with: $0) }, asked)
    }

    @Test func quotesAreLeftOutAroundInlineAnswers() {
        var q = QuotedParagraphs()
        #expect(run(&q, reply).out == ["On 28 Dec, Ann wrote:", "This are my old text.", "Deeper quote."])
    }

    @Test func typingAsksOnlyAboutTheEditedParagraph() {
        var q = QuotedParagraphs()
        _ = run(&q, reply)
        let typed = reply.replacingOccurrences(of: "read it.", with: "read it all.")
        let r = run(&q, typed, cursor: 20)
        #expect(r.asked == ["Hi Ann, I has read it all."])
        #expect(r.out.count == 3)
        // A new paragraph inside the quote.
        let split = typed.replacingOccurrences(of: "old text.\n", with: "old text.\nNew answer.\n")
        let s = run(&q, split)
        #expect(s.asked == ["New answer."] && s.out.count == 3)
    }

    @Test func cursorParagraphIsAskedEveryTime() {
        // Typing a line equal to the quoted one under it must not inherit its answer.
        var q = QuotedParagraphs()
        _ = q.excluded(in: "Same line.") { _ in true }
        let out = q.excluded(in: "Same line.\nSame line.", cursor: 3) { $0.location > 0 }
        #expect(out == [NSRange(location: 11, length: 10)])
    }

    @Test func onlyParagraphsOnScreenAreAsked() {
        var q = QuotedParagraphs()
        let r = run(&q, reply, near: NSRange(location: 0, length: 30), cursor: 3)
        #expect(r.asked == ["Hi Ann, I has read it.", "On 28 Dec, Ann wrote:"])
        #expect(r.out == ["On 28 Dec, Ann wrote:"])
    }

    @Test func noAnswerMeansCheckedAndAskedAgain() {
        var q = QuotedParagraphs()
        let silent = run(&q, reply, answers: false)
        #expect(silent.out.isEmpty && silent.asked.count == QuotedParagraphs.maxMisses)
        #expect(run(&q, reply).out.count == 3)
    }

    @Test func freshForgets() {
        var q = QuotedParagraphs()
        _ = run(&q, reply)
        #expect(run(&q, reply).asked.isEmpty)
        #expect(run(&q, reply, fresh: true).asked.count == 5)
    }

    // MARK: The check

    @Test func excludedParagraphsAreNeverSent() async throws {
        var q = QuotedParagraphs()
        let ranges = q.excluded(in: reply) { [quotes, reply] in quotes.contains((reply as NSString).substring(with: $0)) }
        let fake = FakeCorrector([("I has", "I have"), ("This are", "This is")])
        let r = try await CheckPipeline(client: fake).check(reply, scope: .init(maxLength: .max, excluded: ranges))
        #expect(fake.calls == ["Hi Ann, I has read it.", "An answer in between."])
        #expect(Diff.apply(r.edits, to: reply) == reply.replacingOccurrences(of: "I has", with: "I have"))
        #expect(r.totalChunks == 2 && r.covered.count == 2 && r.deferredChunks == 0)
    }

    @Test func cursorInsideAQuoteDoesNotBringItBack() async throws {
        let fake = FakeCorrector([])
        let all = ProofreadEngine.chunks(of: reply)
        let r = try await CheckPipeline(client: fake).check(reply, scope: .init(cursor: all[2].location + 2, excluded: all))
        #expect(fake.calls.isEmpty && r.totalChunks == 0 && r.edits.isEmpty)
    }

    @Test func nothingExcludedIsTheOldCheck() async throws {
        let a = FakeCorrector([("I has", "I have")]), b = FakeCorrector([("I has", "I have")])
        let old = try await CheckPipeline(client: a).check(reply)
        let new = try await CheckPipeline(client: b).check(reply, scope: .init(excluded: []))
        #expect(old == new && a.calls == b.calls)
    }
}
