import FoxpinCore

extension ChromeReport {
    package var hasResult: Bool { automation != .untested || reason != nil }
    package var javaScriptLabel: String {
        switch javaScript {
        case true: localizedText("Activé")
        case false: localizedText("Désactivé")
        case nil: allowed == true ? localizedText("Non vérifié") : localizedText("Non testé")
        }
    }
    package var annotationLabel: String? {
        switch sourceAnnotation {
        case .template: localizedText("Partiel · %@", localizedText("Source au centre"))
        case .nearbyTemplate: localizedText("Partiel · %@", localizedText("Source ailleurs dans la fenêtre"))
        default: nil
        }
    }

    // Nuxt can add a second, independently located hint to a Vue result.
    // It never replaces Vue as the renderer of a marker.
    package enum Framework: String, CaseIterable {
        case react = "React"
        case vue = "Vue"
        case nuxt = "Nuxt"
    }
    package var detected: [Framework] {
        Framework.allCases.filter { evidence(for: $0)?.identified == true }
    }
    package func evidence(for framework: Framework) -> Detection? {
        switch framework {
        case .react: react
        case .vue: vue
        case .nuxt: nuxt
        }
    }

    package func sourceName(for framework: Framework) -> String {
        switch evidence(for: framework) {
        case .devtools, .nearbyDevtools: framework.rawValue + " DevTools"
        case .tracer, .nearbyTracer: "Vue Tracer"
        case .inspector, .nearbyInspector: "Nuxt DevTools"
        case .center, .nearby: framework == .react ? "React Fiber" : framework.rawValue
        default: framework.rawValue
        }
    }

    package func evidenceLabel(for framework: Framework) -> String? {
        guard let level = evidence(for: framework), let detail = locationLabel(for: framework) else { return nil }
        return level.confirmsComponent ? detail : localizedText("Partiel · %@", detail)
    }

    private func locationLabel(for framework: Framework) -> String? {
        switch evidence(for: framework) {
        case .center, .devtools: localizedText("Composant confirmé au centre")
        case .nearby, .nearbyDevtools: localizedText("Composant confirmé ailleurs dans la fenêtre")
        case .styles: vueStyle.map { localizedText("Au centre, %@", $0.label) } ?? localizedText("Styles au centre")
        case .nearbyStyles:
            vueStyle.map { localizedText("Ailleurs dans la fenêtre, %@", $0.label) }
                ?? localizedText("Styles ailleurs dans la fenêtre")
        case .runtime: localizedText("Noms de composants indisponibles")
        case .template:
            framework == .react ? localizedText("JSX ou annotation au centre") : localizedText("Template au centre")
        case .nearbyTemplate:
            framework == .react
                ? localizedText("JSX ou annotation ailleurs dans la fenêtre")
                : localizedText("Template ailleurs dans la fenêtre")
        case .tracer, .inspector: localizedText("Source au centre")
        case .nearbyTracer, .nearbyInspector: localizedText("Source ailleurs dans la fenêtre")
        case .unseen, .loading, nil: nil
        }
    }

    /// Show the first actionable cause. A skipped probe is not a failed probe.
    package var guidance: (title: String, detail: String) {
        if let reason {
            switch reason {
            case .noWindow:
                return (
                    localizedText("Aucune fenêtre Chrome trouvée"),
                    localizedText("Ouvrez une page web dans une fenêtre Chrome, puis vérifiez à nouveau.")
                )
            case .privateWindow, .unknownPrivacy:
                return (
                    localizedText("Utilisez une fenêtre normale"),
                    localizedText("Foxpin n’inspecte pas les fenêtres privées ni celles dont le mode est inconnu.")
                )
            case .targetChanged, .ambiguousWindow, .uncertainGeometry:
                return (
                    localizedText("Fenêtre ou onglet à confirmer"),
                    localizedText(
                        "Placez la page à tester au premier plan dans Chrome. Revenez dans Foxpin et vérifiez à nouveau."
                    )
                )
            case .excluded:
                return (
                    localizedText("Cette page est exclue"),
                    localizedText(
                        "Utilisez une page HTTP ou HTTPS autorisable. Les pages internes, fichiers et sites exclus sont ignorés."
                    )
                )
            case .originDenied:
                return (
                    localizedText("Autorisez ce site pour continuer"),
                    localizedText(
                        "Chrome est connecté. Dans Foxpin, autorisez l’adresse affichée, port compris, pour une prise ou en permanence."
                    )
                )
            case .jsDisabled:
                return (
                    localizedText("Activez JavaScript dans Chrome"),
                    localizedText("Suivez les indications ci-dessous, puis vérifiez à nouveau.")
                )
            case .busy, .timeout:
                return (
                    localizedText("Chrome n’a pas répondu à temps"),
                    localizedText("Attendez que la page soit chargée, puis vérifiez à nouveau.")
                )
            case .crossOrigin:
                return (
                    localizedText("Contenu intégré à un autre site"),
                    localizedText(
                        "Le centre de la page affiche un cadre isolé. Pointez un élément en dehors du cadre pendant une prise."
                    )
                )
            case .sensitive:
                return (
                    localizedText("Zone protégée"),
                    localizedText("Le centre de la page contient un champ sensible. Essayez sur une autre page.")
                )
            case .noMetadata: break
            default: return (reason.message, localizedText("Vérifiez que la page est disponible, puis réessayez."))
            }
        }
        switch automation {
        case .untested:
            return (
                localizedText("Testez une page ouverte dans Chrome"),
                localizedText("Foxpin vérifie l’accès au site avant de lire l’élément au centre de la page.")
            )
        case .notRunning:
            return (
                localizedText("Ouvrez Google Chrome"),
                localizedText("Affichez la page à tester puis lancez le diagnostic.")
            )
        case .denied:
            return (
                localizedText("Autorisez le contrôle de Chrome"),
                localizedText("Dans Automatisation, dépliez Foxpin puis activez Google Chrome.")
            )
        case .consentRequired:
            return (
                localizedText("Autorisation nécessaire"),
                localizedText("Lancez le diagnostic pour demander à macOS l’accès à Chrome.")
            )
        case .unavailable:
            return (
                localizedText("Chrome indisponible"),
                localizedText("Vérifiez que Google Chrome est ouvert et réessayez.")
            )
        case .authorized:
            if dom == true {
                if detected.isEmpty, let annotationLabel {
                    return (
                        annotationLabel,
                        localizedText(
                            "Un fichier source est indiqué sur l’élément ou un parent. Chaque repère précise le lien trouvé."
                        )
                    )
                }
                if detected.count > 1 {
                    let title =
                        detected.contains(.nuxt)
                        ? (detected.contains(.react)
                            ? localizedText("React, Vue et Nuxt détectés") : localizedText("Vue et Nuxt détectés"))
                        : localizedText("React et Vue détectés")
                    return (
                        title,
                        localizedText("Chaque repère conserve uniquement les composants associés à l’élément pointé.")
                    )
                }
                let framework = detected.first ?? .vue
                let name = sourceName(for: framework)
                switch evidence(for: framework) {
                case .center, .devtools:
                    return (
                        localizedText("Chrome et %@ sont prêts", name),
                        localizedText(
                            "Foxpin a trouvé des composants au centre. Pendant une prise, chaque repère vérifie sa propre cible."
                        )
                    )
                case .nearby, .nearbyDevtools:
                    return (
                        localizedText("Chrome et %@ sont prêts", name),
                        localizedText(
                            "Un composant a été trouvé ailleurs dans la fenêtre. Pointez l’élément voulu pendant une prise."
                        )
                    )
                case .styles, .nearbyStyles:
                    return (
                        localizedText("Vue · composant non confirmé"),
                        localizedText(
                            "Les styles renvoient à des fichiers .vue. Chrome peut masquer les composants. Pendant une prise, Foxpin vérifie chaque élément pointé."
                        )
                    )
                case .runtime:
                    return (
                        localizedText("%@ détecté", name),
                        localizedText(
                            "Les éléments testés n’exposent aucun nom de composant. Essayez de pointer un bouton dans la version de développement."
                        )
                    )
                case .template, .tracer, .inspector:
                    return (
                        localizedText("Fichier %@ détecté", name),
                        localizedText(
                            "Un fichier source est indiqué sur l’élément ou un parent. Chaque repère précise le lien trouvé."
                        )
                    )
                case .nearbyTemplate, .nearbyTracer, .nearbyInspector:
                    return (
                        localizedText("Fichier %@ détecté", name),
                        localizedText(
                            "Un fichier source a été repéré ailleurs dans la fenêtre. Chaque repère vérifie sa propre cible."
                        )
                    )
                case .loading:
                    return (
                        localizedText("La page se charge encore"),
                        localizedText("Attendez que le contenu apparaisse dans Chrome, puis vérifiez à nouveau.")
                    )
                case .unseen, nil:
                    return (
                        localizedText("Chrome est prêt"),
                        localizedText(
                            "Aucun composant repéré aux points testés. Pointez un bouton pendant une prise pour obtenir son sélecteur et ses styles."
                        )
                    )
                }
            }
            return (
                localizedText("Aucun élément identifié"),
                localizedText("Ouvrez une page web chargée avec du contenu au centre, puis vérifiez à nouveau.")
            )
        }
    }
}

extension ChromeReport.Detection {
    fileprivate var identified: Bool {
        switch self {
        case .center, .nearby, .devtools, .nearbyDevtools, .styles, .nearbyStyles, .runtime, .template,
            .nearbyTemplate, .tracer, .nearbyTracer, .inspector, .nearbyInspector:
            true
        case .unseen, .loading: false
        }
    }
}
