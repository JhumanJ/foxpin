import Foundation

package enum Composer {
    package static func time(_ ms: Int) -> String {
        String(format: "%02lld:%02lld.%03lld", ms / 60_000, (ms / 1000) % 60, ms % 1000)
    }
    package static func tag(_ m: Marker) -> String { "[#\(m.number)]" }

    // Only assign word positions if those words can be found verbatim in the returned text.
    // The string, including the punctuation between the tokens, is always the engine's string.
    private typealias Boundary = (index: String.Index, start: Int, end: Int)
    private static func boundaries(_ span: SpeechSpan) -> [Boundary]? {
        guard let words = span.words, !words.isEmpty else { return nil }
        var result: [Boundary] = []
        var cursor = span.text.startIndex
        var lastStart = span.startMs
        var lastEnd = span.startMs
        for word in words {
            let token = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty, word.startMs >= lastStart, word.startMs >= lastEnd - 100,
                word.endMs >= lastEnd, word.startMs <= word.endMs, word.endMs <= span.endMs,
                let match = span.text.range(of: token, options: .literal, range: cursor..<span.text.endIndex),
                !span.text[cursor..<match.lowerBound].contains(where: { $0.isLetter || $0.isNumber })
            else { return nil }
            if result.isEmpty {
                result.append((span.text.startIndex, span.startMs, word.startMs))
            } else if span.text[span.text.index(before: match.lowerBound)].isWhitespace,
                !token.allSatisfy(\.isPunctuation)
            {
                // Every instant in a pause belongs to the same gap. For a small overlap
                // the only shared boundary is the midpoint, not the entire overlap.
                if lastEnd <= word.startMs {
                    result.append((match.lowerBound, lastEnd, word.startMs))
                } else {
                    let middle = word.startMs + (lastEnd - word.startMs) / 2
                    result.append((match.lowerBound, middle, middle))
                }
            }
            cursor = match.upperBound
            lastStart = word.startMs
            lastEnd = word.endMs
        }
        guard !span.text[cursor...].contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        result.append((span.text.endIndex, lastEnd, span.endMs))
        return result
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
                    annotated += annotate(m, .word)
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
            for marker in s.markers { lines.append(cards.render(marker)) }
        }
        if s.warnings.contains(.audioInterrupted) {
            lines.append(localizedText("Prise interrompue. La fin de la dictée peut manquer."))
        }
        if localHelp && s.hasContent && (!s.markers.isEmpty || !s.actions.isEmpty) {
            if !lines.isEmpty { lines.append("") }
            lines.append("**Foxpin CLI · " + localizedText("Contexte supplémentaire facultatif") + "**")
            if !s.markers.isEmpty {
                lines.append("`foxpin inspect \(s.id) {numeroRepere}`")
                lines.append(
                    localizedText(
                        "Filtres combinables · `--components` sources · `--dom` structure · `--css` styles · `--ax` accessibilité"
                    ))
                lines.append(localizedText("Remplace {numeroRepere} par le numéro souhaité (ex. 2 pour #2)."))
            }
            let captured = s.markers.filter(\.hasCrop)
            if !captured.isEmpty {
                func numbers(_ markers: [Marker]) -> String {
                    markers.map(tag).joined(separator: ", ")
                }
                let windows = captured.filter { $0.assets.window == Assets.path($0.number, full: true) }
                var hint = "📷 " + numbers(captured)
                if !windows.isEmpty {
                    hint += " · " + localizedText("`--full` pour %@", numbers(windows))
                }
                lines.append("`foxpin screenshot \(s.id) {numeroRepere}` · " + hint)
            }
            if !s.actions.isEmpty {
                lines.append(
                    "`foxpin timeline \(s.id)` · "
                        + localizedText("Parcours utilisateur, clics et navigation pendant la prise"))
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
