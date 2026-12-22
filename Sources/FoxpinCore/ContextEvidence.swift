import Foundation

extension DOMContext {
    static let kinds = ["section", "heading", "card", "dialog", "form", "label", "table", "neighbour", "nearby"]
    package var title: String {
        switch kind {
        case "section": localizedText("section")
        case "heading": localizedText("titre")
        case "card": localizedText("carte")
        case "dialog": localizedText("dialogue")
        case "form": localizedText("formulaire")
        case "label": localizedText("libellé")
        case "table": localizedText("tableau")
        case "neighbour": localizedText("voisin")
        case "nearby": localizedText("près de")
        default: localizedText("contexte")
        }
    }
}

extension TextEvidence {
    func sanitized() -> TextEvidence? {
        guard (0...2).contains(depth ?? 0) else { return nil }
        func dimension(_ n: Int?) -> Int? {
            n.flatMap { (0...1_000_000).contains($0) ? $0 : nil }
        }
        func choice(_ value: String?, _ choices: [String]) -> String? {
            value.flatMap { choices.contains($0) ? $0 : nil }
        }
        let overflow = ["visible", "hidden", "clip", "auto", "scroll"]
        var result = TextEvidence(
            clientWidth: dimension(clientWidth), scrollWidth: dimension(scrollWidth),
            clientHeight: dimension(clientHeight), scrollHeight: dimension(scrollHeight),
            overflowX: choice(overflowX, overflow), overflowY: choice(overflowY, overflow),
            textOverflow: choice(textOverflow, ["clip", "ellipsis"]),
            whiteSpace: choice(whiteSpace, ["normal", "pre", "nowrap", "pre-wrap", "pre-line", "break-spaces"]),
            lineClamp: lineClamp.flatMap { value in
                guard let n = Int(value), (1...999).contains(n), value == String(n) else { return nil }
                return value
            },
            tooltip: choice(tooltip, ["title", "aria-describedby", "role=tooltip", "data-tooltip"]))
        guard result != TextEvidence() else { return nil }
        result.depth = depth
        return result
    }
}

extension DOMTarget {
    mutating func removeCrossOriginIdentifiers() {
        if Sanitizer.hasDescriptiveSelector(self) {
            selector = nil
            unique = false
        }
        identifiers = nil
        identifierMatches = nil
        ancestorTestIDs = nil
        ancestorTestIDMatches = nil
        tableRow = nil
    }

    static let anchorKeys = ["data-testid", "data-test", "data-cy", "data-qa", "id"]

    static func matchSuffix(_ count: Int?) -> String {
        guard let count else { return "" }
        return count == 1 ? " (" + localizedText("unique") + ")" : " (×\(count))"
    }

    package var rowPosition: String? { tableRow.map { localizedText("ligne %lld", $0) } }
}

extension Sanitizer {
    // Drop account numbers, IBANs, ISINs and BIC-like codes in local labels.
    // Apply this also to fresh web and AX labels without changing older archives.
    private static let privateValue = try! NSRegularExpression(
        pattern:
            #"\d{5}|(?:\d[ .-]?){6}|[?&][\w-]+=|\b(?i:[a-z]{2}\d{2}(?:[ -]?[a-z\d]){8,}|[a-z]{2}[a-z\d]{9}\d|(?:sk-|ghp_|github_pat_)[\w-]+)\b|\b[A-Z]{6}[A-Z\d]{2}(?:[A-Z\d]{3})?\b"#
    )
    package static func localLabel(_ input: String?, limit: Int = 60) -> String? {
        guard let value = Privacy.clean(input, limit: limit),
            privateValue.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) == nil
        else { return nil }
        return value
    }

    // Keep the exception to the opaque-token filter specific to a descriptive data-testid.
    private static let controlNames: Set<Substring> = [
        "button", "link", "tab", "toggle", "menu", "dialog", "panel", "list", "item", "input", "label", "filter",
        "table", "cell", "header", "footer", "form", "card", "toolbar", "section", "page",
    ]
    private static let controlActions: Set<Substring> = [
        "add", "create", "edit", "open", "close", "update", "delete", "remove", "submit", "cancel", "save", "select",
        "toggle", "view", "show", "hide", "export", "import", "search", "filter", "sort", "previous", "next", "back",
        "new", "manage", "switch", "confirm", "copy", "download", "upload",
    ]
    private static func descriptiveTestID(_ raw: String) -> Bool {
        guard (35...80).contains(raw.utf8.count),
            raw.range(of: #"\A[a-z]{2,14}(?:-[a-z]{2,14}){3,8}\z"#, options: .regularExpression) != nil,
            raw.range(
                of:
                    #"token|secret|password|bearer|session|credential|cookie|authorization|apikey|private|accesskey|authkey|[a-f]{9}|\b(?:api|key|auth|sk|ghp|otp|jwt|radix|headlessui|reka)\b"#,
                options: .regularExpression) == nil
        else { return false }
        let words = raw.split(separator: "-")
        guard let last = words.last, controlNames.contains(last) else { return false }
        return words.dropLast().contains(where: controlActions.contains)
    }

    static func hasDescriptiveSelector(_ d: DOMTarget) -> Bool {
        guard let id = d.identifiers?["data-testid"], descriptiveTestID(id) else { return false }
        return d.selector == "[data-testid=\"\(id)\"]"
    }

    // General text sanitization escapes ">" as "›". Only preserve the CSS
    // combinator in short tag paths matching the recorded ancestor chain.
    static func hasStructuralSelector(_ d: DOMTarget) -> Bool {
        guard d.unique, let selector = d.selector, selector.contains(" > "), let parents = d.ancestors,
            selector.utf8.count <= 140, !Privacy.sensitiveName(selector),
            selector.range(
                of: #"\A[a-z][a-z0-9-]{0,30}(?: > [a-z][a-z0-9-]{0,30}){1,3}\z"#, options: .regularExpression) != nil
        else { return false }
        let path = selector.components(separatedBy: " > ")
        let names = parents.prefix(path.count - 1).map { $0.prefix { $0 != "#" } }
        return names.reversed().map(String.init) + [d.tag] == path
    }

    private static func attribute(_ name: String, _ raw: String) -> String? {
        if name == "data-testid", descriptiveTestID(raw) { return raw }
        if name == "aria-label" { return localLabel(raw, limit: 65) }
        if name == "aria-haspopup" {
            return ["true", "false", "menu", "listbox", "tree", "grid", "dialog"].contains(raw) ? raw : nil
        }
        guard
            [
                "id", "data-testid", "data-test", "data-cy", "data-qa", "aria-labelledby", "aria-describedby",
                "aria-controls",
            ].contains(name), localLabel(raw, limit: 80) == raw,
            raw.range(of: #"^[a-zA-Z_][a-zA-Z0-9_.:-]{0,79}$"#, options: .regularExpression) != nil,
            raw.range(of: #"(?i)[0-9a-f]{9}|^(?:radix-|headlessui-|reka-|v-\d)"#, options: .regularExpression) == nil
        else { return nil }
        return raw
    }

    static func context(_ d: inout DOMTarget) {
        var hasNearby = false
        let items = d.context?.prefix(5).compactMap { item -> DOMContext? in
            guard DOMContext.kinds.contains(item.kind), let text = localLabel(item.text) else { return nil }
            if item.kind == "nearby" {
                guard !hasNearby, d.label == nil, ["div", "dl"].contains(d.tag), (d.role ?? d.tag) == d.tag,
                    d.tableCell == nil, d.rectCssPx.height <= 112, !Privacy.sensitiveName(text),
                    !sensitiveCaption(text),
                    text.range(of: #"^[\p{L}\p{M}][\p{L}\p{M} '’\-]{1,39}$"#, options: .regularExpression) != nil
                else { return nil }
                hasNearby = true
            }
            return DOMContext(kind: item.kind, text: text)
        }
        d.context = items?.isEmpty == false ? items : nil
        var kept = [String: String]()
        if let attributes = d.identifiers, attributes.count <= 6 {
            for (name, value) in attributes { kept[name] = attribute(name, value) }
        }
        d.identifiers = kept.isEmpty ? nil : kept
        if let counts = d.identifierMatches {
            let valid = counts.filter { key, count in
                DOMTarget.anchorKeys.contains(key) && kept[key] != nil && (1...8192).contains(count)
            }
            d.identifierMatches = valid.isEmpty ? nil : valid
            // A direct selector cannot be unique when the same literal occurs twice.
            for (key, count) in valid where count > 1 {
                guard let value = kept[key] else { continue }
                if d.selector == (key == "id" ? "#" + value : "[\(key)=\"\(value)\"]") { d.unique = false }
            }
        }
        if let counts = d.ancestorTestIDMatches,
            counts.count != d.ancestorTestIDs?.count || !counts.allSatisfy({ (1...8192).contains($0) })
        {
            d.ancestorTestIDMatches = nil
        }
        if let parents = d.ancestorTestIDs,
            !(1...4).contains(parents.count)
                || !parents.allSatisfy({
                    ($0.utf8.count <= 34 || (d.ancestorTestIDMatches != nil && descriptiveTestID($0)))
                        && attribute("data-testid", $0) == $0
                        && !Privacy.sensitiveName($0)
                })
        {
            d.ancestorTestIDs = nil
            d.ancestorTestIDMatches = nil
        }
        if d.tag != "tr" || d.tableCell != nil || !(1...8192).contains(d.tableRow ?? 0) { d.tableRow = nil }
        d.evidence = d.evidence?.sanitized()
        if let path = d.nodePath,
            d.scope?.isEmpty == false || !(1...48).contains(path.count) || !path.allSatisfy({ (1...8192).contains($0) })
        {
            d.nodePath = nil
        }
        if var cell = d.tableCell {
            cell.rowLabel = localLabel(cell.rowLabel)
            if let row = cell.rowPath, let path = d.nodePath, !row.isEmpty, row.count < path.count,
                path.starts(with: row)
            {
                cell.rowPath = row
            } else {
                cell.rowPath = nil
            }
            d.tableCell = cell
        }
    }

    static func slot(_ web: WebObservation) -> String? {
        guard web.framework == .vue, web.dom != nil, web.components?.isEmpty == false,
            let slot = localLabel(web.slot, limit: 40),
            slot.range(of: #"^[a-zA-Z][a-zA-Z0-9_-]{0,39}$"#, options: .regularExpression) != nil
        else { return nil }
        return slot
    }

    private static func sensitiveColumn(_ d: DOMTarget) -> Bool {
        guard let header = d.tableCell?.header,
            !["button", "link", "menuitem", "tab", "switch", "checkbox"].contains(d.role ?? d.tag)
        else { return false }
        return sensitiveCaption(header)
    }

    private static func sensitiveCaption(_ header: String) -> Bool {
        header.range(
            of:
                #"(?i)\b(?:identifiant|iban|bic|swift|isin|numéro|compte|téléphone|e-?mail|courriel|mot de passe|token|password|account|adresse)\b"#,
            options: .regularExpression) != nil
    }

    // Filter only new observations. An existing archive must keep its original rendition.
    package static func observedPath(_ path: String) -> String {
        "/"
            + Privacy.path(path).split(separator: "/").map { part in
                let value = String(part)
                return localLabel(value) == value ? value : ":id"
            }.joined(separator: "/")
    }

    package static func observedAddress(origin: String, url: String) -> String? {
        guard let parsed = URLComponents(string: url), parsed.user == nil, parsed.password == nil else { return nil }
        return Privacy.address(
            origin: origin, path: observedPath(parsed.percentEncodedPath), query: Privacy.query(in: url))
    }

    static func capturedLabels(_ web: inout WebObservation) {
        web.path = observedPath(web.path)
        guard var d = web.dom else { return }
        if let header = d.tableCell?.header { d.tableCell?.header = localLabel(header) }
        d.label = localLabel(d.label, limit: 120)
        let restricted = sensitiveColumn(d)
        // A dotted test ID could appear in earlier archives. Enforce the
        // narrower long-ID rule at ingestion, never when reopening a take.
        if let id = d.identifiers?["data-testid"], id.utf8.count >= 35, restricted || !descriptiveTestID(id) {
            d.identifiers?["data-testid"] = nil
            d.identifierMatches?["data-testid"] = nil
        }
        if restricted {
            d.identifierMatches = nil
            d.ancestorTestIDs = nil
            d.ancestorTestIDMatches = nil
            if d.label != d.tableCell?.header { d.label = nil }
            d.identifiers?["aria-label"] = nil
        }
        if d.identifiers?.isEmpty == true { d.identifiers = nil }
        if d.identifierMatches?.isEmpty == true { d.identifierMatches = nil }
        if d.label == nil { d.labelSource = nil }
        let longTestID =
            d.selector?.range(
                of: #"(?i)\[\s*data-testid\s*=\s*["']?[^"'\]]{35}"#, options: .regularExpression) != nil
        if restricted && d.selector?.contains("[aria-label") == true
            || ((longTestID || localLabel(d.selector, limit: 240) == nil) && !hasDescriptiveSelector(d))
        {
            d.selector = nil
            d.unique = false
        }
        web.dom = d
    }

    /// AX can contain the very value discarded by the DOM extractor.
    package static func capturedAX(_ input: AXTarget?, web: WebObservation?) -> AXTarget? {
        guard var target = input, let dom = web?.dom else { return input }
        target.label = sensitiveColumn(dom) ? nil : localLabel(target.label, limit: 120)
        target.identifier = localLabel(target.identifier, limit: 80)
        return target
    }
}
