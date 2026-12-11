// SPDX-License-Identifier: MIT

import Foundation

/// Input events fed into ``HotkeyStateMachine`` from global keyboard monitoring.
///
/// Conforms to `Sendable` as an immutable value type.
public enum HotkeyEvent: Sendable, Equatable {
    /// Configured push-to-talk trigger key was pressed down.
    case triggerPressed(at: Date, mode: DictationMode = .normal)
    /// Shift key was pressed while recording in normal mode to upgrade to English mode.
    case shiftPressedWhileRecording
    /// Configured push-to-talk trigger key was released.
    case triggerReleased(at: Date)
    /// Another non-modifier key was pressed, indicating a chorded system/app shortcut.
    case otherKeyPressed
    /// Escape key was pressed to abort an active recording.
    case escapePressed
}

/// Reason a recording session was cancelled instead of transcribed.
///
/// Conforms to `Sendable` as an immutable value type.
public enum CancelReason: Sendable, Equatable {
    /// User pressed another key while holding the trigger key (e.g., `⌘+C`).
    case chordedShortcut
    /// User explicitly pressed Escape while recording.
    case userCancelled
    /// Trigger key was held for less than `minRecordingSeconds`.
    case tooShort
}

/// State transition output produced by ``HotkeyStateMachine/handle(_:)``.
///
/// Conforms to `Sendable` as an immutable value type.
public enum HotkeyAction: Sendable, Equatable {
    /// No transition occurred; ignore the event.
    case none
    /// Begin recording audio in the specified dictation mode.
    case startRecording(mode: DictationMode)
    /// Switch an active recording session to the specified dictation mode.
    case switchMode(DictationMode)
    /// Stop recording and submit audio for transcription in the specified mode.
    case finishRecording(mode: DictationMode)
    /// Discard the active recording for the given reason.
    case cancelRecording(reason: CancelReason)
}

/// Pure, deterministic state machine governing push-to-talk hotkey transitions.
///
/// Conforms to `Sendable` as a value type (`struct`); callers are responsible for synchronizing
/// shared mutable instances across isolation boundaries.
public struct HotkeyStateMachine: Sendable {
    /// Whether a recording session is currently active.
    public private(set) var isRecording: Bool = false
    /// Active dictation mode for the current session (`.normal` when idle).
    public private(set) var currentMode: DictationMode = .normal
    private var startedAt: Date?
    /// Minimum hold duration, in seconds, required to finish rather than cancel as `.tooShort`.
    public let minRecordingSeconds: TimeInterval

    /// Creates a hotkey state machine.
    ///
    /// - Parameter minRecordingSeconds: Minimum recording duration in seconds. Defaults to `0.35`.
    public init(minRecordingSeconds: TimeInterval = 0.35) {
        self.minRecordingSeconds = minRecordingSeconds
    }

    /// Processes a hotkey event and returns the resulting action.
    ///
    /// - Parameter event: Keyboard event observed by the caller.
    /// - Returns: The ``HotkeyAction`` to execute in response to `event`.
    public mutating func handle(_ event: HotkeyEvent) -> HotkeyAction {
        switch event {
        case .triggerPressed(let date, let mode):
            guard !isRecording else {
                return .none
            }
            isRecording = true
            currentMode = mode
            startedAt = date
            return .startRecording(mode: mode)

        case .shiftPressedWhileRecording:
            guard isRecording, currentMode != .english else {
                return .none
            }
            currentMode = .english
            return .switchMode(.english)

        case .triggerReleased(let date):
            guard isRecording else {
                return .none
            }
            let elapsed = date.timeIntervalSince(startedAt ?? date)
            let mode = currentMode
            reset()
            if elapsed < minRecordingSeconds {
                return .cancelRecording(reason: .tooShort)
            }
            return .finishRecording(mode: mode)

        case .otherKeyPressed:
            guard isRecording else {
                return .none
            }
            reset()
            return .cancelRecording(reason: .chordedShortcut)

        case .escapePressed:
            guard isRecording else {
                return .none
            }
            reset()
            return .cancelRecording(reason: .userCancelled)
        }
    }

    /// Resets the state machine to idle, clearing recording state, mode, and start timestamp.
    public mutating func reset() {
        isRecording = false
        currentMode = .normal
        startedAt = nil
    }
}
