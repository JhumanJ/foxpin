import Foundation

package enum Product {
    package static let version = "1.2.1"
    package static let schema = 1
    #if DEBUG
        package static let bundleID = "net.nahum.foxpin.development"
        private static let dataFolder = ".foxpin-development"
    #else
        package static let bundleID = "net.nahum.foxpin"
        private static let dataFolder = ".foxpin"
    #endif
    package static let skill = "foxpin-feedback"
    package static var home: URL {
        let env = ProcessInfo.processInfo.environment
        if let path = env["FOXPIN_HOME"] ?? env["TACK_FEEDBACK_HOME"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(dataFolder)
    }
}

extension UUID {
    package var key: String { uuidString.lowercased() }
    package static func canonical(_ value: String) -> UUID? {
        guard value.utf8.count == 36, let id = UUID(uuidString: value), value.lowercased() == id.key else { return nil }
        return id
    }
}

package enum Engine: String, Codable, CaseIterable, Sendable {
    case openAI = "gpt-transcribe"
    case local = "parakeet-ultra"
    case none
}

package enum Reason: String, Codable, Error, Sendable, CaseIterable {
    // Keep the original raw code readable in older archives and CLI JSON.
    case legacyScriptDisabled = "jsDisabled"
    case devToolsDisconnected
    case permissionDenied, noMetadata, targetChanged, ambiguousWindow, timeout, sensitive, excluded
    case assetMissing, noWindow, noElement, noWebArea, unknownPrivacy, originDenied, uncertainGeometry
    case invalidResponse, unavailable, busy, cancelled, crossOrigin, noImagePermission, privateWindow
    case emptyResponse, transcriptionRefused, localLanguage
    case missingKey, rejectedKey, tooLarge, rateLimit, network, server, localModel, noSpeech, audioInterrupted
    case microphoneUnavailable
    case keychainRead, openAIPermission, openAIQuota, openAICredits, openAISpendingLimit, openAIModel
    package var message: String {
        switch self {
        case .permissionDenied: localizedText("Autorisation refusée")
        case .legacyScriptDisabled: localizedText("Chrome indisponible")
        case .devToolsDisconnected: localizedText("DevTools déconnecté")
        case .noMetadata: localizedText("Composant non identifié sur cette cible")
        case .targetChanged: localizedText("La cible a changé")
        case .ambiguousWindow: localizedText("Fenêtre ambiguë")
        case .timeout: localizedText("Délai dépassé")
        case .sensitive, .excluded, .privateWindow: localizedText("Cible protégée")
        case .assetMissing: localizedText("Capture indisponible")
        case .noWindow: localizedText("Fenêtre introuvable")
        case .noElement: localizedText("Élément non identifié")
        case .noWebArea: localizedText("Surface web non identifiée")
        case .unknownPrivacy: localizedText("Confidentialité non vérifiée")
        case .originDenied: localizedText("Site non autorisé dans Foxpin")
        case .uncertainGeometry: localizedText("Position incertaine")
        case .invalidResponse: localizedText("Format de réponse non reconnu")
        case .emptyResponse: localizedText("Le service de transcription n’a renvoyé aucune réponse")
        case .transcriptionRefused: localizedText("La demande de transcription a été refusée")
        case .unavailable: localizedText("Service indisponible")
        case .busy: localizedText("Fournisseur occupé")
        case .cancelled: localizedText("Annulé")
        case .crossOrigin: localizedText("Cadre d’une autre origine")
        case .noImagePermission: localizedText("Accès à l’écran désactivé")
        case .missingKey: localizedText("Ajoutez une clé OpenAI dans les réglages")
        case .rejectedKey: localizedText("Clé OpenAI invalide ou refusée")
        case .tooLarge: localizedText("Extrait audio trop volumineux")
        case .keychainRead: localizedText("Impossible de lire la clé dans le Trousseau")
        case .openAIPermission: localizedText("Accès à la transcription refusé")
        case .openAIQuota: localizedText("Quota API OpenAI épuisé")
        case .openAICredits: localizedText("Crédits API OpenAI épuisés")
        case .openAISpendingLimit: localizedText("Plafond de dépenses OpenAI atteint")
        case .openAIModel: localizedText("Modèle de transcription indisponible")
        case .rateLimit: localizedText("Trop de requêtes OpenAI")
        case .network: localizedText("Connexion indisponible")
        case .server: localizedText("Erreur du service de transcription")
        case .localLanguage: DictationLanguage.limitation
        case .localModel: localizedText("Installez ou vérifiez Parakeet dans les réglages")
        case .noSpeech: localizedText("Aucune voix détectée")
        case .audioInterrupted: localizedText("Entrée audio interrompue")
        case .microphoneUnavailable: localizedText("Microphone indisponible")
        }
    }
}

package struct Application: Codable, Equatable, Sendable {
    package var name: String
    package var bundleID: String
    package var pid: Int32?
    package var windowID: UInt32?
    package var windowPt: Box?
    package var displayID: UInt32?
    package init(
        _ name: String, _ bundleID: String, pid: Int32? = nil, windowID: UInt32? = nil,
        windowPt: Box? = nil, displayID: UInt32? = nil
    ) {
        self.name = name
        self.bundleID = bundleID
        self.pid = pid
        self.windowID = windowID
        self.windowPt = windowPt
        self.displayID = displayID
    }
}

package struct AXTarget: Codable, Equatable, Sendable {
    package var role: String
    package var label: String?
    package var subrole: String?
    package var identifier: String?
    package var disabled: Bool?
    package var selected: Bool?
    package var rectPt: Box?
    package var ancestors: [String]
    package init(
        _ role: String, label: String? = nil, subrole: String? = nil,
        identifier: String? = nil, disabled: Bool? = nil, selected: Bool? = nil,
        rectPt: Box? = nil, ancestors: [String] = []
    ) {
        self.role = role
        self.label = label
        self.subrole = subrole
        self.identifier = identifier
        self.disabled = disabled
        self.selected = selected
        self.rectPt = rectPt
        self.ancestors = ancestors
    }
}

package struct SourceLocation: Codable, Equatable, Sendable {
    package var file: String
    package var line: Int?
    package var column: Int?
    package var via: String
    package var display: String {
        file + (line.map { ":\($0)" } ?? "") + (column.map { ":\($0)" } ?? "")
    }
}
package struct Component: Codable, Equatable, Sendable {
    package var name: String
    package var definition: SourceLocation?
    package var ownerCandidate: Bool?
    package var via: String?
    var isReactFiber: Bool { via == "react-fiber" || via == "react-devtools" }
    var devToolsName: String? {
        switch via {
        case "vueDevTools", "vueDevTools.file-name": "Vue DevTools"
        case "react-devtools": "React DevTools"
        default: nil
        }
    }
}

/// Additional provenance on an existing Vue source, never a separate renderer.
package struct NuxtEvidence: Codable, Equatable, Sendable {
    package enum Kind: String, Codable, Sendable { case page, layout, component }
    package enum Via: String, Codable, Sendable {
        case vue, template
        case devtools = "nuxt-devtools"
    }
    package let kind: Kind
    package let via: Via
    package let source: SourceLocation
    package var label: String {
        let name = via == .devtools ? "Nuxt DevTools" : "Nuxt"
        switch kind {
        case .page: return localizedText("Page %@", name)
        case .layout: return localizedText("Layout %@", name)
        case .component: return localizedText("Composant %@", name)
        }
    }
}
/// A visible Nuxt inspector agreeing with a separate, live target source.
/// This is corroboration, never an additional component or an inferred call.
package struct NuxtInspection: Codable, Equatable, Sendable {
    package enum Surface: String, Codable, Sendable {
        case overlay = "vue-tracer-overlay"
        case panel = "nuxt-devtools-inspect-panel"
    }
    package let via: Surface
    package let source: SourceLocation
    package var label: String {
        via == .panel ? localizedText("Panneau Nuxt") : localizedText("Survol Nuxt")
    }
}
package struct AncestorAnnotation: Codable, Equatable, Sendable {
    package let depth: Int
    package var source: SourceLocation
    package var name: String?
    package var label: String {
        localizedText("ancêtre DOM") + (name.map { " · \($0)" } ?? "")
    }
}
package struct TableCell: Codable, Equatable, Sendable {
    package let row: Int
    package let column: Int
    package var header: String?
    package var rowLabel: String?
    package var rowPath: [Int]?
    package var label: String {
        let heading = header.map { " « \($0) »" } ?? ""
        return localizedText("ligne %lld, colonne %lld", row, column) + heading
    }
}
package struct DOMContext: Codable, Equatable, Sendable {
    package var kind: String
    package var text: String
}

/// Measurements describe a single box. A clipping style alone does not
/// demonstrate overflow, and the tooltip hint never contains its content.
package struct TextEvidence: Codable, Equatable, Sendable {
    package var clientWidth: Int?
    package var scrollWidth: Int?
    package var clientHeight: Int?
    package var scrollHeight: Int?
    package var overflowX: String?
    package var overflowY: String?
    package var textOverflow: String?
    package var whiteSpace: String?
    package var lineClamp: String?
    package var tooltip: String?
    package var depth: Int?
}

package struct DOMTarget: Codable, Equatable, Sendable {
    package var tag: String
    package var role: String?
    package var label: String?
    package var labelSource: String?
    package var tableCell: TableCell?
    package var textClasses: [String]?
    package var leaf: String?
    package var selector: String?
    package var unique: Bool
    package var rectCssPx: Box
    package var scope: [String]?
    package var ancestors: [String]?
    package var disabled: Bool?
    package var selected: Bool?
    package var context: [DOMContext]?
    package var identifiers: [String: String]?
    /// Counts in this DOM root at observation time, never a count of source calls.
    package var identifierMatches: [String: Int]?
    /// Stable DOM ancestors, outermost first. These are not framework owners.
    package var ancestorTestIDs: [String]?
    package var ancestorTestIDMatches: [Int]?
    package var tableRow: Int?
    /// Full path of one-based element indices below the document element.
    /// Only comparable inside the same verified page group.
    package var nodePath: [Int]?
    package var evidence: TextEvidence?
}
package struct Layout: Codable, Equatable, Sendable {
    package var parentCssPx: Box
    package var display: String
    package var gap: String?
    package var direction: String?
    package var previousGapPx: Double?
    package var nextGapPx: Double?
}
package struct Viewport: Codable, Equatable, Sendable {
    package var width: Double
    package var height: Double
    package var scrollX: Double
    package var scrollY: Double
    package var devicePixelRatio: Double?
    package var scale: Double?
}
package enum WebFramework: String, Codable, Sendable, CaseIterable {
    case react, vue
    package var title: String { self == .react ? "React" : "Vue" }
}

/// An exact DOM scope ID matched a Vite style module. This is not a
/// component definition, rendered hierarchy or invocation location.
package struct VueStyle: Codable, Equatable, Sendable {
    package enum Relation: String, Codable, Sendable {
        case element, leaf, ancestor

        package var label: String {
            switch self {
            case .element: localizedText("style Vue de la cible")
            case .leaf: localizedText("style Vue du sous-élément")
            case .ancestor: localizedText("style Vue d’un parent")
            }
        }
    }
    package let file: String
    package let relation: Relation

    package var label: String { relation.label }
}

package struct WebObservation: Codable, Equatable, Sendable {
    package var origin: String
    package var path: String
    /// Full query of the verified tab, without the leading question mark.
    package var query: String?
    package var viewport: Viewport
    package var dom: DOMTarget?
    package var regionCssPx: Box?
    package var intersects: [String]?
    package var css: [String: String]?
    package var layout: Layout?
    package var framework: WebFramework?
    package var components: [Component]?
    // A named ancestor of an anonymous React renderer is never the selected component.
    package var reactAncestor: Component?
    package var leafComponent: Component?
    package var usage: SourceLocation?
    package var template: SourceLocation?
    package var ancestorAnnotation: AncestorAnnotation?
    package var vueStyles: [VueStyle]?
    package var pageGroup: String?
    package var slot: String?
    package var nuxt: NuxtEvidence?
    package var nuxtInspector: NuxtInspection?
    package var sourceAnnotations: [SourceAnnotation]?
    package var storybook: StorybookSelection?
    package var address: String { Privacy.address(origin: origin, path: path, query: query) }
    package var componentTitle: String? {
        components?.last?.devToolsName ?? componentFramework?.title
    }

    /// Archives predating the framework field only carried Vue component evidence.
    package var componentFramework: WebFramework? {
        if let framework { return framework }
        return components?.isEmpty == false || leafComponent != nil || usage != nil || template != nil
            || vueStyles != nil ? .vue : nil
    }
}

package enum ImageMode: String, Codable, CaseIterable, Sendable { case off, crop, window }
package struct Assets: Codable, Equatable, Sendable {
    package var crop: String?
    package var window: String?
    package var cropRectPt: Box?
    package var targetInCropPx: Box?
    package var pointInCropPx: Point?
    package init() {}
    package static func path(_ n: Int, full: Bool) -> String { "captures/\(n)\(full ? "-window" : "").png" }
}

package enum Placement: String, Codable, Sendable { case word, pause, segment, standalone }
package struct Marker: Codable, Equatable, Identifiable, Sendable {
    package enum Kind: String, Codable, Sendable { case element, region }
    package let id: UUID
    package let number: Int
    package let sequence: Int
    package let offsetMs: Int
    package var kind: Kind = .element
    package var placement: Placement = .standalone
    package var screenPointPt: Point?
    package var regionPt: Box?
    package var app: Application?
    package var ax: AXTarget?
    package var web: WebObservation?
    package var assets = Assets()
    package var warnings: [Reason] = []
    package init(number: Int, offsetMs: Int, point: Point?, id: UUID = UUID()) {
        self.number = number
        self.sequence = number
        self.offsetMs = offsetMs
        self.screenPointPt = point
        self.id = id
    }
    package mutating func redact(_ reason: Reason, preserveGeometry: Bool = false) {
        app = nil
        ax = nil
        web = nil
        assets = Assets()
        if !preserveGeometry {
            screenPointPt = nil
            regionPt = nil
        }
        warnings = [reason]
    }
    package var protected: Bool { warnings.contains { [Reason.sensitive, .excluded, .privateWindow].contains($0) } }
    package var canHaveImage: Bool { !protected && !warnings.contains(.unknownPrivacy) && screenPointPt != nil }
    package var shortLabel: String {
        if protected { return localizedText("Cible protégée") }
        if kind == .region { return localizedText("Zone") }
        if let label = web?.dom?.label ?? web?.dom?.tableCell?.header { return label }
        return ax?.label ?? web?.dom?.role ?? ax?.role ?? app?.name ?? localizedText("Élément")
    }
}

package struct Navigation: Codable, Equatable, Sendable {
    package enum Kind: String, Codable, Sendable { case click, scroll, switchApp, page, modal }
    package var kind: Kind
    package var offsetMs: Int
    package var endMs: Int?
    package var app: String?
    package var role: String?
    package var label: String?
    package var page: String?
    package init(
        _ kind: Kind, _ time: Int, app: String? = nil, role: String? = nil, label: String? = nil,
        page: String? = nil
    ) {
        self.page = page
        self.kind = kind
        self.offsetMs = time
        self.app = app
        self.role = role
        self.label = label
    }
}

package struct TimedWord: Codable, Equatable, Sendable {
    package let text: String
    package let startMs: Int
    package let endMs: Int
    package init(_ text: String, _ start: Int, _ end: Int) {
        self.text = text
        startMs = start
        endMs = end
    }
}
package struct SpeechSpan: Codable, Equatable, Sendable {
    package let startMs: Int
    package let endMs: Int
    package var text: String
    package var words: [TimedWord]?
    package var failure: Reason?
    package init(_ start: Int, _ end: Int, text: String = "", words: [TimedWord]? = nil, failure: Reason? = nil) {
        startMs = start
        endMs = end
        self.text = text
        self.words = words
        self.failure = failure
    }
}

package struct Session: Codable, Equatable, Identifiable, Sendable {
    package enum Status: String, Codable, Sendable { case complete, partial, failed }
    package var schemaVersion = Product.schema
    package var appVersion: String? = Product.version
    package let sessionID: String
    package var id: String { sessionID }
    package let createdAt: Date
    package var durationMs = 0
    package let engine: Engine
    package var status: Status = .complete
    package var markers: [Marker] = []
    package var actions: [Navigation] = []
    package var speech: [SpeechSpan] = []
    package var transcript = ""
    package var promptSHA256: String?
    package var audio: String?
    // Only older archives can have an earlier, independent audio deadline.
    package var audioExpiresAt: Date?
    // Restoring an old crash journal must leave time for a manual retry.
    package var recoveredAt: Date?
    package var metadataLanguage: AppLanguage?
    package var dictationLanguage: DictationLanguage?
    package var warnings: [Reason] = []
    package init(id: UUID = UUID(), engine: Engine, now: Date = Date()) {
        sessionID = id.key
        self.engine = engine
        createdAt = now
    }
    package func expiresAt(after days: Int) -> Date {
        (recoveredAt ?? createdAt).addingTimeInterval(Double(max(1, days)) * 86_400)
    }
    package func nextCleanup(after days: Int) -> Date {
        let expiry = expiresAt(after: days)
        return min(audioExpiresAt ?? expiry, expiry)
    }
    // Automatic navigation is local context only. A copy requires intentional content.
    package var hasContent: Bool { !transcript.isEmpty || !markers.isEmpty }
    package var canCopyAutomatically: Bool { hasContent || (status != .complete && audio != nil) }
    package mutating func finish(_ spans: [SpeechSpan]) {
        speech = spans.sorted { $0.startMs < $1.startMs }
        transcript = speech.compactMap { $0.failure == nil ? $0.text : nil }.filter { !$0.isEmpty }.joined(
            separator: " ")
        if warnings.contains(.audioInterrupted) || speech.contains(where: { $0.failure != nil }) {
            status = transcript.isEmpty ? .failed : .partial
        } else {
            status = .complete
        }
        markers.sort { ($0.offsetMs, $0.sequence) < ($1.offsetMs, $1.sequence) }
        actions.sort { $0.offsetMs < $1.offsetMs }
        let placement = Composer.align(self).placements
        for i in markers.indices { markers[i].placement = placement[markers[i].number] ?? .standalone }
    }
}

package enum Coding {
    package static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
    package static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
