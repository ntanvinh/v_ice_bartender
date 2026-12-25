//
//  AdvancedSettingsPane.swift
//  Ice
//

import SwiftUI

struct AdvancedSettingsPane: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var settings: AdvancedSettings
    @State private var maxSliderLabelWidth: CGFloat = 0

    private var menuBarManager: MenuBarManager {
        appState.menuBarManager
    }

    private func formattedToSeconds(_ interval: TimeInterval) -> LocalizedStringKey {
        let formatted = interval.formatted()
        return if interval == 1 {
            LocalizedStringKey("\(formatted) second")
        } else {
            LocalizedStringKey("\(formatted) seconds")
        }
    }

    private var hasMissingPermissions: Bool {
        appState.permissions.permissionsState != .hasAll
    }

    private var isMacOS27: Bool {
        if #available(macOS 27.0, *) {
            return true
        }
        return false
    }

    var body: some View {
        IceForm {
            if hasMissingPermissions {
                IceSection("Permissions") {
                    allPermissions
                }
            }
            IceSection("Menu Bar Sections") {
                enableAlwaysHiddenSection
                showAllSectionsOnUserDrag
                if !isMacOS27 {
                    sectionDividerStyle
                }
            }
            IceSection("Showing & Hiding") {
                showOnHoverDelay
                if !isMacOS27 {
                    tempShowInterval
                    hideApplicationMenus
                }
            }
            IceSection("Application") {
                showAppIconInDock
                enableSecondaryContextMenu
            }
            if #available(macOS 27.0, *) {
                IceSection("Hiding on macOS 27") {
                    macOS27HidingMethod
                }
                // The native method leaves macOS's own indicators on the bar, so Ice's are only
                // offered with assessment mode, which takes them away.
                if settings.macOS27HidingMethod == .assessmentMode {
                    IceSection("Menu Bar Indicators") {
                        showCaptureIndicator
                    }
                }
            }
            if !hasMissingPermissions {
                IceSection("Permissions") {
                    allPermissions
                }
            }
        }
    }

    @ViewBuilder
    private var macOS27HidingMethod: some View {
        IcePicker("Hiding method", selection: $settings.macOS27HidingMethod) {
            ForEach(MacOS27HidingMethod.allCases) { method in
                Text(method.localized).tag(method)
            }
        }
        .annotation {
            switch settings.macOS27HidingMethod {
            case .nativeAllowList:
                Text("Uses macOS's own Allow in the Menu Bar switch for each hidden app. System items stay native, including Focus and the camera indicator, and clicks on them need no reveal. While hidden, those apps show as not allowed in System Settings > Control Center.")
            case .assessmentMode:
                Text("Uses assessment mode, which also removes Control Centre's modules and needs a brief reveal to pass clicks to system items. Only for systems where the native switch does not work.")
            }
        }
    }

    @ViewBuilder
    private var showCaptureIndicator: some View {
        Toggle(isOn: $settings.showCaptureIndicator) {
            Text("Show a camera and microphone indicator")
            Text("macOS draws none of its own while VIce Bartender is hiding items. Click VIce Bartender's to open Control Centre.")
        }
    }

    @ViewBuilder
    private var enableAlwaysHiddenSection: some View {
        Toggle(
            "Enable the always-hidden section",
            isOn: $settings.enableAlwaysHiddenSection
        )
    }

    @ViewBuilder
    private var showAllSectionsOnUserDrag: some View {
        Toggle(
            "Show all sections when ⌘ Command + dragging menu bar items",
            isOn: $settings.showAllSectionsOnUserDrag
        )
    }

    @ViewBuilder
    private var sectionDividerStyle: some View {
        IcePicker("Section divider style", selection: $settings.sectionDividerStyle) {
            ForEach(SectionDividerStyle.allCases) { style in
                Text(style.localized).tag(style)
            }
        }
    }

    @ViewBuilder
    private var hideApplicationMenus: some View {
        Toggle(
            "Hide app menus when showing menu bar items",
            isOn: $settings.hideApplicationMenus
        )
        .annotation {
            Text(
                """
                Make more room in the menu bar by hiding the current app menus if \
                needed. macOS normally shows VIce Bartender in the Dock while this setting is in \
                effect; turn that off with “Show app icon in the Dock.”
                """
            )
            .padding(.trailing, 75)
        }
    }

    @ViewBuilder
    private var showAppIconInDock: some View {
        Toggle("Show app icon in the Dock", isOn: $settings.showAppIconInDock)
            .annotation("The menu bar icon remains available when this is off.")
    }

    @ViewBuilder
    private var enableSecondaryContextMenu: some View {
        Toggle(
            "Enable secondary context menu",
            isOn: $settings.enableSecondaryContextMenu
        )
        .annotation {
            Text(
                """
                Right-click in an empty area of the menu bar to display a minimal \
                version of VIce Bartender's menu. Disable this setting if you encounter conflicts \
                with other apps.
                """
            )
            .padding(.trailing, 75)
        }
    }

    @ViewBuilder
    private var showOnHoverDelay: some View {
        LabeledContent {
            IceSlider(
                formattedToSeconds(settings.showOnHoverDelay),
                value: $settings.showOnHoverDelay,
                in: 0...1,
                step: 0.1
            )
        } label: {
            Text("Show on hover delay")
                .frame(minWidth: maxSliderLabelWidth, alignment: .leading)
                .onFrameChange { frame in
                    maxSliderLabelWidth = max(maxSliderLabelWidth, frame.width)
                }
        }
        .annotation("The amount of time to wait before showing on hover.")
    }

    @ViewBuilder
    private var tempShowInterval: some View {
        LabeledContent {
            IceSlider(
                formattedToSeconds(settings.tempShowInterval),
                value: $settings.tempShowInterval,
                in: 0...60,
                step: 1
            )
        } label: {
            Text("Temporarily shown item delay")
                .frame(minWidth: maxSliderLabelWidth, alignment: .leading)
                .onFrameChange { frame in
                    maxSliderLabelWidth = max(maxSliderLabelWidth, frame.width)
                }
        }
        .annotation("The amount of time to wait before hiding temporarily shown menu bar items.")
    }

    @ViewBuilder
    private var allPermissions: some View {
        ForEach(appState.permissions.allPermissions) { permission in
            PermissionSettingsRow(permission: permission)
        }
    }
}
