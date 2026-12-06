import AVFoundation
import Speech
import SwiftUI
import UIKit

@MainActor
final class VoiceCapture: ObservableObject {
    enum Phase: Equatable { case idle, requesting, listening, paused, finishing, review }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var level: CGFloat = 0
    @Published private(set) var issue: String?
    @Published private(set) var needsSettings = false
    @Published var transcript = ""

    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var writer: CaptureAudioWriter?
    private var limit: Task<Void, Never>?
    private var finalization: Task<Void, Never>?
    private var session = UUID()
    private var tapInstalled = false
    private var audioSessionActive = false
    private var temporaryAudio: URL?
    private var lastMeterUpdate = Date.distantPast
    private(set) var duration: TimeInterval = 0

    func start() async {
        guard phase == .idle else { return }
        phase = .requesting
        issue = nil
        needsSettings = false
        transcript = ""
        duration = 0
        let token = UUID()
        session = token
        let micAllowed = await AVAudioApplication.requestRecordPermission()
        guard session == token else { return }
        guard micAllowed else {
            fail("Enable Microphone in iOS Settings to record your voice.", settings: true)
            return
        }
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard session == token else { return }
        guard speechStatus == .authorized else {
            fail("Allow Speech Recognition in iOS Settings to turn your recording into text.", settings: speechStatus == .denied)
            return
        }
        guard UIApplication.shared.applicationState != .background else {
            fail("Return to Gettly to start voice capture.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            fail("Speech recognition is unavailable. Check your connection or try again later.")
            return
        }
        self.recognizer = recognizer
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.record, mode: .measurement)
            try audio.setActive(true)
            audioSessionActive = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                throw GettlyError.message("iOS could not open a microphone input.")
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(token.uuidString + ".caf")
            temporaryAudio = url
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            self.request = request
            let writer = try CaptureAudioWriter(url: url, format: format, request: request)
            self.writer = writer
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                let level = writer.append(buffer)
                Task { @MainActor [weak self] in self?.meter(level, session: token) }
            }
            tapInstalled = true
            engine.prepare()
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal == true
                let failure = error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self, self.session == token,
                          [.listening, .paused, .finishing].contains(self.phase) else { return }
                    if let text { self.transcript = text }
                    if isFinal || failure != nil {
                        if let failure, !isFinal { self.issue = "Speech recognition ended: " + failure }
                        self.finishReview()
                    }
                }
            }
            try engine.start()
            phase = .listening
            limit = Task { [weak self] in
                try? await Task.sleep(for: .seconds(55))
                guard !Task.isCancelled, self?.session == token else { return }
                self?.stop()
            }
        } catch {
            teardown()
            discardAudio()
            fail(error.localizedDescription)
        }
    }

    func pause() {
        guard phase == .listening else { return }
        engine.pause()
        level = 0
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        do {
            try engine.start()
            phase = .listening
        } catch {
            finishReview()
            issue = error.localizedDescription
        }
    }

    func stop() {
        guard phase == .listening || phase == .paused else { return }
        closeInput()
        phase = .finishing
        request?.endAudio()
        let token = session
        finalization = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, self?.session == token else { return }
            self?.finishReview()
        }
    }

    func wentToBackground() {
        if phase == .requesting { reset() }
        if phase == .listening || phase == .paused { stop() }
    }

    func reset() {
        session = UUID()
        teardown()
        discardAudio()
        phase = .idle
        issue = nil
        transcript = ""
        needsSettings = false
    }

    func makeRecording(in directory: URL) throws -> VoiceRecording {
        var recording = VoiceRecording(transcript: transcript, duration: duration)
        if let temporaryAudio, duration > 0 {
            let audioDirectory = directory.appendingPathComponent("Recordings", isDirectory: true)
            try FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
            let filename = recording.id.uuidString + ".caf"
            try FileManager.default.copyItem(at: temporaryAudio, to: audioDirectory.appendingPathComponent(filename))
            recording.audioFilename = filename
        }
        return recording
    }

    private func meter(_ value: Float, session: UUID) {
        guard self.session == session, phase == .listening, Date.now.timeIntervalSince(lastMeterUpdate) > 0.045 else { return }
        lastMeterUpdate = .now
        level = CGFloat(value)
    }

    private func closeInput() {
        engine.stop()
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if let writer {
            let result = writer.close()
            duration = result.duration
            if let failure = result.failure {
                issue = "Gettly could not keep recording audio: " + failure
            }
        }
        writer = nil
        if audioSessionActive {
            try? AVAudioSession.sharedInstance().setActive(false)
            audioSessionActive = false
        }
        level = 0
    }

    private func teardown() {
        closeInput()
        limit?.cancel()
        limit = nil
        finalization?.cancel()
        finalization = nil
        recognition?.cancel()
        recognition = nil
        request = nil
        recognizer = nil
    }

    private func finishReview() {
        phase = .review
        teardown()
    }

    private func discardAudio() {
        if let temporaryAudio { try? FileManager.default.removeItem(at: temporaryAudio) }
        temporaryAudio = nil
    }

    private func fail(_ message: String, settings: Bool = false) {
        issue = message
        needsSettings = settings
        phase = .idle
    }
}

private final class CaptureAudioWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let sampleRate: Double
    private let request: SFSpeechAudioBufferRecognitionRequest
    private var file: AVAudioFile?
    private var frames: Double = 0
    private var writeFailure: String?

    init(url: URL, format: AVAudioFormat, request: SFSpeechAudioBufferRecognitionRequest) throws {
        sampleRate = format.sampleRate
        self.request = request
        file = try AVAudioFile(forWriting: url, settings: format.settings,
                               commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }

    func append(_ buffer: AVAudioPCMBuffer) -> Float {
        lock.lock()
        defer { lock.unlock() }
        request.append(buffer)
        if let file {
            do {
                try file.write(from: buffer)
                frames += Double(buffer.frameLength)
            } catch {
                self.file = nil
                writeFailure = error.localizedDescription
            }
        }
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        let squared = (0..<count).reduce(Float(0)) { $0 + samples[$1] * samples[$1] }
        return min(1, sqrt(squared / Float(count)) * 6)
    }

    func close() -> (duration: TimeInterval, failure: String?) {
        lock.lock()
        defer { lock.unlock() }
        file = nil
        return (frames / sampleRate, writeFailure)
    }
}
