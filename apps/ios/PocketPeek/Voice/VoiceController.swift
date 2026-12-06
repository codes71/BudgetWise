import AVFoundation
import Combine
import Darwin
import Foundation
import UIKit
import PocketPeekCore

enum VoiceState: Equatable {
    case idle, recording, transcribing, failed(String)
}

/// Audio remains in RAM on this device. Only returned text is eligible for the separate, consented parser call.
@MainActor
final class VoiceController: ObservableObject {
    @Published private(set) var state: VoiceState = .idle
    @Published private(set) var transfer: VoicePackTransferState
    @Published private(set) var elapsed = 0.0
    @Published private(set) var level: Float = 0
    let downloadSizeText = "1.1 GB"
    let maximumRecordingSeconds = 20
    var modelsReady: Bool {
        switch transfer {
        case .ready: return true
        case .failed: return models.isReady
        default: return false
        }
    }

    var verifyingModels: Bool {
        if case .verifying = transfer { return true }
        return false
    }

    var transferredBytes: Int64? {
        switch transfer {
        case .downloading(let bytes), .verifying(let bytes):
            return min(max(bytes, 0), VoiceModelStore.totalBytes)
        default: return nil
        }
    }

    private let models: VoiceModelStore
    private var recorder: NativeVoiceRecorder?
    private var ticker: Timer?
    private var generation = UUID()
    private var transferObserver: Task<Void, Never>?
    private var removingModels = false
    private var inferenceTask: Task<[String], Error>?
    private var inference: PPVoiceInference?
    private var observers: [NSObjectProtocol] = []

    init() {
        let models = VoiceModelStore.shared
        self.models = models
        transfer = models.isReady ? .ready : .idle
        let states = models.states()
        transferObserver = Task { [weak self] in
            for await state in states {
                guard !Task.isCancelled else { return }
                self?.transfer = state
            }
        }
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.didReceiveMemoryWarningNotification,
                     AVAudioSession.interruptionNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.cancel() }
            })
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        ticker?.invalidate()
        inference?.cancel()
        transferObserver?.cancel()
        inferenceTask?.cancel()
    }

    func downloadModels(allowCellular: Bool = false) {
        guard transferredBytes == nil, !models.isReady, !removingModels,
              recorder == nil, inferenceTask == nil else { return }
        models.startDownload(allowCellular: allowCellular)
    }

    func cancelDownload() {
        guard transferredBytes != nil else { return }
        models.cancelDownload()
    }

    func removeModels() async {
        guard !removingModels, transferredBytes == nil, recorder == nil, inferenceTask == nil else { return }
        // Invalidate any pending microphone permission request before removing the inference files.
        cancel()
        removingModels = true
        defer { removingModels = false }
        do { try await models.remove() }
        catch { transfer = .failed(error.localizedDescription) }
    }

    #if DEBUG
    func setDemoListening(_ listening: Bool) {
        guard ["-demo", "-voice-parity-fixture"].allSatisfy(ProcessInfo.processInfo.arguments.contains) else { return }
        state = listening ? .recording : .idle
    }
    #endif

    func startRecording() async throws {
        guard inferenceTask == nil, transferredBytes == nil, !removingModels, recorder == nil else { throw VoiceFailure.busy }
        guard models.isReady else { throw VoiceFailure.modelsMissing }
        generation = UUID()
        let operation = generation
        let allowed = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard generation == operation else { throw CancellationError() }
        guard allowed else { throw VoiceFailure.microphoneDenied }
        let recorder = NativeVoiceRecorder(maximumSeconds: maximumRecordingSeconds)
        try recorder.start()
        self.recorder = recorder
        state = .recording
        elapsed = 0
        level = 0
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let recorder = self.recorder, self.state == .recording else { return }
                self.elapsed = recorder.duration
                self.level = recorder.level
                // The callback stops collecting at 20 seconds. Keep the bounded clip for the review button.
                if self.elapsed >= Double(self.maximumRecordingSeconds) {
                    recorder.stop()
                    self.ticker?.invalidate()
                    self.ticker = nil
                }
            }
        }
    }

    func stopAndTranscribe() async throws -> [String] {
        guard let recorder, state == .recording else { throw VoiceFailure.microphoneUnavailable }
        recorder.stop()
        ticker?.invalidate()
        ticker = nil
        self.recorder = nil
        level = 0
        let pcm = recorder.samples
        guard pcm.count >= 8_000 else {
            state = .failed(VoiceFailure.tooShort.localizedDescription)
            throw VoiceFailure.tooShort
        }
        guard pcm.allSatisfy(\.isFinite), pcm.contains(where: { abs($0) > 0.001 }) else {
            state = .failed(VoiceFailure.noSpeech.localizedDescription)
            throw VoiceFailure.noSpeech
        }
        // Both Android models peak around 1.8 GB at 20 seconds. Check the process budget, not marketing RAM.
        guard ProcessInfo.processInfo.physicalMemory >= 3_300_000_000, os_proc_available_memory() >= 1_850_000_000 else {
            state = .failed(VoiceFailure.notEnoughMemory.localizedDescription)
            throw VoiceFailure.notEnoughMemory
        }
        state = .transcribing
        let operation = generation
        let runner = PPVoiceInference()
        inference = runner
        let directory = models.directory
        let task = Task.detached(priority: .userInitiated) { () throws -> [String] in
            try await withTaskCancellationHandler {
                var result: [String] = []
                // Large model first, then free its session before loading the smaller model.
                let omni: String = try autoreleasepool {
                    try Task.checkCancellation()
                    let tokens = try VoiceDecoding.parseTokens(String(contentsOf: directory.appendingPathComponent("tokens.txt"), encoding: .utf8))
                    let audio = VoiceDecoding.normalized(pcm).withUnsafeBytes { Data($0) }
                    let idsData = try runner.frameIDs(audio: audio, modelPath: directory.appendingPathComponent("model.int8.onnx").path,
                                                     omnilingual: true, vocabularySize: tokens.count)
                    let ids = idsData.withUnsafeBytes { Array($0.bindMemory(to: Int64.self)) }
                    return VoiceDecoding.omnilingual(ids, tokens: tokens)
                }
                if !omni.isEmpty { result.append(omni) }
                let freococo: String = try autoreleasepool {
                    try Task.checkCancellation()
                    let vocabulary = try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: directory.appendingPathComponent("vocab.json")))
                    let audio = pcm.withUnsafeBytes { Data($0) }
                    let idsData = try runner.frameIDs(audio: audio, modelPath: directory.appendingPathComponent("freococo.onnx").path,
                                                     omnilingual: false, vocabularySize: vocabulary.count)
                    let ids = idsData.withUnsafeBytes { Array($0.bindMemory(to: Int64.self)) }
                    return VoiceDecoding.freococo(ids, vocabulary: vocabulary)
                }
                if !freococo.isEmpty { result.append(freococo) }
                try Task.checkCancellation()
                guard !result.isEmpty else { throw VoiceFailure.noSpeech }
                // API limits each transcript to 500 characters.
                return result.map { Finance.apiPrefix($0, maxUTF16: 500) }
            } onCancel: { runner.cancel() }
        }
        inferenceTask = task
        defer { inferenceTask = nil; inference = nil }
        do {
            let result = try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
            guard generation == operation else { throw CancellationError() }
            state = .idle
            return result
        } catch {
            if generation == operation { state = error is CancellationError ? .idle : .failed(error.localizedDescription) }
            throw error
        }
    }

    /// Scene and account transitions stop private audio work. The device-wide model transfer has its own Cancel action.
    func cancel() {
        generation = UUID()
        recorder?.stop()
        recorder = nil
        ticker?.invalidate()
        ticker = nil
        inferenceTask?.cancel()
        inference?.cancel()
        elapsed = 0
        level = 0
        state = .idle
    }
}

/// The audio tap writes to a locked buffer. SwiftUI never reads mutable realtime audio state directly.
private final class NativeVoiceRecorder {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private let maximumSamples: Int
    private var pcm: [Float] = []
    private var amplitude: Float = 0
    private var tapInstalled = false
    private var running = false
    var samples: [Float] { lock.lock(); defer { lock.unlock() }; return pcm }
    var duration: Double { lock.lock(); defer { lock.unlock() }; return Double(pcm.count) / 16_000 }
    var level: Float { lock.lock(); defer { lock.unlock() }; return amplitude }

    init(maximumSeconds: Int) { maximumSamples = maximumSeconds * 16_000 }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: output) else {
            try? session.setActive(false)
            throw VoiceFailure.microphoneUnavailable
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16_000 / format.sampleRate) + 32)
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if supplied { status.pointee = .noDataNow; return nil }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, let data = converted.floatChannelData?[0] else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            let count = min(Int(converted.frameLength), self.maximumSamples - self.pcm.count)
            guard count > 0 else { return }
            self.pcm.append(contentsOf: UnsafeBufferPointer(start: data, count: count))
            let energy = UnsafeBufferPointer(start: data, count: count).reduce(Float(0)) { $0 + $1 * $1 }
            self.amplitude = min(1, sqrt(energy / Float(count)) * 8)
        }
        tapInstalled = true
        do { try engine.start(); running = true }
        catch { stop(); throw error }
    }

    func stop() {
        if running { engine.stop(); running = false }
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    deinit { stop() }
}
