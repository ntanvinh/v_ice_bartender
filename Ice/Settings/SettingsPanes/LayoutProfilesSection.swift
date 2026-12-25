//
//  LayoutProfilesSection.swift
//  Ice
//

import SwiftUI

/// Profile switcher and management controls shown at the top of Menu Bar Layout on macOS 27.
@available(macOS 27.0, *)
struct LayoutProfilesSection: View {
    private enum SheetMode: Identifiable {
        case saveNew
        case rename(LayoutProfile)

        var id: String {
            switch self {
            case .saveNew: "saveNew"
            case .rename(let profile): "rename-\(profile.id.uuidString)"
            }
        }
    }

    @ObservedObject var manager: LayoutProfileManager27
    @State private var sheetMode: SheetMode?
    @State private var draftName = ""
    @State private var profilePendingDelete: LayoutProfile?

    private static var suggestedNames: [String] {
        [
            String(localized: "Work"),
            String(localized: "Meeting"),
            String(localized: "On the Go"),
        ]
    }

    private var menuTitle: String {
        if let active = manager.activeProfile {
            return active.name
        }
        if manager.profiles.isEmpty {
            return String(localized: "No Profiles")
        }
        return String(localized: "None")
    }

    private var unusedSuggestedNames: [String] {
        let existing = Set(manager.profiles.map(\.name))
        return Self.suggestedNames.filter { !existing.contains($0) }
    }

    var body: some View {
        IceSection {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Profile")
                    if manager.activeProfile != nil && manager.hasActiveProfileChanges {
                        modifiedBadge
                    }
                    Spacer(minLength: 8)
                    if manager.activeProfile != nil && manager.hasActiveProfileChanges {
                        Button("Update") {
                            manager.updateActiveProfile()
                        }
                        .controlSize(.small)
                    }
                    profileMenu
                }

                if manager.profiles.isEmpty {
                    Text("Save layouts for different setups (such as Work, Meeting, or On the Go) and switch them from the menu bar icon.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if
                    !manager.lastUnlistedApplications.isEmpty,
                    let appliedName = manager.lastAppliedProfileName
                {
                    unlistedNotice(profileName: appliedName, apps: manager.lastUnlistedApplications)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $sheetMode) { mode in
            nameSheet(for: mode)
        }
        .alert(
            Text("Delete “\(profilePendingDelete?.name ?? "")”?"),
            isPresented: Binding(
                get: { profilePendingDelete != nil },
                set: { isPresented in
                    if !isPresented {
                        profilePendingDelete = nil
                    }
                }
            ),
            presenting: profilePendingDelete
        ) { profile in
            Button("Delete", role: .destructive) {
                manager.deleteProfile(id: profile.id)
                profilePendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                profilePendingDelete = nil
            }
        } message: { _ in
            Text("Your current menu bar layout will not change.")
        }
    }

    @ViewBuilder
    private var modifiedBadge: some View {
        Text("Modified")
            .font(.caption.weight(.medium))
            .foregroundStyle(.orange)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.orange.opacity(0.14), in: Capsule())
    }

    @ViewBuilder
    private var profileMenu: some View {
        Menu {
            if !manager.profiles.isEmpty {
                ForEach(manager.profiles) { profile in
                    Toggle(
                        profile.name,
                        isOn: Binding(
                            get: { profile.id == manager.activeProfileID },
                            set: { _ in
                                manager.applyProfile(id: profile.id)
                            }
                        )
                    )
                }
                Divider()
            }

            Button("Save Current Layout…") {
                draftName = ""
                sheetMode = .saveNew
            }

            if let active = manager.activeProfile {
                Button("Update") {
                    manager.updateActiveProfile()
                }
                Button("Rename…") {
                    draftName = active.name
                    sheetMode = .rename(active)
                }
                Button("Duplicate") {
                    manager.duplicateProfile(id: active.id)
                }
                Divider()
                Button("Delete…", role: .destructive) {
                    profilePendingDelete = active
                }
            }
        } label: {
            Text(menuTitle)
        }
        .menuStyle(.button)
        .fixedSize()
    }

    @ViewBuilder
    private func unlistedNotice(profileName: String, apps: [String]) -> some View {
        let appList = apps.joined(separator: ", ")
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Text("Kept current section for apps not in “\(profileName)”: \(appList)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                manager.dismissUnlistedNotice()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text("Dismiss"))
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func nameSheet(for mode: SheetMode) -> some View {
        let trimmed = LayoutProfiles27.normalizedName(draftName)
        let isSaveNew: Bool = {
            if case .saveNew = mode {
                return true
            }
            return false
        }()

        VStack(alignment: .leading, spacing: 14) {
            Text(isSaveNew ? "Save Layout Profile" : "Rename Profile")
                .font(.headline)

            TextField(
                "Profile name",
                text: $draftName,
                prompt: Text("e.g. Work, Meeting, On the Go")
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                commitSheet(mode)
            }

            if isSaveNew && !unusedSuggestedNames.isEmpty {
                HStack(spacing: 6) {
                    ForEach(unusedSuggestedNames, id: \.self) { suggestion in
                        Button(suggestion) {
                            draftName = suggestion
                        }
                        .controlSize(.small)
                    }
                }
            }

            if isSaveNew {
                Text("Saves app sections, status reveal exceptions, and the Ice Bar setting. macOS System Settings switches are not changed.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    sheetMode = nil
                }
                Button(isSaveNew ? "Save" : "Rename") {
                    commitSheet(mode)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func commitSheet(_ mode: SheetMode) {
        let didCommit: Bool
        switch mode {
        case .saveNew:
            didCommit = manager.saveCurrentLayout(named: draftName)
        case .rename(let profile):
            didCommit = manager.renameProfile(id: profile.id, to: draftName)
        }
        if didCommit {
            sheetMode = nil
        }
    }
}
