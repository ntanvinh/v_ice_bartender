//
//  LayoutBarPaddingView.swift
//  Ice
//

import Cocoa
import Combine
import OSLog

/// A Cocoa view that manages the menu bar layout interface.
final class LayoutBarPaddingView: NSView {
    private let container: LayoutBarContainer

    /// Called when a drag enters or leaves this tray.
    var onDragHoverChanged: ((Bool) -> Void)?

    /// The layout view's arranged views.
    var arrangedViews: [LayoutBarItemView] {
        get { container.arrangedViews }
        set { container.arrangedViews = newValue }
    }

    /// Creates a layout bar view with the given app state, section, and spacing.
    ///
    /// - Parameters:
    ///   - appState: The shared app state instance.
    ///   - section: The section whose items are represented.
    init(appState: AppState, section: MenuBarSection.Name) {
        self.container = LayoutBarContainer(appState: appState, section: section)

        super.init(frame: .zero)

        addSubview(container)
        self.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            container.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: 7.5),
            leadingAnchor.constraint(lessThanOrEqualTo: container.leadingAnchor, constant: -7.5),
        ])

        registerForDraggedTypes([.layoutBarItem])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = container.updateArrangedViewsForDrag(with: sender, phase: .entered)
        onDragHoverChanged?(operation != [])
        return operation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHoverChanged?(false)
        if let sender {
            container.updateArrangedViewsForDrag(with: sender, phase: .exited)
        }
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        container.updateArrangedViewsForDrag(with: sender, phase: .updated)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDragHoverChanged?(false)
        container.updateArrangedViewsForDrag(with: sender, phase: .ended)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHoverChanged?(false)
        defer {
            DispatchQueue.main.async {
                self.container.canSetArrangedViews = true
            }
        }

        guard let draggingSource = sender.draggingSource as? LayoutBarItemView else {
            return false
        }

        if #available(macOS 27.0, *), let appState = container.appState {
            let moved = LayoutBarSectionMover.moveOnMacOS27(
                item: draggingSource.item,
                to: container.section,
                appState: appState,
                undoManager: window?.undoManager
            )
            guard moved else {
                returnToOldContainer(draggingSource)
                return false
            }
            if !draggingSource.item.isControlItem, container.section == .visible {
                // The bar is what the Visible row shows, so the order the tile was dropped in
                // is made the bar's order too. The hidden rows have nothing on the bar to move.
                let item = draggingSource.item
                let order = arrangedViews.map(\.item)
                Task {
                    await ItemReorderer27.reflect(item: item, order: order, appState: appState)
                }
            }
            return true
        }

        let oldSection = draggingSource.oldContainerInfo?.container.section
        let targetSection = container.section
        let undoManager = window?.undoManager
        let appState = container.appState

        if let index = arrangedViews.firstIndex(of: draggingSource) {
            if arrangedViews.count == 1 {
                Task {
                    // dragging source is the only view in the layout bar, so we
                    // need to find a target item
                    let items = await MenuBarItem.getMenuBarItems(option: .activeSpace)
                    let targetItem: MenuBarItem? = switch container.section {
                    case .visible: nil // visible section always has more than 1 item
                    case .hidden: items.first(matching: .hiddenControlItem)
                    case .alwaysHidden: items.first(matching: .alwaysHiddenControlItem)
                    }
                    if let targetItem {
                        move(item: draggingSource.item, to: .leftOfItem(targetItem))
                        if let oldSection, oldSection != targetSection, let appState {
                            LayoutBarSectionMover.registerUndoLegacy(
                                item: draggingSource.item,
                                from: oldSection,
                                to: targetSection,
                                appState: appState,
                                undoManager: undoManager
                            )
                        }
                    } else {
                        Logger.default.error("No target item for layout bar drag")
                    }
                }
            } else if arrangedViews.indices.contains(index + 1) {
                // we have a view to the right of the dragging source
                let targetItem = arrangedViews[index + 1].item
                move(item: draggingSource.item, to: .leftOfItem(targetItem))
                if let oldSection, oldSection != targetSection, let appState {
                    LayoutBarSectionMover.registerUndoLegacy(
                        item: draggingSource.item,
                        from: oldSection,
                        to: targetSection,
                        appState: appState,
                        undoManager: undoManager
                    )
                }
            } else if arrangedViews.indices.contains(index - 1) {
                // we have a view to the left of the dragging source
                let targetItem = arrangedViews[index - 1].item
                move(item: draggingSource.item, to: .rightOfItem(targetItem))
                if let oldSection, oldSection != targetSection, let appState {
                    LayoutBarSectionMover.registerUndoLegacy(
                        item: draggingSource.item,
                        from: oldSection,
                        to: targetSection,
                        appState: appState,
                        undoManager: undoManager
                    )
                }
            }
        }

        return true
    }

    /// Puts a tile that was dragged here back in the row and place it came from.
    private func returnToOldContainer(_ view: LayoutBarItemView) {
        container.shouldAnimateNextLayoutPass = false
        arrangedViews.removeAll { $0 === view }
        guard let (old, index) = view.oldContainerInfo else {
            return
        }
        old.shouldAnimateNextLayoutPass = false
        old.arrangedViews.insert(view, at: min(index, old.arrangedViews.count))
    }

    private func move(item: MenuBarItem, to destination: MenuBarItemManager.MoveDestination) {
        guard let appState = container.appState else {
            return
        }
        Task {
            try await Task.sleep(for: .milliseconds(25))
            do {
                try await appState.itemManager.move(item: item, to: destination)
                appState.itemManager.removeTemporarilyShownItemFromCache(with: item.tag)
            } catch {
                Logger.default.error("Error moving menu bar item: \(error, privacy: .public)")
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }
}

// MARK: - LayoutBarSectionMover

/// Shared section-move and undo logic used by both drag-and-drop and the layout context menu.
@MainActor
enum LayoutBarSectionMover {
    /// Moves an item's application to the given section on macOS 27, preserving
    /// `NativeSwitch27` checks, automatic system-switch toggling, alerts, and undo registration.
    ///
    /// - Returns: `true` if the move was applied (or was a no-op for a control item),
    ///   `false` if macOS owns the item and the tile should remain in its previous section.
    @available(macOS 27.0, *)
    @discardableResult
    static func moveOnMacOS27(
        item: MenuBarItem,
        to targetSection: MenuBarSection.Name,
        appState: AppState,
        undoManager: UndoManager?
    ) -> Bool {
        guard !item.isControlItem, let bundleID = item.sourceApplication?.bundleIdentifier else {
            return true
        }
        if
            targetSection != .visible,
            !NativeSwitch27.canIceHide(bundleID: bundleID, tracked: NativeAllowListConcealer27.trackedBundleIDs())
        {
            if let menuBarSwitch = NativeSwitch27.menuBarSwitch(bundleID: bundleID, title: item.title) {
                turnOff(menuBarSwitch, appState: appState, item: item, bundleID: bundleID)
            } else {
                presentAlertForItemOnlyMacOSCanHide(item, bundleID: bundleID, failure: nil)
            }
            return false
        }
        let previousSection = appState.concealer27.section(for: bundleID)
        let newSection = MacOS27Section(targetSection)
        appState.concealer27.setSection(newSection, for: bundleID)
        if previousSection != newSection {
            registerUndoMacOS27(
                bundleID: bundleID,
                itemName: item.displayName,
                from: previousSection,
                to: newSection,
                appState: appState,
                undoManager: undoManager
            )
        }
        return true
    }

    @available(macOS 27.0, *)
    private static func registerUndoMacOS27(
        bundleID: String,
        itemName: String,
        from previousSection: MacOS27Section,
        to newSection: MacOS27Section,
        appState: AppState,
        undoManager: UndoManager?
    ) {
        guard let undoManager else {
            return
        }
        undoManager.registerUndo(withTarget: appState) { state in
            MainActor.assumeIsolated {
                state.concealer27.setSection(previousSection, for: bundleID)
                registerUndoMacOS27(
                    bundleID: bundleID,
                    itemName: itemName,
                    from: newSection,
                    to: previousSection,
                    appState: state,
                    undoManager: undoManager
                )
            }
        }
        undoManager.setActionName(String(localized: "Move \(itemName)"))
    }

    @available(macOS 27.0, *)
    private static func turnOff(_ menuBarSwitch: NativeSwitch27.MenuBarSwitch, appState: AppState, item: MenuBarItem, bundleID: String) {
        Task { @MainActor in
            let outcome = await appState.nativeSwitches27.set(menuBarSwitch, shown: false)
            if case .failed(let message) = outcome {
                presentAlertForItemOnlyMacOSCanHide(item, bundleID: bundleID, failure: message)
            }
        }
    }

    @available(macOS 27.0, *)
    private static func presentAlertForItemOnlyMacOSCanHide(_ item: MenuBarItem, bundleID: String, failure: String?) {
        let label = NativeSwitch27.label(bundleID: bundleID, title: item.title)
        let alert = NSAlert()
        alert.messageText = label.map { String(localized: "VIce Bartender cannot hide \($0).") } ?? String(localized: "VIce Bartender cannot hide this item.")
        let guidance = String(localized: "macOS draws it and keeps it out of VIce Bartender's reach, so it would stay in the menu bar.") + " "
            + (label.map { String(localized: "Turn off \u{201C}\($0)\u{201D} under Menu Bar Controls in System Settings > Menu Bar to hide it.") }
                ?? String(localized: "If macOS has a switch for it under Menu Bar Controls in System Settings > Menu Bar, turn it off there."))
        alert.informativeText = failure.map { "\($0)\n\n\(guidance)" } ?? guidance
        alert.addButton(withTitle: String(localized: "Open Menu Bar Settings"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        // After the drag has ended: a modal session inside a drop would hold the drag open.
        DispatchQueue.main.async {
            if alert.runModal() == .alertFirstButtonReturn {
                MenuBarSettingsLink27.open()
            }
        }
    }

    /// Moves an item to the given section on macOS 14–26 using the section's divider item.
    static func moveOnLegacyMacOS(
        item: MenuBarItem,
        from oldSection: MenuBarSection.Name?,
        to targetSection: MenuBarSection.Name,
        appState: AppState,
        undoManager: UndoManager?
    ) {
        Task {
            let items = await MenuBarItem.getMenuBarItems(option: .activeSpace)
            let destination: MenuBarItemManager.MoveDestination? = switch targetSection {
            case .visible:
                items.first(matching: .hiddenControlItem).map { .rightOfItem($0) }
            case .hidden:
                items.first(matching: .hiddenControlItem).map { .leftOfItem($0) }
            case .alwaysHidden:
                items.first(matching: .alwaysHiddenControlItem).map { .leftOfItem($0) }
            }
            guard let destination else {
                Logger.default.error("No target divider for moving \(item.logString, privacy: .public) to \(targetSection.logString, privacy: .public)")
                return
            }
            do {
                try await appState.itemManager.move(item: item, to: destination)
                appState.itemManager.removeTemporarilyShownItemFromCache(with: item.tag)
                if let oldSection, oldSection != targetSection {
                    registerUndoLegacy(
                        item: item,
                        from: oldSection,
                        to: targetSection,
                        appState: appState,
                        undoManager: undoManager
                    )
                }
            } catch {
                Logger.default.error("Error moving menu bar item: \(error, privacy: .public)")
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    static func registerUndoLegacy(
        item: MenuBarItem,
        from previousSection: MenuBarSection.Name,
        to newSection: MenuBarSection.Name,
        appState: AppState,
        undoManager: UndoManager?
    ) {
        guard let undoManager else {
            return
        }
        undoManager.registerUndo(withTarget: appState) { state in
            MainActor.assumeIsolated {
                moveOnLegacyMacOS(
                    item: item,
                    from: newSection,
                    to: previousSection,
                    appState: state,
                    undoManager: undoManager
                )
            }
        }
        undoManager.setActionName(String(localized: "Move \(item.displayName)"))
    }
}
