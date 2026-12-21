import AppKit
import FoxpinCore
import FoxpinMac
import SwiftUI

struct LocalSitesRow: View {
    @Binding var enabled: Bool
    var body: some View {
        Row(
            "desktopcomputer", localizedText("Sites de développement locaux"),
            localizedText("localhost, 127.0.0.1 et [::1], sur tous les ports HTTP et HTTPS.")
        ) {
            Toggle(localizedText("Sites locaux"), isOn: $enabled).toggleStyle(.switch).labelsHidden()
        }
    }
}

struct ChromeView: View {
    @ObservedObject var studio: Studio
    var guided = false
    private var report: ChromeReport { studio.report }
    private var access: Bool? {
        switch report.automation {
        case .authorized: true
        case .denied: false
        default: nil
        }
    }
    var body: some View {
        if !guided {
            Card {
                Row(
                    "globe", localizedText("Enrichir les repères Chrome"),
                    localizedText(
                        "Lecture ponctuelle du DOM, du style et des composants exposés sur les origines autorisées.")
                ) {
                    Toggle(localizedText("Activer Chrome"), isOn: $studio.preferences.chrome).labelsHidden()
                        .toggleStyle(
                            .switch
                        )
                        .disabled(
                            studio.phase.busy
                        )
                        .onChange(of: studio.preferences.chrome) { _, enabled in
                            if !enabled {
                                if studio.waitingFor == .automation { studio.finishAccessStep() }
                                studio.report = ChromeReport()
                                studio.pendingOrigin = nil
                            }
                        }
                }
                if studio.preferences.chrome {
                    Rule()
                    LocalSitesRow(enabled: $studio.preferences.localSites).disabled(studio.phase.busy)
                }
            }
        }
        if studio.preferences.chrome {
            HStack(spacing: 12) {
                LabelTitle(localizedText("Diagnostic de l’onglet actif"))
                Spacer()
                if studio.diagnosing { ProgressView().controlSize(.small) }
                Button(report.hasResult ? localizedText("Vérifier à nouveau") : localizedText("Lancer le diagnostic")) {
                    studio.diagnose(consent: true)
                }
                .buttonStyle(
                    ActionStyle(
                        primary: !guided
                            || (report.dom != true && report.allowed != false && report.automation != .denied))
                )
                .disabled(studio.diagnosing || studio.phase.busy)
            }

            Card {
                Row(
                    report.dom == true ? "checkmark.circle.fill" : "info.circle",
                    studio.diagnosing ? localizedText("Vérification en cours…") : report.guidance.title,
                    studio.diagnosing
                        ? localizedText("Foxpin vérifie la fenêtre et les autorisations du site.")
                        : report.guidance.detail
                ) {
                    if report.automation == .denied {
                        AccessButton(studio: studio, item: .automation, primary: true)
                    }
                }
                if studio.waitingFor == .automation && report.automation == .denied {
                    AccessHelp(studio: studio, item: .automation)
                }
                if !guided && (report.javaScript == false || !report.hasResult) {
                    VStack(alignment: .leading, spacing: 8) {
                        if !report.hasResult { LabelTitle(localizedText("JavaScript dans Chrome")) }
                        ChromeMenuGuide()
                    }.padding(.horizontal, 16).padding(.bottom, 14)
                }
                if let origin = studio.pendingOrigin ?? (report.allowed == false ? report.origin : nil),
                    !studio.preferences.policy(once: studio.once).permits(origin)
                {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(origin).font(.system(.body, design: .monospaced)).textSelection(.enabled).lineLimit(2)
                        HStack(spacing: 10) {
                            Button(localizedText("Pour une prise")) { allow(origin, always: false) }.buttonStyle(
                                ActionStyle())
                            Button(localizedText("Toujours autoriser ce site")) { allow(origin, always: true) }
                                .buttonStyle(ActionStyle(primary: false))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 52).padding(.bottom, 15).disabled(studio.diagnosing)
                }
                if !guided {
                    Rule()
                    VStack(spacing: 11) {
                        if report.allowed == true, let site = report.origin {
                            HStack(spacing: 12) {
                                Text(localizedText("Site testé"))
                                Spacer()
                                Text(verbatim: site).font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(site)
                            }
                        }
                        status(
                            "Google Chrome", Diagnostics.chromePID != nil, yes: localizedText("Ouvert"),
                            no: localizedText("Fermé"))
                        if report.automation != .untested && report.automation != .notRunning {
                            HStack {
                                Text(localizedText("Automatisation"))
                                Spacer()
                                Readiness(report.automation.label, access)
                            }
                        }
                        if let allowed = report.allowed {
                            status(
                                localizedText("Accès au site"), allowed, yes: localizedText("Autorisé"),
                                no: localizedText("À autoriser"))
                        }
                        if let js = report.javaScript {
                            status("JavaScript", js, yes: localizedText("Disponible"), no: localizedText("À activer"))
                        }
                        if let dom = report.dom {
                            status(
                                localizedText("Élément au centre de la page"), dom, yes: localizedText("Identifié"),
                                no: localizedText("Introuvable"))
                        }
                    }.padding(16)
                }
                if report.dom == true {
                    Rule()
                    VStack(spacing: 11) {
                        if let label = report.annotationLabel {
                            HStack {
                                Text(localizedText("Annotation de source"))
                                Spacer()
                                Readiness(label, nil)
                            }
                        }
                        if report.detected.isEmpty && report.annotationLabel == nil {
                            HStack {
                                Text(localizedText("Composants React, Vue et Nuxt"))
                                Spacer()
                                Readiness(
                                    report.vue == .loading
                                        ? localizedText("En attente du contenu")
                                        : localizedText("Aucun aux points testés"),
                                    nil)
                            }
                        }
                        ForEach(report.detected, id: \.self) { framework in
                            HStack {
                                Text(localizedText("Contexte %@", report.sourceName(for: framework)))
                                Spacer()
                                if let label = report.evidenceLabel(for: framework) {
                                    Readiness(
                                        label, report.evidence(for: framework)?.confirmsComponent == true ? true : nil)
                                }
                            }
                        }
                    }.padding(16)
                }
            }
        }
        if !studio.preferences.chrome || (report.hasResult && report.javaScript != false) {
            DisclosureGroup(localizedText("Afficher le guide JavaScript")) {
                ChromeMenuGuide().padding(.top, 8)
            }
            .font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
        }
        if !guided {
            if studio.preferences.chrome && (!studio.preferences.origins.isEmpty || !studio.once.isEmpty) {
                SitePermissions(studio: studio, icons: studio.siteIcons)
            }
            Hint(
                localizedText(
                    "Le diagnostic vise l’onglet actif de la première fenêtre Chrome, même sur un autre bureau. Il ne change ni l’onglet ni les réglages du navigateur."
                )
            )
        }
    }

    private func allow(_ origin: String, always: Bool) {
        let resume = report.allowed == false && report.origin == origin && !studio.phase.busy
        studio.authorize(origin, always: always)
        if resume { studio.diagnose(consent: false, expectedOrigin: origin) }
    }
    private func status(_ label: String, _ flag: Bool, yes: String, no: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Readiness(flag ? yes : no, flag)
        }
    }
}

struct PrivacyView: View {
    @ObservedObject var studio: Studio
    @State private var retention: Int?
    var body: some View {
        Card {
            Row(
                "crop", localizedText("Captures locales"),
                localizedText("Une zone conserve son rectangle. Un élément conserve aussi une marge de contexte.")
            ) {
                Picker(localizedText("Images"), selection: $studio.preferences.imageMode) {
                    Text(localizedText("Sans image")).tag(ImageMode.off)
                    Text(localizedText("Recadrage seul")).tag(ImageMode.crop)
                    Text(localizedText("Recadrage et fenêtre")).tag(ImageMode.window)
                }.labelsHidden()
            }
            if studio.preferences.imageMode != .off {
                Rule()
                Row(
                    "rectangle.dashed", localizedText("Enregistrement de l’écran"),
                    localizedText(
                        "Les images restent sur le Mac. Les pixels voisins peuvent contenir des informations privées.")
                ) {
                    AccessButton(studio: studio, item: .capture)
                }
            }
            Rule()
            Row(
                "lock.shield", localizedText("Mode Chrome strict"),
                localizedText(
                    "En cas de doute sur la confidentialité d’une fenêtre Chrome, ne garder que le temps et la géométrie."
                )
            ) {
                Toggle(localizedText("Mode strict"), isOn: $studio.preferences.strict).labelsHidden().toggleStyle(
                    .switch)
            }
        }
        .disabled(studio.phase.busy)
        LabelTitle(localizedText("Exclusions"))
        Card {
            TextSetting(
                label: localizedText("Applications"),
                hint: localizedText("Nom ou identifiant d’app, séparés par des virgules."),
                placeholder: localizedText("Mots de passe, com.apple.MobileSMS"),
                value: $studio.preferences.excludedApps)
            Color.line.frame(height: 1).padding(.horizontal, 16)
            TextSetting(
                label: localizedText("Domaines"),
                hint:
                    localizedText(
                        "Les sous-domaines sont aussi exclus. Un repère protégé garde uniquement son temps et son numéro."
                    ),
                placeholder: "example.com, private.example.org", value: $studio.preferences.excludedDomains)
        }
        .disabled(studio.phase.busy)
        AudioRetentionView(studio: studio)
        LabelTitle(localizedText("Historique"))
        Card {
            Row(
                "clock", localizedText("Conserver les prises pendant"),
                localizedText("La suppression d’une prise efface aussi son texte, ses images et son audio.")
            ) {
                Picker(
                    localizedText("Conserver les prises pendant"),
                    selection: Binding(
                        get: { studio.preferences.retention },
                        set: { value in
                            if value < studio.preferences.retention {
                                retention = value
                            } else {
                                studio.preferences.retention = value
                            }
                        })
                ) {
                    ForEach([1, 7, 14, 30, 90], id: \.self) { days in Text(daysText(days)).tag(days)
                    }
                }.labelsHidden()
            }
        }
        .disabled(studio.phase.busy)
        Hint(
            localizedText(
                "Foxpin n’envoie ni image ni archive. Le mode sans image reste le choix le plus prudent sur une page contenant des informations sensibles."
            )
        )
        .confirmationDialog(
            localizedText("Supprimer les prises de plus de %@ ?", daysText(retention ?? 0)),
            isPresented: Binding(get: { retention != nil }, set: { if !$0 { retention = nil } })
        ) {
            Button(localizedText("Raccourcir la conservation"), role: .destructive) {
                if let retention { studio.preferences.retention = retention }
            }
            Button(localizedText("Annuler"), role: .cancel) { retention = nil }
        } message: {
            Text(localizedText("Le texte, les images et l’audio de ces prises seront supprimés définitivement."))
        }
    }
}

struct AudioRetentionView: View {
    @ObservedObject var studio: Studio
    var body: some View {
        LabelTitle(localizedText("Sauvegarde audio"))
        Card {
            Row(
                "waveform", localizedText("Conserver l’audio après transcription"),
                localizedText(
                    "Les prochaines transcriptions réussies, y compris les réessais, suivent ce réglage. Les enregistrements déjà conservés gardent leur échéance."
                )
            ) {
                Toggle(localizedText("Conserver l’audio après transcription"), isOn: $studio.preferences.keepAudio)
                    .labelsHidden().toggleStyle(.switch)
            }
            if studio.preferences.keepAudio {
                Rule()
                Row(
                    "timer", localizedText("Supprimer automatiquement après"),
                    localizedText(
                        "L’audio reste sur ce Mac jusqu’à cette échéance ou jusqu’à la suppression de la prise.")
                ) {
                    Picker(
                        localizedText("Supprimer automatiquement après"), selection: $studio.preferences.audioRetention
                    ) {
                        ForEach([1, 3, 7], id: \.self) { days in
                            Text(daysText(days)).tag(days)
                        }
                    }.labelsHidden()
                }
            }
        }.disabled(studio.phase.busy)
        Hint(
            localizedText(
                "Foxpin sauvegarde temporairement la prise sur ce Mac. En cas d’échec ou de transcription partielle, l’audio reste disponible dans l’historique."
            ))
    }
}

struct AgentsView: View {
    @ObservedObject var studio: Studio
    @State private var remove: Agent?
    var body: some View {
        Hint(
            localizedText(
                "Votre agent peut déjà travailler avec le texte collé. Sur ce Mac, le CLI permet de consulter une seule cible ou une seule image à la fois, même si Foxpin est fermé."
            )
        )
        Card {
            if studio.installation.isReadOnlyVolume && !studio.installation.inApplications {
                Row(
                    "arrow.down.app", localizedText("Installer Foxpin avant le CLI"),
                    localizedText(
                        "Le lien vers la commande ne fonctionnerait plus une fois le disque éjecté. Après installation, vous reviendrez ici."
                    )
                ) {
                    Button(localizedText("Installer Foxpin")) { studio.installOrRestart() }
                        .buttonStyle(ActionStyle()).disabled(!studio.canRestart)
                }
            } else {
                Row(
                    "terminal", localizedText("Installer le CLI foxpin"),
                    localizedText(
                        "Crée un lien vers cette copie de l’app dans ~/.local/bin. Placez l’app à son emplacement définitif avant l’installation."
                    )
                ) {
                    if studio.installedCLI {
                        Readiness(localizedText("Installé"), true)
                    } else {
                        Button(localizedText("Installer le CLI")) { studio.installCLI() }.buttonStyle(ActionStyle())
                    }
                }
            }
        }
        LabelTitle(localizedText("Skill foxpin-feedback"))
        Card {
            ForEach(Agent.allCases, id: \.self) { agent in
                if agent == .claude { Rule() }
                let state = studio.agentState[agent] ?? .absent
                Row(
                    agent == .codex ? "chevron.left.forwardslash.chevron.right" : "asterisk",
                    "\(agent == .codex ? "Codex" : "Claude Code")",
                    agent == .codex ? "$foxpin-feedback" : "/foxpin-feedback"
                ) {
                    switch state {
                    case .installed:
                        HStack {
                            Readiness(localizedText("Installé"), true)
                            Button(localizedText("Retirer")) { remove = agent }.buttonStyle(ActionStyle(primary: false))
                        }
                    case .outdated:
                        Button(localizedText("Mettre à jour")) { studio.manageSkill(agent, uninstall: false) }
                            .buttonStyle(
                                ActionStyle(primary: false))
                    case .modified, .unmanaged: Readiness(localizedText("Dossier modifié, préservé"), nil)
                    case .absent:
                        Button(localizedText("Installer")) { studio.manageSkill(agent, uninstall: false) }.buttonStyle(
                            ActionStyle(primary: false))
                    }
                }
            }
        }
        Hint(
            localizedText(
                "Après installation, rechargez l’agent si besoin. Invoquez le skill explicitement pour l’utiliser à coup sûr."
            )
        )
        LabelTitle(localizedText("Consulter un repère"))
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("foxpin inspect UUID {numeroRepere}")
                Text(localizedText("Filtres au choix") + " · --components  --dom  --css  --ax").font(.caption)
                    .foregroundStyle(
                        .secondary)
                Text("foxpin timeline UUID")
                Text("foxpin screenshot UUID {numeroRepere}")
            }.font(.system(.body, design: .monospaced)).textSelection(.enabled).padding(16)
        }
        Hint(
            localizedText(
                "L’export contient déjà l’identifiant de la prise. Remplacez {numeroRepere} par le numéro du repère, par exemple 2 pour #2. Sans numéro, Foxpin liste les repères disponibles."
            )
        )
        Hint(
            localizedText(
                "timeline donne les temps exacts. 📷 indique un recadrage enregistré. screenshot renvoie le chemin d’un seul PNG local. Ajoutez --full si la fenêtre a aussi été conservée."
            )
        )
        .confirmationDialog(
            localizedText("Retirer le skill de cet agent ?"),
            isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } })
        ) {
            Button(localizedText("Retirer"), role: .destructive) {
                if let remove { studio.manageSkill(remove, uninstall: true) }
            }
        }
    }
}
