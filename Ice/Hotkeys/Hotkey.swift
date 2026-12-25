//
//  Hotkey.swift
//  Ice
//

import Combine
import OSLog

// MARK: - Hotkey

/// A combination of a key and modifiers that can be used to
/// trigger actions on system-wide key-up or key-down events.
@MainActor
final class Hotkey: ObservableObject {
    /// The registration state of a hotkey.
    enum RegistrationState: Equatable {
        case unset
        case active
        case failed(String)
    }

    /// The hotkey's key combination.
    @Published var keyCombination: KeyCombination? {
        didSet {
            enable()
        }
    }

    /// The current registration state of the hotkey.
    @Published private(set) var registrationState: RegistrationState = .unset

    /// The shared app state.
    private weak var appState: AppState?

    /// Manages the lifetime of the hotkey observation.
    private var listener: Listener?

    /// The hotkey's action.
    let action: HotkeyAction

    /// A Boolean value that indicates whether the hotkey is enabled.
    var isEnabled: Bool {
        #if DEBUG
        if captureShowsEnabled { return true }
        #endif
        return listener != nil
    }

    /// Whether the hotkey's action is currently disabled by a setting (e.g. Always-Hidden section turned off).
    private var isDisabledBySectionSetting: Bool {
        guard let appState else {
            return false
        }
        switch action {
        case .toggleAlwaysHiddenSection:
            return appState.menuBarManager.section(withName: .alwaysHidden)?.isEnabled == false
        default:
            return false
        }
    }

    #if DEBUG
    /// Makes a recorder show the shortcut without registering it, for the screenshot harness.
    var captureShowsEnabled = false
    #endif

    /// Creates a hotkey with the given action and key combination.
    init(action: HotkeyAction, keyCombination: KeyCombination? = nil) {
        self.action = action
        self.keyCombination = keyCombination
    }

    /// Performs the initial setup of the hotkey.
    func performSetup(with appState: AppState) {
        self.appState = appState
        enable()
    }

    /// Enables the hotkey.
    func enable() {
        disable()
        guard keyCombination != nil else {
            registrationState = .unset
            return
        }
        guard let appState else {
            #if DEBUG
            registrationState = captureShowsEnabled ? .active : .unset
            #else
            registrationState = .unset
            #endif
            return
        }
        if isDisabledBySectionSetting {
            registrationState = .unset
            return
        }
        switch Listener.create(hotkey: self, eventKind: .keyDown, appState: appState) {
        case .success(let newListener):
            listener = newListener
            registrationState = .active
        case .failure(let error):
            listener = nil
            registrationState = .failed(error.localizedReason)
        }
    }

    /// Disables the hotkey.
    func disable() {
        listener?.invalidate()
        listener = nil
        if keyCombination == nil {
            registrationState = .unset
        }
    }
}

// MARK: - Hotkey Listener

extension Hotkey {
    /// An object that manages the lifetime of a hotkey observation.
    private final class Listener {
        private weak var registry: HotkeyRegistry?
        private var id: UInt32?

        private init(registry: HotkeyRegistry, id: UInt32) {
            self.registry = registry
            self.id = id
        }

        @MainActor
        static func create(
            hotkey: Hotkey,
            eventKind: HotkeyRegistry.EventKind,
            appState: AppState
        ) -> Result<Listener, HotkeyRegistry.RegistrationError> {
            let registry = appState.settings.hotkeys.registry
            let result = registry.register(hotkey: hotkey, eventKind: eventKind) { [weak hotkey, weak appState] in
                guard let hotkey, let appState else {
                    return
                }
                hotkey.action.perform(appState: appState)
            }
            return result.map { id in
                Listener(registry: registry, id: id)
            }
        }

        deinit {
            invalidate()
        }

        func invalidate() {
            guard let id else {
                return
            }
            guard let registry else {
                Logger.hotkeys.error("Error invalidating hotkey: missing HotkeyRegistry")
                return
            }
            defer {
                self.id = nil
            }
            registry.unregister(id)
        }
    }
}

// MARK: Hotkey: Equatable
extension Hotkey: @MainActor Equatable {
    static func == (lhs: Hotkey, rhs: Hotkey) -> Bool {
        lhs.keyCombination == rhs.keyCombination &&
        lhs.action == rhs.action
    }
}

// MARK: Hotkey: Hashable
extension Hotkey: @MainActor Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(keyCombination)
        hasher.combine(action)
    }
}
