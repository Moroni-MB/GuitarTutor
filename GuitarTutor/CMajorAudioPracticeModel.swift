import Combine
import Foundation

enum CMajorAudioDisplayState: Equatable {
    case starting
    case listening
    case soundDetected
    case analyzing
    case cMajorDetected
    case notConfidentC
    case unclear
    case permissionRequired
    case setupError(String)

    var message: String {
        switch self {
        case .starting:
            return "Starting microphone..."
        case .listening:
            return "Listening for guitar..."
        case .soundDetected:
            return "Guitar sound detected."
        case .analyzing:
            return "Analyzing chord..."
        case .cMajorDetected:
            return "C major detected."
        case .notConfidentC:
            return "Chord does not confidently match C major."
        case .unclear:
            return "Audio unclear. Try strumming again."
        case .permissionRequired:
            return "Microphone permission required. Enable microphone access in Settings."
        case .setupError(let detail):
            return detail
        }
    }
}

final class CMajorAudioPracticeModel: ObservableObject {
    @Published private(set) var displayState: CMajorAudioDisplayState = .starting
    @Published private(set) var isListening = false
    @Published private(set) var latestAnalysis: CMajorChordAnalysis?
    @Published private(set) var diagnosticSummary = "No audio analyzed yet."

    private let processingQueue = DispatchQueue(label: "GuitarTutor.cmajor.audio.analysis")
    private let analyzer = CMajorChordAnalyzer()
    private let windowSize = 8192
    private let hopSize = 4096

    // Accessed on the main thread except for sample state, which is owned by
    // processingQueue.
    private var captureIdentifier: UUID?
    private var isStarting = false
    private var generation = 0
    private var pendingSamples: [Float] = []
    private var smoother = CMajorChordSmoother()
    private var noiseFloorEstimator = CMajorNoiseFloorEstimator()
    private var analyzedWindowCount = 0

    func startListening() {
        guard captureIdentifier == nil, !isStarting else { return }
        isStarting = true
        generation += 1
        let currentGeneration = generation
        displayState = .starting

        processingQueue.async { [weak self] in
            self?.pendingSamples.removeAll()
            self?.smoother.reset()
            self?.noiseFloorEstimator.reset()
            self?.analyzedWindowCount = 0
        }

        captureIdentifier = AudioCaptureService.shared.acquire(
            onFrame: { [weak self] frame in
                guard let self else { return }
                self.processingQueue.async { [weak self] in
                    self?.consume(frame, generation: currentGeneration)
                }
            },
            completion: { [weak self] result in
                guard let self, self.generation == currentGeneration else { return }
                self.isStarting = false

                switch result {
                case .success:
                    self.isListening = true
                    self.displayState = .listening
                    print("=== C MAJOR AUDIO === Microphone capture started.")
                case .failure(let error):
                    print("=== C MAJOR AUDIO === Microphone capture failed: \(error.localizedDescription)")
                    if let identifier = self.captureIdentifier {
                        AudioCaptureService.shared.release(identifier)
                    }
                    self.captureIdentifier = nil
                    self.isListening = false
                    if case .permissionDenied = error {
                        self.displayState = .permissionRequired
                    } else {
                        self.displayState = .setupError(error.localizedDescription)
                    }
                }
            }
        )
    }

    func stopListening() {
        generation += 1
        isStarting = false
        isListening = false
        if let captureIdentifier {
            AudioCaptureService.shared.release(captureIdentifier)
            self.captureIdentifier = nil
        }

        processingQueue.async { [weak self] in
            self?.pendingSamples.removeAll()
            self?.smoother.reset()
            self?.noiseFloorEstimator.reset()
            self?.analyzedWindowCount = 0
        }
        latestAnalysis = nil
        diagnosticSummary = "No audio analyzed yet."
        displayState = .starting
    }

    private func consume(_ frame: AudioCaptureFrame, generation: Int) {
        pendingSamples.append(contentsOf: frame.samples)
        while pendingSamples.count >= windowSize {
            let samples = Array(pendingSamples.prefix(windowSize))
            pendingSamples.removeFirst(hopSize)
            analyzedWindowCount += 1
            let currentWindowCount = analyzedWindowCount

            let rms = AudioAnalyzer.calculateRMS(samples: samples)
            let estimatedNoiseFloor = noiseFloorEstimator.append(rms: rms)
            let analysis = analyzer.analyze(
                samples: samples,
                sampleRate: frame.sampleRate,
                estimatedNoiseFloor: estimatedNoiseFloor
            )
            let smoothedDecision = smoother.append(analysis.decision)
            if currentWindowCount.isMultiple(of: 12) {
                print(
                    "=== C MAJOR AUDIO INPUT === " +
                    "RMS: \(String(format: "%.4f", analysis.rms)), " +
                    "noise: \(String(format: "%.4f", analysis.estimatedNoiseFloor)), " +
                    "gate: \(String(format: "%.4f", analysis.activityThreshold)) " +
                    "(\(analysis.activityGatePassed ? "pass" : "blocked")), " +
                    "sample rate: \(Int(frame.sampleRate)) Hz, " +
                    "raw: \(analysis.decision), smoothed: \(smoothedDecision)" +
                    (analysis.rejectionReason.map { ", reason: \($0)" } ?? "")
                )
            }
            let displayState = displayState(
                for: smoothedDecision,
                analysis: analysis,
                windowCount: currentWindowCount
            )

            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.generation == generation,
                      self.isListening else { return }
                self.latestAnalysis = analysis
                self.diagnosticSummary =
                    "Input \(Int(frame.sampleRate)) Hz · window \(currentWindowCount) · " +
                    "raw \(analysis.decision) · smoothed \(smoothedDecision)\n" +
                    analysis.diagnosticSummary
                self.displayState = displayState
            }
        }
    }

    private func displayState(
        for decision: CMajorChordDecision,
        analysis: CMajorChordAnalysis,
        windowCount: Int
    ) -> CMajorAudioDisplayState {
        switch decision {
        case .silence:
            return .listening
        case .cMajor:
            return .cMajorDetected
        case .notCMajor:
            return .notConfidentC
        case .uncertain:
            if analysis.activityGatePassed, windowCount == 1 {
                return .soundDetected
            }
            return windowCount < 5 ? .analyzing : .unclear
        }
    }
}
