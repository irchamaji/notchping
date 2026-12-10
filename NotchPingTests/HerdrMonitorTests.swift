import Foundation
import Testing
@testable import NotchPing

@Suite("Herdr Monitor & Screen Parser")
struct HerdrMonitorTests {
    @Test("Extracts blocked question from terminal screen")
    func extractsQuestion() {
        let screen = "Is this old?\n│ Do you want to make this edit? │\n❯ 1. Yes\n  2. No"
        #expect(HerdrScreenParser.question(from: screen) == "Do you want to make this edit?")
        #expect(HerdrScreenParser.question(from: "no question here") == nil)
    }

    @Test("Extracts finished reply without tool calls or prompt chrome")
    func extractsResult() {
        let screen = [
            "❯ fix the login form",
            "⏺ Bash(npm test)",
            "  ⎿ ok",
            "",
            "⏺ I fixed the validation.",
            "  Two tests added.",
            "",
            "✻ Worked for 12s",
            "───────────",
            "❯ ",
            "  ⏵⏵ auto mode on (shift+tab to cycle)",
        ].joined(separator: "\n")

        #expect(HerdrScreenParser.result(from: screen) == "I fixed the validation. Two tests added.")
        #expect(HerdrScreenParser.result(from: "") == nil)
    }

    @Test("Cuts long messages cleanly at a word boundary")
    func cutsLongReplyAtWord() {
        let longText = "⏺ " + String(repeating: "word ", count: 60)
        let parsed = HerdrScreenParser.result(from: longText)
        #expect(parsed != nil)
        #expect((parsed?.count ?? 999) <= HerdrScreenParser.maxMessageLength)
        #expect(parsed?.hasSuffix("word…") == true)
    }

    @Test("Parses Herdr where label into space and meaningful tab")
    func parsesWhereLabel() {
        let full = HerdrScreenParser.parseWhere("ping / 1 · Herdr-Notch Handover")
        #expect(full.space == "ping")
        #expect(full.tab == "Herdr-Notch Handover")

        let numericOnly = HerdrScreenParser.parseWhere("ping / 2")
        #expect(numericOnly.space == "ping")
        #expect(numericOnly.tab == nil)

        let sameAsSpace = HerdrScreenParser.parseWhere("zoomy / 1 · zoomy")
        #expect(sameAsSpace.space == "zoomy")
        #expect(sameAsSpace.tab == nil)
    }

    @Test("Tracks Herdr snapshots, ignores sub-agents, skips stale initial done, and clears on exit")
    func tracksSnapshotsAndFiltersSubAgents() {
        var tracker = HerdrSnapshotTracker()

        // Initial snapshot: working + blocked emit, stale done is skipped, sub-agent is skipped.
        let t1 = HerdrTerminalRecord(
            address: "t1",
            parent: nil,
            lifecycleState: "live",
            statusState: "working",
            statusApp: "claude-code",
            statusMessage: nil,
            statusTitle: nil,
            statusMS: 100,
            cwd: "/Users/dev/ping",
            whereLabel: "ping / 1 · Main",
            foregroundName: "claude",
            foregroundPID: 101
        )
        let t2OldDone = HerdrTerminalRecord(
            address: "t2",
            parent: nil,
            lifecycleState: "live",
            statusState: "done",
            statusApp: "codex",
            statusMessage: nil,
            statusTitle: nil,
            statusMS: 90,
            cwd: "/Users/dev/app",
            whereLabel: "app / 1 · app",
            foregroundName: "codex",
            foregroundPID: 102
        )
        let subAgent = HerdrTerminalRecord(
            address: "t3",
            parent: "t1",
            lifecycleState: "live",
            statusState: "blocked",
            statusApp: "claude-code",
            statusMessage: "Child question?",
            statusTitle: nil,
            statusMS: 100,
            cwd: "/Users/dev/ping",
            whereLabel: nil,
            foregroundName: "claude",
            foregroundPID: 103
        )

        let initial = tracker.process(terminals: [t1, t2OldDone, subAgent])
        #expect(initial.events.count == 1)
        #expect(initial.events.first?.sessionID == "t1")
        #expect(initial.events.first?.state == .running)
        #expect(initial.events.first?.source == "herdr")

        // Next snapshot: t1 finishes -> emits done + screen read request!
        let t1Done = HerdrTerminalRecord(
            address: "t1",
            parent: nil,
            lifecycleState: "live",
            statusState: "done",
            statusApp: "claude-code",
            statusMessage: nil,
            statusTitle: nil,
            statusMS: 200,
            cwd: "/Users/dev/ping",
            whereLabel: "ping / 1 · Main",
            foregroundName: "claude",
            foregroundPID: 101
        )
        let second = tracker.process(terminals: [t1Done, t2OldDone, subAgent])
        #expect(second.events.count == 1)
        #expect(second.events.first?.sessionID == "t1")
        #expect(second.events.first?.state == .done)
        #expect(second.events.first?.space == "ping")
        #expect(second.events.first?.tab == "Main")
        #expect(second.screenReadRequests.count == 1)
        #expect(second.screenReadRequests.first?.address == "t1")

        // Next snapshot: t1 disappears -> clears!
        let third = tracker.process(terminals: [t2OldDone])
        #expect(third.events.count == 1)
        #expect(third.events.first?.sessionID == "t1")
        #expect(third.events.first?.state == .clear)
    }

    @Test("Parses raw hc events JSON line")
    func parsesHCEventsJSONLine() {
        let line = #"{"channel":null,"seq":42,"terminals":[{"address":"t1g","parent":null,"state":"live","cwd":"/Users/dev/ping","labels":{"where":"ping / 1 · Task"},"foreground":{"pid":555,"name":"agy"},"status":{"app":"antigravity","state":"blocked","msg":"Allow command?"},"status_ms":1796871845274}]}"#
        let parsed = HerdrSnapshotTracker.parseTerminals(fromEventLine: line)
        #expect(parsed?.count == 1)
        #expect(parsed?.first?.address == "t1g")
        #expect(parsed?.first?.statusState == "blocked")
        #expect(parsed?.first?.statusMessage == "Allow command?")
        #expect(parsed?.first?.foregroundPID == 555)
    }
}
