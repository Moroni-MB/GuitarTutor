import Combine
import Foundation

final class AudioManager: ObservableObject {
    @Published var errorMessage: String?
    @Published var isListening = false
    @Published var audioLevel: Float = 0
    @Published var detectedFrequency: Float = 0
    @Published var detectedNote: String = "--"
    @Published var centsOff: Float = 0
    @Published var feedback = "Play one open string"
    @Published var selectedString = 0

    private let processingQueue = DispatchQueue(label: "GuitarTutor.audio.processing")
    private var pendingSamples: [Float] = [] // Access only on processingQueue
    private var recentNotes: [String] = []   // Access only on processingQueue
    private var generation = 0               // Access only on main thread
    private var captureIdentifier: UUID?
    private var isStarting = false
    private let windowSize = 4096
    private let hopSize = 2048

    func startListening() {
        guard captureIdentifier == nil, !isStarting else { return }
        isStarting = true
        errorMessage = nil
        generation += 1
        let currentGeneration = generation

        processingQueue.async { [weak self] in
            self?.pendingSamples.removeAll()
            self?.recentNotes.removeAll()
        }

        captureIdentifier = AudioCaptureService.shared.acquire(
            onFrame: { [weak self] frame in
                guard let self else { return }
                self.processingQueue.async { [weak self] in
                    self?.consume(
                        samples: frame.samples,
                        sampleRate: frame.sampleRate,
                        generation: currentGeneration
                    )
                }
            },
            completion: { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.generation == currentGeneration else { return }
                self.isStarting = false

                switch result {
                case .success:
                    self.isListening = true
                    self.errorMessage = nil
                case .failure(let error):
                    if let identifier = self.captureIdentifier {
                        AudioCaptureService.shared.release(identifier)
                    }
                    self.captureIdentifier = nil
                    self.isListening = false
                    self.errorMessage = error.localizedDescription
                }
            }
        })
    }

    private func consume(samples: [Float], sampleRate: Float, generation: Int) {
        pendingSamples.append(contentsOf: samples)
        while pendingSamples.count >= windowSize {
            let window = Array(pendingSamples.prefix(windowSize))
            pendingSamples.removeFirst(hopSize)
            let rms = AudioAnalyzer.calculateRMS(samples: window)
            let db = 20 * log10(max(rms, 0.00001))
            let level = max(0, min(1, (db + 60) / 60))
            let frequency = AudioAnalyzer.hasMeaningfulAudio(rms: rms)
                ? PitchDetector.detectPitch(samples: window, sampleRate: sampleRate) : nil
            let note = frequency.flatMap { GuitarNote.fromFrequency($0) }
            if let note {
                recentNotes.append(note.name)
                if recentNotes.count > 3 { recentNotes.removeFirst() }
            } else {
                recentNotes.removeAll()
            }
            let stable = note != nil && recentNotes.count == 3 && recentNotes.allSatisfy { $0 == note!.name }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isListening, self.generation == generation else { return }
                self.audioLevel = level
                guard stable, let note else {
                    self.detectedNote = "--"
                    self.detectedFrequency = 0
                    self.centsOff = 0
                    self.feedback = rms < 0.01 ? "Waiting for a guitar note" : "Listening for a stable note..."
                    return
                }
                self.detectedNote = note.name
                self.detectedFrequency = note.frequency
                self.centsOff = note.centsOff
                let expected = GuitarNote.openStrings[self.selectedString].name
                self.feedback = note.name == expected
                    ? (abs(note.centsOff) <= 15 ? "Correct note!" : "Correct note, but check your tuning")
                    : "Detected \(note.name). Try the \(expected) string."
            }
        }
    }

    func stopListening() {
        generation += 1
        isStarting = false
        if let captureIdentifier {
            AudioCaptureService.shared.release(captureIdentifier)
            self.captureIdentifier = nil
        }
        isListening = false
        audioLevel = 0
        detectedFrequency = 0
        detectedNote = "--"
        centsOff = 0
        feedback = "Play one open string"
        processingQueue.async { [weak self] in
            self?.pendingSamples.removeAll()
            self?.recentNotes.removeAll()
        }
    }
}
