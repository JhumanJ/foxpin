import AppKit
import FoxpinAudio
import FoxpinCore
import FoxpinMac

extension Studio {
    /// Recovery never starts recognition, changes the clipboard, or interrupts
    /// a new take. A restored recording is explicitly retried from History.
    func restoreRecordings() {
        let store = archive
        let days = preferences.retention
        let prune = settingsAvailable
        let retain = preferences.keepAudio
        Task {
            let (restored, cleanupFailed) = await Task.detached(priority: .utility) {
                let saved = try? RecordingBackup.recover(
                    in: store, keepAudio: retain, compress: RecordingFile.compressed)
                let keep = Set(saved?.map { $0.session.id } ?? [])
                let failed = prune && saved != nil && (try? store.prune(days: days, excluding: keep)) == nil
                return (saved, failed)
            }.value
            let recovered = restored?.first?.session.id
            refreshHistory(focus: phase.busy ? nil : recovered)
            if restored == nil {
                notice = localizedText("Récupération incomplète. Les fichiers de secours sont conservés.")
            } else if let recovered, !phase.busy, failureID == nil {
                failureID = recovered
                notice = localizedText("Prise récupérée. Retrouvez-la dans l’historique.")
                announce?(notice ?? "")
            } else if cleanupFailed {
                notice = localizedText("Suppression impossible. Vérifiez le dossier de données.")
            }
        }
    }

    func finish(_ result: Finalized, id: String) async {
        switch result {
        case .archived, .empty:
            do { try await checkpoint?.archived() } catch {
                notice = localizedText("Suppression impossible. Vérifiez le dossier de données.")
            }
            checkpoint = nil
        case .duplicate, .unsaved: break
        }
        processing = nil
        let copied = delivery.finish(id, result: result) { copyText($0) }
        hud.action = .none
        backup = nil
        failureID = nil
        lastFailure = nil
        switch result {
        case .duplicate, .empty:
            checkpoint = nil
            phase = .idle
            hud.state = .done
            hud.title = localizedText("Rien à copier")
            hud.caption = localizedText("Presse-papier inchangé")
        case .archived(let saved):
            let session = saved.session
            refreshHistory(focus: session.id)
            if copied == true && session.status == .complete {
                phase = .copied
                hud.state = .done
                hud.title =
                    session.markers.isEmpty
                    ? localizedText("Dictée copiée")
                    : localizedText("Copié · %@", markerCountText(session.markers.count))
                hud.caption = localizedText("Collez avec ⌘V")
            } else {
                phase = .recoverableFailure
                failureID = session.id
                hud.state = .failure
                if copied == false {
                    hud.title = localizedText("Copie interrompue")
                    hud.caption = localizedText("Le texte est dans l’historique")
                    hud.action = .copy
                } else {
                    lastFailure = session.speechFailure ?? session.warnings.first
                    hud.title = lastFailure?.message ?? localizedText("Prise incomplète")
                    if copied == true {
                        hud.caption =
                            session.hasContent
                            ? localizedText("Résultat partiel copié · audio conservé")
                            : localizedText("Audio conservé dans l’historique")
                    } else {
                        hud.caption = localizedText("Presse-papier inchangé")
                    }
                    hud.action = .recover
                }
            }
        case .unsaved:
            phase = .recoverableFailure
            backup = result
            hud.state = .failure
            hud.title = localizedText("Échec d’enregistrement")
            hud.caption =
                copied == true
                ? localizedText("Copie de secours effectuée sans lien local.")
                : localizedText("Résultat conservé en mémoire")
            hud.action = .recover
        }
        statusChanged?()
        showHUD?()
        announce?(hud.title)
        dismissLater(phase == .recoverableFailure ? 8 : 2.4)
    }
    func dismissLater(_ seconds: Double) {
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, !self.phase.busy else { return }
            self.hideHUD?()
            if self.phase == .copied {
                self.phase = .idle
                self.statusChanged?()
            }
        }
    }
    func hudAction(_ action: HUDState.Action) {
        switch action {
        case .none: break
        case .voice: openScreen?(lastFailure == .permissionDenied ? .permissions : .voice)
        case .permissions: openScreen?(.permissions)
        case .pointingAccess:
            guard phase.live, !hud.pointing else { return }
            if needsInstallation { openScreen?(.permissions) } else { ask(.accessibility) }
        case .retryPointing: retryPointing()
        case .recover: openScreen?(.history)
        case .copy: if let failureID { recopy(failureID) }
        }
    }
    private func scheduleHistoryCleanup(_ items: [Session], retry: Bool) {
        expiryTask?.cancel()
        let days = preferences.retention
        guard settingsAvailable, let deadline = items.map({ $0.nextCleanup(after: days) }).min() else { return }
        expiryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(retry ? 60 : 0.1, min(86_400, deadline.timeIntervalSinceNow))))
                while self?.phase.busy == true || self?.backup != nil { try await Task.sleep(for: .seconds(5)) }
                self?.refreshHistory(prune: true)
            } catch {}
        }
    }

    func refreshHistory(prune: Bool = false, focus: String? = nil) {
        let generation = UUID()
        historyGeneration = generation
        let days = preferences.retention
        let canPrune = settingsAvailable && prune && backup == nil && !phase.busy
        let store = archive
        Task {
            let (recent, retryCleanup) = await Task.detached(priority: .utility) { () -> ([Session]?, Bool) in
                let failed = canPrune && (try? store.prune(days: days)) == nil
                return (try? store.recent(), failed)
            }.value
            guard generation == historyGeneration else { return }
            historyLoaded = true
            guard let recent else {
                notice = localizedText("Historique inaccessible.")
                return
            }
            sessions = recent
            scheduleHistoryCleanup(recent, retry: retryCleanup || (prune && !canPrune))
            if retryCleanup { notice = localizedText("Suppression impossible. Vérifiez le dossier de données.") }
            if let focus, recent.contains(where: { $0.id == focus }) {
                select(focus)
            } else if !recent.contains(where: { $0.id == selected }) {
                select(recent.first?.id)
            }
        }
    }
    func select(_ id: String?) {
        selected = id
        preview = ""
        oldReview = nil
        guard let id else { return }
        let store = archive
        Task {
            let text = await Task.detached(priority: .userInitiated) { try? store.reader(id).prompt() }.value
            guard id == selected else { return }
            preview = text ?? localizedText("Texte indisponible. L’archive a été modifiée ou supprimée.")
        }
    }
    func copyTimeline(_ id: String) {
        guard !phase.busy, UUID.canonical(id)?.key == id else { return }
        notice =
            copyText("foxpin timeline \(id)")
            ? localizedText("Commande de la chronologie copiée.") : localizedText("Copie impossible.")
    }
    func copyCommand(_ id: String, _ marker: Marker, section: Section? = nil, image: ImageMode = .off) {
        guard !phase.busy, UUID.canonical(id)?.key == id, marker.number > 0 else { return }
        let cmd: String
        if image == .off {
            cmd = "foxpin inspect \(id) \(marker.number)" + (section.map { " --\($0.rawValue)" } ?? "")
        } else {
            guard marker.canHaveImage, marker.assets.crop != nil,
                image != .window || marker.assets.window != nil
            else { return }
            cmd = "foxpin screenshot \(id) \(marker.number)" + (image == .window ? " --full" : "")
        }
        notice =
            copyText(cmd)
            ? localizedText("Commande copiée pour le repère #%lld.", marker.number) : localizedText("Copie impossible.")
    }
    func recopy(_ id: String) {
        guard !phase.busy else { return }
        do {
            let text = try archive.reader(id).prompt()
            guard copyText(text) else { throw ArchiveError.unavailable }
            notice = localizedText("Texte copié à l’identique.")
            if failureID == id {
                failureID = nil
                phase = .idle
                hideHUD?()
            }
        } catch {
            notice = localizedText("Copie impossible. L’archive est absente ou le presse-papier est indisponible.")
        }
    }
    func remove(_ id: String) {
        guard !phase.busy, backup == nil else { return }
        do {
            try archive.delete(id)
            if failureID == id { failureID = nil }
            refreshHistory()
            notice = localizedText("Prise supprimée.")
        } catch { notice = localizedText("Suppression impossible. Vérifiez le dossier de données.") }
    }
    func retry(_ session: Session) {
        if session.nextCleanup(after: preferences.retention) <= Date() {
            notice = localizedText("L’audio de cette prise est indisponible.")
            refreshHistory(prune: true)
            return
        }
        if session.engine == .local && !preferences.dictationLanguage.supportedLocally {
            notice = Reason.localLanguage.message
            return
        }
        if session.engine == .local && !canUseModel {
            notice = Reason.localModel.message
            return
        }
        guard !installing, !phase.busy, backup == nil, session.audio != nil, delivery.begin(session.id) else {
            return
        }
        phase = .finalizing
        dismissTask?.cancel()
        hud.state = .working
        hud.title = localizedText("Nouvel essai")
        hud.caption = localizedText("Même prise · mêmes numéros")
        hud.action = .none
        showHUD?()
        statusChanged?()
        let settings = preferences
        processing = Task {
            do {
                let provider = try await Task.detached {
                    try Engines.prepare(
                        session.engine, language: settings.dictationLanguage, glossary: settings.glossary,
                        environment: Self.development)
                }.value
                let result = try await finalizer.retry(
                    session.id, engine: provider, keepAudio: settings.keepAudio,
                    dictation: settings.dictationLanguage,
                    metadata: settings.metadataLanguage, decompress: { try RecordingFile.decode($0) })
                await finish(result, id: session.id)
            } catch {
                processing = nil
                delivery.cancel()
                phase = .recoverableFailure
                failureID = session.id
                notice = (error as? Reason)?.message ?? localizedText("L’audio de cette prise est indisponible.")
                hud.state = .failure
                hud.title = (error as? Reason)?.message ?? localizedText("Réessai impossible")
                hud.caption = localizedText("L’archive précédente est conservée")
                hud.action = .recover
                dismissLater(5)
                statusChanged?()
            }
        }
    }
    func backupAction(save: Bool) {
        guard case .unsaved(let snapshot, let samples, let replacing) = backup else { return }
        if save {
            let id = snapshot.session.id
            guard delivery.begin(id) else { return }
            phase = .finalizing
            Task {
                let result = await finalizer.persist(
                    snapshot, samples: samples, keepAudio: preferences.keepAudio,
                    replacing: replacing)
                await finish(result, id: id)
            }
        } else {
            if copyText(Composer.emergency(snapshot.session)) {
                notice = localizedText("Copie de secours effectuée sans lien local.")
            } else {
                notice = localizedText("Impossible d’écrire dans le presse-papier.")
            }
        }
    }
    func openLegacy() {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.allowsMultipleSelection = false
        dialog.prompt = localizedText("Lire")
        dialog.message = localizedText(
            "Choisissez le dossier d’une prise Foxpin ou Tack v0.4.0. Son contenu reste en lecture seule.")
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            oldReview = try LegacyReview.open(url)
            selected = nil
            preview = oldReview?.text ?? ""
        } catch { notice = localizedText("Ce dossier ne contient pas de prise lisible.") }
    }
}
