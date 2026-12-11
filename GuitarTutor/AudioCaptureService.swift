import AVFoundation
import Foundation

struct AudioCaptureFrame {
    let samples: [Float]
    let sampleRate: Float
}

/// Owns the app's single microphone engine and fans captured frames out to
/// independent practice consumers. Engine and audio-session changes are
/// serialized on `sessionQueue`.
final class AudioCaptureService {
    static let shared = AudioCaptureService()

    typealias FrameHandler = (AudioCaptureFrame) -> Void
    typealias StartCompletion = (Result<Void, AudioCaptureError>) -> Void

    private let audioEngine = AVAudioEngine()
    private let sessionQueue = DispatchQueue(label: "GuitarTutor.audio.session")
    private let consumerRegistry = AudioCaptureConsumerRegistry()

    // Accessed only on sessionQueue.
    private var pendingCompletions: [UUID: StartCompletion] = [:]
    private var isRequestingPermission = false
    private var isTapInstalled = false
    private var isSessionActive = false

    private init() {}

    @discardableResult
    func acquire(
        onFrame: @escaping FrameHandler,
        completion: @escaping StartCompletion
    ) -> UUID {
        let identifier = UUID()
        consumerRegistry.register(onFrame, id: identifier)

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.pendingCompletions[identifier] = completion
            self.startIfNeeded()
        }

        return identifier
    }

    func release(_ identifier: UUID) {
        consumerRegistry.remove(id: identifier)

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.pendingCompletions[identifier] = nil
            guard !self.hasConsumers else {
                self.startIfNeeded()
                return
            }
            self.stopCaptureIfNeeded()
        }
    }

    private var hasConsumers: Bool {
        !consumerRegistry.isEmpty
    }

    private func startIfNeeded() {
        guard hasConsumers else { return }

        if audioEngine.isRunning {
            completePendingStarts(with: .success(()))
            return
        }
        guard !isRequestingPermission else { return }

        isRequestingPermission = true
        requestRecordPermission { [weak self] granted in
            guard let self else { return }
            self.sessionQueue.async {
                self.isRequestingPermission = false
                guard self.hasConsumers else { return }
                guard granted else {
                    self.completePendingStarts(with: .failure(.permissionDenied))
                    return
                }

                do {
                    try self.startCapture()
                    self.completePendingStarts(with: .success(()))
                } catch {
                    self.stopCaptureIfNeeded()
                    self.completePendingStarts(
                        with: .failure(.setupFailed(error.localizedDescription))
                    )
                }
            }
        }
    }

    private func requestRecordPermission(completion: @escaping (Bool) -> Void) {
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: completion)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(completion)
        }
    }

    private func startCapture() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [.mixWithOthers])
        try session.setActive(true)
        isSessionActive = true

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0,
              format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32 else {
            throw AudioCaptureError.unsupportedInputFormat
        }

        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self,
                  let channel = buffer.floatChannelData?[0] else { return }

            let samples = Array(
                UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            )
            let frame = AudioCaptureFrame(
                samples: samples,
                sampleRate: Float(format.sampleRate)
            )
            self.deliver(frame)
        }
        isTapInstalled = true

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            isTapInstalled = false
            throw error
        }
    }

    /// The real-time callback only snapshots subscribers and hands off copied
    /// samples. Subscribers enqueue analysis on their own serial queues.
    private func deliver(_ frame: AudioCaptureFrame) {
        let handlers = consumerRegistry.handlers

        for handler in handlers {
            handler(frame)
        }
    }

    private func completePendingStarts(with result: Result<Void, AudioCaptureError>) {
        let completions = Array(pendingCompletions.values)
        pendingCompletions.removeAll()
        DispatchQueue.main.async {
            completions.forEach { $0(result) }
        }
    }

    private func stopCaptureIfNeeded() {
        guard audioEngine.isRunning || isTapInstalled || isSessionActive else { return }

        audioEngine.stop()
        if isTapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            isTapInstalled = false
        }
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: [.notifyOthersOnDeactivation]
        )
        isSessionActive = false
    }
}

/// Thread-safe subscriber bookkeeping, separated so shared audio lease behavior
/// can be regression-tested without starting a microphone in unit tests.
final class AudioCaptureConsumerRegistry {
    typealias FrameHandler = (AudioCaptureFrame) -> Void

    private let lock = NSLock()
    private var consumers: [UUID: FrameHandler] = [:]

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return consumers.isEmpty
    }

    var handlers: [FrameHandler] {
        lock.lock()
        defer { lock.unlock() }
        return Array(consumers.values)
    }

    func register(_ handler: @escaping FrameHandler, id: UUID) {
        lock.lock()
        consumers[id] = handler
        lock.unlock()
    }

    func remove(id: UUID) {
        lock.lock()
        consumers[id] = nil
        lock.unlock()
    }
}

enum AudioCaptureError: LocalizedError {
    case permissionDenied
    case unsupportedInputFormat
    case setupFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone permission is required. Enable it in Settings to analyze guitar audio."
        case .unsupportedInputFormat:
            return "The microphone input format is not supported on this device."
        case .setupFailed(let message):
            return "Microphone setup failed: \(message)"
        }
    }
}
