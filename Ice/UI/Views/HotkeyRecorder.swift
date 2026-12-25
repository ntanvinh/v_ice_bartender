//
//  HotkeyRecorder.swift
//  Ice
//

import Combine
import SwiftUI

// MARK: - HotkeyRecorder

struct HotkeyRecorder<Label: View>: View {
    @StateObject private var model: HotkeyRecorderModel

    private let label: Label

    init(hotkey: Hotkey, settings: HotkeysSettings, @ViewBuilder label: () -> Label) {
        self._model = StateObject(wrappedValue: HotkeyRecorderModel(hotkey: hotkey, settings: settings))
        self.label = label()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                segmentStack
            } label: {
                label
            }

            if let hint = model.inlineHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let error = model.inlineError {
                SwiftUI.Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if case .failed(let reason) = model.hotkey.registrationState {
                SwiftUI.Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .alert(
            "Hotkey is reserved by macOS",
            isPresented: $model.isPresentingSystemReservedError
        ) {
            Button("OK") {
                model.isPresentingSystemReservedError = false
            }
        }
        .alert(
            "Shortcut Already in Use",
            isPresented: Binding(
                get: { model.pendingConflict != nil },
                set: { if !$0 { model.cancelConflict() } }
            ),
            presenting: model.pendingConflict
        ) { conflict in
            Button("Move to This Action") {
                model.confirmReassignConflict(conflict)
            }
            Button("Cancel", role: .cancel) {
                model.cancelConflict()
            }
        } message: { conflict in
            Text("\(conflict.combination.displayValue) is already assigned to \u{201C}\(conflict.conflictingHotkey.action.localizedTitle)\u{201D}.")
        }
    }

    @ViewBuilder
    private var segmentStack: some View {
        HStack(spacing: 1) {
            leadingSegment
            trailingSegment
        }
        .frame(width: 132, height: 24)
    }

    @ViewBuilder
    private var leadingSegment: some View {
        Button {
            if model.isRecording {
                model.stopRecording()
            } else {
                model.startRecording()
            }
        } label: {
            leadingSegmentLabel
        }
        .buttonStyle(
            HotkeyRecorderButtonStyle(
                segment: .leading,
                isHighlighted: model.isRecording
            )
        )
    }

    @ViewBuilder
    private var trailingSegment: some View {
        Button {
            if model.isRecording {
                model.stopRecording()
            } else if model.hotkey.keyCombination != nil {
                model.clearHotkey()
            } else {
                model.startRecording()
            }
        } label: {
            trailingSegmentLabel
        }
        .buttonStyle(
            HotkeyRecorderButtonStyle(
                segment: .trailing,
                isHighlighted: false
            )
        )
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private var leadingSegmentLabel: some View {
        if model.isRecording {
            Text("Type Hotkey")
        } else if let keyCombination = model.hotkey.keyCombination {
            if case .failed = model.hotkey.registrationState {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .imageScale(.small)
                    Text(keyCombination.displayValue)
                }
            } else {
                Text(keyCombination.displayValue)
            }
        } else {
            Text("Record Hotkey")
        }
    }

    @ViewBuilder
    private var trailingSegmentLabel: some View {
        let (name, label, padding) = if model.isRecording {
            ("escape", String(localized: "Cancel"), 6.0)
        } else if model.hotkey.keyCombination != nil {
            ("xmark", String(localized: "Clear"), 7.5)
        } else {
            ("record.circle", String(localized: "Record"), 5.5)
        }
        Image(systemName: name)
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .padding(padding)
            .accessibilityLabel(label)
    }
}

// MARK: - HotkeyRecorderModel

@MainActor
private final class HotkeyRecorderModel: ObservableObject {
    struct Conflict {
        let combination: KeyCombination
        let conflictingHotkey: Hotkey
    }

    @Published private(set) var isRecording = false

    @Published var isPresentingSystemReservedError = false
    @Published var pendingConflict: Conflict?
    @Published var inlineHint: String?
    @Published var inlineError: String?

    let hotkey: Hotkey
    private weak var settings: HotkeysSettings?
    private var previousCombination: KeyCombination?

    private lazy var monitor = EventMonitor.local(for: .keyDown) { [weak self] event in
        guard let self else {
            return event
        }
        handleKeyDown(event: event)
        return nil
    }

    private var cancellables = Set<AnyCancellable>()

    init(hotkey: Hotkey, settings: HotkeysSettings) {
        self.hotkey = hotkey
        self.settings = settings
        configureCancellables()
    }

    private func configureCancellables() {
        var c = Set<AnyCancellable>()

        hotkey.objectWillChange
            .sink { [weak self] in
                self?.objectWillChange.send()
            }
            .store(in: &c)

        cancellables = c
    }

    func startRecording() {
        guard !isRecording else {
            return
        }
        previousCombination = hotkey.keyCombination
        inlineHint = nil
        inlineError = nil
        hotkey.disable()
        monitor.start()
        isRecording = true
    }

    func stopRecording() {
        guard isRecording else {
            return
        }
        monitor.stop()
        hotkey.enable()
        inlineHint = nil
        isRecording = false
    }

    func clearHotkey() {
        inlineHint = nil
        inlineError = nil
        hotkey.keyCombination = nil
    }

    func confirmReassignConflict(_ conflict: Conflict) {
        pendingConflict = nil
        conflict.conflictingHotkey.keyCombination = nil
        assignAndVerify(conflict.combination)
    }

    func cancelConflict() {
        pendingConflict = nil
        hotkey.enable()
    }

    private func handleKeyDown(event: NSEvent) {
        let keyCombination = KeyCombination(event: event)
        guard !keyCombination.modifiers.isEmpty else {
            if keyCombination.key == .escape {
                stopRecording()
            } else {
                NSSound.beep()
                inlineHint = String(localized: "Include ⌘, ⌥, or ⌃")
            }
            return
        }
        guard keyCombination.modifiers != .shift else {
            NSSound.beep()
            inlineHint = String(localized: "Include ⌘, ⌥, or ⌃")
            return
        }
        guard !keyCombination.isSystemReserved else {
            isPresentingSystemReservedError = true
            return
        }

        // Stop monitoring before presenting alerts or registering.
        monitor.stop()
        inlineHint = nil
        isRecording = false

        // Re-recording the same combination for this action is not a conflict.
        if
            let settings,
            let conflicting = settings.hotkeys.first(where: { $0 !== hotkey && $0.keyCombination == keyCombination })
        {
            pendingConflict = Conflict(combination: keyCombination, conflictingHotkey: conflicting)
            return
        }

        assignAndVerify(keyCombination)
    }

    private func assignAndVerify(_ keyCombination: KeyCombination) {
        let oldCombination = previousCombination
        hotkey.keyCombination = keyCombination
        if case .failed(let reason) = hotkey.registrationState {
            // Restore the previous shortcut so the user doesn't lose a working binding.
            hotkey.keyCombination = oldCombination
            inlineError = reason
        } else {
            inlineError = nil
        }
    }
}

// MARK: - HotkeyRecorderButtonStyle

private struct HotkeyRecorderButtonStyle: ButtonStyle {
    enum Segment {
        case leading
        case trailing
    }

    var segment: Segment
    var isHighlighted: Bool

    private var radii: RectangleCornerRadii {
        let r: CGFloat = if #available(macOS 26.0, *) { 6 } else { 5 }
        return switch segment {
        case .leading: RectangleCornerRadii(topLeading: r, bottomLeading: r)
        case .trailing: RectangleCornerRadii(bottomTrailing: r, topTrailing: r)
        }
    }

    private var borderShape: some InsettableShape {
        if #available(macOS 26.0, *) {
            UnevenRoundedRectangle(cornerRadii: radii, style: .continuous)
        } else {
            UnevenRoundedRectangle(cornerRadii: radii, style: .circular)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let isProminent = configuration.isPressed != isHighlighted
        borderShape
            .fill(isProminent ? .tertiary : .quaternary)
            .opacity(isProminent ? 0.5 : 0.75)
            .overlay {
                configuration.label
                    .lineLimit(1)
                    .foregroundStyle(.primary)
            }
            .contentShape([.interaction, .focusEffect], borderShape)
    }
}
