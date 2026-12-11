// SPDX-License-Identifier: MIT

import XCTest
@testable import MicuCore

final class HotkeyStateMachineTests: XCTestCase {
    func testNormalPressAndReleaseFinishesRecording() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0)), .startRecording(mode: .normal))
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)

        // 重複 press は無視
        XCTAssertEqual(sm.handle(.triggerPressed(at: t0.addingTimeInterval(0.1))), .none)

        let t1 = t0.addingTimeInterval(0.5)
        XCTAssertEqual(sm.handle(.triggerReleased(at: t1)), .finishRecording(mode: .normal))
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)
    }

    func testEnglishModePressAndReleaseFinishesInEnglishMode() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0, mode: .english)), .startRecording(mode: .english))
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .english)

        // 英語モード中に Shift を押し直してもキャンセルされない
        XCTAssertEqual(sm.handle(.shiftPressedWhileRecording), .none)
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .english)

        XCTAssertEqual(sm.handle(.triggerReleased(at: t0.addingTimeInterval(0.6))), .finishRecording(mode: .english))
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)
    }

    func testShiftPressedShortlyOrLongAfterTriggerSwitchesToEnglishMode() {
        // 録音開始直後（0.08s後）に Shift を押しても英語モードへ切り替わる
        var smShort = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(smShort.handle(.triggerPressed(at: t0, mode: .normal)), .startRecording(mode: .normal))
        XCTAssertEqual(smShort.handle(.shiftPressedWhileRecording), .switchMode(.english))
        XCTAssertTrue(smShort.isRecording)
        XCTAssertEqual(smShort.currentMode, .english)
        XCTAssertEqual(smShort.handle(.triggerReleased(at: t0.addingTimeInterval(0.5))), .finishRecording(mode: .english))
        XCTAssertFalse(smShort.isRecording)
        XCTAssertEqual(smShort.currentMode, .normal)

        // 録音開始から時間が経ったあとに Shift を押しても停止せず英語モードへ切り替わる
        var smLater = HotkeyStateMachine(minRecordingSeconds: 0.35)
        XCTAssertEqual(smLater.handle(.triggerPressed(at: t0, mode: .normal)), .startRecording(mode: .normal))
        XCTAssertEqual(smLater.handle(.shiftPressedWhileRecording), .switchMode(.english))
        XCTAssertEqual(smLater.handle(.shiftPressedWhileRecording), .none)
        XCTAssertTrue(smLater.isRecording)
        XCTAssertEqual(smLater.currentMode, .english)
        XCTAssertEqual(smLater.handle(.triggerReleased(at: t0.addingTimeInterval(1.5))), .finishRecording(mode: .english))
        XCTAssertFalse(smLater.isRecording)
        XCTAssertEqual(smLater.currentMode, .normal)
    }

    func testRegularKeyAfterSwitchingToEnglishModeStillCancelsAsChordedShortcut() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0, mode: .normal)), .startRecording(mode: .normal))
        XCTAssertEqual(sm.handle(.shiftPressedWhileRecording), .switchMode(.english))
        XCTAssertEqual(sm.handle(.otherKeyPressed), .cancelRecording(reason: .chordedShortcut))
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)
    }

    func testTooShortReleaseCancelsRecordingAndResetsMode() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0, mode: .english)), .startRecording(mode: .english))
        XCTAssertEqual(
            sm.handle(.triggerReleased(at: t0.addingTimeInterval(0.2))),
            .cancelRecording(reason: .tooShort)
        )
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)
    }

    func testOtherKeyPressedCancelsAsChordedShortcut() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0)), .startRecording(mode: .normal))
        XCTAssertEqual(sm.handle(.otherKeyPressed), .cancelRecording(reason: .chordedShortcut))
        XCTAssertFalse(sm.isRecording)

        // 離してもすでにキャンセル済みなので none
        XCTAssertEqual(sm.handle(.triggerReleased(at: t0.addingTimeInterval(0.6))), .none)
    }

    func testEscapeCancelsRecording() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0)), .startRecording(mode: .normal))
        XCTAssertEqual(sm.handle(.escapePressed), .cancelRecording(reason: .userCancelled))
        XCTAssertFalse(sm.isRecording)
    }

    func testIdleEventsReturnNoneAndKeepIdleState() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerReleased(at: t0)), .none)
        XCTAssertEqual(sm.handle(.escapePressed), .none)
        XCTAssertEqual(sm.handle(.otherKeyPressed), .none)
        XCTAssertEqual(sm.handle(.shiftPressedWhileRecording), .none)
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)
    }

    func testResetClearsRecordingAndMode() {
        var sm = HotkeyStateMachine(minRecordingSeconds: 0.35)
        let t0 = Date(timeIntervalSince1970: 1000)

        XCTAssertEqual(sm.handle(.triggerPressed(at: t0, mode: .english)), .startRecording(mode: .english))
        XCTAssertTrue(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .english)

        sm.reset()
        XCTAssertFalse(sm.isRecording)
        XCTAssertEqual(sm.currentMode, .normal)
        XCTAssertEqual(sm.handle(.triggerReleased(at: t0.addingTimeInterval(1.0))), .none)
    }
}
