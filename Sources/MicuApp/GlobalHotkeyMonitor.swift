// SPDX-License-Identifier: MIT

import AppKit
import Carbon.HIToolbox
import Foundation
import MicuCore

@MainActor
final class GlobalHotkeyMonitor {
    // IOKit / NSEvent device-dependent modifier masks (NX_DEVICELCMDKEYMASK 等)
    private static let leftCommandMask: UInt = 0x0000_0008
    private static let rightCommandMask: UInt = 0x0000_0010
    private static let leftOptionMask: UInt = 0x0000_0020
    private static let rightOptionMask: UInt = 0x0000_0040

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var stateMachine: HotkeyStateMachine
    private var triggerKey: TriggerKey
    private var isTriggerDown = false

    var onAction: ((HotkeyAction) -> Void)?

    init(triggerKey: TriggerKey, minRecordingSeconds: TimeInterval = 0.35) {
        self.triggerKey = triggerKey
        self.stateMachine = HotkeyStateMachine(minRecordingSeconds: minRecordingSeconds)
    }

    func update(triggerKey: TriggerKey, minRecordingSeconds: TimeInterval) {
        let changed = (self.triggerKey != triggerKey) || (self.stateMachine.minRecordingSeconds != minRecordingSeconds)
        guard changed else { return }

        self.triggerKey = triggerKey
        self.isTriggerDown = false
        self.stateMachine = HotkeyStateMachine(minRecordingSeconds: minRecordingSeconds)
    }

    func start() {
        stop()

        let mask: NSEvent.EventTypeMask = [
            .flagsChanged,
            .keyDown,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown
        ]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            let keyCode = Self.extractKeyCode(from: event)
            let flagsRaw = event.modifierFlags.rawValue
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.processEvent(type: type, keyCode: keyCode, flagsRaw: flagsRaw)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.processEvent(type: type, keyCode: keyCode, flagsRaw: flagsRaw)
                }
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            let keyCode = Self.extractKeyCode(from: event)
            let flagsRaw = event.modifierFlags.rawValue
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.processEvent(type: type, keyCode: keyCode, flagsRaw: flagsRaw)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.processEvent(type: type, keyCode: keyCode, flagsRaw: flagsRaw)
                }
            }
            return event
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        let notifications: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        workspaceObservers = notifications.map { name in
            wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleSystemSleepOrLock()
                }
            }
        }
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        isTriggerDown = false
        stateMachine.reset()
    }

    func forceReset() {
        isTriggerDown = false
        stateMachine.reset()
    }

    private func handleSystemSleepOrLock() {
        isTriggerDown = false
        if stateMachine.isRecording {
            emit(stateMachine.handle(.otherKeyPressed))
        } else {
            stateMachine.reset()
        }
    }

    private func processEvent(type: NSEvent.EventType, keyCode: UInt16, flagsRaw: UInt) {
        let flags = NSEvent.ModifierFlags(rawValue: flagsRaw)

        switch type {
        case .flagsChanged:
            let relevantFlagPressed = isRelevantModifierActive(flags: flags, rawValue: flagsRaw, for: triggerKey)
            let nonShiftUnexpected = hasNonShiftUnexpectedModifiers(flags: flags, rawValue: flagsRaw, for: triggerKey)
            let shiftPressed = flags.contains(.shift)

            if stateMachine.isRecording && nonShiftUnexpected {
                isTriggerDown = false
                emit(stateMachine.handle(.otherKeyPressed))
                return
            }

            if keyCode == triggerKey.keyCode {
                if relevantFlagPressed && !isTriggerDown {
                    guard !nonShiftUnexpected, !IsSecureEventInputEnabled() else { return }
                    isTriggerDown = true
                    let mode: DictationMode = shiftPressed ? .english : .normal
                    emit(stateMachine.handle(.triggerPressed(at: Date(), mode: mode)))
                } else if !relevantFlagPressed && isTriggerDown {
                    isTriggerDown = false
                    emit(stateMachine.handle(.triggerReleased(at: Date())))
                }
            } else if isTriggerDown && !relevantFlagPressed {
                // 別の修飾キー操作などで対象キーのフラグが消えた場合のスタック防止
                isTriggerDown = false
                emit(stateMachine.handle(.triggerReleased(at: Date())))
            } else if stateMachine.isRecording && shiftPressed {
                emit(stateMachine.handle(.shiftPressedWhileRecording))
            }

        case .keyDown:
            guard stateMachine.isRecording else { return }
            if keyCode == 53 { // Escape
                isTriggerDown = false
                emit(stateMachine.handle(.escapePressed))
            } else {
                isTriggerDown = false
                emit(stateMachine.handle(.otherKeyPressed))
            }

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard stateMachine.isRecording else { return }
            isTriggerDown = false
            emit(stateMachine.handle(.otherKeyPressed))

        default:
            break
        }
    }

    nonisolated private static func extractKeyCode(from event: NSEvent) -> UInt16 {
        switch event.type {
        case .flagsChanged, .keyDown, .keyUp:
            return event.keyCode
        default:
            return 0
        }
    }

    private func emit(_ action: HotkeyAction) {
        guard action != .none else { return }
        onAction?(action)
    }

    private func isRelevantModifierActive(flags: NSEvent.ModifierFlags, rawValue: UInt, for key: TriggerKey) -> Bool {
        switch key {
        case .rightCommand:
            let sideMask = Self.leftCommandMask | Self.rightCommandMask
            if (rawValue & sideMask) != 0 {
                return (rawValue & Self.rightCommandMask) != 0
            }
            return flags.contains(.command)
        case .rightOption:
            let sideMask = Self.leftOptionMask | Self.rightOptionMask
            if (rawValue & sideMask) != 0 {
                return (rawValue & Self.rightOptionMask) != 0
            }
            return flags.contains(.option)
        case .functionKey:
            return flags.contains(.function)
        }
    }

    private func hasNonShiftUnexpectedModifiers(flags: NSEvent.ModifierFlags, rawValue: UInt, for key: TriggerKey) -> Bool {
        switch key {
        case .rightCommand:
            return (rawValue & Self.leftCommandMask) != 0
                || flags.contains(.option)
                || flags.contains(.control)
        case .rightOption:
            return (rawValue & Self.leftOptionMask) != 0
                || flags.contains(.command)
                || flags.contains(.control)
        case .functionKey:
            return flags.contains(.command)
                || flags.contains(.option)
                || flags.contains(.control)
        }
    }
}
