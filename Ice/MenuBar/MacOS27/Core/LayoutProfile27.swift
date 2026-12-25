//
//  LayoutProfile27.swift
//  Ice
//

import Foundation

/// A saved menu bar layout profile for macOS 27.
struct LayoutProfile: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var name: String
    var sections: [String: Int]
    var statusRevealOff: [String]
    var useIceBar: Bool?

    init(
        id: UUID = UUID(),
        name: String,
        sections: [String: Int],
        statusRevealOff: [String] = [],
        useIceBar: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.sections = sections
        self.statusRevealOff = statusRevealOff
        self.useIceBar = useIceBar
    }
}

/// Pure operations on macOS 27 menu bar layout profiles.
enum LayoutProfiles27 {
    /// Result of applying a profile on top of the current layout.
    struct ApplyPlan: Equatable, Sendable {
        let layout: [String: MacOS27Section]
        let unlistedBundleIDs: [String]
        let statusRevealOff: [String]
        let useIceBar: Bool?
    }

    /// Trims leading and trailing whitespace from a profile name.
    static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Creates a profile capturing the current layout and settings, or `nil` if `name` is blank.
    static func create(
        id: UUID = UUID(),
        name: String,
        currentLayout: [String: MacOS27Section],
        presentBundleIDs: Set<String>,
        statusRevealOff: Set<String>,
        useIceBar: Bool?
    ) -> LayoutProfile? {
        let trimmed = normalizedName(name)
        guard !trimmed.isEmpty else {
            return nil
        }
        return LayoutProfile(
            id: id,
            name: trimmed,
            sections: SectionLayout27.snapshot(current: currentLayout, present: presentBundleIDs),
            statusRevealOff: statusRevealOff.sorted(),
            useIceBar: useIceBar
        )
    }

    /// Returns a copy of `profile` updated with the current layout and settings, keeping its ID
    /// and name while preserving previously recorded offline applications.
    static func updating(
        _ profile: LayoutProfile,
        currentLayout: [String: MacOS27Section],
        presentBundleIDs: Set<String>,
        statusRevealOff: Set<String>,
        useIceBar: Bool?
    ) -> LayoutProfile {
        LayoutProfile(
            id: profile.id,
            name: profile.name,
            sections: SectionLayout27.snapshot(
                current: currentLayout,
                present: presentBundleIDs,
                preserving: profile.sections
            ),
            statusRevealOff: statusRevealOff.sorted(),
            useIceBar: useIceBar
        )
    }

    /// Returns a renamed copy of `profile`, or `nil` if the new name is blank.
    static func renamed(_ profile: LayoutProfile, to newName: String) -> LayoutProfile? {
        let trimmed = normalizedName(newName)
        guard !trimmed.isEmpty else {
            return nil
        }
        var copy = profile
        copy.name = trimmed
        return copy
    }

    /// Renames the profile with `id` in `profiles`, or returns `nil` if not found or blank.
    static func renaming(
        id: UUID,
        to newName: String,
        in profiles: [LayoutProfile]
    ) -> [LayoutProfile]? {
        guard
            let index = profiles.firstIndex(where: { $0.id == id }),
            let renamedProfile = renamed(profiles[index], to: newName)
        else {
            return nil
        }
        var updated = profiles
        updated[index] = renamedProfile
        return updated
    }

    /// Produces a unique copy name that does not collide with `existing`.
    static func uniqueCopyName(
        base: String,
        existing: Set<String>,
        firstCopy: (String) -> String = { "\($0) Copy" },
        numberedCopy: (String, Int) -> String = { "\($0) Copy \($1)" }
    ) -> String {
        let first = firstCopy(base)
        if !existing.contains(first) {
            return first
        }
        var number = 2
        while existing.contains(numberedCopy(base, number)) {
            number += 1
        }
        return numberedCopy(base, number)
    }

    /// Duplicates the profile with `id` and inserts the copy right after it.
    static func duplicating(
        id: UUID,
        in profiles: [LayoutProfile],
        newID: UUID = UUID(),
        copyName: (String, Set<String>) -> String = { base, existing in
            uniqueCopyName(base: base, existing: existing)
        }
    ) -> (profiles: [LayoutProfile], duplicated: LayoutProfile)? {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        let original = profiles[index]
        let existingNames = Set(profiles.map(\.name))
        let duplicated = LayoutProfile(
            id: newID,
            name: copyName(original.name, existingNames),
            sections: original.sections,
            statusRevealOff: original.statusRevealOff,
            useIceBar: original.useIceBar
        )
        var updated = profiles
        updated.insert(duplicated, at: index + 1)
        return (updated, duplicated)
    }

    /// Deletes the profile with `id`, clearing `activeID` only when the deleted profile was active.
    static func deleting(
        id: UUID,
        from profiles: [LayoutProfile],
        activeID: UUID?
    ) -> (profiles: [LayoutProfile], activeID: UUID?) {
        let updated = profiles.filter { $0.id != id }
        let nextActive = activeID == id ? nil : activeID
        return (updated, nextActive)
    }

    /// Returns whether the current layout or settings differ from `profile`.
    static func hasChanges(
        between profile: LayoutProfile,
        currentLayout: [String: MacOS27Section],
        statusRevealOff: Set<String>,
        useIceBar: Bool?
    ) -> Bool {
        if Set(profile.statusRevealOff) != statusRevealOff {
            return true
        }
        if
            let profileUseIceBar = profile.useIceBar,
            let currentUseIceBar = useIceBar,
            profileUseIceBar != currentUseIceBar
        {
            return true
        }
        let profileSections = profile.sections.compactMapValues(MacOS27Section.init(rawValue:))
        let allBundleIDs = Set(profileSections.keys).union(currentLayout.keys)
        for bundleID in allBundleIDs {
            let expected = profileSections[bundleID] ?? .visible
            let actual = currentLayout[bundleID] ?? .visible
            if expected != actual {
                return true
            }
        }
        return false
    }

    /// Builds the merge plan for applying `profile` onto `currentLayout`.
    static func apply(
        _ profile: LayoutProfile,
        to currentLayout: [String: MacOS27Section],
        presentBundleIDs: Set<String>
    ) -> ApplyPlan {
        let merged = SectionLayout27.applying(
            profileSections: profile.sections,
            to: currentLayout,
            present: presentBundleIDs
        )
        return ApplyPlan(
            layout: merged.layout,
            unlistedBundleIDs: merged.unlisted,
            statusRevealOff: Array(Set(profile.statusRevealOff)).sorted(),
            useIceBar: profile.useIceBar
        )
    }

    /// Encodes a profile list for storage in `Defaults`.
    static func encode(_ profiles: [LayoutProfile]) -> Data? {
        try? JSONEncoder().encode(profiles)
    }

    /// Decodes a profile list previously stored in `Defaults`.
    static func decode(_ data: Data) -> [LayoutProfile]? {
        try? JSONDecoder().decode([LayoutProfile].self, from: data)
    }
}
