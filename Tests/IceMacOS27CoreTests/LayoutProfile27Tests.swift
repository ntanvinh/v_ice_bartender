import Foundation
import Testing
@testable import IceMacOS27Core

@Suite("LayoutProfile27")
struct LayoutProfile27Tests {
    @Test("Creates a profile from current sparse layout and present visible apps")
    func createProfile() throws {
        let id = UUID()
        let profile = try #require(LayoutProfiles27.create(
            id: id,
            name: "  Làm việc  ",
            currentLayout: [
                "ru.keepcoder.Telegram": .hidden,
                "com.offline.Hidden": .alwaysHidden,
            ],
            presentBundleIDs: ["eu.exelban.Stats", "ru.keepcoder.Telegram"],
            statusRevealOff: ["ru.keepcoder.Telegram", "com.caldis.Mos"],
            useIceBar: true
        ))

        #expect(profile.id == id)
        #expect(profile.name == "Làm việc")
        #expect(profile.sections == [
            "eu.exelban.Stats": MacOS27Section.visible.rawValue,
            "ru.keepcoder.Telegram": MacOS27Section.hidden.rawValue,
            "com.offline.Hidden": MacOS27Section.alwaysHidden.rawValue,
        ])
        #expect(profile.statusRevealOff == ["com.caldis.Mos", "ru.keepcoder.Telegram"])
        #expect(profile.useIceBar == true)
    }

    @Test("Rejects blank profile names on create and rename")
    func rejectsBlankNames() {
        #expect(LayoutProfiles27.create(
            name: "   \n  ",
            currentLayout: [:],
            presentBundleIDs: [],
            statusRevealOff: [],
            useIceBar: nil
        ) == nil)

        let profile = LayoutProfile(name: "Họp", sections: [:])
        #expect(LayoutProfiles27.renamed(profile, to: "   ") == nil)
        #expect(LayoutProfiles27.renaming(id: profile.id, to: "", in: [profile]) == nil)
    }

    @Test("Renames an existing profile and preserves order")
    func renameProfile() throws {
        let first = LayoutProfile(name: "Làm việc", sections: ["a": 1])
        let second = LayoutProfile(name: "Họp", sections: ["b": 2])

        let renamed = try #require(LayoutProfiles27.renaming(id: first.id, to: "  Di chuyển ", in: [first, second]))
        #expect(renamed.map(\.id) == [first.id, second.id])
        #expect(renamed[0].name == "Di chuyển")
        #expect(renamed[1].name == "Họp")
        #expect(LayoutProfiles27.renaming(id: UUID(), to: "Other", in: [first, second]) == nil)
    }

    @Test("Duplicates a profile right after the original with unique names")
    func duplicateProfile() throws {
        let work = LayoutProfile(
            name: "Work",
            sections: ["a": 1, "b": 0],
            statusRevealOff: ["a"],
            useIceBar: false
        )
        let meeting = LayoutProfile(name: "Meeting", sections: [:])

        let firstDup = try #require(LayoutProfiles27.duplicating(id: work.id, in: [work, meeting]))
        #expect(firstDup.duplicated.name == "Work Copy")
        #expect(firstDup.duplicated.id != work.id)
        #expect(firstDup.duplicated.sections == work.sections)
        #expect(firstDup.duplicated.statusRevealOff == work.statusRevealOff)
        #expect(firstDup.duplicated.useIceBar == false)
        #expect(firstDup.profiles.map(\.name) == ["Work", "Work Copy", "Meeting"])

        let secondDup = try #require(LayoutProfiles27.duplicating(id: work.id, in: firstDup.profiles))
        #expect(secondDup.duplicated.name == "Work Copy 2")
        #expect(secondDup.profiles.map(\.name) == ["Work", "Work Copy 2", "Work Copy", "Meeting"])
    }

    @Test("Deleting active profile clears activeID; deleting another keeps activeID")
    func deleteProfile() {
        let first = LayoutProfile(name: "Làm việc", sections: ["a": 1])
        let second = LayoutProfile(name: "Họp", sections: ["a": 0])

        let keepActive = LayoutProfiles27.deleting(id: second.id, from: [first, second], activeID: first.id)
        #expect(keepActive.profiles == [first])
        #expect(keepActive.activeID == first.id)

        let clearActive = LayoutProfiles27.deleting(id: first.id, from: [first, second], activeID: first.id)
        #expect(clearActive.profiles == [second])
        #expect(clearActive.activeID == nil)
    }

    @Test("Detects changes accurately across sections, statusRevealOff, and useIceBar")
    func hasChangesDetection() {
        let profile = LayoutProfile(
            name: "Work",
            sections: [
                "com.visible.App": MacOS27Section.visible.rawValue,
                "com.hidden.App": MacOS27Section.hidden.rawValue,
            ],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: true
        )

        // Exact match: sparse currentLayout omits .visible entries.
        #expect(!LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: ["com.hidden.App": .hidden],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: true
        ))

        // Section changed: visible app moved to hidden.
        #expect(LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: ["com.hidden.App": .hidden, "com.visible.App": .hidden],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: true
        ))

        // Section changed: hidden app moved back to visible (removed from sparse layout).
        #expect(LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: [:],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: true
        ))

        // Unlisted app moved to hidden triggers modified state.
        #expect(LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: ["com.hidden.App": .hidden, "com.new.App": .hidden],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: true
        ))

        // statusRevealOff changed.
        #expect(LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: ["com.hidden.App": .hidden],
            statusRevealOff: [],
            useIceBar: true
        ))

        // useIceBar changed when profile specifies it.
        #expect(LayoutProfiles27.hasChanges(
            between: profile,
            currentLayout: ["com.hidden.App": .hidden],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: false
        ))

        // useIceBar ignored when profile leaves it nil.
        var flexible = profile
        flexible.useIceBar = nil
        #expect(!LayoutProfiles27.hasChanges(
            between: flexible,
            currentLayout: ["com.hidden.App": .hidden],
            statusRevealOff: ["com.hidden.App"],
            useIceBar: false
        ))
    }

    @Test("Applying a profile preserves uninstalled apps and keeps sections of unlisted apps")
    func applyProfileMerge() {
        let profile = LayoutProfile(
            name: "Meeting",
            sections: [
                "com.slack.App": MacOS27Section.visible.rawValue,
                "com.telegram.App": MacOS27Section.hidden.rawValue,
                "com.uninstalled.App": MacOS27Section.alwaysHidden.rawValue,
                "com.corrupt.App": 99,
            ],
            statusRevealOff: ["com.telegram.App", "com.uninstalled.App", "com.telegram.App"],
            useIceBar: false
        )

        let currentLayout: [String: MacOS27Section] = [
            "com.slack.App": .hidden,
            "com.discord.Unlisted": .hidden,
        ]
        let present: Set<String> = [
            "com.slack.App",
            "com.telegram.App",
            "com.discord.Unlisted",
            "com.raycast.UnlistedVisible",
        ]

        let plan = LayoutProfiles27.apply(profile, to: currentLayout, presentBundleIDs: present)

        // Slack moves to visible (removed from sparse layout), Telegram becomes hidden,
        // uninstalled app stays in layout, unlisted Discord keeps .hidden, unlisted Raycast keeps .visible.
        #expect(plan.layout == [
            "com.telegram.App": .hidden,
            "com.uninstalled.App": .alwaysHidden,
            "com.discord.Unlisted": .hidden,
        ])
        #expect(plan.unlistedBundleIDs == ["com.discord.Unlisted", "com.raycast.UnlistedVisible"])
        #expect(plan.statusRevealOff == ["com.telegram.App", "com.uninstalled.App"])
        #expect(plan.useIceBar == false)
    }

    @Test("Updating a profile preserves previously recorded offline apps")
    func updateProfilePreservesOfflineApps() {
        let existing = LayoutProfile(
            name: "Work",
            sections: [
                "com.offline.Visible": MacOS27Section.visible.rawValue,
                "com.offline.Hidden": MacOS27Section.hidden.rawValue,
                "com.running.App": MacOS27Section.hidden.rawValue,
            ],
            statusRevealOff: [],
            useIceBar: false
        )

        let updated = LayoutProfiles27.updating(
            existing,
            currentLayout: ["com.offline.Hidden": .hidden],
            presentBundleIDs: ["com.running.App", "com.new.App"],
            statusRevealOff: ["com.offline.Hidden"],
            useIceBar: true
        )

        #expect(updated.id == existing.id)
        #expect(updated.name == existing.name)
        #expect(updated.sections == [
            "com.offline.Visible": MacOS27Section.visible.rawValue,
            "com.offline.Hidden": MacOS27Section.hidden.rawValue,
            "com.running.App": MacOS27Section.visible.rawValue,
            "com.new.App": MacOS27Section.visible.rawValue,
        ])
        #expect(updated.statusRevealOff == ["com.offline.Hidden"])
        #expect(updated.useIceBar == true)
    }

    @Test("Codable round-trip preserves Vietnamese names and optional fields")
    func codableRoundTrip() throws {
        let profiles = [
            LayoutProfile(
                name: "Làm việc",
                sections: ["eu.exelban.Stats": 0, "ru.keepcoder.Telegram": 1],
                statusRevealOff: ["ru.keepcoder.Telegram"],
                useIceBar: true
            ),
            LayoutProfile(
                name: "Họp",
                sections: ["com.tinyspeck.slackmacgap": 2],
                statusRevealOff: [],
                useIceBar: nil
            ),
            LayoutProfile(
                name: "Di chuyển",
                sections: [:],
                statusRevealOff: [],
                useIceBar: false
            ),
        ]

        let data = try #require(LayoutProfiles27.encode(profiles))
        let decoded = try #require(LayoutProfiles27.decode(data))
        #expect(decoded == profiles)
    }
}
