import Foundation
import Testing
@testable import GuitarTutor

struct GuitarTutorTests {
    private let sampleRate: Float = 48_000
    private let sampleCount = 8_192

    @Test func guitarNoteConversionPreservesExistingMonophonicSupport() {
        #expect(GuitarNote.fromFrequency(111)?.name == "A2")
        #expect(GuitarNote.fromFrequency(82)?.name == "E2")
        #expect(GuitarNote.fromFrequency(195)?.name == "G3")
    }

    @Test func chordAnalyzerRejectsSilence() {
        let result = CMajorChordAnalyzer().analyze(
            samples: [Float](repeating: 0, count: sampleCount),
            sampleRate: sampleRate
        )

        #expect(result.decision == .silence)
    }

    @Test func chordAnalyzerDoesNotCallBackgroundNoiseCMajor() {
        let noise = signal(notes: [], noiseAmplitude: 0.05)
        let result = CMajorChordAnalyzer().analyze(samples: noise, sampleRate: sampleRate)

        #expect(result.decision != .cMajor)
    }

    @Test func chordAnalyzerDoesNotCallSingleC3AChord() {
        let result = analyze(notes: [(48, 0.2)], harmonics: false)

        #expect(result.decision != .cMajor)
        #expect(result.presentPitchClasses.contains("C"))
        #expect(!result.presentPitchClasses.contains("E"))
        #expect(!result.presentPitchClasses.contains("G"))
    }

    @Test func chordAnalyzerKeepsC3AndE3Uncertain() {
        let result = analyze(notes: [(48, 0.16), (52, 0.14)], harmonics: false)

        #expect(result.decision == .uncertain)
        #expect(!result.presentPitchClasses.contains("G"))
    }

    @Test func chordAnalyzerRecognizesC3E3G3Together() {
        let result = analyze(notes: [(48, 0.14), (52, 0.13), (55, 0.12)], harmonics: false)

        #expect(result.decision == .cMajor)
        #expect(result.confidence > 0)
    }

    @Test func chordAnalyzerRecognizesCmajorWithRealisticHarmonics() {
        let result = analyze(
            notes: [(48, 0.14), (52, 0.12), (55, 0.12), (60, 0.08), (64, 0.08)],
            harmonics: true
        )

        #expect(result.decision == .cMajor)
    }

    @Test func chordAnalyzerRejectsAnIncorrectChord() {
        // B diminished: B2, D3, and F3.
        let result = analyze(notes: [(47, 0.14), (50, 0.13), (53, 0.12)], harmonics: false)

        #expect(result.decision != .cMajor)
    }

    @Test func chordAnalyzerToleratesSlightlyDetunedNotes() {
        let result = analyze(
            notes: [(48, 0.14), (52, 0.13), (55, 0.12)],
            harmonics: true,
            detuneCents: 18
        )

        #expect(result.decision == .cMajor)
    }

    @Test func chordSmootherRequiresConsensusAndHoldsBriefSilence() {
        var smoother = CMajorChordSmoother()

        #expect(smoother.append(.cMajor) == .uncertain)
        #expect(smoother.append(.cMajor) == .uncertain)
        #expect(smoother.append(.cMajor) == .cMajor)
        #expect(smoother.append(.silence) == .cMajor)
        #expect(smoother.append(.silence) == .cMajor)
        #expect(smoother.append(.silence) == .silence)
    }

    private func analyze(
        notes: [(midi: Int, amplitude: Float)],
        harmonics: Bool,
        detuneCents: Float = 0
    ) -> CMajorChordAnalysis {
        CMajorChordAnalyzer().analyze(
            samples: signal(notes: notes, harmonics: harmonics, detuneCents: detuneCents),
            sampleRate: sampleRate
        )
    }

    private func signal(
        notes: [(midi: Int, amplitude: Float)],
        harmonics: Bool = false,
        detuneCents: Float = 0,
        noiseAmplitude: Float = 0
    ) -> [Float] {
        var randomState: UInt32 = 0x1234_5678
        return (0..<sampleCount).map { sampleIndex in
            let time = Float(sampleIndex) / sampleRate
            var value: Float = 0

            for note in notes {
                let baseFrequency = 440 * pow(2, Float(note.midi - 69) / 12)
                    * pow(2, detuneCents / 1200)
                let partials: [(multiple: Int, level: Float)] = harmonics
                    ? [(1, 1), (2, 0.50), (3, 0.28), (4, 0.16), (5, 0.10), (6, 0.06)]
                    : [(1, 1)]
                for partial in partials {
                    value += note.amplitude * partial.level
                        * sin(2 * .pi * baseFrequency * Float(partial.multiple) * time)
                }
            }

            randomState = 1_664_525 &* randomState &+ 1_013_904_223
            let unitNoise = Float(randomState) / Float(UInt32.max) * 2 - 1
            return value + unitNoise * noiseAmplitude
        }
    }
}
