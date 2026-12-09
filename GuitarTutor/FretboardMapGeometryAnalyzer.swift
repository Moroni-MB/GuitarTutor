//
//  FretboardMapGeometryAnalyzer.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/8/26.
//


//
// FretboardMapGeometryAnalyzer.swift
// GuitarTutor
//
// Stage B.3.7
// Analyze saved fretboard geometry.
//

import Foundation
import CoreGraphics

enum FretboardNutDirection: String {
    case firstEnd = "First end"
    case lastEnd = "Last end"
    case uncertain = "Uncertain"
}

struct MissingFretGap {
    // Indices refer to the original ordered input.
    let beforeIndex: Int
    let afterIndex: Int
    let estimatedMissingCount: Int
}

struct FretboardMapGeometryAnalysis {
    let orderedFrets: [MappedFret]
    let nutDirection: FretboardNutDirection
    let directionConfidence: CGFloat
    let missingGaps: [MissingFretGap]
    let message: String
}

struct FretboardMapGeometryAnalyzer {

    private let expectedRatio = CGFloat(
        pow(2.0, -1.0 / 12.0)
    )

    func analyze(
        frets: [MappedFret]
    ) -> FretboardMapGeometryAnalysis {

        guard frets.count >= 5 else {
            return FretboardMapGeometryAnalysis(
                orderedFrets: frets,
                nutDirection: .uncertain,
                directionConfidence: 0,
                missingGaps: [],
                message: "Not enough fret candidates."
            )
        }

        // MARK: - Estimate Neck Axis

        let count = CGFloat(frets.count)

        let meanX = frets.map(\.center.x)
            .reduce(0, +) / count

        let meanY = frets.map(\.center.y)
            .reduce(0, +) / count

        let xx = frets.reduce(CGFloat.zero) {
            $0 + pow($1.center.x - meanX, 2)
        }

        let yy = frets.reduce(CGFloat.zero) {
            $0 + pow($1.center.y - meanY, 2)
        }

        let xy = frets.reduce(CGFloat.zero) {
            $0 + ($1.center.x - meanX) *
                 ($1.center.y - meanY)
        }

        let angle = 0.5 * atan2(
            2 * xy,
            xx - yy
        )

        let axisX = cos(angle)
        let axisY = sin(angle)

        func projection(_ fret: MappedFret) -> CGFloat {
            (fret.center.x - meanX) * axisX +
            (fret.center.y - meanY) * axisY
        }

        let sorted = frets.sorted {
            projection($0) < projection($1)
        }

        // MARK: - Measure Consecutive Spacing

        let gaps = (1..<sorted.count).map { index in
            abs(
                projection(sorted[index]) -
                projection(sorted[index - 1])
            )
        }

        guard gaps.allSatisfy({ $0 > 0.00001 }) else {
            return uncertainResult(
                frets: sorted,
                message: "Overlapping fret positions."
            )
        }

        // MARK: - Compare Both Directions

        // Ignore very large gaps when determining
        // direction. They may represent missed frets.
        let sortedGaps = gaps.sorted()
        let medianGap = sortedGaps[sortedGaps.count / 2]

        func directionScore(
            _ candidateGaps: [CGFloat]
        ) -> (score: CGFloat, comparisons: Int) {

            var errors: [CGFloat] = []

            for index in 1..<candidateGaps.count {

                let previous = candidateGaps[index - 1]
                let current = candidateGaps[index]

                // Exclude extreme gap pairs.
                guard previous <= medianGap * 1.7,
                      current <= medianGap * 1.7 else {
                    continue
                }

                let ratio = current / previous

                guard ratio.isFinite else { continue }

                errors.append(
                    abs(log(ratio / expectedRatio))
                )
            }

            guard errors.count >= 3 else {
                return (.infinity, errors.count)
            }

            errors.sort()

            return (
                errors[errors.count / 2],
                errors.count
            )
        }

        let forward = directionScore(gaps)
        let backward = directionScore(
            Array(gaps.reversed())
        )

        guard forward.score.isFinite,
              backward.score.isFinite else {
            return uncertainResult(
                frets: sorted,
                message: "Insufficient reliable spacing."
            )
        }

        let difference = abs(
            forward.score - backward.score
        )

        // Experimental confidence measure.
        // This is not a calibrated probability.
        let confidence = min(
            1,
            difference / 0.12
        )

        guard confidence >= 0.25 else {
            return uncertainResult(
                frets: sorted,
                message: "Nut direction is ambiguous."
            )
        }

        let nutAtFirst = forward.score < backward.score

        let direction: FretboardNutDirection =
            nutAtFirst ? .firstEnd : .lastEnd

        let ordered = nutAtFirst
            ? sorted
            : Array(sorted.reversed())

        // MARK: - Detect Possible Missing Frets

        let orderedGaps = nutAtFirst
            ? gaps
            : Array(gaps.reversed())

        var missing: [MissingFretGap] = []

        // Only flag clear isolated large gaps.
        // Do not automatically insert or renumber.
        if orderedGaps.count >= 3 {

            for index in orderedGaps.indices {

                let gap = orderedGaps[index]

                var neighbors: [CGFloat] = []

                if index > 0 {
                    neighbors.append(
                        orderedGaps[index - 1]
                    )
                }

                if index + 1 < orderedGaps.count {
                    neighbors.append(
                        orderedGaps[index + 1]
                    )
                }

                guard !neighbors.isEmpty else {
                    continue
                }

                let localReference =
                    neighbors.reduce(0, +) /
                    CGFloat(neighbors.count)

                guard localReference > 0 else {
                    continue
                }

                let ratio = gap / localReference

                if ratio > 1.65 && ratio < 2.8 {

                    missing.append(
                        MissingFretGap(
                            beforeIndex: index,
                            afterIndex: index + 1,
                            estimatedMissingCount: 1
                        )
                    )
                }
            }
        }

        return FretboardMapGeometryAnalysis(
            orderedFrets: ordered,
            nutDirection: direction,
            directionConfidence: confidence,
            missingGaps: missing,
            message: missing.isEmpty
                ? "Direction estimated. No clear missing gaps."
                : "Direction estimated. Possible missing frets."
        )
    }

    private func uncertainResult(
        frets: [MappedFret],
        message: String
    ) -> FretboardMapGeometryAnalysis {

        FretboardMapGeometryAnalysis(
            orderedFrets: frets,
            nutDirection: .uncertain,
            directionConfidence: 0,
            missingGaps: [],
            message: message
        )
    }
}
