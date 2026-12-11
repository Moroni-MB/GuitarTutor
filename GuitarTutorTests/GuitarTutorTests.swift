import CoreGraphics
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

    @Test func chordAnalyzerRejectsSilenceAndReportsActivityGate() {
        let result = CMajorChordAnalyzer().analyze(
            samples: [Float](repeating: 0, count: sampleCount),
            sampleRate: sampleRate
        )

        #expect(result.decision == .silence)
        #expect(!result.activityGatePassed)
        #expect(result.rejectionReason == "below audio activity gate")
    }

    @Test func chordAnalyzerRecognizesNormalVolumeCMajor() {
        let result = analyze(
            notes: [(48, 0.14), (52, 0.13), (55, 0.12)],
            harmonics: true,
            signalScale: 0.03,
            estimatedNoiseFloor: 0.0005
        )

        #expect(result.rms > 0.003 && result.rms < 0.008)
        #expect(result.activityGatePassed)
        #expect(result.decision == .cMajor)
    }

    @Test func chordAnalyzerPreservesLoudCMajorRecognition() {
        let result = analyze(
            notes: [(48, 0.14), (52, 0.13), (55, 0.12)],
            harmonics: true
        )

        #expect(result.decision == .cMajor)
        #expect(result.activityGatePassed)
    }

    @Test func chordAnalyzerRejectsQuietBackgroundAtAdaptiveGate() {
        let quietNoise = signal(notes: [], noiseAmplitude: 0.0005)
        let result = CMajorChordAnalyzer().analyze(
            samples: quietNoise,
            sampleRate: sampleRate,
            estimatedNoiseFloor: 0.0005
        )

        #expect(result.decision == .silence)
        #expect(!result.activityGatePassed)
        #expect(abs(result.activityThreshold - 0.00125) < 0.000001)
    }

    @Test func noiseFloorEstimatorUsesLowRecentPercentileAndResets() {
        var estimator = CMajorNoiseFloorEstimator()
        _ = estimator.append(rms: 0.0005)
        _ = estimator.append(rms: 0.005)
        let floor = estimator.append(rms: 0.006)

        #expect(floor == 0.0005)
        estimator.reset()
        #expect(estimator.estimatedNoiseFloor == 0.00035)
    }

    @Test func chordAnalyzerEvaluatesBriefStrumTransientWindow() {
        let fullChord = signal(
            notes: [(48, 0.14), (52, 0.13), (55, 0.12)],
            harmonics: true
        )
        let transientLength = 4_800 // 100 ms at 48 kHz, shorter than one analysis window.
        let transient = fullChord.enumerated().map { index, sample in
            index < transientLength ? sample : 0
        }
        let result = CMajorChordAnalyzer().analyze(
            samples: transient,
            sampleRate: sampleRate,
            estimatedNoiseFloor: 0.0005
        )

        #expect(result.rms > result.activityThreshold)
        #expect(result.activityGatePassed)
        #expect(result.decision == .cMajor)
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

    @Test func audioCaptureRegistryKeepsOtherConsumersAfterOneLeaseIsReleased() {
        let registry = AudioCaptureConsumerRegistry()
        let firstID = UUID()
        let secondID = UUID()
        registry.register({ _ in }, id: firstID)
        registry.register({ _ in }, id: secondID)

        #expect(!registry.isEmpty)
        #expect(registry.handlers.count == 2)

        registry.remove(id: firstID)
        #expect(!registry.isEmpty)
        #expect(registry.handlers.count == 1)

        registry.remove(id: secondID)
        #expect(registry.isEmpty)
        #expect(registry.handlers.isEmpty)
    }

    @Test func selectorChoosesTheOnlyHandNearFirstThreeFrets() {
        var selector = FrettingHandSelector()
        let result = selector.select(
            candidates: [hand(id: 0, x: 0.22, y: 0.43)],
            fretboardMap: map(leftSide: true)
        )

        #expect(result.selectedCandidateID == 0)
        #expect(result.status == .selected)
        #expect(!result.landmarks.isEmpty)
    }

    @Test func selectorPrefersFrettingHandOverStrummingHand() {
        var selector = FrettingHandSelector()
        let result = selector.select(
            candidates: [
                hand(id: 0, x: 0.78, y: 0.78),
                hand(id: 1, x: 0.22, y: 0.43)
            ],
            fretboardMap: map(leftSide: true)
        )

        #expect(result.selectedCandidateID == 1)
    }

    @Test func higherConfidenceStrummingHandDoesNotReplaceFrettingHand() {
        var selector = FrettingHandSelector()
        let fretHand = hand(id: 0, x: 0.22, y: 0.43, confidence: 0.55)
        let strumHand = hand(id: 1, x: 0.78, y: 0.78, confidence: 0.99)
        let result = selector.select(
            candidates: [strumHand, fretHand],
            fretboardMap: map(leftSide: true)
        )

        #expect(result.selectedCandidateID == 0)
    }

    @Test func selectorKeepsPartiallyOccludedFrettingHand() {
        var selector = FrettingHandSelector()
        _ = selector.select(
            candidates: [hand(id: 0, x: 0.22, y: 0.43)],
            fretboardMap: map(leftSide: true)
        )
        let partiallyOccluded = hand(
            id: 0,
            x: 0.22,
            y: 0.43,
            fingertipCount: 2
        )
        let result = selector.select(
            candidates: [partiallyOccluded],
            fretboardMap: map(leftSide: true)
        )

        #expect(result.selectedCandidateID == 0)
        #expect(!result.landmarks.isEmpty)
    }

    @Test func selectorWithholdsLandmarksWhenOnlyStrummingHandRemains() {
        var selector = FrettingHandSelector()
        _ = selector.select(
            candidates: [hand(id: 0, x: 0.22, y: 0.43)],
            fretboardMap: map(leftSide: true)
        )

        var result = selector.select(
            candidates: [hand(id: 1, x: 0.78, y: 0.78)],
            fretboardMap: map(leftSide: true)
        )
        #expect(result.status == .temporarilyOccluded)
        #expect(result.landmarks.isEmpty)

        for _ in 0..<12 {
            result = selector.select(
                candidates: [hand(id: 1, x: 0.78, y: 0.78)],
                fretboardMap: map(leftSide: true)
            )
        }
        #expect(result.landmarks.isEmpty)
        #expect(result.selectedCandidateID == nil)
    }

    @Test func selectorReacquiresFrettingHandAfterTemporaryLoss() {
        var selector = FrettingHandSelector()
        _ = selector.select(
            candidates: [hand(id: 0, x: 0.22, y: 0.43)],
            fretboardMap: map(leftSide: true)
        )
        for _ in 0..<3 {
            _ = selector.select(candidates: [], fretboardMap: map(leftSide: true))
        }

        let result = selector.select(
            candidates: [hand(id: 0, x: 0.22, y: 0.43)],
            fretboardMap: map(leftSide: true)
        )
        #expect(result.selectedCandidateID == 0)
        #expect(!result.landmarks.isEmpty)
    }

    @Test func selectorReturnsUnavailableWhenBothHandsAreFarFromFretboard() {
        var selector = FrettingHandSelector()
        let result = selector.select(
            candidates: [
                hand(id: 0, x: 0.78, y: 0.78),
                hand(id: 1, x: 0.82, y: 0.70)
            ],
            fretboardMap: map(leftSide: true)
        )

        #expect(result.landmarks.isEmpty)
        #expect(result.selectedCandidateID == nil)
        #expect(result.status == .uncertain)
    }

    @Test func selectorUsesGeometryWhenFretboardIsOnReversedSide() {
        var selector = FrettingHandSelector()
        let result = selector.select(
            candidates: [
                hand(id: 0, x: 0.22, y: 0.43),
                hand(id: 1, x: 0.78, y: 0.43)
            ],
            fretboardMap: map(leftSide: false)
        )

        #expect(result.selectedCandidateID == 1)
    }

    @Test func selectorPreservesPreviewBeforeCalibration() {
        var selector = FrettingHandSelector()
        let result = selector.select(
            candidates: [hand(id: 0, x: 0.76, y: 0.76)],
            fretboardMap: nil
        )

        #expect(result.status == .unlocalized)
        #expect(result.selectedCandidateID == 0)
        #expect(!result.landmarks.isEmpty)
    }

    @Test func selectorMaintainsIdentityWhenVisionCandidateOrderChanges() {
        var selector = FrettingHandSelector()
        let first = selector.select(
            candidates: [
                hand(id: 0, x: 0.78, y: 0.78),
                hand(id: 1, x: 0.22, y: 0.43)
            ],
            fretboardMap: map(leftSide: true)
        )
        let next = selector.select(
            candidates: [
                hand(id: 0, x: 0.22, y: 0.43),
                hand(id: 1, x: 0.78, y: 0.78)
            ],
            fretboardMap: map(leftSide: true)
        )

        #expect(first.selectedCandidateID == 1)
        #expect(next.selectedCandidateID == 0)
        #expect(next.status == .stable)
    }

    private func hand(
        id: Int,
        x: CGFloat,
        y: CGFloat,
        confidence: Float = 0.9,
        fingertipCount: Int = 3
    ) -> HandPoseCandidate {
        let tipNames = ["indexTip", "middleTip", "ringTip"]
        var landmarks = tipNames.prefix(fingertipCount).map {
            HandLandmark(
                id: $0,
                x: x,
                y: 1 - y,
                confidence: confidence
            )
        }
        landmarks.append(
            HandLandmark(
                id: "wrist",
                x: x,
                y: 1 - y,
                confidence: confidence
            )
        )
        return HandPoseCandidate(id: id, landmarks: landmarks)
    }

    private func map(leftSide: Bool) -> CalibratedFretboardMap {
        let x: CGFloat = leftSide ? 0.20 : 0.72
        let frets = (0..<3).map { index in
            let y = CGFloat(0.40 + Double(index) * 0.08)
            let box = CGRect(x: x, y: y, width: 0.06, height: 0.06)
            return MappedFret(
                provisionalNumber: index + 1,
                center: CGPoint(x: box.midX, y: box.midY),
                boundingBox: box,
                observations: 5
            )
        }
        return CalibratedFretboardMap(
            frets: frets,
            neckRegion: CGRect(x: leftSide ? 0.16 : 0.68, y: 0.35, width: 0.20, height: 0.30),
            acceptedFrames: 5,
            createdAt: Date(timeIntervalSince1970: 1),
            physicalNumberingVerified: true
        )
    }

    private func analyze(
        notes: [(midi: Int, amplitude: Float)],
        harmonics: Bool,
        detuneCents: Float = 0,
        signalScale: Float = 1,
        estimatedNoiseFloor: Float = 0.00035
    ) -> CMajorChordAnalysis {
        CMajorChordAnalyzer().analyze(
            samples: signal(
                notes: notes,
                harmonics: harmonics,
                detuneCents: detuneCents,
                scale: signalScale
            ),
            sampleRate: sampleRate,
            estimatedNoiseFloor: estimatedNoiseFloor
        )
    }

    private func signal(
        notes: [(midi: Int, amplitude: Float)],
        harmonics: Bool = false,
        detuneCents: Float = 0,
        noiseAmplitude: Float = 0,
        scale: Float = 1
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
            return value * scale + unitNoise * noiseAmplitude
        }
    }
}
