import Foundation

package enum Composer {
    package static func time(_ ms: Int) -> String {
        String(format: "%02lld:%02lld.%03lld", ms / 60_000, (ms / 1000) % 60, ms % 1000)
    }
    package static func tag(_ m: Marker) -> String { "[#\(m.number)]" }

    // Only assign word positions if those words can be found verbatim in the returned text.
    // The string, including the punctuation between the tokens, is always the engine's string.
    private static func boundaries(_ span: SpeechSpan) -> [(String.Index, Int, Int)]? {
        guard let words = span.words, !words.isEmpty else { return nil }
        var result: [(String.Index, Int, Int)] = []
        var cursor = span.text.startIndex
        var last = span.startMs
        for word in words {
            let token = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty, word.startMs >= last - 100, word.startMs <= word.endMs,
                let match = span.text.range(of: token, options: .literal, range: cursor..<span.text.endIndex),
                !span.text[cursor..<match.lowerBound].contains(where: { $0.isLetter || $0.isNumber })
            else { return nil }
            if match.lowerBound == span.text.startIndex
                || span.text[span.text.index(before: match.lowerBound)].isWhitespace
            {
                result.append((match.lowerBound, last, word.startMs))
            }
            cursor = match.upperBound
            last = word.endMs
        }
        guard !span.text[cursor...].contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        result.append((span.text.endIndex, last, span.endMs))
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
                output.append("⟦\(error.message)⟧")
                for m in inside { output.append(annotate(m, .segment)) }
            } else if !inside.isEmpty, let positions = boundaries(span) {
                var cursor = span.text.startIndex
                var floor = 0
                for m in inside {
                    let t = m.offsetMs
                    func cost(_ i: Int) -> Int {
                        let (_, a, b) = positions[i]
                        return max(0, max(a - t, t - b)) - min(85, max(0, b - a) / 3)
                    }
                    let best = (floor..<positions.count).min { cost($0) < cost($1) } ?? floor
                    floor = best
                    let end = positions[best].0
                    output.append(String(span.text[cursor..<end]).trimmingCharacters(in: .whitespaces))
                    output.append(annotate(m, .word))
                    cursor = end
                }
                output.append(String(span.text[cursor...]))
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
            let alignment = align(s)
            let text = alignment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { lines.append(text) }
            if alignment.placements.values.contains(.segment) {
                lines.append(localizedText("Placement approximatif dans la dictée."))
            }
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
                    markers.map { "#\($0.number)" }.joined(separator: ", ")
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
        return lines.joined(separator: "\n")
    }
}

extension Marker {
    var hasCrop: Bool { canHaveImage && assets.crop == Assets.path(number, full: false) }
}
