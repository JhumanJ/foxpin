import AppKit
import FoxpinCore
import SwiftUI

struct HistoryView: View {
    @ObservedObject var studio: Studio
    @Environment(\.selectionSlide) private var selectionSlide
    @State private var query = ""
    @State private var delete: String?
    @State private var showRaw = false
    @State private var captures = [UUID: ImageMode]()
    private var sessions: [Session] {
        guard !query.isEmpty else { return studio.sessions }
        return studio.sessions.filter { s in
            s.transcript.localizedCaseInsensitiveContains(query) || s.sessionID.contains(query)
                || s.markers.contains(where: matches)
        }
    }
    private func matches(_ marker: Marker) -> Bool {
        func contains(_ text: String?) -> Bool { text?.localizedCaseInsensitiveContains(query) == true }
        if contains(marker.shortLabel) { return true }
        guard let web = marker.web else { return false }
        let dom = web.dom
        if [
            web.address, web.usage?.display, dom?.tableCell?.header, dom?.tableCell?.rowLabel, dom?.selector,
            web.componentTitle, web.nuxt?.label, web.nuxt?.source.display, web.storybook?.label,
            web.template?.display, web.ancestorAnnotation?.source.display, web.nuxtInspector?.label, dom?.rowPosition,
        ]
        .contains(where: contains) {
            return true
        }
        return web.vueStyles?.contains(where: { contains($0.file) }) == true
            || web.sourceAnnotations?.contains(where: { contains($0.source.display) || contains($0.source.via) })
                == true
            || web.components?.contains(where: { contains($0.name) || contains($0.definition?.file) }) == true
            || dom?.context?.contains(where: { contains($0.text) }) == true
            || dom?.identifiers?.values.contains(where: contains) == true
            || dom?.ancestorTestIDs?.contains(where: contains) == true
    }
    private var selected: Session? { studio.sessions.first { $0.id == studio.selected } }
    var body: some View {
        VStack(spacing: 0) {
            if studio.backup != nil {
                HStack {
                    Label(localizedText("Prise non enregistrée"), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(
                            .orange)
                    Spacer()
                    Button(localizedText("Copie de secours")) { studio.backupAction(save: false) }
                    Button(localizedText("Réessayer")) { studio.backupAction(save: true) }.buttonStyle(
                        .borderedProminent)
                }.disabled(studio.phase.busy).padding(.horizontal, 15).padding(.vertical, 12)
            }
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(localizedText("Mes prises")).font(.system(size: 19, weight: .semibold))
                        Spacer()
                        Text("\(sessions.count)").foregroundStyle(Color.muted).monospacedDigit()
                    }.padding(.horizontal, 15)
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(localizedText("Rechercher une prise"), text: $query).textFieldStyle(.plain)
                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }.buttonStyle(.plain)
                        }
                    }.padding(10).background(Color.sectionFill, in: RoundedRectangle(cornerRadius: 11))
                        .padding(.horizontal, 13)
                    if sessions.isEmpty {
                        Text(
                            query.isEmpty ? localizedText("Aucune prise enregistrée") : localizedText("Aucun résultat")
                        ).font(.callout)
                            .foregroundStyle(.secondary).padding(.horizontal, 15)
                        Spacer()
                    } else {
                        sessionList
                    }
                    Button(localizedText("Ouvrir une archive…")) { studio.openLegacy() }.buttonStyle(.plain)
                        .foregroundStyle(
                            .secondary
                        )
                        .padding(.horizontal, 16).padding(.bottom, 16).help(
                            localizedText("Lecture seule d’une prise Foxpin ou Tack v0.4.0"))
                }.frame(width: 252).padding(.top, 16)
                Group {
                    if let old = studio.oldReview {
                        VStack(alignment: .leading, spacing: 16) {
                            Label(localizedText("Archive · lecture seule"), systemImage: "archivebox")
                            ScrollView {
                                Text(old.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(25).padding(
                            .top, 20)
                    } else if let s = selected {
                        detail(s)
                    } else {
                        ContentUnavailableView {
                            Label(localizedText("Vos prises apparaîtront ici"), systemImage: "waveform.and.mic")
                        } description: {
                            Text(
                                localizedText(
                                    "Utilisez %@ pour commencer une prise, ou choisissez « Annoter sans micro » dans la barre des menus.",
                                    studio.preferences.shortcut(.record).label
                                )
                            )
                        }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.sectionFill, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .shadow(color: .black.opacity(0.035), radius: 5, y: 2)
            }.padding(.leading, 14).padding(.trailing, 28).padding(.bottom, 24)
        }
        .onMoveCommand { direction in
            guard let index = sessions.firstIndex(where: { $0.id == studio.selected }) else { return }
            if direction == .up && index > 0 { studio.select(sessions[index - 1].id) }
            if direction == .down && index + 1 < sessions.count { studio.select(sessions[index + 1].id) }
        }
        .alert(
            localizedText("Supprimer cette prise ?"),
            isPresented: Binding(get: { delete != nil }, set: { if !$0 { delete = nil } }),
            presenting: delete
        ) { id in
            Button(localizedText("Supprimer"), role: .destructive) { studio.remove(id) }
            Button(localizedText("Annuler"), role: .cancel) {}
        } message: { _ in
            Text(
                localizedText(
                    "L’audio, le texte et les captures seront supprimés. Les commandes de cette prise ne fonctionneront plus."
                )
            )
        }
    }

    // Measure only the selected row. A filtered or recycled row has no highlight.
    private struct SelectedRow: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = value ?? nextValue()
        }
    }

    private var sessionList: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(sessions) { session in
                        let active = studio.selected == session.id
                        Button {
                            studio.select(session.id)
                        } label: {
                            HistoryRow(s: session)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .anchorPreference(key: SelectedRow.self, value: .bounds) { active ? $0 : nil }
                    }
                }
                .backgroundPreferenceValue(SelectedRow.self) { anchor in
                    if let anchor {
                        GeometryReader { proxy in
                            let rect = proxy[anchor]
                            RoundedRectangle(cornerRadius: 9)
                                .fill(Color.mandarine.opacity(0.11))
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                                .animation(selectionSlide, value: studio.selected)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 7)
            }
            .onChange(of: studio.selected, initial: true) { _, id in
                if let id { reader.scrollTo(id) }
            }
        }
    }

    @ViewBuilder func detail(_ s: Session) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(
                        s.createdAt.formatted(
                            .dateTime.locale(AppLanguage.current.locale).day().month(.wide).hour().minute())
                    )
                    .font(.system(size: 17, weight: .semibold))
                    Text(
                        [
                            String(Composer.time(s.durationMs).prefix(5)), markerCountText(s.markers.count),
                            s.engine == .none
                                ? localizedText("Sans micro") : s.engine == .local ? "Parakeet" : "OpenAI",
                        ].joined(separator: " · ")
                    )
                    .foregroundStyle(Color.muted).font(.system(size: 12).monospacedDigit())
                }
                Spacer()
                Button {
                    delete = s.id
                } label: {
                    Image(systemName: "trash")
                }.buttonStyle(.plain).help(localizedText("Supprimer la prise")).accessibilityLabel(
                    localizedText("Supprimer la prise")
                )
                .disabled(studio.phase.busy || studio.backup != nil)
                Button {
                    studio.recopy(s.id)
                } label: {
                    Label(
                        s.status == .complete ? localizedText("Recopier") : localizedText("Copier le résultat partiel"),
                        systemImage: "doc.on.doc")
                }.disabled(studio.phase.busy).buttonStyle(ActionStyle())
            }
            if s.status != .complete || s.audio != nil {
                HStack {
                    if s.status != .complete {
                        if s.engine == .openAI, let reason = s.speechFailure {
                            OpenAIErrorView(reason: reason) { studio.screen = .voice }
                        } else {
                            Readiness(
                                s.speechFailure?.message ?? s.warnings.first?.message
                                    ?? localizedText("Prise incomplète"),
                                false)
                        }
                    } else {
                        Label(audioLabel(s), systemImage: "waveform").foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer()
                    if s.audio != nil {
                        let title = s.status == .complete ? localizedText("Retranscrire") : localizedText("Réessayer")
                        Button(s.engine == .openAI ? localizedText("%@ avec OpenAI", title) : title) { studio.retry(s) }
                            .fixedSize().disabled(studio.phase.busy).help(
                                s.speech.contains(where: { $0.failure != nil })
                                    ? localizedText("Reprendre les extraits manquants avec le moteur de cette prise")
                                    : localizedText("Retranscrire l’audio disponible avec le moteur de cette prise"))
                    }
                }.padding(11).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            }
            if !s.markers.isEmpty {
                ChoiceBar(localizedText("Repères"), localizedText("Texte à coller"), second: $showRaw)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if showRaw || s.markers.isEmpty {
                        Text(verbatim: studio.preview).font(.system(size: 13, design: .monospaced)).lineSpacing(4)
                            .textSelection(.enabled)
                    } else {
                        if !s.speech.isEmpty {
                            Text(verbatim: Composer.align(s).text).lineSpacing(4).font(.system(size: 15)).textSelection(
                                .enabled)
                        }
                        markerList(s)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(1)
            }.id(s.id)
            HStack {
                Text(s.id).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).textSelection(
                    .enabled)
                Spacer()
                Button {
                    studio.copyTimeline(s.id)
                } label: {
                    Label(localizedText("Copier la commande timeline"), systemImage: "clock")
                }.buttonStyle(.plain).foregroundStyle(Color.rust).font(.caption).disabled(studio.phase.busy)
            }
        }.padding(24).frame(
            maxWidth: .infinity, maxHeight: .infinity
        )
        .task(id: s.id) {
            captures = [:]
            let archive = studio.archive
            let modes = await Task.detached(priority: .utility) {
                (try? archive.reader(s.id).captureModes()) ?? [:]
            }.value
            if !Task.isCancelled { captures = modes }
        }
    }

    private func markerList(_ session: Session) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(session.markers) { marker in
                if marker.id != session.markers.first?.id {
                    Color.line.frame(height: 1).padding(.leading, 46)
                }
                MarkerView(
                    studio: studio, marker: marker, session: session.id, archive: studio.archive,
                    capture: captures[marker.id] ?? .off)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.line))
    }

    private func audioLabel(_ session: Session) -> String {
        let days = studio.preferences.retention
        let day = session.nextCleanup(after: days).formatted(
            .dateTime.locale(AppLanguage.current.locale).day().month(.abbreviated).hour().minute())
        if let legacy = session.audioExpiresAt, legacy < session.expiresAt(after: days) {
            return localizedText("Audio jusqu’au %@", day)
        }
        return localizedText("Prise conservée jusqu’au %@", day)
    }
}

private struct HistoryRow: View {
    let s: Session
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(
                    systemName: s.status != .complete
                        ? "exclamationmark.circle" : s.engine == .none ? "scope" : "waveform"
                )
                .foregroundStyle(s.status == .complete ? Color.rust : Color.orange)
                Text(
                    s.createdAt.formatted(
                        .dateTime.locale(AppLanguage.current.locale).day().month(.abbreviated).hour().minute())
                )
                .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(s.markers.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(
                verbatim: s.transcript.isEmpty
                    ? s.speechFailure?.message ?? s.markers.first?.shortLabel
                        ?? localizedText("Transcription incomplète")
                    : s.transcript
            )
            .font(.system(size: 13, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
        }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

private struct MarkerView: View {
    @ObservedObject var studio: Studio
    let marker: Marker
    let session: String
    let archive: ArchiveStore
    let capture: ImageMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var hovered = false
    @State private var showTechnical = false
    @State private var image: NSImage?
    @State private var absent = false

    private var cell: TableCell? {
        guard !marker.protected, marker.kind == .element else { return nil }
        return marker.web?.dom?.tableCell
    }

    private var title: String { cell?.header ?? marker.shortLabel }

    private var secondary: String? {
        if let cell {
            return [marker.web?.dom?.label, cell.rowLabel].compactMap { $0 }.first { $0 != title }
        }
        let context = subtitle
        return context == title ? nil : context
    }

    private var subtitle: String {
        guard !marker.protected else { return marker.shortLabel }
        guard let dom = marker.web?.dom else { return source }
        let location = dom.context?.first(where: { $0.text != marker.shortLabel })?.text
        let position =
            cell.map { [$0.label, $0.rowLabel].compactMap { $0 }.joined(separator: " · ") } ?? dom.rowPosition
        return [marker.web?.storybook?.label, location, position, source].compactMap { $0 }.joined(separator: " · ")
    }

    private var source: String {
        if let page = marker.web {
            if let usage = page.usage {
                let name = usage.display.split(separator: "/").last.map(String.init) ?? usage.display
                return [
                    page.componentTitle, page.nuxt?.label, localizedText("Usage"), name, page.components?.last?.name,
                    page.nuxtInspector?.source == usage ? page.nuxtInspector?.label : nil,
                ]
                .compactMap { $0 }
                .joined(separator: " · ")
            }
            if let components = page.components, !components.isEmpty {
                let chain = components.suffix(3).map(\.name).joined(separator: " › ")
                return [page.componentTitle, page.nuxt?.label, chain].compactMap { $0 }.joined(separator: " · ")
            }
            if let source = page.template {
                return [page.nuxt?.label, source.display, page.nuxtInspector?.label].compactMap { $0 }
                    .joined(separator: " · ")
            }
            if let ancestor = page.ancestorAnnotation { return "\(ancestor.source.display) · \(ancestor.label)" }
            if let annotation = page.sourceAnnotations?.first {
                return "\(annotation.source.display) · \(annotation.label)"
            }
            if let style = page.vueStyles?.first { return "\(style.file) · \(style.label)" }
            return [page.componentFramework?.title, page.address].compactMap { $0 }.joined(separator: " · ")
        }
        return marker.app?.name ?? marker.warnings.first?.message ?? localizedText("Sans contexte")
    }

    private var help: String {
        guard !marker.protected else { return title }
        var lines = [marker.shortLabel, subtitle, marker.placement.title]
        for extra in [marker.web?.usage?.display, marker.web?.nuxt?.source.display, marker.web?.address]
            .compactMap({ $0 })
        {
            if !subtitle.contains(extra) { lines.append(extra) }
        }
        return lines.joined(separator: "\n")
    }

    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.23) }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(motion) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Text(verbatim: "#\(marker.number)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .frame(minWidth: 18, minHeight: 20).padding(.horizontal, 4)
                        .foregroundStyle(Color.rust)
                        .background(
                            Color.mandarine.opacity(expanded ? 0.18 : 0.10),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .fixedSize()
                    HStack(spacing: 8) {
                        Text(verbatim: title).font(.system(size: 13, weight: .semibold)).layoutPriority(1)
                        if let secondary {
                            Text(verbatim: secondary).font(.system(size: 12)).foregroundStyle(Color.muted)
                        }
                    }
                    .lineLimit(1)
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    if let cell {
                        ViewThatFits(in: .horizontal) {
                            Text(localizedText("ligne %lld, colonne %lld", cell.row, cell.column))
                                .font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.muted)
                                .fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }
                        .opacity(expanded ? 0 : 1)
                        .accessibilityHidden(expanded)
                        .accessibilityLabel(cell.label)
                    }
                    if capture != .off && !absent {
                        Image(systemName: "photo").foregroundStyle(Color.muted)
                            .accessibilityLabel(localizedText("Recadrage enregistré"))
                    }
                    Text(verbatim: Composer.time(marker.offsetMs)).font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color.muted).fixedSize()
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Color.line.frame(width: 1, height: 12) }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                        .foregroundStyle(expanded ? Color.rust : Color.muted)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 39)
                .contentShape(Rectangle())
                .background(expanded ? Color.mandarine.opacity(0.075) : Color.primary.opacity(hovered ? 0.035 : 0))
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityValue(expanded ? localizedText("Déplié") : localizedText("Replié"))
            .accessibilityHint(marker.placement.title)
            .help(help)
            VStack(spacing: 0) {
                if expanded {
                    details
                        .transition(.opacity.combined(with: .offset(y: -5)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .clipped()
        }
    }

    private var commands: some View {
        Menu(localizedText("Copier la commande du CLI")) {
            Button(localizedText("Détail du repère")) { studio.copyCommand(session, marker) }
            if marker.web?.componentFramework != nil {
                Button(localizedText("Composants")) {
                    studio.copyCommand(session, marker, section: .components)
                }
            }
            if marker.web?.dom != nil {
                Button(localizedText("Élément DOM")) { studio.copyCommand(session, marker, section: .dom) }
            }
            if marker.web?.css != nil || marker.web?.dom?.evidence != nil || marker.web?.layout != nil {
                Button(localizedText("Style et disposition")) {
                    studio.copyCommand(session, marker, section: .css)
                }
            }
            if marker.ax != nil {
                Button(localizedText("Accessibilité")) { studio.copyCommand(session, marker, section: .ax) }
            }
            if capture != .off && image != nil {
                Button(localizedText("Chemin du recadrage")) {
                    studio.copyCommand(session, marker, image: .crop)
                }
                if capture == .window {
                    Button(localizedText("Chemin de la fenêtre complète")) {
                        studio.copyCommand(session, marker, image: .window)
                    }
                }
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .font(.system(size: 12))
        .disabled(studio.phase.busy)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let web = marker.web, !marker.protected {
                Label(web.address, systemImage: "globe").textSelection(.enabled)
                if !source.contains(web.address) {
                    Label(source, systemImage: "chevron.left.forwardslash.chevron.right").textSelection(.enabled)
                }
                if let cell {
                    Label(
                        [cell.label, cell.rowLabel].compactMap { $0 }.joined(separator: " · "),
                        systemImage: "tablecells"
                    )
                    .textSelection(.enabled)
                }
            } else if let app = marker.app, !marker.protected {
                Label(app.name, systemImage: "macwindow").textSelection(.enabled)
            }
            Label(marker.placement.title, systemImage: "clock")
            if let image {
                Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 230).clipShape(
                    RoundedRectangle(cornerRadius: 7))
            } else if absent {
                Hint(localizedText("Capture indisponible."))
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    technicalButton
                    Spacer(minLength: 10)
                    commands
                }
                VStack(alignment: .leading) {
                    technicalButton
                    commands
                }
            }
            if showTechnical {
                Text(verbatim: Detail(marker, sections: []).human(marker, sections: []))
                    .font(.system(size: 11, design: .monospaced))
                    .lineSpacing(3).textSelection(.enabled)
                    .transition(.opacity)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.muted)
        .padding(.vertical, 12).padding(.leading, 46).padding(.trailing, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .task(id: marker.id) {
            guard marker.assets.crop != nil, image == nil else { return }
            let data = await Task.detached { () -> Data? in
                try? archive.reader(session).cropData(marker.number)
            }.value
            guard !Task.isCancelled else { return }
            let crop = data.flatMap { NSImage(data: $0) }
            withAnimation(motion) {
                image = crop
                absent = crop == nil
            }
        }
    }

    private var technicalButton: some View {
        Button {
            withAnimation(motion) { showTechnical.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(showTechnical ? 90 : 0)).accessibilityHidden(true)
                Text(localizedText("Détail du repère"))
            }
            .fixedSize()
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.rust)
        .accessibilityValue(showTechnical ? localizedText("Déplié") : localizedText("Replié"))
    }
}
