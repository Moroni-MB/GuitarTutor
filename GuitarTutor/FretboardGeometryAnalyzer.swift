//
//  FretboardGeometryAnalyzer.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/1/26.
//


import Foundation
import CoreGraphics

// One fret candidate after geometric ordering.
struct GeometricFret {
    let number: Int
    let detection: FretDetection
    let center: CGPoint
    let distanceFromPrevious: CGFloat?
}

struct FretboardGeometryResult {
    let frets: [GeometricFret]
    let neckAngleDegrees: CGFloat
    let spacingRatios: [CGFloat]
}

struct FretSpacingWarning {
    let fromFret: Int
    let toFret: Int
    let measuredRatio: CGFloat
    let expectedRatio: CGFloat
    let message: String
}

struct FretNumberingCorrection {
    let correctedFrets: [GeometricFret]
    let missingFretNumbers: [Int]
    let correctionApplied: Bool
    let message: String
}

struct AnchoredFretResult {
    let frets: [GeometricFret]
    let unmatchedDetections: Int
    let message: String
}

struct FretboardGeometryAnalyzer {

    // The nut is on the right side of our test image.
    // This will become configurable later.
    var nutOnRight = true

    // MARK: - Analyze Fret Geometry

    func analyze(
        detections: [FretDetection]
    ) -> FretboardGeometryResult {

        // Exclude hand detections.
        let fretDetections = detections.filter {
            $0.className.hasPrefix("fret")
        }

        guard fretDetections.count >= 2 else {
            return FretboardGeometryResult(
                frets: [],
                neckAngleDegrees: 0,
                spacingRatios: []
            )
        }

        // Calculate the center of each detection.
        let candidates = fretDetections.map { detection in
            (
                detection: detection,
                center: CGPoint(
                    x: detection.boundingBox.midX,
                    y: detection.boundingBox.midY
                )
            )
        }

        // Estimate neck direction using the outermost
        // detected fret centers.
        let sortedByX = candidates.sorted {
            $0.center.x < $1.center.x
        }

        let first = sortedByX.first!.center
        let last = sortedByX.last!.center

        let dx = last.x - first.x
        let dy = last.y - first.y

        let angle = atan2(dy, dx)

        // Unit vector along the neck.
        let axisX = cos(angle)
        let axisY = sin(angle)

        // Project each fret center onto the neck axis.
        let projected = candidates.map { candidate in

            let projection =
                candidate.center.x * axisX +
                candidate.center.y * axisY

            return (
                detection: candidate.detection,
                center: candidate.center,
                projection: projection
            )
        }

        // For this photograph, fret 1 is on the right.
        let ordered = projected.sorted {
            nutOnRight
                ? $0.projection > $1.projection
                : $0.projection < $1.projection
        }

        var frets: [GeometricFret] = []
        var previousProjection: CGFloat?

        for (index, candidate) in ordered.enumerated() {

            let spacing: CGFloat?

            if let previousProjection {
                spacing = abs(
                    candidate.projection - previousProjection
                )
            } else {
                spacing = nil
            }

            frets.append(
                GeometricFret(
                    number: index + 1,
                    detection: candidate.detection,
                    center: candidate.center,
                    distanceFromPrevious: spacing
                )
            )

            previousProjection = candidate.projection
        }

        // Compare successive fret spacing.
        var ratios: [CGFloat] = []

        for index in 2..<frets.count {

            guard let previous =
                    frets[index - 1].distanceFromPrevious,
                  let current =
                    frets[index].distanceFromPrevious,
                  previous > 0 else {
                continue
            }

            ratios.append(current / previous)
        }

        return FretboardGeometryResult(
            frets: frets,
            neckAngleDegrees: angle * 180 / .pi,
            spacingRatios: ratios
        )
    }
    
    // MARK: - Validate Fret Spacing

    func validateSpacing(
        geometry: FretboardGeometryResult
    ) -> [FretSpacingWarning] {

        // Equal-tempered guitar fret spacing ratio.
        let expectedRatio = CGFloat(pow(2.0, -1.0 / 12.0))

        // Initial tolerance for our experiments.
        // This is not a calibrated accuracy threshold.
        let tolerance: CGFloat = 0.12

        let frets = geometry.frets

        guard frets.count >= 3 else {
            return []
        }

        var warnings: [FretSpacingWarning] = []

        for index in 2..<frets.count {

            guard let previous =
                    frets[index - 1].distanceFromPrevious,
                  let current =
                    frets[index].distanceFromPrevious,
                  previous > 0 else {
                continue
            }

            let ratio = current / previous

            guard ratio.isFinite else {
                continue
            }

            let deviation = abs(ratio - expectedRatio)

            if deviation > tolerance {

                let message: String

                if ratio > expectedRatio {
                    message =
                        "Spacing is larger than expected. " +
                        "Check for a missing fret or perspective distortion."
                } else {
                    message =
                        "Spacing is smaller than expected. " +
                        "Check for a duplicate detection or perspective distortion."
                }

                warnings.append(
                    FretSpacingWarning(
                        fromFret: frets[index - 1].number,
                        toFret: frets[index].number,
                        measuredRatio: ratio,
                        expectedRatio: expectedRatio,
                        message: message
                    )
                )
            }
        }

        return warnings
    }
    
    // MARK: - Correct One Missing Fret

    func correctMissingFret(
        geometry: FretboardGeometryResult
    ) -> FretNumberingCorrection {

        let frets = geometry.frets

        guard frets.count >= 5 else {
            return FretNumberingCorrection(
                correctedFrets: frets,
                missingFretNumbers: [],
                correctionApplied: false,
                message: "Not enough frets for correction."
            )
        }

        // A single missing fret creates one unusually
        // large gap, followed by a much smaller ratio.
        let largeGapThreshold: CGFloat = 1.5
        let recoveryThreshold: CGFloat = 0.65

        var possibleGaps: [Int] = []

        // Index identifies the detected fret immediately
        // AFTER the suspected missing region.
        for index in 2..<(frets.count - 1) {

            guard let previous =
                    frets[index - 1].distanceFromPrevious,
                  let current =
                    frets[index].distanceFromPrevious,
                  let next =
                    frets[index + 1].distanceFromPrevious,
                  previous > 0,
                  current > 0 else {
                continue
            }

            let largeRatio = current / previous
            let recoveryRatio = next / current

            if largeRatio > largeGapThreshold &&
               recoveryRatio < recoveryThreshold {

                possibleGaps.append(index)
            }
        }

        // Avoid making an automatic correction if
        // there is no clear, unique missing region.
        guard possibleGaps.count == 1,
              let gapIndex = possibleGaps.first else {

            return FretNumberingCorrection(
                correctedFrets: frets,
                missingFretNumbers: [],
                correctionApplied: false,
                message: "No unique missing fret identified."
            )
        }

        // Assumption: the first detected fret is fret 1.
        // One missing fret occurs before gapIndex.
        let missingNumber = gapIndex + 1

        let corrected = frets.enumerated().map {
            index, fret in

            let correctedNumber =
                index >= gapIndex
                    ? index + 2
                    : index + 1

            return GeometricFret(
                number: correctedNumber,
                detection: fret.detection,
                center: fret.center,
                distanceFromPrevious:
                    fret.distanceFromPrevious
            )
        }

        return FretNumberingCorrection(
            correctedFrets: corrected,
            missingFretNumbers: [missingNumber],
            correctionApplied: true,
            message:
                "Possible missing fret \(missingNumber). " +
                "Later fret numbers were adjusted."
        )
    }

    
    // MARK: - Nut-Anchored Fret Numbering

    func analyzeWithReferences(
        detections: [FretDetection],
        nut: CGPoint,
        knownFret: CGPoint,
        knownFretNumber: Int,
        maximumFret: Int = 12
    ) -> AnchoredFretResult {

        guard knownFretNumber >= 1,
              knownFretNumber <= maximumFret else {
            return AnchoredFretResult(
                frets: [],
                unmatchedDetections: detections.count,
                message: "Invalid reference fret number."
            )
        }

        let dx = knownFret.x - nut.x
        let dy = knownFret.y - nut.y
        let referenceDistance = hypot(dx, dy)

        guard referenceDistance > 1 else {
            return AnchoredFretResult(
                frets: [],
                unmatchedDetections: detections.count,
                message: "Reference points are too close."
            )
        }

        let axisX = dx / referenceDistance
        let axisY = dy / referenceDistance

        // Position of the center of fret space n,
        // expressed as a fraction of scale length.
        func fretFraction(_ n: Int) -> Double {
            let nearWire = 1 - pow(
                2.0,
                -Double(n - 1) / 12.0
            )
            let farWire = 1 - pow(
                2.0,
                -Double(n) / 12.0
            )
            return (nearWire + farWire) / 2
        }

        let referenceFraction = fretFraction(
            knownFretNumber
        )

        let estimatedScale =
            Double(referenceDistance) / referenceFraction

        let fretDetections = detections.filter {
            $0.className.hasPrefix("fret")
        }

        var available = fretDetections.map { detection in
            (
                detection: detection,
                center: CGPoint(
                    x: detection.boundingBox.midX,
                    y: detection.boundingBox.midY
                )
            )
        }

        var matched: [GeometricFret] = []
        var previousCenter: CGPoint?

        for number in 1...maximumFret {

            let expectedDistance = CGFloat(
                estimatedScale * fretFraction(number)
            )

            let expectedCenter = CGPoint(
                x: nut.x + axisX * expectedDistance,
                y: nut.y + axisY * expectedDistance
            )

            // Approximate physical width of this fret space.
            let startFraction = 1 - pow(
                2.0,
                -Double(number - 1) / 12.0
            )
            let endFraction = 1 - pow(
                2.0,
                -Double(number) / 12.0
            )

            let expectedWidth = CGFloat(
                estimatedScale * (endFraction - startFraction)
            )

            // Conservative matching tolerance.
            let tolerance = max(5, expectedWidth * 0.45)
            
            print("\nExpected fret:", number)

            print(
                "Expected position:",
                String(
                    format: "(%.2f, %.2f)",
                    Double(expectedCenter.x),
                    Double(expectedCenter.y)
                )
            )

            print(
                "Matching tolerance:",
                String(
                    format: "%.2f",
                    Double(tolerance)
                )
            )

            // Find the nearest remaining detection
            // along the fretboard axis.
            let nearest = available.map { item in

                let projection =
                    (item.center.x - nut.x) * axisX +
                    (item.center.y - nut.y) * axisY

                let difference = abs(
                    projection - expectedDistance
                )

                return (
                    className: item.detection.className,
                    difference: difference
                )
            }
            .min {
                $0.difference < $1.difference
            }

            if let nearest {

                print(
                    "Nearest YOLO detection:",
                    nearest.className
                )

                print(
                    "Distance error:",
                    String(
                        format: "%.2f",
                        Double(nearest.difference)
                    )
                )

                print(
                    "Within tolerance:",
                    nearest.difference <= tolerance
                )
            }


            let candidates = available.enumerated().compactMap {
                index, item -> (Int, CGFloat)? in

                let projection =
                    (item.center.x - nut.x) * axisX +
                    (item.center.y - nut.y) * axisY

                let difference = abs(
                    projection - expectedDistance
                )

                return difference <= tolerance
                    ? (index, difference)
                    : nil
            }

            guard let best = candidates.min(
                by: { $0.1 < $1.1 }
            ) else {
                continue
            }

            let item = available.remove(at: best.0)

            let spacing: CGFloat?

            if let previousCenter {
                spacing = hypot(
                    item.center.x - previousCenter.x,
                    item.center.y - previousCenter.y
                )
            } else {
                spacing = nil
            }

            matched.append(
                GeometricFret(
                    number: number,
                    detection: item.detection,
                    center: item.center,
                    distanceFromPrevious: spacing
                )
            )

            previousCenter = item.center
        }

        return AnchoredFretResult(
            frets: matched,
            unmatchedDetections: available.count,
            message: "Nut-anchored matching completed."
        )
    }

}
