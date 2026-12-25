//
//  LayoutProfileManager27.swift
//  Ice
//

import Cocoa
import Combine
import OSLog

/// Stores, tracks, and applies saved menu bar layout profiles on macOS 27.
@available(macOS 27.0, *)
@MainActor
final class LayoutProfileManager27: ObservableObject {
    @Published private(set) var profiles = [LayoutProfile]()
    @Published private(set) var activeProfileID: UUID?
    @Published private(set) var hasActiveProfileChanges = false
    @Published private(set) var lastUnlistedApplications = [String]()
    @Published private(set) var lastAppliedProfileName: String?

    private let logger = Logger(category: "LayoutProfileManager27")
    private weak var concealer: Concealer27?
    private weak var appState: AppState?
    private var cancellables = Set<AnyCancellable>()

    /// The currently active profile, if one is selected and still exists.
    var activeProfile: LayoutProfile? {
        guard let activeProfileID else {
            return nil
        }
        return profiles.first { $0.id == activeProfileID }
    }

    init(concealer: Concealer27) {
        self.concealer = concealer
        loadFromDefaults()
        refreshModifiedState()
    }

    func performSetup(with appState: AppState) {
        self.appState = appState
        cancellables.removeAll()

        NotificationCenter.default.publisher(for: StatusReveal27.settingDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshModifiedState()
            }
            .store(in: &cancellables)

        appState.settings.general.$useIceBar
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshModifiedState()
            }
            .store(in: &cancellables)

        refreshModifiedState()
    }

    /// Saves the current layout and related settings as a new profile and selects it.
    @discardableResult
    func saveCurrentLayout(named name: String) -> Bool {
        guard let concealer else {
            return false
        }
        let present = presentManageableApplications()
        guard let profile = LayoutProfiles27.create(
            name: name,
            currentLayout: concealer.currentLayout,
            presentBundleIDs: present.bundleIDs,
            statusRevealOff: concealer.statusReveal.currentDisabledBundleIDs,
            useIceBar: currentUseIceBar
        ) else {
            return false
        }
        profiles.append(profile)
        activeProfileID = profile.id
        clearUnlistedNotice()
        persist()
        refreshModifiedState()
        logger.notice("Saved layout profile '\(profile.name, privacy: .public)' with \(profile.sections.count, privacy: .public) apps")
        return true
    }

    /// Overwrites the active profile with the current layout and settings.
    func updateActiveProfile() {
        guard
            let concealer,
            let activeProfileID,
            let index = profiles.firstIndex(where: { $0.id == activeProfileID })
        else {
            return
        }
        let present = presentManageableApplications()
        profiles[index] = LayoutProfiles27.updating(
            profiles[index],
            currentLayout: concealer.currentLayout,
            presentBundleIDs: present.bundleIDs,
            statusRevealOff: concealer.statusReveal.currentDisabledBundleIDs,
            useIceBar: currentUseIceBar
        )
        clearUnlistedNotice()
        persist()
        refreshModifiedState()
        logger.notice("Updated layout profile '\(self.profiles[index].name, privacy: .public)'")
    }

    /// Renames a profile.
    @discardableResult
    func renameProfile(id: UUID, to newName: String) -> Bool {
        guard let updated = LayoutProfiles27.renaming(id: id, to: newName, in: profiles) else {
            return false
        }
        profiles = updated
        if lastAppliedProfileName != nil, activeProfileID == id, let profile = activeProfile {
            lastAppliedProfileName = profile.name
        }
        persist()
        return true
    }

    /// Duplicates a profile without changing the current menu bar layout.
    func duplicateProfile(id: UUID) {
        let result = LayoutProfiles27.duplicating(id: id, in: profiles) { base, existing in
            LayoutProfiles27.uniqueCopyName(
                base: base,
                existing: existing,
                firstCopy: { String(localized: "\($0) Copy") },
                numberedCopy: { String(localized: "\($0) Copy \($1)") }
            )
        }
        guard let result else {
            return
        }
        profiles = result.profiles
        persist()
        logger.notice("Duplicated layout profile as '\(result.duplicated.name, privacy: .public)'")
    }

    /// Deletes a profile without changing the current menu bar layout.
    func deleteProfile(id: UUID) {
        let result = LayoutProfiles27.deleting(id: id, from: profiles, activeID: activeProfileID)
        profiles = result.profiles
        if activeProfileID != result.activeID {
            activeProfileID = result.activeID
            clearUnlistedNotice()
        }
        persist()
        refreshModifiedState()
        logger.notice("Deleted layout profile \(id.uuidString, privacy: .public)")
    }

    /// Applies a saved profile in a single layout pass without touching macOS system switches.
    func applyProfile(id: UUID) {
        guard
            let concealer,
            let profile = profiles.first(where: { $0.id == id })
        else {
            return
        }
        if activeProfileID == id && !hasActiveProfileChanges {
            return
        }

        let present = presentManageableApplications()
        let plan = LayoutProfiles27.apply(
            profile,
            to: concealer.currentLayout,
            presentBundleIDs: present.bundleIDs
        )

        concealer.statusReveal.setDisabledBundleIDs(plan.statusRevealOff)
        if
            let useIceBar = plan.useIceBar,
            let appState,
            appState.settings.general.useIceBar != useIceBar
        {
            appState.settings.general.useIceBar = useIceBar
        }

        activeProfileID = profile.id
        persistActiveProfileID()

        let unlistedNames = plan.unlistedBundleIDs
            .map { bundleID in
                present.names[bundleID]
                    ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
                    ?? bundleID
            }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        lastUnlistedApplications = unlistedNames
        lastAppliedProfileName = unlistedNames.isEmpty ? nil : profile.name

        logger.notice(
            "Applying layout profile '\(profile.name, privacy: .public)' (\(plan.unlistedBundleIDs.count, privacy: .public) unlisted)"
        )
        concealer.applyLayout(plan.layout)
    }

    /// Dismisses the banner listing apps that were not in the last applied profile.
    func dismissUnlistedNotice() {
        clearUnlistedNotice()
    }

    /// Recomputes whether the current layout or settings differ from the active profile.
    func refreshModifiedState() {
        guard let concealer, let profile = activeProfile else {
            if hasActiveProfileChanges {
                hasActiveProfileChanges = false
            }
            return
        }
        let changed = LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: concealer.currentLayout,
            statusRevealOff: concealer.statusReveal.currentDisabledBundleIDs,
            useIceBar: currentUseIceBar
        )
        if hasActiveProfileChanges != changed {
            hasActiveProfileChanges = changed
        }
    }

    // MARK: Private

    private var currentUseIceBar: Bool {
        appState?.settings.general.useIceBar ?? Defaults.bool(forKey: .useIceBar)
    }

    private func clearUnlistedNotice() {
        if !lastUnlistedApplications.isEmpty {
            lastUnlistedApplications = []
        }
        if lastAppliedProfileName != nil {
            lastAppliedProfileName = nil
        }
    }

    private func loadFromDefaults() {
        if
            let data = Defaults.data(forKey: .macOS27LayoutProfiles),
            let decoded = LayoutProfiles27.decode(data)
        {
            profiles = decoded
        } else {
            profiles = []
        }
        if
            let rawID = Defaults.string(forKey: .macOS27ActiveLayoutProfileID),
            let id = UUID(uuidString: rawID),
            profiles.contains(where: { $0.id == id })
        {
            activeProfileID = id
        } else {
            activeProfileID = nil
        }
    }

    private func persist() {
        if let data = LayoutProfiles27.encode(profiles) {
            Defaults.set(data, forKey: .macOS27LayoutProfiles)
        }
        persistActiveProfileID()
    }

    private func persistActiveProfileID() {
        if let activeProfileID {
            Defaults.set(activeProfileID.uuidString, forKey: .macOS27ActiveLayoutProfileID)
        } else {
            Defaults.removeObject(forKey: .macOS27ActiveLayoutProfileID)
        }
    }

    private func presentManageableApplications() -> (bundleIDs: Set<String>, names: [String: String]) {
        guard let appState else {
            return ([], [:])
        }
        let tracked = NativeAllowListConcealer27.trackedBundleIDs()
        var bundleIDs = Set<String>()
        var names = [String: String]()
        for item in appState.itemManager.itemCache.managedItems {
            guard
                item.canBeHidden,
                !item.isSystemClone,
                !item.isControlItem,
                let application = item.sourceApplication,
                let bundleID = application.bundleIdentifier,
                NativeSwitch27.canIceHide(bundleID: bundleID, tracked: tracked)
            else {
                continue
            }
            bundleIDs.insert(bundleID)
            if names[bundleID] == nil {
                names[bundleID] = application.localizedName ?? bundleID
            }
        }
        return (bundleIDs, names)
    }
}
