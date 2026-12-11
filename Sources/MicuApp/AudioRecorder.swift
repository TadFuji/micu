// SPDX-License-Identifier: MIT

import AVFoundation
import Foundation

enum AudioRecorderError: LocalizedError {
    case permissionDenied
    case failedToStart(String)
    case noActiveRecording
    case emptyAudio
    case silentAudio

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "マイクの使用が許可されていません。設定画面の「権限チェック」から許可してください。"
        case .failedToStart(let reason):
            return "録音を開始できませんでした（\(reason)）。"
        case .noActiveRecording:
            return "録音データが見つかりませんでした。"
        case .emptyAudio:
            return "音声が記録されませんでした。"
        case .silentAudio:
            return "音声が検出されませんでした。"
        }
    }
}

@MainActor
final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    static let maxRecordingSeconds: TimeInterval = 180
    private static let silenceThresholdDb: Float = -50.0
    private static let audioDirectoryName = "micu-audio"

    private static var audioDirectoryURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(audioDirectoryName, isDirectory: true)
    }

    private var recorder: AVAudioRecorder?
    private var currentFileURL: URL?
    private var pendingFileURL: URL?
    private var meterTimer: Timer?
    private var startedAt: Date?
    private var peakDecibels: Float = -160.0

    var onMeterUpdate: ((TimeInterval, Float) -> Void)?
    var onUnexpectedStop: ((String) -> Void)?
    var onMaxDurationReached: (() -> Void)?

    static func cleanupOrphanedFiles() {
        let fm = FileManager.default
        let directories = [audioDirectoryURL, fm.temporaryDirectory]
        for dir in directories {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for item in items where item.lastPathComponent.hasPrefix("micu-") && item.pathExtension == "m4a" {
                try? fm.removeItem(at: item)
            }
        }
    }

    static func authorizationStatus() -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestPermission() async -> Bool {
        let status = authorizationStatus()
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }

    func startRecording() throws {
        cancel()

        let fm = FileManager.default
        let dirURL = Self.audioDirectoryURL
        if !fm.fileExists(atPath: dirURL.path) {
            try fm.createDirectory(
                at: dirURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } else {
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dirURL.path)
        }

        let fileURL = dirURL.appendingPathComponent("micu-\(UUID().uuidString).m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]

        let newRecorder: AVAudioRecorder
        do {
            newRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
        } catch {
            throw AudioRecorderError.failedToStart(error.localizedDescription)
        }

        newRecorder.delegate = self
        newRecorder.isMeteringEnabled = true
        guard newRecorder.prepareToRecord(), newRecorder.record() else {
            try? fm.removeItem(at: fileURL)
            throw AudioRecorderError.failedToStart("マイク入力を初期化できませんでした。")
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)

        self.recorder = newRecorder
        self.currentFileURL = fileURL
        self.startedAt = Date()
        self.peakDecibels = -160.0

        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollMeters()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.meterTimer = timer
    }

    func stopAndReadData() throws -> Data {
        meterTimer?.invalidate()
        meterTimer = nil

        guard let activeRecorder = recorder, let fileURL = currentFileURL else {
            throw AudioRecorderError.noActiveRecording
        }

        activeRecorder.updateMeters()
        let finalPeak = max(peakDecibels, activeRecorder.peakPower(forChannel: 0))

        self.recorder = nil
        self.currentFileURL = nil
        self.startedAt = nil
        self.peakDecibels = -160.0
        activeRecorder.stop()

        guard finalPeak >= Self.silenceThresholdDb else {
            try? FileManager.default.removeItem(at: fileURL)
            throw AudioRecorderError.silentAudio
        }

        do {
            let data = try Data(contentsOf: fileURL)
            guard data.count > 128 else {
                try? FileManager.default.removeItem(at: fileURL)
                throw AudioRecorderError.emptyAudio
            }
            discardPendingFile()
            self.pendingFileURL = fileURL
            return data
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    func discardPendingFile() {
        if let pendingFileURL {
            try? FileManager.default.removeItem(at: pendingFileURL)
            self.pendingFileURL = nil
        }
    }

    func cancel() {
        meterTimer?.invalidate()
        meterTimer = nil

        let activeRecorder = recorder
        recorder = nil
        startedAt = nil
        peakDecibels = -160.0
        activeRecorder?.stop()

        if let fileURL = currentFileURL {
            try? FileManager.default.removeItem(at: fileURL)
            currentFileURL = nil
        }
        discardPendingFile()
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        guard !flag else { return }
        Task { @MainActor [weak self] in
            self?.handleUnexpectedStop(for: recorder, reason: "録音が途中で中断されました。")
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor [weak self] in
            self?.handleUnexpectedStop(for: recorder, reason: "音声の録音エラーが発生しました。")
        }
    }

    private func handleUnexpectedStop(for target: AVAudioRecorder, reason: String) {
        guard recorder === target else { return }
        cancel()
        onUnexpectedStop?(reason)
    }

    private func pollMeters() {
        guard let recorder else { return }
        if !recorder.isRecording {
            handleUnexpectedStop(for: recorder, reason: "マイク入力が途中で停止しました。")
            return
        }

        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0) // dB (-160 .. 0)
        let peak = recorder.peakPower(forChannel: 0)
        if peak > peakDecibels {
            peakDecibels = peak
        }
        let normalized = Self.normalizePower(power)
        let elapsed = Date().timeIntervalSince(startedAt ?? Date())
        if elapsed >= Self.maxRecordingSeconds {
            onMaxDurationReached?()
            return
        }
        onMeterUpdate?(elapsed, normalized)
    }

    private static func normalizePower(_ decibels: Float) -> Float {
        let minDb: Float = -55.0
        if decibels <= minDb {
            return 0.0
        }
        if decibels >= 0.0 {
            return 1.0
        }
        return (decibels - minDb) / abs(minDb)
    }
}
