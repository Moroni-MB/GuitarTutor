//
//  FretboardAutoCalibrator.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/4/26.
//

import Foundation
import CoreGraphics

enum FretboardScanStatus: String {
    case idle = "Ready to scan"
    case searching = "Position guitar in frame"
    case scanning = "Scanning fretboard..."
    case stable = "Stable fretboard detected"
}

struct FretboardScanResult {
    let status: FretboardScanStatus
    let acceptedFrames: Int
    let requiredFrames: Int
    let detectedFrets: Int
    let message: String
}

final class FretboardAutoCalibrator {

    private let analyzer = FretboardGeometryAnalyzer()

    private let requiredFrames = 5
    private let minimumFrets = 8

    // Fraction of the 640 x 640 model image.
    private let positionTolerance: CGFloat = 0.035
    private let minimumMatchRatio: CGFloat = 0.70

    private var previousCenters: [CGPoint] = []
    private var acceptedFrames = 0
    private var stable = false

    func reset() {
        previousCenters = []
        acceptedFrames = 0
        stable = false
    }

    func process(
        detections: [FretDetection],
        imageSize: CGSize = CGSize(
            width: 640,
            height: 640
        )
    ) -> FretboardScanResult {
        
        print("\n=== AUTO SCAN INPUT ===")
        print("Received detections:", detections.count)
        print("Already stable:", stable)
        print("Accepted frames:", acceptedFrames)


        if stable {
            return FretboardScanResult(
                status: .stable,
                acceptedFrames: acceptedFrames,
                requiredFrames: requiredFrames,
                detectedFrets: previousCenters.count,
                message: "Fretboard scan completed."
            )
        }

        let geometry = chooseBestGeometry(
            detections: detections
        )

        let frets = geometry.frets
        
        print("Geometric fret candidates:", frets.count)
        print("Minimum required:", minimumFrets)


        guard frets.count >= minimumFrets else {
            reset()

            return FretboardScanResult(
                status: .searching,
                acceptedFrames: 0,
                requiredFrames: requiredFrames,
                detectedFrets: frets.count,
                message: "Move the guitar closer and keep the neck visible."
            )
        }

        let warnings = analyzer.validateSpacing(
            geometry: geometry
        )
        
        print("Spacing warnings:", warnings.count)

        for warning in warnings {
            print(
                "Warning between frets",
                warning.fromFret,
                "and",
                warning.toFret
            )

            print(
                "Measured ratio:",
                String(
                    format: "%.4f",
                    Double(warning.measuredRatio)
                )
            )
        }


        guard warnings.isEmpty else {
            reset()

            return FretboardScanResult(
                status: .searching,
                acceptedFrames: 0,
                requiredFrames: requiredFrames,
                detectedFrets: frets.count,
                message: "Hold the guitar steady so the frets are visible."
            )
        }

        let centers = frets.map {
            CGPoint(
                x: $0.center.x / imageSize.width,
                y: $0.center.y / imageSize.height
            )
        }

        if previousCenters.isEmpty {

            previousCenters = centers
            acceptedFrames = 1
            
            print("\n=== AUTO CALIBRATION DIAGNOSTICS ===")
            print("First valid frame accepted.")
            print("Detected frets:", centers.count)
            print("Stable frames:", acceptedFrames)

        } else {

            
            let matchCount = countMatchingFrets(
                current: centers,
                previous: previousCenters
            )

            let minimumCount = min(
                centers.count,
                previousCenters.count
            )

            let matchRatio = CGFloat(matchCount) /
                CGFloat(max(minimumCount, 1))

            if matchRatio >= minimumMatchRatio {

                acceptedFrames += 1

            } else {

                acceptedFrames = 1
            }

            print("\n=== AUTO CALIBRATION DIAGNOSTICS ===")
            print("Current frets:", centers.count)
            print("Previous frets:", previousCenters.count)
            print("Matched frets:", matchCount)
            print(
                "Match ratio:",
                String(format: "%.2f", Double(matchRatio))
            )
            print("Stable frames:", acceptedFrames)


            previousCenters = centers
        }

        if acceptedFrames >= requiredFrames {
            stable = true

            return makeResult(
                status: .stable,
                detectedFrets: frets.count,
                message: "Fretboard is stable. Ready to calibrate!"
            )
        }

        return makeResult(
            status: .scanning,
            detectedFrets: frets.count,
            message: "Keep the guitar steady..."
        )
    }
    
    
    // MARK: - Automatic Fretboard Direction

    private func chooseBestGeometry(
        detections: [FretDetection]
    ) -> FretboardGeometryResult {

        let rightAnalyzer = FretboardGeometryAnalyzer(
            nutOnRight: true
        )

        let leftAnalyzer = FretboardGeometryAnalyzer(
            nutOnRight: false
        )

        let rightGeometry = rightAnalyzer.analyze(
            detections: detections
        )

        let leftGeometry = leftAnalyzer.analyze(
            detections: detections
        )

        let rightWarnings = rightAnalyzer.validateSpacing(
            geometry: rightGeometry
        )

        let leftWarnings = leftAnalyzer.validateSpacing(
            geometry: leftGeometry
        )

        print("\n=== FRETBOARD DIRECTION TEST ===")
        print("Nut right warnings:", rightWarnings.count)
        print("Nut left warnings:", leftWarnings.count)

        if leftWarnings.count < rightWarnings.count {
            print("Selected direction: Nut Left")
            return leftGeometry
        }

        print("Selected direction: Nut Right")
        return rightGeometry
    }

    // MARK: - Match Frets Between Frames

    private func countMatchingFrets(
        current: [CGPoint],
        previous: [CGPoint]
    ) -> Int {

        var remaining = previous
        var matches = 0

        for point in current {

            guard !remaining.isEmpty else {
                break
            }

            let distances = remaining.enumerated().map {
                index, candidate in

                (
                    index,
                    hypot(
                        point.x - candidate.x,
                        point.y - candidate.y
                    )
                )
            }

            guard let nearest = distances.min(
                by: { $0.1 < $1.1 }
            ) else {
                continue
            }

            if nearest.1 <= positionTolerance {

                matches += 1

                // Prevent matching the same previous
                // fret more than once.
                remaining.remove(at: nearest.0)
            }
        }

        return matches
    }


    private func makeResult(
        status: FretboardScanStatus,
        detectedFrets: Int,
        message: String
    ) -> FretboardScanResult {

        FretboardScanResult(
            status: status,
            acceptedFrames: acceptedFrames,
            requiredFrames: requiredFrames,
            detectedFrets: detectedFrets,
            message: message
        )
    }
}
