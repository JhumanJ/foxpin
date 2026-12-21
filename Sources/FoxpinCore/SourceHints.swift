import Foundation

/// A DOM attribute describes the annotated node. It is not a runtime component,
/// a definition, or evidence that a particular parent instantiated that component.
package struct SourceAnnotation: Codable, Equatable, Sendable {
    package let depth: Int
    package let source: SourceLocation

    package var label: String {
        depth == 0 ? localizedText("Annotation de la cible") : localizedText("Annotation du parent DOM +%lld", depth)
    }

    private var valid: Bool {
        let path = source.file
        let vue = path.hasSuffix(".vue")
        guard source.via == "data-insp-path" || (source.via == "data-tsd-source" && !vue),
            (1...2_000_000).contains(source.line ?? 0), (1...2_000_000).contains(source.column ?? 0),
            !Privacy.sensitiveName(path),
            path.range(of: #"\A[\p{L}\d._/\[\]() +~-]+\z"#, options: .regularExpression) != nil,
            Privacy.sourceFile(path, jsx: !vue) == path,
            path.range(
                of: #"(?i)\d{6}|[a-f0-9]{12}|(?:^|/)(?:\.|sk-|ghp_|github_pat_)"#,
                options: .regularExpression) == nil,
            path.range(
                of: #"(?i)(?:^|/)(?:users|home|var|volumes|node_modules|dist|build)/"#,
                options: .regularExpression) == nil
        else { return false }
        return true
    }

    static func validated(in web: WebObservation) -> [Self]? {
        guard let annotations = web.sourceAnnotations, (1...2).contains(annotations.count),
            web.dom != nil, web.regionCssPx == nil, web.dom?.scope?.contains("iframe isolée") != true,
            annotations.allSatisfy({ (0...3).contains($0.depth) }),
            annotations.count == 1 || (annotations[0].depth == 0 && annotations[1].depth > 0)
        else { return nil }
        let safe = annotations.filter(\.valid)
        return safe.isEmpty ? nil : safe
    }
}

/// The manager's selected story is context for the page, never the source of a manager button.
package struct StorybookSelection: Codable, Equatable, Hashable, Sendable {
    package enum Context: String, Codable, Sendable { case manager, iframe, preview }
    package let id: String
    package let context: Context

    package var label: String {
        switch context {
        case .manager: localizedText("Interface Storybook · sélection %@", id)
        case .iframe: "Storybook · iframe · " + id
        case .preview: localizedText("Aperçu Storybook · %@", id)
        }
    }

    private static func valid(_ value: String) -> Bool {
        (4...34).contains(value.utf8.count) && Privacy.clean(value) == value && !Privacy.sensitiveName(value)
            && value.range(
                of: #"\A[a-z][a-z0-9]*(?:-[a-z0-9]+)*--[a-z][a-z0-9]*(?:-[a-z0-9]+)*\z"#,
                options: .regularExpression) != nil
            && value.range(
                of: #"\d{5}|[0-9a-f]{9}|(?:^|-)(?:sk|ghp|jwt|otp|key|auth|api)(?:-|$)"#,
                options: .regularExpression) == nil
    }

    static func selectedID(in url: URLComponents) -> String? {
        let preview = url.percentEncodedPath.hasSuffix("/iframe.html")
        let name = preview ? "id" : "path"
        guard let query = url.percentEncodedQuery, query.utf8.count < 4096, let items = url.queryItems else {
            return nil
        }
        if preview {
            let modes = items.filter { $0.name == "viewMode" }
            guard modes.count == 1, modes.first?.value == "story", !items.contains(where: { $0.name == "path" })
            else { return nil }
        } else if items.contains(where: { $0.name == "id" || $0.name == "viewMode" }) {
            return nil
        }
        let values = items.filter { $0.name == name }
        guard values.count == 1, let value = values.first?.value,
            preview || value.hasPrefix("/story/")
        else { return nil }
        let id = preview ? value : String(value.dropFirst("/story/".count))
        return valid(id) ? id : nil
    }

    func validated(in web: WebObservation) -> Self? {
        guard let dom = web.dom, web.regionCssPx == nil, Self.valid(id),
            web.path.hasSuffix("/iframe.html") == (context == .preview)
        else { return nil }
        let expected = context == .iframe ? ["iframe #storybook-preview-iframe"] : []
        return (dom.scope ?? []) == expected ? self : nil
    }
}
