import Foundation

/// A render-local index. All entries use the trusted document group assigned
/// by ChromeProvider. Without that group every observation stands on its own.
struct MarkerCards {
    let compact: Bool
    private struct Page: Hashable {
        let group: String
        let address: String
        let storybook: StorybookSelection?
    }
    private struct Position: Hashable {
        let page: Page
        let path: [Int]
    }
    private struct DescriptionKey: Hashable {
        let page: Page
        let kind: String
        let value: [String]
    }
    private var pages = [Page: Int]()
    private var targets = [Position: Marker]()
    private var rows = [Position: Marker]()
    private var descriptions = [DescriptionKey: Int]()

    init(compact: Bool) { self.compact = compact }

    private func size(_ b: Box) -> String { "\(Int(b.width.rounded()))×\(Int(b.height.rounded()))" }
    private func position(_ b: Box) -> String {
        "x=\(Int(b.x.rounded())) y=\(Int(b.y.rounded())) · \(size(b))"
    }
    private func role(_ raw: String) -> String {
        switch raw {
        case "button": localizedText("bouton")
        case "link", "a": localizedText("lien")
        case "textbox": localizedText("champ")
        case "menuitem": localizedText("option")
        case "checkbox": localizedText("case")
        default: raw
        }
    }
    private func labeled(_ role: String, _ label: String?) -> String {
        role + (label.map { " « \($0) »" } ?? "")
    }

    mutating func render(_ marker: Marker) -> String {
        var fields = ["- \(Composer.tag(marker))"]
        var detail: [String] = []
        if marker.protected { return fields[0] + " · " + localizedText("cible protégée") }
        let page = marker.web.flatMap { web in
            web.pageGroup.map { Page(group: $0, address: web.address, storybook: web.storybook) }
        }
        if let web = marker.web {
            if let page, let first = pages[page] {
                fields.append(localizedText("même page que #%lld", first))
            } else {
                fields.append(
                    web.address.replacingOccurrences(of: #"^https?://"#, with: "", options: .regularExpression))
                if let story = web.storybook { fields.append(story.label) }
                if let page { pages[page] = marker.number }
            }
        } else if let app = marker.app {
            if app.bundleID == "com.apple.dock" && marker.ax == nil && marker.warnings.contains(.noElement) {
                fields.append(localizedText("cible non confirmée"))
            } else {
                fields.append(app.bundleID == "com.google.Chrome" && app.name == "Google Chrome" ? "Chrome" : app.name)
            }
        }
        if marker.kind == .region, let b = marker.web?.regionCssPx ?? marker.regionPt {
            fields.append(
                localizedText("zone") + " " + position(b) + " "
                    + (marker.web?.regionCssPx == nil ? localizedText("pt écran") : "px CSS"))
            if !compact, let elements = marker.web?.intersects, !elements.isEmpty {
                detail.append(localizedText("Éléments croisés") + " · " + elements.prefix(2).joined(separator: ", "))
            }
        } else if let web = marker.web, let dom = web.dom {
            describe(marker, web, dom, page, fields: &fields, detail: &detail)
        } else if let ax = marker.ax {
            fields.append(labeled(ax.role, ax.label))
            if ax.disabled == true { fields.append(localizedText("désactivé")) }
            if ax.selected == true { fields.append(localizedText("sélectionné")) }
            if let rect = ax.rectPt { fields.append(position(rect) + " pt") }
            if let id = ax.identifier { fields.append("`\(id)`") }
        } else if let p = marker.screenPointPt {
            fields.append("x=\(Int(p.x.rounded())) y=\(Int(p.y.rounded())) " + localizedText("pt écran"))
        }
        if let reason = marker.warnings.first(where: { ![.noMetadata, .noImagePermission, .assetMissing].contains($0) }
        ),
            marker.web == nil || reason == .crossOrigin
        {
            fields.append(reason.message)
        }
        return fields.joined(separator: " · ") + (detail.isEmpty ? "" : "\n  " + detail.joined(separator: " · "))
    }

    /// The path alone would also match a replacement at the same position.
    /// Require identical full observations plus an independent stable anchor.
    private mutating func repeated(_ m: Marker, _ web: WebObservation, _ d: DOMTarget, _ page: Page?) -> Int? {
        guard let page, let path = d.nodePath, d.scope?.isEmpty != false else { return nil }
        let anchored =
            d.unique
            && d.identifiers?.contains(where: { key, value in
                guard let selector = d.selector else { return false }
                if key == "id" { return selector == "#" + value }
                return ["data-testid", "data-qa", "data-test", "data-cy"].contains(key)
                    && selector == "[\(key)=\"\(value)\"]"
            }) == true
        let cell = d.tableCell
        let identifiedCell = cell?.rowPath != nil && cell?.rowLabel != nil && cell?.header != nil
        guard anchored || identifiedCell else { return nil }
        let key = Position(page: page, path: path)
        guard let prior = targets[key], prior.web == web && prior.app == m.app && prior.warnings == m.warnings else {
            targets[key] = m
            return nil
        }
        return prior.number
    }

    private mutating func sameRow(_ m: Marker, _ d: DOMTarget, _ page: Page?) -> Marker? {
        guard let page, let cell = d.tableCell, let row = cell.rowPath, d.nodePath != nil,
            d.scope?.isEmpty != false, cell.rowLabel != nil
        else { return nil }
        let key = Position(page: page, path: row)
        guard let prior = rows[key], let other = prior.web?.dom, let previous = other.tableCell,
            prior.web?.viewport == m.web?.viewport, previous.row == cell.row, previous.rowLabel == cell.rowLabel,
            other.context == d.context, other.ancestorTestIDs == d.ancestorTestIDs
        else {
            rows[key] = m
            return nil
        }
        return previous.column != cell.column ? prior : nil
    }

    /// Referring to identical strings makes no claim that the instances match.
    private mutating func reference(_ page: Page?, _ number: Int, _ kind: String, _ value: [String]) -> Int? {
        guard let page, !value.isEmpty else { return nil }
        let key = DescriptionKey(page: page, kind: kind, value: value)
        if let prior = descriptions[key] { return prior }
        descriptions[key] = number
        return nil
    }

    private mutating func describe(
        _ marker: Marker, _ web: WebObservation, _ d: DOMTarget, _ page: Page?,
        fields: inout [String], detail: inout [String]
    ) {
        if let n = repeated(marker, web, d, page) {
            fields = Array(fields.prefix(1))
            if let name = d.tableCell?.header ?? d.label { fields.append(name) }
            fields.append(localizedText("même cible que #%lld", n))
            return
        }
        let relative = sameRow(marker, d, page)
        if relative != nil { fields = Array(fields.prefix(1)) }
        var hints = anchors(d)
        if d.tableCell == nil || d.label != nil {
            var name = role(d.role ?? d.tag)
            // A plain tag (or verified path ending in it) already names the
            // target. Preserve distinct accessible roles and selector status.
            if name == d.tag, let selector = d.selector, !hints.isEmpty,
                selector == d.tag || selector.hasSuffix(" > " + d.tag)
            {
                name = hints.removeFirst()
            }
            fields.append(labeled(name, d.label))
        }
        if d.disabled == true { fields.append(localizedText("désactivé")) }
        if d.selected == true { fields.append(localizedText("sélectionné")) }
        if let leaf = d.leaf, leaf != d.tag, ["svg", "path", "use", "img", "i"].contains(leaf) {
            fields.append(localizedText("icône") + " " + leaf + (web.leafComponent.map { " · \($0.name)" } ?? ""))
        } else if let part = web.leafComponent {
            fields.append(localizedText("sous-élément") + " " + part.name)
        }
        if let cell = d.tableCell {
            if let relative, let rect = relative.web?.dom?.rectCssPx {
                let b = d.rectCssPx
                var text = localizedText("même ligne que #%lld, colonne %lld", relative.number, cell.column)
                if let header = cell.header { text += " « \(header) »" }
                if b.x >= rect.x + rect.width { text += " " + localizedText("à droite") }
                if b.x + b.width <= rect.x { text += " " + localizedText("à gauche") }
                fields.append(text)
            } else {
                fields.append(cell.label + (cell.rowLabel.map { " · \($0)" } ?? ""))
            }
        } else if let row = d.rowPosition {
            fields.append(row)
        }
        fields += hints
        if let scope = d.scopeLabel, web.storybook?.context != .iframe { fields.append(scope) }
        if let context = d.context, !context.isEmpty {
            let labels = context.filter { $0.text != d.label }.prefix(compact ? 2 : 4).map {
                labeled($0.title, $0.text)
            }
            if let n = reference(page, marker.number, "context", labels) {
                if relative == nil { fields.append(localizedText("libellés comme #%lld", n)) }
            } else {
                fields += labels
            }
        } else if !d.unique, d.tableCell == nil, let parents = d.ancestors, !parents.isEmpty {
            fields.append(localizedText("dans") + " " + parents.reversed().joined(separator: " › "))
        }
        let paths = sources(web)
        if let n = reference(page, marker.number, "sources", paths) {
            detail.append(localizedText("sources comme #%lld", n))
        } else {
            detail += paths
        }
        detail.append(position(d.rectCssPx) + " px")
        detail += appearance(web, comparedTo: relative)
        if let e = d.evidence { detail += evidence(e) }
    }

    private func anchors(_ d: DOMTarget) -> [String] {
        var fields = [String]()
        let ids = d.identifiers ?? [:]
        let anchors = DOMTarget.anchorKeys
        func selector(_ key: String, _ id: String) -> String {
            key == "id" ? "#" + id : "[\(key)=\"\(id)\"]"
        }
        if let current = d.selector {
            let count = d.identifierMatches?.first { key, _ in
                guard let id = ids[key] else { return false }
                return current == selector(key, id)
            }?.value
            let repeated = count.flatMap { $0 > 1 ? " ×\($0)" : nil } ?? ""
            let label = d.unique ? localizedText("unique") : localizedText("ambigu") + repeated
            fields.append("`\(current)` (\(label))")
        }
        let keys = anchors + ids.keys.filter { !anchors.contains($0) }.sorted()
        let hints = keys.compactMap { key -> String? in
            guard let id = ids[key], d.selector != selector(key, id) else { return nil }
            if d.selector?.hasSuffix(" " + selector(key, id)) == true && d.identifierMatches?[key] == nil { return nil }
            if !anchors.contains(key) && id == d.label { return nil }
            return "`\(key)=\(id)`" + DOMTarget.matchSuffix(d.identifierMatches?[key])
        }
        fields += hints.prefix(compact ? 1 : 2)
        if let parents = d.ancestorTestIDs, let nearest = parents.indices.last {
            // A repeated row is often meaningful only within its nearest unique container.
            let counts = d.ancestorTestIDMatches
            let unique = parents.indices.last { counts?[$0] == 1 }
            let chosen = Set([nearest, unique ?? nearest]).sorted()
            let trail = chosen.compactMap { index -> String? in
                let id = parents[index]
                if d.selector?.contains("[data-testid=\"\(id)\"] ") == true { return nil }
                return "`\(id)`" + DOMTarget.matchSuffix(counts?[index])
            }
            if !trail.isEmpty {
                fields.append(localizedText("dans") + " data-testid " + trail.joined(separator: " › "))
            }
        }
        return fields
    }

    private func sources(_ web: WebObservation) -> [String] {
        var result: [String] = []
        let components = web.components ?? []
        if web.framework != nil, let title = web.componentTitle {
            result.append(title)
        }
        if components.last?.via == "react-sentry" { result.append("Sentry") }
        if let ancestor = web.reactAncestor {
            result.append(ancestor.name + " (" + localizedText("parent possible") + ")")
        }
        if web.framework == .vue, components.count > 5,
            let first = components.firstIndex(where: { $0.definition != nil })
        {
            // Start at application code. Retain the control at the boundary
            // with a library and the actual host, but not every internal wrapper.
            let names = components.indices.dropFirst(first).compactMap { i -> String? in
                if components[i].definition != nil || i == components.count - 1
                    || (i > first && components[i - 1].definition != nil)
                {
                    return components[i].name
                }
                return nil
            }
            result.append(names.suffix(5).joined(separator: " > "))
        } else if !components.isEmpty {
            let names = components.map(\.name)
            let relevant = components.enumerated().filter { i, c in
                i == 0 || i == components.count - 1 || c.ownerCandidate == true
                    || !["Transition", "KeepAlive", "Suspense", "RouterView", "Teleport", "BaseTransition"].contains(
                        c.name)
            }.map { $0.element.name }
            result.append((relevant.count > 5 ? [names[0]] + relevant.suffix(4) : relevant).joined(separator: " > "))
        }
        if let slot = web.slot { result.append("slot `\(slot)`") }
        var shown = Set<String>()
        func location(_ path: String, _ label: String) {
            guard shown.insert(path).inserted else { return }
            var role = label
            if let inspector = web.nuxtInspector, inspector.source.display == path {
                role += " · " + inspector.label
            }
            if let nuxt = web.nuxt, label != nuxt.label,
                nuxt.source.display == path || (nuxt.source.line == nil && path.hasPrefix(nuxt.source.file + ":"))
            {
                role += " · " + nuxt.label
                shown.insert(nuxt.source.display)
            }
            result.append("`\(path)` (\(role))")
        }
        if let usage = web.usage { location(usage.display, localizedText("usage observé")) }
        if let def = components.last?.definition { location(def.file, localizedText("définition")) }
        if web.usage == nil {
            if let template = web.template {
                let label =
                    template.via == "react-sentry"
                    ? localizedText("fichier indiqué")
                    : (web.framework == .react ? localizedText("JSX rendu") : "template")
                location(template.display, label)
            }
            if let ancestor = web.ancestorAnnotation { location(ancestor.source.display, ancestor.label) }
            var owner = components.last(where: { $0.ownerCandidate == true })?.definition
            if owner == nil, web.framework == .vue, components.last?.definition == nil {
                let parents = components.dropLast()
                owner =
                    parents.last(where: { $0.via == "vnode.ctx" && $0.definition != nil })?.definition
                    ?? parents.last(where: { $0.definition != nil })?.definition
            }
            if let owner, owner.file != web.template?.file {
                location(owner.file, localizedText("parent possible"))
            }
        }
        if let nuxt = web.nuxt { location(nuxt.source.display, nuxt.label) }
        for annotation in (web.sourceAnnotations ?? []).prefix(compact ? 1 : 2) {
            location(annotation.source.display, annotation.label + " · " + annotation.source.via)
        }
        for item in (web.vueStyles ?? []).filter({ $0.file != web.template?.file }).prefix(compact ? 1 : 2) {
            location(item.file, item.label)
        }
        return result
    }

    private func appearance(_ web: WebObservation, comparedTo other: Marker?) -> [String] {
        guard let css = web.css else { return [] }
        var result: [String] = []
        if !compact, let radius = css["borderRadius"], radius != "0px" {
            result.append(localizedText("rayon") + " " + radius)
        }
        if let other, let old = other.web?.css, css["fontSize"] != nil, css["fontFamily"] != nil,
            ["fontSize", "fontFamily", "fontWeight", "lineHeight"].allSatisfy({ css[$0] == old[$0] && css[$0] != nil })
        {
            result.append(localizedText("même typo que #%lld", other.number))
        } else {
            if let size = css["fontSize"] {
                var font = size
                if !compact, let line = css["lineHeight"], line != "normal" { font += "/" + line }
                if let family = css["fontFamily"]?.split(separator: ",").first {
                    let name = family.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    if !name.isEmpty && name.count <= 36 { font = name + " " + font }
                }
                result.append(font)
            }
            if let weight = css["fontWeight"] { result.append(localizedText("graisse") + " " + weight) }
        }
        if let color = css["color"] {
            let key =
                other?.web?.css?["color"].map { $0 != color } == true
                ? localizedText("couleur différente") : localizedText("texte")
            result.append(key + " " + color)
        }
        if !compact, let classes = web.dom?.textClasses, !classes.isEmpty {
            result.append("`" + classes.joined(separator: " ") + "`")
        }
        if !compact, let color = css["backgroundColor"], !color.contains("0, 0, 0, 0") {
            result.append(localizedText("fond") + " " + color)
        }
        return result
    }
    private func evidence(_ e: TextEvidence) -> [String] {
        var result: [String] = []
        var notes: [String] = []
        for (axis, content, visible, overflow) in [
            ("x", e.scrollWidth, e.clientWidth, e.overflowX), ("y", e.scrollHeight, e.clientHeight, e.overflowY),
        ] {
            if let content, let visible, visible > 0, content > visible {
                notes.append(
                    localizedText("débordement mesuré") + " \(axis) \(content)>\(visible) px"
                        + (overflow.map { " (\($0))" } ?? ""))
            }
        }
        if e.textOverflow == "ellipsis" { notes.append("CSS ellipsis") }
        if let clamp = e.lineClamp { notes.append("CSS line-clamp \(clamp)") }
        if !notes.isEmpty {
            result.append(
                ((e.depth ?? 0) > 0 ? localizedText("ancêtre DOM") + " · " : "") + notes.joined(separator: ", "))
        }
        if let hint = e.tooltip {
            result.append(
                (hint == "role=tooltip" ? localizedText("infobulle liée") : localizedText("indice d’infobulle"))
                    + " (\(hint))")
        }
        return result
    }
}
