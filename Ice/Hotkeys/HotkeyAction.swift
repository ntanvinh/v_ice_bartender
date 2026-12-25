//
//  HotkeyAction.swift
//  Ice
//

import AppKit
import SwiftUI

enum HotkeyAction: String, Codable, CaseIterable {
    // Menu Bar Sections
    case toggleHiddenSection = "ToggleHiddenSection"
    case toggleAlwaysHiddenSection = "ToggleAlwaysHiddenSection"

    // Menu Bar Items
    case searchMenuBarItems = "SearchMenuBarItems"

    // Other
    case enableIceBar = "EnableIceBar"
    case toggleApplicationMenus = "ToggleApplicationMenus"
    case toggleAutoRehide = "ToggleAutoRehide"

    var localizedTitle: String {
        switch self {
        case .toggleHiddenSection:
            String(localized: "Toggle the hidden section")
        case .toggleAlwaysHiddenSection:
            String(localized: "Toggle the always-hidden section")
        case .searchMenuBarItems:
            String(localized: "Search menu bar items")
        case .enableIceBar:
            String(localized: "Enable the Ice Bar")
        case .toggleApplicationMenus:
            String(localized: "Toggle application menus")
        case .toggleAutoRehide:
            String(localized: "Toggle automatically rehide")
        }
    }

    @MainActor
    func perform(appState: AppState) {
        switch self {
        case .toggleHiddenSection:
            guard let section = appState.menuBarManager.section(withName: .hidden) else {
                return
            }
            section.toggle()
            // Prevent the section from automatically rehiding after mouse movement.
            if !section.isHidden {
                appState.menuBarManager.showOnHoverAllowed = false
            }
        case .toggleAlwaysHiddenSection:
            guard let section = appState.menuBarManager.section(withName: .alwaysHidden) else {
                return
            }
            section.toggle()
            // Prevent the section from automatically rehiding after mouse movement.
            if !section.isHidden {
                appState.menuBarManager.showOnHoverAllowed = false
            }
        case .searchMenuBarItems:
            appState.menuBarManager.searchPanel.toggle()
        case .enableIceBar:
            appState.settings.general.useIceBar.toggle()
        case .toggleApplicationMenus:
            appState.menuBarManager.toggleApplicationMenus()
        case .toggleAutoRehide:
            appState.settings.general.autoRehide.toggle()
            let enabled = appState.settings.general.autoRehide
            let message = enabled
                ? String(localized: "Automatically rehide: On")
                : String(localized: "Automatically rehide: Off")
            let symbol = enabled ? "eye.slash" : "eye"
            HotkeyFeedbackHUD.shared.show(message: message, symbolName: symbol)
        }
    }
}

/// Brief non-activating HUD shown when toggling a setting via global hotkey.
@MainActor
private final class HotkeyFeedbackHUD: NSPanel {
    static let shared = HotkeyFeedbackHUD()

    private var dismissTask: Task<Void, Never>?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private init() {
        super.init(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .mainMenu + 1
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.ignoresMouseEvents = true
        self.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .moveToActiveSpace]
    }

    func show(message: String, symbolName: String) {
        dismissTask?.cancel()

        let view = HStack(spacing: 8) {
            Image(systemName: symbolName)
                .font(.body.weight(.semibold))
            Text(message)
                .font(.body.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.quaternary)
        }

        let hostingView = NSHostingView(rootView: view)
        hostingView.setFrameSize(hostingView.fittingSize)
        contentView = hostingView
        setContentSize(hostingView.fittingSize)

        if let screen = NSScreen.screenWithMouse ?? NSScreen.main {
            let menuBarHeight = screen.getMenuBarHeight() ?? 24
            let x = screen.frame.midX - frame.width / 2
            let y = screen.frame.maxY - menuBarHeight - frame.height - 16
            setFrameOrigin(CGPoint(x: x, y: y))
        }

        orderFrontRegardless()

        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else {
                return
            }
            self?.orderOut(nil)
            self?.contentView = nil
        }
    }
}
