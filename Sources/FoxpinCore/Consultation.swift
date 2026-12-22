import Foundation

extension Placement {
    package var title: String {
        switch self {
        case .word: localizedText("Aligné sur un mot")
        case .pause: localizedText("Dans une pause")
        case .segment: localizedText("Placement approximatif")
        case .standalone: localizedText("Sans dictée")
        }
    }
}

extension DOMTarget {
    var scopeLabel: String? {
        guard let scope, !scope.isEmpty else { return nil }
        return scope.map { value in
            switch value {
            case "iframe isolée": localizedText("iframe isolée")
            case "iframe même origine": localizedText("iframe même origine")
            default: value
            }
        }.joined(separator: " → ")
    }
}
extension Navigation.Kind {
    var title: String {
        switch self {
        case .scroll: localizedText("Défilement")
        case .click: localizedText("Clic")
        case .switchApp: localizedText("Changement d’app")
        case .page: localizedText("Changement de page")
        case .modal: localizedText("Dialogue observé")
        }
    }
}

package enum Section: String, Codable, CaseIterable, Sendable {
    case components, dom, css, ax
}

package struct Detail: Encodable {
    package let number: Int
    package let offsetMs: Int
    package let kind: Marker.Kind
    package let placement: Placement
    package let warnings: [Reason]
    package var missing: [Section] = []
    package var application: Application?
    package var screenPointPt: Point?
    package var regionPt: Box?
    package var assets: Assets?
    package var framework: WebFramework?
    package var nuxt: NuxtEvidence?
    package var nuxtInspector: NuxtInspection?
    package var sourceAnnotations: [SourceAnnotation]?
    package var storybook: StorybookSelection?
    package var components: [Component]?
    package var reactAncestor: Component?
    package var leafComponent: Component?
    package var slot: String?
    package var vueStyles: [VueStyle]?
    package var usage: SourceLocation?
    package var template: SourceLocation?
    package var ancestorAnnotation: AncestorAnnotation?
    package var origin: String?
    package var path: String?
    package var query: String?
    package var dom: DOMTarget?
    package var regionCssPx: Box?
    package var intersects: [String]?
    package var viewport: Viewport?
    package var css: [String: String]?
    package var evidence: TextEvidence?
    package var layout: Layout?
    package var ax: AXTarget?

    package init(_ marker: Marker, sections: Set<Section>) {
        let m = Sanitizer.marker(marker)
        number = m.number
        offsetMs = m.offsetMs
        kind = m.kind
        placement = m.placement
        warnings = m.warnings
        if sections.isEmpty {
            application = m.app
            screenPointPt = m.screenPointPt
            regionPt = m.regionPt
            assets = m.assets
        }
        let web = m.web
        for part in Section.allCases where sections.isEmpty || sections.contains(part) {
            switch part {
            case .ax:
                ax = m.ax
                if ax == nil { missing.append(part) }
            case .components:
                storybook = web?.storybook
                sourceAnnotations = web?.sourceAnnotations
                framework = web?.componentFramework
                nuxt = web?.nuxt
                nuxtInspector = web?.nuxtInspector
                components = web?.components
                reactAncestor = web?.reactAncestor
                vueStyles = web?.vueStyles
                leafComponent = web?.leafComponent
                slot = web?.slot
                usage = web?.usage
                template = web?.template
                ancestorAnnotation = web?.ancestorAnnotation
                if (components ?? []).isEmpty && reactAncestor == nil && leafComponent == nil && usage == nil
                    && template == nil
                    && ancestorAnnotation == nil && vueStyles == nil && sourceAnnotations == nil && storybook == nil
                {
                    missing.append(part)
                }
            case .dom:
                storybook = web?.storybook
                dom = web?.dom
                regionCssPx = web?.regionCssPx
                viewport = web?.viewport
                origin = web?.origin
                path = web?.path
                query = web?.query
                intersects = web?.intersects
                if dom == nil && regionCssPx == nil { missing.append(part) }
            case .css:
                vueStyles = web?.vueStyles
                css = web?.css
                layout = web?.layout
                if dom == nil { evidence = web?.dom?.evidence }
                if (css ?? [:]).isEmpty && layout == nil && vueStyles == nil && web?.dom?.evidence == nil {
                    missing.append(part)
                }
            }
        }
    }

    package func human(_ marker: Marker, sections: Set<Section>) -> String {
        var lines = ["[#\(number)] \(Composer.time(offsetMs)) · \(placement.title)"]
        if sections.isEmpty { lines.append(Composer.card(marker)) }
        if !sections.isEmpty, let storybook { lines.append(storybook.label) }
        func box(_ value: Box) -> String {
            String(format: "x=%.1f y=%.1f %.1f×%.1f", value.x, value.y, value.width, value.height)
        }
        if let framework, !sections.isEmpty { lines.append(framework.title) }
        if let components {
            for c in components {
                var label = c.name + (c.ownerCandidate == true ? " · " + localizedText("parent possible") : "")
                if let name = c.devToolsName { label += " · " + name }
                if let definition = c.definition {
                    label += " · " + localizedText("définition") + " \(definition.display) (\(definition.via))"
                    if nuxt?.source == definition, let nuxt { label += " · " + nuxt.label }
                }
                lines.append(label)
            }
        }
        if let reactAncestor {
            lines.append(reactAncestor.name + " · " + localizedText("parent possible"))
        }
        if let leafComponent {
            var line = localizedText("Sous-élément") + " · \(leafComponent.name)"
            if let name = leafComponent.devToolsName { line += " · " + name }
            if let file = leafComponent.definition {
                line += " · " + localizedText("définition") + " \(file.display) (\(file.via))"
            }
            lines.append(line)
        }
        if let slot { lines.append(localizedText("Slot Vue") + " · " + slot) }
        func corroboration(_ source: SourceLocation) -> String {
            guard let nuxtInspector, nuxtInspector.source == source else { return "" }
            return " · " + nuxtInspector.label
        }
        if let usage {
            lines.append(localizedText("Usage observé") + " · \(usage.display) (\(usage.via))" + corroboration(usage))
        }
        if let template {
            let label =
                template.via == "react-sentry"
                ? localizedText("Fichier indiqué")
                : (framework == .react ? localizedText("JSX rendu") : localizedText("Template observé"))
            var line = "\(label) · \(template.display) (\(template.via))" + corroboration(template)
            if nuxt?.source == template, let nuxt { line += " · " + nuxt.label }
            lines.append(line)
        }
        if let ancestor = ancestorAnnotation {
            lines.append("\(ancestor.label) · \(ancestor.source.display) (\(ancestor.source.via))")
        }
        for item in sourceAnnotations ?? [] {
            lines.append("\(item.label) · \(item.source.display) (\(item.source.via))")
        }
        for style in vueStyles ?? [] {
            lines.append("\(style.file) · \(style.label) (Vite)")
        }
        if let origin, let path { lines.append(Privacy.address(origin: origin, path: path, query: query)) }
        if let d = dom {
            lines.append(
                [
                    d.role ?? d.tag, d.label, d.leaf.map { localizedText("feuille %@", $0) },
                    d.selector.map { "\($0) (\(d.unique ? localizedText("unique") : localizedText("ambigu")))" },
                    box(d.rectCssPx) + " CSS px",
                ].compactMap { $0 }.joined(separator: " · "))
            for item in d.context ?? [] { lines.append(item.title + " · " + item.text) }
            if let ids = d.ancestorTestIDs, !ids.isEmpty {
                let trail = ids.enumerated().map { index, id in
                    "[data-testid=\"\(id)\"]" + DOMTarget.matchSuffix(d.ancestorTestIDMatches?[index])
                }
                lines.append("DOM · " + trail.joined(separator: " › "))
            }
            if let attributes = d.identifiers {
                let fields = attributes.keys.sorted().map { key in
                    "\(key)=\(attributes[key]!)" + DOMTarget.matchSuffix(d.identifierMatches?[key])
                }
                lines.append(fields.joined(separator: " · "))
            }
            if let row = d.rowPosition { lines.append(row) }
            if let cell = d.tableCell { lines.append(cell.label + (cell.rowLabel.map { " · " + $0 } ?? "")) }
            if let tokens = d.textClasses, !tokens.isEmpty {
                lines.append(localizedText("Classes") + " · " + tokens.joined(separator: " "))
            }
            if let scope = d.scopeLabel { lines.append(scope) }
            if let ancestors = d.ancestors, !ancestors.isEmpty { lines.append(ancestors.joined(separator: " > ")) }
        }
        if let regionCssPx { lines.append(localizedText("Zone") + " · \(box(regionCssPx)) CSS px") }
        if let e = evidence ?? dom?.evidence {
            let values = [
                e.clientWidth.map { "clientWidth=\($0)" }, e.scrollWidth.map { "scrollWidth=\($0)" },
                e.clientHeight.map { "clientHeight=\($0)" }, e.scrollHeight.map { "scrollHeight=\($0)" },
                e.overflowX.map { "overflowX=\($0)" }, e.overflowY.map { "overflowY=\($0)" },
                e.textOverflow.map { "textOverflow=\($0)" }, e.whiteSpace.map { "whiteSpace=\($0)" },
                e.lineClamp.map { "lineClamp=\($0)" },
            ].compactMap { $0 }
            if !values.isEmpty {
                let source =
                    e.depth == 2
                    ? localizedText("Grand-parent") : (e.depth == 1 ? localizedText("Parent") : localizedText("Cible"))
                lines.append(source + " · " + values.joined(separator: " · "))
            }
            if let hint = e.tooltip { lines.append(localizedText("Indice d’infobulle") + " · " + hint) }
        }
        if let intersects, !intersects.isEmpty {
            lines.append(localizedText("Éléments croisés") + " · " + intersects.joined(separator: " · "))
        }
        if let css, !css.isEmpty {
            let keys =
                sections.isEmpty
                ? ["fontFamily", "fontSize", "lineHeight", "fontWeight", "gap", "borderRadius", "color"]
                : css.keys.sorted()
            lines.append(keys.compactMap { key in css[key].map { "\(key)=\($0)" } }.joined(separator: " · "))
        }
        if let l = layout {
            lines.append(
                localizedText("Parent") + " \(l.display) · \(box(l.parentCssPx)) CSS px"
                    + (l.gap.map { " · gap \($0)" } ?? ""))
            if let previous = l.previousGapPx {
                lines.append(localizedText("Distance précédente mesurée") + " · \(previous) px")
            }
            if let next = l.nextGapPx { lines.append(localizedText("Distance suivante mesurée") + " · \(next) px") }
        }
        if let ax {
            lines.append(
                [ax.role, ax.subrole, ax.label, ax.identifier, ax.rectPt.map { box($0) + " pt" }].compactMap { $0 }
                    .joined(separator: " · "))
            if !ax.ancestors.isEmpty { lines.append(ax.ancestors.joined(separator: " > ")) }
        }
        if !warnings.isEmpty { lines.append(warnings.map(\.message).joined(separator: " · ")) }
        for item in missing where !sections.isEmpty { lines.append(localizedText("Section %@ absente", item.rawValue)) }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

package struct TimelineEntry: Codable {
    package let offsetMs: Int
    package let type: String
    package let text: String
    package var endMs: Int?
    package var number: Int?
    package var placement: Placement?
    package var action: Navigation?
    package static func entries(_ session: Session, human: Bool = false) -> [TimelineEntry] {
        let s = Sanitizer.session(session)
        var entries = s.speech.map {
            TimelineEntry(offsetMs: $0.startMs, type: "comment", text: $0.failure?.message ?? $0.text, endMs: $0.endMs)
        }
        entries += s.markers.map {
            TimelineEntry(
                offsetMs: $0.offsetMs, type: "marker", text: $0.shortLabel, number: $0.number, placement: $0.placement)
        }
        for a in s.actions {
            entries.append(
                TimelineEntry(
                    offsetMs: a.offsetMs, type: "action",
                    text: [human ? a.kind.title : a.kind.rawValue, a.app, a.role, a.label, a.page].compactMap { $0 }
                        .joined(
                            separator: " · "),
                    endMs: a.endMs, action: a))
        }
        return entries.sorted { ($0.offsetMs, $0.number ?? 0) < ($1.offsetMs, $1.number ?? 0) }
    }
    package var line: String {
        let span = Composer.time(offsetMs) + (endMs.map { "–\(Composer.time($0))" } ?? "")
        let label = number.map { "[#\($0)]" } ?? (type == "comment" ? localizedText("Dictée") : localizedText("Action"))
        return "\(span) · \(label) · \(text)" + (placement.map { " · \($0.title)" } ?? "")
    }
}
