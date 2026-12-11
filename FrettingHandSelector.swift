import CoreGraphics
import Foundation

struct HandPoseCandidate: Identifiable {
    /// Index in Vision's result array for the current frame.
    let id: Int
    let landmarks: [HandLandmark]
}

enum FrettingHandSelectionStatus: String {
    case unlocalized
    case selected
    case stable
    case uncertain
    case temporarilyOccluded
    case lost
}

struct FrettingHandSelection {
    let landmarks: [HandLandmark]
    let candidateCount: Int
    let selectedCandidateID: Int?
    let status: FrettingHandSelectionStatus
    let spatialScore: Float?
    let reason: String

    var diagnosticMessage: String {
        let selected = selectedCandidateID.map { "candidate \($0 + 1)" } ?? "none"
        let score = spatialScore.map { String(format: "%.2f", $0) } ?? "n/a"
        return "Vision hands: \(candidateCount) · selected: \(selected) · " +
            "state: \(status.rawValue) · score: \(score) · \(reason)"
    }
}

/// Selects the hand whose landmarks are near the calibrated first-position
/// fret geometry. Input landmark coordinates use Vision's normalized,
/// bottom-left-origin space; fret geometry uses normalized camera coordinates
/// with a top-left origin, matching FingerFretMapper and CameraPreview.
struct FrettingHandSelector {
    private struct CandidateScore {
        let candidate: HandPoseCandidate
        let anchor: CGPoint
        let score: Float
        let fingertipScore: Float
        let fingertipCount: Int
    }

    private var previousAnchor: CGPoint?
    private var previousSelectionWasLocalized = false
    private var missedFrames = 0
    private var stableFrameCount = 0
    private var pendingReplacementAnchor: CGPoint?
    private var pendingReplacementFrames = 0

    private let minimumSelectionScore: Float = 0.38
    private let continuityScore: Float = 0.20
    private let strongReplacementScore: Float = 0.72
    private let occlusionGraceFrames = 10
    private let maximumAnchorDistance: CGFloat = 0.24

    mutating func select(
        candidates: [HandPoseCandidate],
        fretboardMap: CalibratedFretboardMap?,
        confirmedFirstPosition: ConfirmedFirstPosition? = nil
    ) -> FrettingHandSelection {
        guard !candidates.isEmpty else {
            return missingSelection(candidateCount: 0)
        }

        guard let fretboardMap else {
            let candidate = unlocalizedCandidate(from: candidates)
            previousAnchor = candidate.anchor
            previousSelectionWasLocalized = false
            missedFrames = 0
            stableFrameCount = 0
            return FrettingHandSelection(
                landmarks: candidate.candidate.landmarks,
                candidateCount: candidates.count,
                selectedCandidateID: candidate.candidate.id,
                status: .unlocalized,
                spatialScore: nil,
                reason: "No fretboard map yet; preserving Vision's existing first-hand preview."
            )
        }

        let targets: [MappedFret]
        if let confirmedFirstPosition,
           let confirmed = confirmedFirstPosition.resolve(in: fretboardMap) {
            targets = confirmed
        } else {
            targets = fretboardMap.frets
                .sorted { $0.provisionalNumber < $1.provisionalNumber }
                .prefix(3)
                .map { $0 }
        }

        guard targets.count == 3 else {
            return missingSelection(
                candidateCount: candidates.count,
                reason: "First-position fret geometry is unavailable."
            )
        }

        let scoredCandidates = candidates.map {
            score($0, near: targets, in: fretboardMap.neckRegion)
        }
        let bestCandidate = scoredCandidates.max {
            $0.score < $1.score
        }

        if previousSelectionWasLocalized,
           let previousAnchor {
            let continuityCandidate = scoredCandidates
                .filter {
                    distance($0.anchor, previousAnchor) <= maximumAnchorDistance
                }
                .min {
                    distance($0.anchor, previousAnchor) <
                        distance($1.anchor, previousAnchor)
                }

            if let continuityCandidate,
               continuityCandidate.score >= continuityScore {
                guard continuityCandidate.fingertipCount >= 2,
                      continuityCandidate.score >= minimumSelectionScore else {
                    previousAnchor = continuityCandidate.anchor
                    missedFrames = 0
                    stableFrameCount += 1
                    return FrettingHandSelection(
                        landmarks: [],
                        candidateCount: candidates.count,
                        selectedCandidateID: continuityCandidate.candidate.id,
                        status: .uncertain,
                        spatialScore: continuityCandidate.score,
                        reason: "Previous hand is continuous, but too few fingertips are near the first three frets."
                    )
                }

                previousAnchor = continuityCandidate.anchor
                missedFrames = 0
                stableFrameCount += 1
                pendingReplacementAnchor = nil
                pendingReplacementFrames = 0
                return selected(
                    continuityCandidate,
                    candidateCount: candidates.count,
                    status: stableFrameCount >= 2 ? .stable : .selected,
                    reason: stableFrameCount >= 2
                        ? "Kept the same hand by position continuity and first-position proximity."
                        : "Selected by first-position proximity; confirming temporal continuity."
                )
            }

            missedFrames += 1

            if let bestCandidate,
               bestCandidate.score >= strongReplacementScore,
               bestCandidate.fingertipCount >= 2 {
                if let pendingReplacementAnchor,
                   distance(bestCandidate.anchor, pendingReplacementAnchor) <= 0.08 {
                    pendingReplacementFrames += 1
                } else {
                    self.pendingReplacementAnchor = bestCandidate.anchor
                    pendingReplacementFrames = 1
                }

                if pendingReplacementFrames >= 2 {
                    self.previousAnchor = bestCandidate.anchor
                    missedFrames = 0
                    stableFrameCount = 1
                    previousSelectionWasLocalized = true
                    self.pendingReplacementAnchor = nil
                    pendingReplacementFrames = 0
                    return selected(
                        bestCandidate,
                        candidateCount: candidates.count,
                        status: .selected,
                        reason: "Previous hand was lost; a new hand stayed strongly aligned with the first three frets."
                    )
                }
            } else {
                pendingReplacementAnchor = nil
                pendingReplacementFrames = 0
            }

            if missedFrames <= occlusionGraceFrames {
                return FrettingHandSelection(
                    landmarks: [],
                    candidateCount: candidates.count,
                    selectedCandidateID: nil,
                    status: .temporarilyOccluded,
                    spatialScore: bestCandidate?.score,
                    reason: "Withheld landmarks during a brief loss; retained only the identity anchor."
                )
            }

            previousAnchor = nil
            previousSelectionWasLocalized = false
            stableFrameCount = 0
            pendingReplacementAnchor = nil
            pendingReplacementFrames = 0
        }

        guard let bestCandidate,
              bestCandidate.score >= minimumSelectionScore,
              bestCandidate.fingertipCount >= 2 else {
            missedFrames = min(missedFrames + 1, occlusionGraceFrames + 1)
            return FrettingHandSelection(
                landmarks: [],
                candidateCount: candidates.count,
                selectedCandidateID: nil,
                status: missedFrames <= occlusionGraceFrames
                    ? .temporarilyOccluded
                    : .lost,
                spatialScore: bestCandidate?.score,
                reason: "No candidate has enough fingertip evidence near the first three frets."
            )
        }

        previousAnchor = bestCandidate.anchor
        previousSelectionWasLocalized = true
        missedFrames = 0
        stableFrameCount = 1
        return selected(
            bestCandidate,
            candidateCount: candidates.count,
            status: .selected,
            reason: "Selected by fingertip and hand-landmark proximity to the first three frets."
        )
    }

    mutating func reset() {
        previousAnchor = nil
        previousSelectionWasLocalized = false
        missedFrames = 0
        stableFrameCount = 0
        pendingReplacementAnchor = nil
        pendingReplacementFrames = 0
    }

    private func unlocalizedCandidate(
        from candidates: [HandPoseCandidate]
    ) -> CandidateScore {
        if let previousAnchor,
           let nearest = candidates
            .map({ candidate in
                CandidateScore(
                    candidate: candidate,
                    anchor: anchor(for: candidate.landmarks),
                    score: 0,
                    fingertipScore: 0,
                    fingertipCount: 0
                )
            })
            .filter({ distance($0.anchor, previousAnchor) <= maximumAnchorDistance })
            .min(by: {
                distance($0.anchor, previousAnchor) <
                    distance($1.anchor, previousAnchor)
            }) {
            return nearest
        }

        let first = candidates[0]
        return CandidateScore(
            candidate: first,
            anchor: anchor(for: first.landmarks),
            score: 0,
            fingertipScore: 0,
            fingertipCount: 0
        )
    }

    private func score(
        _ candidate: HandPoseCandidate,
        near frets: [MappedFret],
        in neckRegion: CGRect
    ) -> CandidateScore {
        let radius = max(
            0.035,
            max(neckRegion.width, neckRegion.height) * 0.18
        )
        let padding = radius * 0.35
        let fingertipLandmarks = candidate.landmarks.filter {
            $0.id.localizedLowercase.contains("tip")
        }
        let supportLandmarks = candidate.landmarks.filter {
            let id = $0.id.localizedLowercase
            return id.contains("mcp") || id.contains("wrist") || id.contains("cmc")
        }

        let fingertipScores = fingertipLandmarks.map {
            proximity(of: cameraPoint(for: $0), to: frets, padding: padding, radius: radius)
        }
        let supportScores = supportLandmarks.map {
            proximity(of: cameraPoint(for: $0), to: frets, padding: padding, radius: radius)
        }

        let fingertipScore = mean(fingertipScores)
        let supportScore = mean(supportScores)
        let combinedScore: Float
        if fingertipScores.isEmpty {
            combinedScore = min(0.30, supportScore * 0.65)
        } else if supportScores.isEmpty {
            combinedScore = fingertipScore
        } else {
            combinedScore = fingertipScore * 0.75 + supportScore * 0.25
        }

        return CandidateScore(
            candidate: candidate,
            anchor: anchor(for: candidate.landmarks),
            score: combinedScore,
            fingertipScore: fingertipScore,
            fingertipCount: fingertipLandmarks.count
        )
    }

    private func proximity(
        of point: CGPoint,
        to frets: [MappedFret],
        padding: CGFloat,
        radius: CGFloat
    ) -> Float {
        let bestDistance = frets.map {
            distance(point, to: $0.boundingBox, padding: padding)
        }.min() ?? .infinity
        let normalizedDistance = Float(bestDistance / radius)
        return exp(-0.5 * normalizedDistance * normalizedDistance)
    }

    private func selected(
        _ candidate: CandidateScore,
        candidateCount: Int,
        status: FrettingHandSelectionStatus,
        reason: String
    ) -> FrettingHandSelection {
        FrettingHandSelection(
            landmarks: candidate.candidate.landmarks,
            candidateCount: candidateCount,
            selectedCandidateID: candidate.candidate.id,
            status: status,
            spatialScore: candidate.score,
            reason: reason
        )
    }

    private func missingSelection(
        candidateCount: Int,
        reason: String = "No hand candidate is currently visible."
    ) -> FrettingHandSelection {
        missedFrames += 1

        guard let previousAnchor,
              previousSelectionWasLocalized,
              missedFrames <= occlusionGraceFrames else {
            if missedFrames > occlusionGraceFrames {
                self.previousAnchor = nil
                previousSelectionWasLocalized = false
                stableFrameCount = 0
            }
            return FrettingHandSelection(
                landmarks: [],
                candidateCount: candidateCount,
                selectedCandidateID: nil,
                status: .lost,
                spatialScore: nil,
                reason: reason
            )
        }

        // Keep only the anchor for continuity; never republish stale points.
        _ = previousAnchor
        return FrettingHandSelection(
            landmarks: [],
            candidateCount: candidateCount,
            selectedCandidateID: nil,
            status: .temporarilyOccluded,
            spatialScore: nil,
            reason: "No current landmarks; temporarily retaining the hand identity anchor."
        )
    }

    private func anchor(for landmarks: [HandLandmark]) -> CGPoint {
        let structuralLandmarks = landmarks.filter {
            let id = $0.id.localizedLowercase
            return id.contains("mcp") || id.contains("wrist")
        }
        let points = (structuralLandmarks.isEmpty ? landmarks : structuralLandmarks)
            .map(cameraPoint(for:))

        guard !points.isEmpty else { return .zero }
        return CGPoint(
            x: points.map(\.x).reduce(0, +) / CGFloat(points.count),
            y: points.map(\.y).reduce(0, +) / CGFloat(points.count)
        )
    }

    private func cameraPoint(for landmark: HandLandmark) -> CGPoint {
        CGPoint(x: landmark.x, y: 1 - landmark.y)
    }

    private func distance(_ first: CGPoint, _ second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func distance(
        _ point: CGPoint,
        to rect: CGRect,
        padding: CGFloat
    ) -> CGFloat {
        let dx = max(rect.minX - padding - point.x, 0, point.x - rect.maxX - padding)
        let dy = max(rect.minY - padding - point.y, 0, point.y - rect.maxY - padding)
        return hypot(dx, dy)
    }

    private func mean(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Float(values.count)
    }
}
