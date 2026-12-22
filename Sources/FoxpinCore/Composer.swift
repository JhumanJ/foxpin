import Foundation

package enum Composer {
    package static func time(_ ms: Int) -> String {
        String(format: "%02lld:%02lld.%03lld", ms / 60_000, (ms / 1000) % 60, ms % 1000)
    }
    package static func tag(_ m: Marker) -> String { "[#\(m.number)]" }

    // Keep the recognizer's text intact. A click in a pause belongs anywhere in
    // that gap. Ordered words may overlap (even with equal starts or ends).
    // Their midpoint remains ordered and does not change either source time.
    private struct Boundary {
        let index: String.Index
        let start: Int
        let end: Int
        let coverage: ClosedRange<Int>

        init(_ index: String.Index, _ left: Int, _ right: Int, coverage: ClosedRange<Int>) {
            self.index = index
            let middle = right + (left - right) / 2
            start = left <= right ? left : middle
            end = left <= right ? right : middle
            self.coverage = coverage
        }
    }

    private static func boundaries(_ span: SpeechSpan) -> [Boundary]? {
        guard let words = span.words, !words.isEmpty else { return nil }
        var result: [Boundary] = []
        let coverage = span.startMs...span.endMs
        var cursor = span.text.startIndex
        var lastStart = span.startMs
        var lastEnd = span.startMs
        for word in words {
            let token = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if token.isEmpty { continue }
            guard word.startMs >= lastStart, word.endMs >= lastEnd,
                word.startMs <= word.endMs, word.endMs <= span.endMs,
                let match = span.text.range(of: token, options: .literal, range: cursor..<span.text.endIndex),
                !span.text[cursor..<match.lowerBound].contains(where: { $0.isLetter || $0.isNumber })
            else { return partialBoundaries(span, words) }
            if result.isEmpty {
                result.append(Boundary(span.text.startIndex, span.startMs, word.startMs, coverage: coverage))
            } else if span.text[span.text.index(before: match.lowerBound)].isWhitespace,
                !token.allSatisfy(\.isPunctuation)
            {
                result.append(Boundary(match.lowerBound, lastEnd, word.startMs, coverage: coverage))
            }
            cursor = match.upperBound
            lastStart = word.startMs
            lastEnd = word.endMs
        }
        guard !result.isEmpty, !span.text[cursor...].contains(where: { $0.isLetter || $0.isNumber }) else {
            return partialBoundaries(span, words)
        }
        result.append(Boundary(span.text.endIndex, lastEnd, span.endMs, coverage: coverage))
        return result
    }

    // A genuinely inconsistent token must not send an entire take to its end.
    // Recover exact runs from either edge, without hunting for a repeated word
    // across a mismatch. Only adjacent, independently matched words form a gap.
    private static func partialBoundaries(_ span: SpeechSpan, _ input: [TimedWord]) -> [Boundary]? {
        let text = span.text.split(whereSeparator: \.isWhitespace)
        let words = input.filter { !$0.text.allSatisfy(\.isWhitespace) }
        guard text.count >= 2, words.count >= 2 else { return nil }
        func matches(_ i: Int, _ j: Int) -> Bool {
            text[i] == words[j].text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var indices = [Int?](repeating: nil, count: words.count)
        var prefix = 0
        while prefix < min(words.count, text.count), matches(prefix, prefix) {
            indices[prefix] = prefix
            prefix += 1
        }
        var i = text.count
        var j = words.count
        while i > prefix, j > prefix, matches(i - 1, j - 1) {
            i -= 1
            j -= 1
            indices[j] = i
        }
        for k in words.indices {
            let w = words[k]
            if w.startMs < span.startMs || w.endMs > span.endMs || w.startMs > w.endMs {
                indices[k] = nil
            } else if k > 0, w.startMs < words[k - 1].startMs || w.endMs < words[k - 1].endMs {
                indices[k - 1] = nil
                indices[k] = nil
            }
        }
        var result = [Boundary]()
        for k in 1..<words.count {
            guard let l = indices[k - 1], let r = indices[k], r == l + 1,
                !text[r].allSatisfy(\.isPunctuation)
            else { continue }
            let a = words[k - 1]
            let b = words[k]
            let gap = Boundary(text[r].startIndex, a.endMs, b.startMs, coverage: a.startMs...b.endMs)
            guard gap.start >= (result.last?.end ?? span.startMs) else { continue }
            if k == 1, l == 0 {
                result.append(Boundary(span.text.startIndex, span.startMs, a.startMs, coverage: span.startMs...a.endMs))
            }
            result.append(gap)
            if k == words.count - 1, r == text.count - 1 {
                result.append(Boundary(span.text.endIndex, b.endMs, span.endMs, coverage: b.startMs...span.endMs))
            }
        }
        return result.isEmpty ? nil : result
    }

    package static func align(_ s: Session) -> (text: String, placements: [Int: Placement]) {
        var placements: [Int: Placement] = [:]
        var output: [String] = []
        var remaining = s.markers.sorted { ($0.offsetMs, $0.sequence) < ($1.offsetMs, $1.sequence) }[...]
        func annotate(_ marker: Marker, _ placement: Placement) -> String {
            placements[marker.number] = placement
            return tag(marker)
        }
        for span in s.speech {
            while let next = remaining.first, next.offsetMs <= span.startMs {
                output.append(annotate(remaining.removeFirst(), .pause))
            }
            let inside = remaining.prefix { $0.offsetMs < span.endMs }
            remaining = remaining.dropFirst(inside.count)
            if let error = span.failure {
                // Account diagnostics belong in the local UI, not in agent feedback.
                let message: String
                switch error {
                case .missingKey, .keychainRead, .rejectedKey, .openAIQuota, .openAICredits, .openAISpendingLimit,
                    .openAIPermission, .openAIModel:
                    message = localizedText("Transcription incomplète")
                default: message = error.message
                }
                output.append("⟦\(message)⟧")
                for m in inside { output.append(annotate(m, .segment)) }
            } else if !inside.isEmpty, let positions = boundaries(span) {
                var cursor = span.text.startIndex
                var annotated = ""
                var gap = 0
                for m in inside {
                    // Both lists are chronological. Advance only when the following
                    // gap is closer than the preceding one, with ties going left.
                    while gap + 1 < positions.count,
                        m.offsetMs - positions[gap].end > positions[gap + 1].start - m.offsetMs
                    {
                        gap += 1
                    }
                    let end = positions[gap].index
                    annotated += span.text[cursor..<end]
                    if let last = annotated.last, !last.isWhitespace { annotated += " " }
                    annotated += annotate(m, positions[gap].coverage.contains(m.offsetMs) ? .word : .segment)
                    if end != span.text.endIndex { annotated += " " }
                    cursor = end
                }
                annotated += span.text[cursor...]
                output.append(annotated)
            } else {
                // A pause may separate two chunks. Continuous speech is never split by word counts.
                for m in inside where m.offsetMs - span.startMs <= 80 { output.append(annotate(m, .pause)) }
                output.append(span.text)
                for m in inside where m.offsetMs - span.startMs > 80 {
                    output.append(annotate(m, span.endMs - m.offsetMs <= 80 ? .pause : .segment))
                }
            }
        }
        for m in remaining { output.append(annotate(m, s.speech.isEmpty ? .standalone : .pause)) }
        return (output.filter { !$0.isEmpty }.joined(separator: " "), placements)
    }

    package static func card(_ marker: Marker, compact: Bool = false) -> String {
        var cards = MarkerCards(compact: compact)
        return cards.render(Sanitizer.marker(marker))
    }

    package static func emergency(_ session: Session) -> String {
        var copy = session
        for i in copy.markers.indices { copy.markers[i].assets = Assets() }
        return render(copy, localHelp: false)
    }

    package static func render(_ input: Session, localHelp: Bool = true) -> String {
        AppLanguage.$output.withValue(input.metadataLanguage ?? .fr) {
            export(Sanitizer.session(input), localHelp: localHelp)
        }
    }

    private static func captureNumbers(_ markers: [Marker]) -> String {
        if markers.count >= 3, let first = markers.first, let last = markers.last,
            zip(markers, markers.dropFirst()).allSatisfy({ $0.number == $1.number - 1 })
        {
            return "[#\(first.number)–#\(last.number)]"
        }
        if markers.count > 3, let last = markers.last {
            return markers.prefix(2).map(tag).joined(separator: ", ") + ", …, " + tag(last)
        }
        return markers.map(tag).joined(separator: ", ")
    }

    private static func export(_ s: Session, localHelp: Bool) -> String {
        guard s.hasContent || s.status != .complete else { return "" }
        if s.markers.isEmpty && s.actions.isEmpty && s.status == .complete { return s.transcript }
        var lines: [String] = []
        func section(_ title: String) {
            if !lines.isEmpty { lines.append("") }
            lines.append("## " + title)
        }
        if s.speech.isEmpty && !s.transcript.isEmpty { lines.append(s.transcript) }
        if !s.speech.isEmpty {
            let text = align(s).text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { lines.append(text) }
        }
        if !s.markers.isEmpty {
            section(localizedText("Repères"))
            var cards = MarkerCards(compact: s.markers.count > 8)
            let denied =
                s.markers.count > 1
                && s.markers.allSatisfy {
                    $0.web == nil && $0.warnings == [.originDenied]
                }
            if denied { lines.append(Reason.originDenied.message) }
            for var marker in s.markers {
                if denied { marker.warnings = [] }
                lines.append(cards.render(marker))
            }
        }
        if s.warnings.contains(.audioInterrupted) {
            lines.append(localizedText("Prise interrompue. La fin de la dictée peut manquer."))
        }
        if localHelp && s.hasContent && (!s.markers.isEmpty || !s.actions.isEmpty) {
            if !lines.isEmpty { lines.append("") }
            let title = "**Foxpin CLI · " + localizedText("Contexte supplémentaire facultatif") + "**"
            let timeline = "`foxpin timeline \(s.id)`"
            if s.markers.isEmpty {
                lines.append(title + " · " + timeline)
            } else {
                var inspect =
                    title
                    + " · `foxpin inspect \(s.id) {numeroRepere}` · `--all` · `--components` `--dom` `--css` `--ax`"
                if s.markers.contains(where: { $0.web?.usage == nil && $0.web?.components?.last?.definition != nil }) {
                    inspect += " · `--locate`"
                }
                lines.append(inspect)
                var extras = [String]()
                let captured = s.markers.filter(\.hasCrop)
                if !captured.isEmpty {
                    let windows = captured.filter { $0.assets.window == Assets.path($0.number, full: true) }
                    var hint = "`foxpin screenshot \(s.id) {numeroRepere}` · 📷 " + captureNumbers(captured)
                    if windows.count == captured.count {
                        hint += " · `--full`"
                    } else if !windows.isEmpty {
                        hint += " · " + localizedText("`--full` pour %@", captureNumbers(windows))
                    }
                    extras.append(hint)
                }
                if !s.actions.isEmpty { extras.append(timeline) }
                if !extras.isEmpty { lines.append(extras.joined(separator: " · ")) }
            }
        }
        // Without CLI help the last card can end in a reference or a CSS hash.
        // Close that token before the paste cursor so T3 won't open its PR menu.
        if !localHelp, !s.markers.isEmpty, let last = lines.indices.last {
            lines[last] = lines[last].replacingOccurrences(
                of: #"(?<!\S)(#[\p{L}\p{M}\p{N}_-]*)\z"#, with: "`$1`", options: .regularExpression)
        }
        return lines.joined(separator: "\n")
    }
}

extension Marker {
    var hasCrop: Bool { canHaveImage && assets.crop == Assets.path(number, full: false) }
}
