import Foundation

enum CMajorChordDecision {
    case silence
    case uncertain
    case cMajor
    case notCMajor
}

nonisolated extension CMajorChordDecision: Equatable {
    static func == (lhs: CMajorChordDecision, rhs: CMajorChordDecision) -> Bool {
        switch (lhs, rhs) {
        case (.silence, .silence),
             (.uncertain, .uncertain),
             (.cMajor, .cMajor),
             (.notCMajor, .notCMajor):
            return true
        default:
            return false
        }
    }
}

struct CMajorToneDiagnostic: Equatable {
    let note: String
    let expectedFrequency: Float
    let measuredFrequency: Float
    let amplitude: Float
    let isPresent: Bool
}

struct CMajorChordAnalysis: Equatable {
    let decision: CMajorChordDecision
    let confidence: Float
    let rms: Float
    let estimatedNoiseFloor: Float
    let activityThreshold: Float
    let activityGatePassed: Bool
    let rejectionReason: String?
    let presentPitchClasses: [String]
    let tones: [CMajorToneDiagnostic]

    var diagnosticSummary: String {
        let toneSummary = tones.map { tone in
            let marker = tone.isPresent ? "+" : "-"
            return String(
                format: "%@%@ %.1fHz %.4f",
                marker,
                tone.note,
                tone.measuredFrequency,
                tone.amplitude
            )
        }.joined(separator: " | ")
        let rejection = rejectionReason.map { " · rejected: \($0)" } ?? ""
        return String(
            format: "RMS %.4f · noise %.4f · gate %.4f (%@) · confidence %.2f · pitch classes [%@]\n%@%@",
            rms,
            estimatedNoiseFloor,
            activityThreshold,
            activityGatePassed ? "pass" : "blocked",
            confidence,
            presentPitchClasses.joined(separator: ","),
            toneSummary,
            rejection
        )
    }
}

/// A small Goertzel-based spectral analyzer for C-major pitch-class evidence.
/// It reports chord-class evidence only; it cannot identify strings or verify
/// the exact x32010 voicing.
struct CMajorChordAnalyzer {
    // The activity gate follows a bounded estimate of ambient RMS. The cap
    // prevents a strum during startup from making its own gate unreachable.
    private let minimumRMS: Float = 0.001
    private let maximumRMSGate: Float = 0.0018
    private let noiseFloorMultiplier: Float = 2.5
    private let minimumNoteAmplitude: Float = 0.0005
    private let relativeAmplitudeThreshold: Float = 0.20
    private let midiRange = 40...76 // E2 through E5: guitar fundamentals and useful partials.
    private let tuningOffsetsInCents: [Float] = [-24, -12, 0, 12, 24]
    private let chordPitchClasses: Set<Int> = [0, 4, 7]
    private let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private let harmonicWeights: [Int: Float] = [2: 0.65, 3: 0.45, 4: 0.30, 5: 0.25, 6: 0.20]

    func analyze(
        samples: [Float],
        sampleRate: Float,
        estimatedNoiseFloor: Float = 0.00035
    ) -> CMajorChordAnalysis {
        let rms = AudioAnalyzer.calculateRMS(samples: samples)
        let noiseFloor = estimatedNoiseFloor.isFinite
            ? max(0, estimatedNoiseFloor)
            : 0
        let activityThreshold = min(
            maximumRMSGate,
            max(minimumRMS, noiseFloor * noiseFloorMultiplier)
        )
        guard samples.count >= 4096, sampleRate > 0, sampleRate.isFinite else {
            return result(
                .uncertain,
                confidence: 0,
                rms: rms,
                noiseFloor: noiseFloor,
                activityThreshold: activityThreshold,
                rejectionReason: "insufficient samples or invalid sample rate",
                pitchClasses: [],
                tones: []
            )
        }
        guard AudioAnalyzer.hasMeaningfulAudio(rms: rms, threshold: activityThreshold) else {
            return result(
                .silence,
                confidence: 0,
                rms: rms,
                noiseFloor: noiseFloor,
                activityThreshold: activityThreshold,
                rejectionReason: "below audio activity gate",
                pitchClasses: [],
                tones: expectedToneDiagnostics(from: [:], threshold: .infinity)
            )
        }

        let windowed = applyHannWindow(samples)
        let windowSum = Float(samples.count - 1) / 2
        guard windowSum > 0 else {
            return result(.uncertain, confidence: 0, rms: rms, pitchClasses: [], tones: [])
        }

        var rawAmplitudes: [Int: (amplitude: Float, cents: Float)] = [:]
        for midiNote in midiRange {
            let nominalFrequency = frequency(forMIDINote: midiNote)
            var bestAmplitude: Float = 0
            var bestOffset: Float = 0
            for offset in tuningOffsetsInCents {
                let tunedFrequency = nominalFrequency * pow(2, offset / 1200)
                let amplitude = goertzelAmplitude(
                    samples: windowed,
                    frequency: tunedFrequency,
                    sampleRate: sampleRate,
                    windowSum: windowSum
                )
                if amplitude > bestAmplitude {
                    bestAmplitude = amplitude
                    bestOffset = offset
                }
            }
            rawAmplitudes[midiNote] = (bestAmplitude, bestOffset)
        }

        // Remove likely overtone energy before counting a pitch class. This
        // keeps a strong C3 harmonic at G4 or E5 from inventing extra chord tones.
        var correctedAmplitudes: [Int: (amplitude: Float, cents: Float)] = [:]
        for midiNote in midiRange {
            guard let raw = rawAmplitudes[midiNote] else { continue }
            var likelyHarmonicAmplitude: Float = 0
            for lowerNote in midiRange where lowerNote < midiNote {
                guard let source = rawAmplitudes[lowerNote] else { continue }
                let ratio = pow(2, Float(midiNote - lowerNote) / 12)
                let harmonicNumber = Int(ratio.rounded())
                guard let weight = harmonicWeights[harmonicNumber] else { continue }
                let harmonicCents = abs(1200 * log2(ratio / Float(harmonicNumber)))
                guard harmonicCents <= 20 else { continue }
                likelyHarmonicAmplitude = max(
                    likelyHarmonicAmplitude,
                    source.amplitude * weight
                )
            }
            correctedAmplitudes[midiNote] = (
                max(0, raw.amplitude - likelyHarmonicAmplitude),
                raw.cents
            )
        }

        let noteThreshold = max(minimumNoteAmplitude, rms * relativeAmplitudeThreshold)
        var pitchClassAmplitudes: [Int: (amplitude: Float, midiNote: Int, cents: Float)] = [:]
        for midiNote in midiRange {
            guard let evidence = correctedAmplitudes[midiNote] else { continue }
            let pitchClass = midiNote % 12
            if evidence.amplitude > (pitchClassAmplitudes[pitchClass]?.amplitude ?? 0) {
                pitchClassAmplitudes[pitchClass] = (evidence.amplitude, midiNote, evidence.cents)
            }
        }

        let presentClasses = pitchClassAmplitudes
            .filter { $0.value.amplitude >= noteThreshold }
            .map(\.key)
            .sorted()
        let presentChordClasses = chordPitchClasses.filter { presentClasses.contains($0) }
        let dissonantClasses = presentClasses.filter { !chordPitchClasses.contains($0) }
        let targetEnergy = chordPitchClasses.reduce(Float.zero) {
            $0 + (pitchClassAmplitudes[$1]?.amplitude ?? 0)
        }
        let dissonantEnergy = dissonantClasses.reduce(Float.zero) {
            $0 + (pitchClassAmplitudes[$1]?.amplitude ?? 0)
        }

        let decision: CMajorChordDecision
        let confidence: Float
        if presentChordClasses.count == chordPitchClasses.count {
            let weakestChordTone = chordPitchClasses
                .compactMap { pitchClassAmplitudes[$0]?.amplitude }
                .min() ?? 0
            decision = .cMajor
            confidence = min(1, weakestChordTone / max(noteThreshold * 2, 0.0001))
        } else if presentChordClasses.isEmpty, dissonantClasses.count >= 2,
                  dissonantEnergy > max(targetEnergy * 0.45, noteThreshold * 2) {
            decision = .notCMajor
            confidence = min(1, Float(dissonantClasses.count) / 3)
        } else {
            decision = .uncertain
            confidence = min(1, Float(presentChordClasses.count) / 3)
        }

        let tones = expectedToneDiagnostics(
            from: correctedAmplitudes,
            threshold: noteThreshold
        )
        let rejectionReason: String?
        switch decision {
        case .cMajor:
            rejectionReason = nil
        case .notCMajor:
            rejectionReason = "non-C-major pitch classes dominate"
        case .uncertain:
            rejectionReason = presentChordClasses.isEmpty
                ? "no C/E/G chord-tone evidence"
                : "incomplete C/E/G chord-tone evidence"
        case .silence:
            rejectionReason = "below audio activity gate"
        }

        return result(
            decision,
            confidence: confidence,
            rms: rms,
            noiseFloor: noiseFloor,
            activityThreshold: activityThreshold,
            rejectionReason: rejectionReason,
            pitchClasses: presentClasses.map { noteNames[$0] },
            tones: tones
        )
    }

    private func expectedToneDiagnostics(
        from amplitudes: [Int: (amplitude: Float, cents: Float)],
        threshold: Float
    ) -> [CMajorToneDiagnostic] {
        let targetNotes = [(48, "C3"), (52, "E3"), (55, "G3"), (60, "C4"), (64, "E4")]
        return targetNotes.map { target in
            let (midiNote, name) = target
            let evidence = amplitudes[midiNote]
            return CMajorToneDiagnostic(
                note: name,
                expectedFrequency: frequency(forMIDINote: midiNote),
                measuredFrequency: frequency(forMIDINote: midiNote) * pow(2, (evidence?.cents ?? 0) / 1200),
                amplitude: evidence?.amplitude ?? 0,
                isPresent: (evidence?.amplitude ?? 0) >= threshold
            )
        }
    }

    private func result(
        _ decision: CMajorChordDecision,
        confidence: Float,
        rms: Float,
        noiseFloor: Float = 0.00035,
        activityThreshold: Float = 0.001,
        rejectionReason: String? = nil,
        pitchClasses: [String],
        tones: [CMajorToneDiagnostic]
    ) -> CMajorChordAnalysis {
        CMajorChordAnalysis(
            decision: decision,
            confidence: confidence,
            rms: rms,
            estimatedNoiseFloor: noiseFloor,
            activityThreshold: activityThreshold,
            activityGatePassed: rms >= activityThreshold,
            rejectionReason: rejectionReason,
            presentPitchClasses: pitchClasses,
            tones: tones
        )
    }

    private func frequency(forMIDINote midiNote: Int) -> Float {
        440 * pow(2, Float(midiNote - 69) / 12)
    }

    private func applyHannWindow(_ samples: [Float]) -> [Float] {
        guard samples.count > 1 else { return samples }
        let denominator = Float(samples.count - 1)
        return samples.enumerated().map { index, sample in
            let window = 0.5 - 0.5 * cos(2 * .pi * Float(index) / denominator)
            return sample * window
        }
    }

    private func goertzelAmplitude(
        samples: [Float],
        frequency: Float,
        sampleRate: Float,
        windowSum: Float
    ) -> Float {
        guard frequency > 0, frequency < sampleRate / 2 else { return 0 }
        let coefficient = 2 * cos(2 * .pi * frequency / sampleRate)
        var previous: Float = 0
        var previousPrevious: Float = 0
        for sample in samples {
            let current = sample + coefficient * previous - previousPrevious
            previousPrevious = previous
            previous = current
        }
        let power = max(
            0,
            previous * previous + previousPrevious * previousPrevious
                - coefficient * previous * previousPrevious
        )
        return 2 * sqrt(power) / windowSum
    }
}

/// Tracks a low percentile of recent window levels as an ambient-noise estimate.
/// The analyzer bounds how much this estimate can raise its activity gate.
struct CMajorNoiseFloorEstimator {
    private let historyLimit = 32
    private let minimumEstimate: Float = 0.00035
    private var recentLevels: [Float] = []

    mutating func append(rms: Float) -> Float {
        guard rms.isFinite, rms >= 0 else { return estimatedNoiseFloor }
        recentLevels.append(rms)
        if recentLevels.count > historyLimit {
            recentLevels.removeFirst(recentLevels.count - historyLimit)
        }

        let sortedLevels = recentLevels.sorted()
        let percentileIndex = Int(Float(sortedLevels.count - 1) * 0.20)
        return max(minimumEstimate, sortedLevels[percentileIndex])
    }

    var estimatedNoiseFloor: Float {
        guard !recentLevels.isEmpty else { return minimumEstimate }
        let sortedLevels = recentLevels.sorted()
        let percentileIndex = Int(Float(sortedLevels.count - 1) * 0.20)
        return max(minimumEstimate, sortedLevels[percentileIndex])
    }

    mutating func reset() {
        recentLevels.removeAll()
    }
}

/// A five-window majority filter with short silence holdover. Heavy analysis
/// remains stateless; this small state machine is owned by the processing queue.
struct CMajorChordSmoother {
    private var history: [CMajorChordDecision] = []
    private var stableDecision: CMajorChordDecision?
    private var consecutiveSilence = 0

    mutating func append(_ decision: CMajorChordDecision) -> CMajorChordDecision {
        history.append(decision)
        if history.count > 5 { history.removeFirst() }

        if decision == .silence {
            consecutiveSilence += 1
        } else {
            consecutiveSilence = 0
        }

        if consecutiveSilence >= 3 {
            stableDecision = nil
            return .silence
        }

        let cMajorCount = history.filter { $0 == .cMajor }.count
        if cMajorCount >= 3 {
            stableDecision = .cMajor
            return .cMajor
        }

        let incorrectCount = history.filter { $0 == .notCMajor }.count
        if incorrectCount >= 3 {
            stableDecision = .notCMajor
            return .notCMajor
        }

        if let stableDecision,
           decision == .silence || decision == .uncertain {
            return stableDecision
        }
        return decision == .silence ? .silence : .uncertain
    }

    mutating func reset() {
        history.removeAll()
        stableDecision = nil
        consecutiveSilence = 0
    }
}
