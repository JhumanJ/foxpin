import Foundation

package enum PillMode: String, Codable, CaseIterable, Sendable {
    case compact, mini, hidden
}

package struct Preferences: Codable, Equatable, Sendable {
    package init() {}
    package var engine: Engine = .local
    // Missing in older preferences. Only a deliberate override pins a Core Audio device.
    package var microphoneUID: String?
    package var interfaceLanguage: AppLanguage?
    package var dictationLanguage: DictationLanguage = .technical
    package var metadataLanguage: AppLanguage = .en
    package var glossary = ""
    package var requireControl = false
    private var customPointingModifiers: ShortcutModifiers?
    // Retain undoKey for pre-customization configurations, including the U and B options.
    package var undoKey = "Z"
    package private(set) var shortcutOverrides: [String: ShortcutBinding]?
    // Both fields are absent on older installations. Positions are local to each
    // display and format, so docking a take doesn't change the next take's default.
    private var preferredPillMode: PillMode?
    package var pillMode: PillMode {
        get { preferredPillMode ?? .compact }
        set { preferredPillMode = newValue == .compact ? nil : newValue }
    }
    package var pillPositions: [String: CGPoint]?
    package var navigation = true
    package var imageMode: ImageMode = .crop
    package var keepAudio = true
    package static let retentionOptions = [1, 3, 7, 14, 30, 90]
    package static let defaultRetention = 1
    package var retention = Self.defaultRetention
    package var chrome = false {
        didSet {
            if oldValue != chrome { chromeSetupComplete = false }
        }
    }
    // Home shortcut visibility only. Never use this as a permission or a live diagnostic.
    private var didCompleteChromeSetup: Bool?
    package var chromeSetupComplete: Bool {
        get { chrome && didCompleteChromeSetup == true }
        set { didCompleteChromeSetup = chrome ? newValue : nil }
    }
    // Chrome itself is opt-in. Unless the user restricts markers to individual
    // sites, include every eligible site. Never grant passive navigation or icons here.
    private var allowAllSites: Bool?
    package var allSites: Bool {
        get { allowAllSites ?? true }
        set { allowAllSites = newValue }
    }
    package var localSites = true
    package var strict = false
    package var origins: [String] = []
    package var excludedDomains = ""
    package var excludedApps = ""
    package var hasSeenGuide = false
    // Absent on Macs that completed the old guide. This records a pending
    // choice only. macOS remains the source of truth for access.
    package enum ContextStep: String, Codable, Sendable { case capture, chrome }
    package var contextStep: ContextStep?
    package var resumeInGuide: Bool?
    /// Unfinished setup step for the system's "Quit & Reopen" action. No grant is persisted.
    package var resumeAccess: String?

    package mutating func beginGuide() {
        if !hasSeenGuide {
            hasSeenGuide = true
            contextStep = .capture
        }
        // A pre-existing macOS grant says nothing about whether the user has seen the example.
        if contextStep == .capture && imageMode == .off {
            advanceGuide()
        }
    }

    package mutating func advanceGuide() {
        // Chrome may be enabled even when Automation or DevTools still need setup.
        contextStep = contextStep == .capture ? .chrome : nil
    }

    /// Only settings are eligible for automatic recovery. Sessions, skills and
    /// credentials stay in their original store and are never pruned by Foxpin.
    package static func load(root: URL, previous: URL? = nil) throws -> Self {
        func read(_ folder: URL) throws -> Self {
            let bytes = try SafeDirectory(folder).data("preferences.json", limit: 65536, missing: .missing)
            // The old file always stored keepAudio and retention, even when their
            // values were defaults. Never guess which of them the owner changed.
            guard var object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
                throw ArchiveError.invalid
            }
            if object["dictationLanguage"] == nil, let automatic = object["autoLanguage"] as? Bool {
                object["dictationLanguage"] = automatic ? "auto" : "technical"
                object["metadataLanguage"] = object["metadataLanguage"] ?? "fr"
            }
            guard let migrated = try? JSONSerialization.data(withJSONObject: object),
                var settings = try? JSONDecoder().decode(Self.self, from: migrated),
                settings.engine != .none, ["Z", "U", "B"].contains(settings.undoKey),
                Self.retentionOptions.contains(settings.retention)
            else { throw ArchiveError.invalid }
            // Older versions kept the result in memory. Don't ask users with
            // Chrome already enabled and onboarding finished to repeat setup.
            if settings.chrome && settings.didCompleteChromeSetup == nil {
                settings.chromeSetupComplete =
                    settings.hasSeenGuide && settings.contextStep == nil && settings.resumeAccess != "Automation"
            }
            return settings
        }
        do { return try read(root) } catch ArchiveError.missing {
            guard let previous, var settings = try? read(previous) else {
                var defaults = Self()
                if (try? SafeDirectory(root).directory("sessions")) != nil {
                    defaults.retention = 14
                    defaults.keepAudio = false
                    defaults.navigation = false
                    defaults.metadataLanguage = .fr
                }
                return defaults
            }
            // The new bundle ID requires its own setup, TCC grants and Keychain item.
            settings.hasSeenGuide = false
            settings.chromeSetupComplete = false
            settings.resumeAccess = nil
            settings.contextStep = nil
            settings.resumeInGuide = nil
            return settings
        }
    }

    package static func previousHome(for root: URL) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let env = ProcessInfo.processInfo.environment
        guard env["FOXPIN_HOME"] == nil, env["TACK_FEEDBACK_HOME"] == nil,
            root.standardizedFileURL.path == home.appendingPathComponent(".foxpin").standardizedFileURL.path
        else { return nil }
        return home.appendingPathComponent(".voxpin", isDirectory: true)
    }

    package func save(root: URL) throws {
        let data = try Coding.encoder.encode(self)
        guard data.count <= 65536 else { throw ArchiveError.invalid }
        try ArchiveStore.ensurePrivate(root)
        try ArchiveStore.writePrivate(data, to: root.appendingPathComponent("preferences.json"))
    }
    package func shortcut(_ action: ShortcutAction) -> ShortcutBinding {
        if let binding = shortcutOverrides?[action.rawValue], binding.isValid, !binding.isReserved,
            !binding.isEscape || action == .escape
        {
            return binding
        }
        if action == .undo { return ShortcutBinding(key: undoKey, modifiers: [.control, .option]) }
        return action.defaultBinding
    }

    package mutating func setShortcut(_ binding: ShortcutBinding, for action: ShortcutAction) {
        guard binding.isValid, !binding.isReserved, !binding.isEscape || action == .escape else { return }
        var overrides = shortcutOverrides ?? [:]
        if action == .undo && binding.modifiers == [.control, .option] && ["z", "u", "b"].contains(binding.key) {
            undoKey = binding.key.uppercased()
            overrides.removeValue(forKey: action.rawValue)
        } else {
            overrides[action.rawValue] = binding == action.defaultBinding ? nil : binding
        }
        shortcutOverrides = overrides.isEmpty ? nil : overrides
    }

    package mutating func resetShortcuts() {
        shortcutOverrides = nil
        undoKey = "Z"
        pointingModifiers = .option
    }

    package var pointingModifiers: ShortcutModifiers {
        get {
            if let custom = customPointingModifiers, !custom.isEmpty, custom.isSubset(of: .all) { return custom }
            return requireControl ? [.control, .option] : .option
        }
        set {
            guard !newValue.isEmpty, newValue.isSubset(of: .all) else { return }
            requireControl = newValue.contains(.control)
            customPointingModifiers = newValue == .option || newValue == [.control, .option] ? nil : newValue
        }
    }

    package var modifiers: String { pointingModifiers.label }
    package func policy(once: Set<String>) -> Policy {
        func tokens(_ text: String) -> Set<String> {
            Set(
                text.lowercased().split(whereSeparator: { $0 == "," || $0 == "\n" }).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }.filter { !$0.isEmpty })
        }
        var p = Policy()
        p.chrome = chrome
        p.localSites = localSites
        p.allSites = allSites
        p.strict = strict
        p.origins = Set(origins.compactMap(Privacy.origin)).union(once)
        p.excludedApps = tokens(excludedApps)
        p.excludedDomains = Set(
            tokens(excludedDomains).compactMap { value in
                let url = value.contains("://") ? value : "https://" + value
                return URL(string: url)?.host?.lowercased()
            })
        p.navigation = navigation
        p.images = imageMode
        return p
    }
}
