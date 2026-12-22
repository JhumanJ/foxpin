import Foundation

/// The same boundary is applied on ingestion, archive read/write, clipboard and CLI output.
package enum Sanitizer {
    package static let styles: Set<String> = [
        "width", "height", "color", "backgroundColor", "fontFamily", "fontSize", "fontWeight", "lineHeight",
        "paddingTop", "paddingRight", "paddingBottom", "paddingLeft", "borderRadius", "borderWidth", "borderColor",
        "borderStyle", "opacity", "display", "alignItems", "alignSelf", "justifyContent", "gap", "flexDirection",
        "textAlign",
    ]
    private static func list(_ strings: [String]?, _ count: Int) -> [String]? {
        strings.map { $0.prefix(count).compactMap { Privacy.clean($0, limit: 80) } }
    }
    private static func style(_ input: String?) -> String? {
        guard let value = Privacy.clean(input, limit: 100),
            !value.lowercased().contains("url("), !value.contains(";"),
            value.range(of: #"^[\p{L}0-9 .,'%#()\/"_+-]+$"#, options: .regularExpression) != nil
        else { return nil }
        return value
    }
    package static func web(_ input: WebObservation) -> WebObservation? {
        var w = input
        guard Privacy.origin(w.origin) == w.origin,
            (1...100_000).contains(w.viewport.width), (1...100_000).contains(w.viewport.height),
            abs(w.viewport.scrollX) < 1e8, abs(w.viewport.scrollY) < 1e8,
            (0.05...32).contains(w.viewport.devicePixelRatio ?? 1), (0.05...32).contains(w.viewport.scale ?? 1)
        else { return nil }
        w.path = Privacy.path(w.path)
        w.query = Privacy.encodedQuery(w.query)
        if let group = w.pageGroup,
            group.utf8.count != 32 || group.range(of: #"^[a-f0-9]{32}$"#, options: .regularExpression) == nil
        {
            w.pageGroup = nil
        }
        if var d = w.dom {
            guard d.rectCssPx.valid, let tag = Privacy.identifier(d.tag, limit: 40) else { return nil }
            d.tag = tag
            d.leaf = Privacy.identifier(d.leaf, limit: 40)
            d.role = Privacy.identifier(d.role, limit: 40)
            d.label = Privacy.clean(d.label)
            d.labelSource =
                ["aria-label", "aria-labelledby", "text", "alt", "title", "label"].contains(d.labelSource ?? "")
                ? d.labelSource : nil
            context(&d)
            d.ancestors = list(d.ancestors, 3)
            d.scope = list(d.scope, 5)
            if !hasDescriptiveSelector(d) && !hasStructuralSelector(d) {
                d.selector = Privacy.clean(d.selector, limit: 240)
                if let selector = d.selector,
                    selector.range(of: #"(?i)\[\s*(value|href|src|style|on\w+)|[;\{\}$]"#, options: .regularExpression)
                        != nil
                {
                    d.selector = nil
                }
            }
            if d.selector == nil { d.unique = false }
            if var cell = d.tableCell, (1...1_000_000).contains(cell.row), (1...96).contains(cell.column) {
                cell.header = Privacy.clean(cell.header, limit: 60)
                d.tableCell = cell
            } else {
                d.tableCell = nil
            }
            d.textClasses = d.textClasses?.prefix(4).compactMap {
                guard let token = Privacy.identifier($0, limit: 34), Privacy.clean(token) != nil,
                    token.range(
                        of: #"^(?:(?:text|font|leading)-[a-z0-9-]+|tabular-nums)$"#, options: .regularExpression) != nil
                else { return nil }
                return token
            }
            w.dom = d
        }
        if let region = w.regionCssPx, !region.valid { return nil }
        w.intersects = list(w.intersects, 5)
        w.css = w.css?.filter { styles.contains($0.key) }.compactMapValues(style)
        if var l = w.layout, l.parentCssPx.valid, let display = style(l.display) {
            l.display = display
            l.gap = style(l.gap)
            l.direction = style(l.direction)
            if abs(l.nextGapPx ?? 0) > 50000 { l.nextGapPx = nil }
            if abs(l.previousGapPx ?? 0) > 50000 { l.previousGapPx = nil }
            w.layout = l
        } else {
            w.layout = nil
        }
        func component(_ item: Component) -> Component? {
            // Some libraries explicitly publish names like Styled(button).
            // Keep this grammar local to Fiber names, never to selectors or identifiers.
            guard let name = Privacy.clean(item.name, limit: 80), name == item.name,
                Privacy.identifier(name, limit: 80) != nil
                    || (item.isReactFiber
                        && name.range(
                            of: #"^(?:Styled|ForwardRef|Memo|WithTheme)\([A-Za-z][A-Za-z0-9_]{0,62}\)\z"#,
                            options: .regularExpression) != nil)
            else { return nil }
            let react = input.framework == .react
            guard (item.isReactFiber || item.via == "react-sentry") == react else { return nil }
            let definition =
                react || item.definition?.via.hasPrefix("react-") == true || item.definition?.via == "vue-tracer"
                ? nil : Privacy.source(item.definition)
            return Component(
                name: name, definition: definition,
                ownerCandidate: item.via == "react-sentry" ? nil : item.ownerCandidate,
                via: Privacy.identifier(item.via, limit: 40))
        }
        w.leafComponent = w.leafComponent.flatMap(component)
        w.leafComponent?.ownerCandidate = nil
        // A truncated chain or an invalid last entry would promote a parent
        // to the selected component. Do not reassign the hit during cleanup.
        if let chain = input.components, !chain.isEmpty, chain.count <= (w.leafComponent == nil ? 8 : 7),
            let selected = chain.last.flatMap(component), selected.ownerCandidate != true
        {
            w.components = chain.dropLast().compactMap(component) + [selected]
        } else {
            w.components = nil
        }
        if w.framework == .react, w.dom != nil, w.regionCssPx == nil, input.components == nil,
            let ancestor = w.reactAncestor.flatMap(component), ancestor.isReactFiber, ancestor.ownerCandidate == true,
            ancestor.name.range(of: #"^[A-Z][A-Za-z0-9_]{2,79}\z"#, options: .regularExpression) != nil
        {
            w.reactAncestor = ancestor
        } else {
            w.reactAncestor = nil
        }
        w.slot = slot(w)
        if let styles = w.vueStyles {
            var seen = Set<String>()
            let items = styles.prefix(4).compactMap { item -> VueStyle? in
                guard let file = Privacy.vueFile(item.file), seen.insert(file).inserted else { return nil }
                return VueStyle(file: file, relation: item.relation)
            }
            w.vueStyles = items.isEmpty || w.dom == nil ? nil : items
        }
        w.template = Privacy.source(w.template)
        w.usage = Privacy.source(w.usage)
        if w.framework == .react {
            // JSX at a rendered host is a template location, never a component definition.
            w.vueStyles = nil
            if !["react-host-jsx", "react-inspector", "react-sentry"].contains(w.template?.via ?? "") {
                w.template = nil
            }
            if w.usage?.via != "react-owner-jsx" || w.components?.allSatisfy(\.isReactFiber) != true
                || w.components?.dropLast().last?.ownerCandidate != true
                || w.components?.last?.ownerCandidate == true || w.template?.display == w.usage?.display
            {
                w.usage = nil
            }
        } else if w.template?.via.hasPrefix("react-") == true {
            w.template = nil
        }
        if w.framework != .react, let usage = w.usage {
            let owners = w.components?.filter { $0.ownerCandidate == true }.compactMap { $0.definition?.file } ?? []
            if !["verified-inspector-location", "vnode-inspector", "vue-tracer"].contains(usage.via)
                || usage.line == nil
                || (usage.via == "vue-tracer" && w.components?.last?.definition == nil)
                || !owners.contains(usage.file) || usage.file == w.components?.last?.definition?.file
            {
                w.usage = nil
            }
        }
        let allowed = w.framework == .react ? ["react-inspector", "react-sentry"] : ["data-v-inspector"]
        if var ancestor = w.ancestorAnnotation, w.dom != nil, w.framework != nil, w.template == nil,
            w.components == nil, w.usage == nil, (1...3).contains(ancestor.depth),
            allowed.contains(ancestor.source.via), let source = Privacy.source(ancestor.source)
        {
            ancestor.source = source
            if w.framework == .react, let name = Privacy.identifier(ancestor.name, limit: 80) {
                ancestor.name = Privacy.clean(name)
            } else {
                ancestor.name = nil
            }
            w.ancestorAnnotation = ancestor
        } else {
            w.ancestorAnnotation = nil
        }
        w.nuxt = nuxtEvidence(w)
        if w.dom?.scope == input.dom?.scope {
            w.storybook = w.storybook?.validated(in: w)
            w.sourceAnnotations = SourceAnnotation.validated(in: w)
        } else {
            w.storybook = nil
            w.sourceAnnotations = nil
        }
        if let inspection = w.nuxtInspector {
            let source = inspection.source
            if w.framework != .vue || w.dom == nil || w.dom?.scope?.isEmpty == false || w.regionCssPx != nil
                || source.line == nil || source.column == nil || Privacy.sensitiveName(source.file)
                || !(source == w.template && ["data-v-inspector", "vue-tracer"].contains(source.via)
                    || source == w.usage && ["vnode-inspector", "vue-tracer"].contains(source.via))
            {
                w.nuxtInspector = nil
            }
        }
        return w
    }

    private static func nuxtEvidence(_ web: WebObservation) -> NuxtEvidence? {
        guard let evidence = web.nuxt, web.framework == .vue, web.dom != nil,
            let source = Privacy.source(evidence.source), source == evidence.source, !Privacy.sensitiveName(source.file)
        else { return nil }
        // A filename alone cannot establish provenance. Keep the Nuxt label
        // only on the exact source already checked for this target.
        switch evidence.via {
        case .template:
            guard source == web.template, ["data-v-inspector", "vue-tracer"].contains(source.via) else { return nil }
        case .vue, .devtools:
            guard source.via == "type.__file", web.components?.contains(where: { $0.definition == source }) == true
            else { return nil }
        }
        let folder = source.file.split(separator: "/").dropLast().first {
            ["pages", "layouts", "components"].contains($0)
        }
        guard folder.map(String.init) == evidence.kind.rawValue + "s" else { return nil }
        return NuxtEvidence(kind: evidence.kind, via: evidence.via, source: source)
    }
    package static func marker(_ input: Marker) -> Marker {
        var m = input
        if let reason = m.warnings.first(where: { [.privateWindow, .sensitive, .excluded].contains($0) }) {
            m.redact(reason)
            return m
        }
        if let point = m.screenPointPt, !point.valid { m.screenPointPt = nil }
        if let region = m.regionPt, !region.valid { m.regionPt = nil }
        if var app = m.app {
            app.name = Privacy.clean(app.name, limit: 80) ?? "Application"
            app.bundleID = Privacy.identifier(app.bundleID, limit: 180) ?? ""
            if app.windowPt?.valid == false { app.windowPt = nil }
            m.app = app
        }
        if var ax = m.ax {
            if ax.role.contains("Secure") || ax.subrole?.contains("Secure") == true {
                m.redact(.sensitive)
                return m
            }
            ax.role = Privacy.identifier(ax.role) ?? "AXUnknown"
            ax.subrole = Privacy.identifier(ax.subrole)
            ax.identifier = Privacy.identifier(Privacy.clean(ax.identifier, limit: 80))
            ax.label = ["AXTextField", "AXTextArea", "AXComboBox"].contains(ax.role) ? nil : Privacy.clean(ax.label)
            ax.ancestors = list(ax.ancestors, 3) ?? []
            if ax.rectPt?.valid == false { ax.rectPt = nil }
            m.ax = m.kind == .region ? nil : ax
        }
        m.web = m.web.flatMap(web)
        if m.kind == .region || m.warnings.contains(.crossOrigin) {
            m.web?.sourceAnnotations = nil
            m.web?.storybook = nil
            m.web?.reactAncestor = nil
        }
        if m.warnings.contains(.crossOrigin) {
            m.web?.dom?.context = nil
            m.web?.dom?.removeCrossOriginIdentifiers()
            m.web?.dom?.evidence = nil
            m.web?.dom?.nodePath = nil
            m.web?.dom?.tableCell?.rowLabel = nil
            m.web?.dom?.tableCell?.rowPath = nil
            m.web?.slot = nil
            m.web?.nuxt = nil
            m.web?.nuxtInspector = nil
        }
        if m.kind == .region {
            m.web?.dom = nil
            m.web?.css = nil
            m.web?.framework = nil
            m.web?.components = nil
            m.web?.leafComponent = nil
            m.web?.slot = nil
            m.web?.usage = nil
            m.web?.template = nil
            m.web?.nuxt = nil
            m.web?.nuxtInspector = nil
            m.web?.vueStyles = nil
        }
        return m
    }
    package static func session(_ input: Session) -> Session {
        var s = input
        s.markers = s.markers.map(marker)
        s.actions = s.actions.map { Navigation.sanitized($0) }
        return s
    }
}

extension Navigation {
    static func sanitized(_ input: Navigation) -> Navigation {
        var n = input
        n.app = Privacy.clean(n.app, limit: 80)
        n.role = Privacy.identifier(n.role)
        let clickable = ["AXButton", "AXMenuItem", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXTab"]
        let modal = ["AXDialog", "AXSheet"]
        if let page = n.page {
            guard [.page, .modal, .click].contains(n.kind), let origin = Privacy.origin(page),
                let address = Sanitizer.observedAddress(origin: origin, url: page)
            else {
                return Navigation(n.kind, n.offsetMs)
            }
            n.page = address
            if n.kind == .page {
                n.role = nil
                n.label = nil
            } else {
                let allowed = n.kind == .modal ? modal : clickable
                guard let role = n.role, allowed.contains(role) else { return Navigation(n.kind, n.offsetMs) }
                n.label = Sanitizer.localLabel(n.label, limit: 80)
            }
        } else if n.kind == .modal {
            guard let role = n.role, modal.contains(role) else { return Navigation(.modal, n.offsetMs) }
            n.label = Sanitizer.localLabel(n.label, limit: 80)
        } else {
            // Keep the original read contract for pre-1.0.4 native click labels.
            n.label = n.role.map { clickable.contains($0) } == true ? Privacy.clean(n.label, limit: 80) : nil
        }
        return n
    }
}
