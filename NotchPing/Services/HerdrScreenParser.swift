import Foundation

/// Extracts concise question or response summaries from raw terminal screen text (e.g. `hc read --lines 80`).
nonisolated enum HerdrScreenParser {
    static let maxMessageLength = 140

    private static let _ansiRegex = try! NSRegularExpression(
        pattern: #"\x1B\[[0-9;?]*[A-Za-z]|\x1B\][^\x07]*\x07"#
    )
    private static let _leadingEdgesRegex = try! NSRegularExpression(
        pattern: #"^[\s│┃║|╭╰>❯●○◆⏺•*\-]+"#
    )
    private static let _trailingEdgesRegex = try! NSRegularExpression(
        pattern: #"[\s│┃║|╮╯]+$"#
    )
    private static let _whitespaceRegex = try! NSRegularExpression(
        pattern: #"\s+"#
    )
    private static let _chromeRegex = try! NSRegularExpression(
        pattern: #"^\s*(?:[❯›>$]|[⏵✻※⎿]|\[hc\]|[─━═╌┄\-_\s]*$)|shift\+tab|esc to |turn off (?:with|recaps)|\? for shortcuts|ctrl\+[a-z] to"#,
        options: [.caseInsensitive]
    )
    private static let _promptRegex = try! NSRegularExpression(
        pattern: #"^\s*[❯›]\s"#
    )
    private static let _replyRegex = try! NSRegularExpression(
        pattern: #"^\s*[⏺•●]\s+(?![\w.-]+\()"#
    )
    private static let _letterRegex = try! NSRegularExpression(
        pattern: #"\p{L}"#
    )

    static func message(forState state: String, screen: String) -> String? {
        switch state.lowercased() {
        case "blocked":
            return question(from: screen)
        case "done":
            return result(from: screen)
        default:
            return nil
        }
    }

    static func question(from screen: String) -> String? {
        let all = _lines(screen)
        for line in all.reversed() {
            let cleaned = _clean(line)
            if cleaned.count > 3 && cleaned.hasSuffix("?") {
                return _cut(cleaned)
            }
        }
        return nil
    }

    static func result(from screen: String) -> String? {
        let all = _lines(screen)
        var end = all.count - 1
        while end >= 0 && (_matches(_chromeRegex, in: all[end]) || !_matches(_letterRegex, in: all[end])) {
            end -= 1
        }
        guard end >= 0 else { return nil }

        var start = end
        while start > 0
                && !all[start - 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !_matches(_promptRegex, in: all[start - 1]) {
            start -= 1
        }

        var index = end
        while index >= 0 && !_matches(_promptRegex, in: all[index]) {
            if _matches(_replyRegex, in: all[index]) {
                start = index
                break
            }
            index -= 1
        }

        let text = all[start...end]
            .map(_clean)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        return text.isEmpty ? nil : _cut(text)
    }

    /// Parses Herdr's `labels["where"]` (e.g. `"ping / 1 · Herdr-Notch Handover"`) into `(space, tab)`.
    static func parseWhere(_ whereLabel: String?) -> (space: String?, tab: String?) {
        guard let raw = whereLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (nil, nil)
        }
        let parts = raw.components(separatedBy: " / ")
        let space = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSpace = (space?.isEmpty == false) ? space : nil

        guard parts.count >= 2 else {
            return (resolvedSpace, nil)
        }
        let remainder = parts.dropFirst().joined(separator: " / ").trimmingCharacters(in: .whitespacesAndNewlines)
        let tabCandidate: String
        if let dotRange = remainder.range(of: " · ") {
            tabCandidate = String(remainder[dotRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            tabCandidate = remainder
        }

        if tabCandidate.isEmpty
            || tabCandidate == resolvedSpace
            || tabCandidate.allSatisfy(\.isNumber) {
            return (resolvedSpace, nil)
        }
        return (resolvedSpace, tabCandidate)
    }

    private static func _lines(_ screen: String) -> [String] {
        let range = NSRange(screen.startIndex..<screen.endIndex, in: screen)
        let stripped = _ansiRegex.stringByReplacingMatches(in: screen, range: range, withTemplate: "")
        return stripped.components(separatedBy: "\n")
    }

    private static func _clean(_ line: String) -> String {
        var result = line
        result = _replacing(_leadingEdgesRegex, in: result, with: "")
        result = _replacing(_trailingEdgesRegex, in: result, with: "")
        result = _replacing(_whitespaceRegex, in: result, with: " ")
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func _cut(_ text: String, max: Int = maxMessageLength) -> String {
        guard text.count > max else { return text }
        let limitIndex = text.index(text.startIndex, offsetBy: max - 1)
        let room = String(text[..<limitIndex])
        if let lastSpace = room.lastIndex(of: " "),
           room.distance(from: room.startIndex, to: lastSpace) > max / 2 {
            let trimmed = String(room[..<lastSpace]).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:."))
            return trimmed + "…"
        }
        let trimmed = room.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:."))
        return trimmed + "…"
    }

    private static func _matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    private static func _replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
