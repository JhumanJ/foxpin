import AppKit
import Combine
import Sparkle

extension Studio {
    // The distributed app starts Sparkle only after the single-instance and
    // installation handoffs. A local checkout must never replace itself.
    func startUpdates() {
        guard updates == nil, Bundle.main.object(forInfoDictionaryKey: "FoxpinDistribution") as? Bool == true,
            installation.inApplications, !installation.isReadOnlyVolume
        else { return }
        let service = AppUpdates(studio: self)
        updates = service
        service.controller.startUpdater()
    }

    var updatesAvailable: Bool { updates != nil }
    var canCheckForUpdates: Bool { canRestart && updates?.controller.updater.canCheckForUpdates == true }

    var automaticallyChecksForUpdates: Bool {
        get { updates?.controller.updater.automaticallyChecksForUpdates ?? false }
        set { updates?.controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        NSApp.activate()
        updates?.controller.checkForUpdates(nil)
    }
}

/// Sparkle owns the schedule and preferences. Foxpin only gates presentation
/// and restart on the same state that protects a manual permission relaunch.
@MainActor final class AppUpdates: NSObject, SPUUpdaterDelegate {
    private weak var studio: Studio?
    private(set) lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    private var observations = Set<AnyCancellable>()
    private var resume: AnyCancellable?
    private(set) var relaunching = false

    init(studio: Studio) {
        self.studio = studio
        super.init()
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates, options: [.new])
            .merge(with: updater.publisher(for: \.automaticallyChecksForUpdates, options: [.new]))
            .sink { [weak studio] _ in studio?.objectWillChange.send() }
            .store(in: &observations)
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard studio?.canRestart == true else { throw CocoaError(.userCancelled) }
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate updateItem: SUAppcastItem, updateCheck: SPUUpdateCheck)
        throws
    {
        // A take could have started while the feed was downloading.
        try self.updater(updater, mayPerform: updateCheck)
    }

    func updater(
        _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        postponeIfBusy(installHandler)
    }

    func postponeIfBusy(_ installHandler: @escaping () -> Void) -> Bool {
        guard let studio, !studio.canRestart else { return false }
        // @Published sends before the change. Recheck once on the main queue
        // after the new state (including any unsaved backup) is visible.
        resume = studio.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self, weak studio] in
                guard let self, self.resume != nil, studio?.canRestart == true else { return }
                self.resume = nil
                installHandler()
            }
        return true
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        // Close the gap between Sparkle committing the install and AppKit quit.
        relaunching = true
        studio?.installing = true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        resume = nil
        if relaunching {
            relaunching = false
            studio?.installing = false
        }
    }
}
