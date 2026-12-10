import Foundation
import Testing
@testable import NotchPing

@Suite("Alert Queue")
struct AlertQueueTests {
    private func alert(_ kind: String, _ terminal: String) -> AgentAlert {
        AgentAlert(kind: kind, agent: "a", space: "s", tab: "", message: "", terminal: terminal)
    }

    private func snapshot(_ queue: AlertQueue) -> (String?, [String]) {
        (queue.current?.terminal, queue.waiting.map(\.terminal))
    }

    @Test("Orders blocked before done, deduplicates per terminal, and respects hold on hover")
    func queueOrderingDeduplicationAndHold() {
        var q = AlertQueue()
        q.push(alert("done", "a"))
        q.push(alert("done", "b"))
        #expect(snapshot(q).0 == "a")
        #expect(snapshot(q).1 == ["b"])

        // Blocked interrupts a finished alert, which returns to the front of finished.
        q.push(alert("blocked", "c"))
        #expect(snapshot(q).0 == "c")
        #expect(snapshot(q).1 == ["a", "b"])

        // Blocked among themselves are FIFO.
        q.push(alert("blocked", "d"))
        q.push(alert("blocked", "e"))
        #expect(snapshot(q).0 == "c")
        #expect(snapshot(q).1 == ["d", "e", "a", "b"])

        // One alert per terminal replaces the previous tier placement.
        q.push(alert("done", "d"))
        #expect(snapshot(q).0 == "c")
        #expect(snapshot(q).1 == ["e", "a", "b", "d"])

        q.advance()
        #expect(snapshot(q).0 == "e")
        #expect(snapshot(q).1 == ["a", "b", "d"])

        q.clear("b")
        #expect(snapshot(q).0 == "e")
        #expect(snapshot(q).1 == ["a", "d"])

        q.clear("e")
        #expect(snapshot(q).0 == "a")
        #expect(snapshot(q).1 == ["d"])

        q.advance()
        q.advance()
        #expect(snapshot(q).0 == nil)
        #expect(snapshot(q).1.isEmpty)

        // Under the pointer nothing is swapped until hold ends.
        q.push(alert("done", "a"))
        q.push(alert("blocked", "b"), held: true)
        #expect(snapshot(q).0 == "a")
        #expect(snapshot(q).1 == ["b"])

        q.clear("a", held: true)
        #expect(snapshot(q).0 == "a")
        #expect(snapshot(q).1 == ["b"])

        q.promote(held: false)
        #expect(snapshot(q).0 == "b")
        #expect(snapshot(q).1 == ["a"])
    }

    @Test("Ignores stale out-of-order stamps")
    func ignoresStaleStamps() {
        var late = AlertQueue()
        late.clear("a", stamp: 200)
        late.push(alert("blocked", "a"), stamp: 100)
        #expect(snapshot(late).0 == nil)
        #expect(snapshot(late).1.isEmpty)

        late.push(alert("blocked", "a"), stamp: 300)
        late.clear("a", stamp: 250)
        #expect(snapshot(late).0 == "a")
        #expect(snapshot(late).1.isEmpty)
    }

    @Test("Error alerts share urgent blocked priority")
    func errorSharesUrgentPriority() {
        var q = AlertQueue()
        q.push(alert("done", "a"))
        q.push(alert("error", "b"))
        #expect(snapshot(q).0 == "b")
        #expect(snapshot(q).1 == ["a"])
    }
}
