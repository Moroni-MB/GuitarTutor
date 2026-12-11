//
//  FretboardAutoCalibrator.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/4/26.
//

//
// FretboardAutoCalibrator.swift
// GuitarTutor
//
// Stage B.3.2 - Improved multi-frame calibration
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

    // True only when this frame contributes
    // to the current calibration sequence.
    let frameAccepted: Bool

    init(
        status: FretboardScanStatus,
        acceptedFrames: Int,
        requiredFrames: Int,
        detectedFrets: Int,
        message: String,
        frameAccepted: Bool = false
    ) {
        self.status = status
        self.acceptedFrames = acceptedFrames
        self.requiredFrames = requiredFrames
        self.detectedFrets = detectedFrets
        self.message = message
        self.frameAccepted = frameAccepted
    }
}

final class FretboardAutoCalibrator {

    private let analyzer = FretboardGeometryAnalyzer()

    private let requiredFrames = 5
    private let minimumFrets = 8

    private let positionTolerance: CGFloat = 0.035
    private let minimumMatchRatio: CGFloat = 0.70

    private let maximumRejectedFrames = 3

    private var referenceCenters: [CGPoint] = []
    private var acceptedFrames = 0
    private var rejectedFrames = 0
    private var stable = false

    func reset() {
        referenceCenters = []
        acceptedFrames = 0
        rejectedFrames = 0
        stable = false
    }

    func process(
        detections: [FretDetection],
        imageSize: CGSize = CGSize(
            width: 640,
            height: 640
        )
    ) -> FretboardScanResult {

        if stable {
            return makeResult(
                status: .stable,
                detectedFrets: referenceCenters.count,
                message: "Fretboard scan completed."
            )
        }

        guard imageSize.width > 0,
              imageSize.height > 0 else {
            return reject(
                detectedFrets: 0,
                message: "Invalid camera image dimensions."
            )
        }

        let geometry = chooseBestGeometry(
            detections: detections
        )

        let frets = geometry.frets

        guard frets.count >= minimumFrets else {
            return reject(
                detectedFrets: frets.count,
                message: frets.isEmpty
                    ? "Position your guitar in the camera."
                    : "Move closer and keep the first three frets visible."
            )
        }

        let warnings = analyzer.validateSpacing(
            geometry: geometry
        )

        // Spacing warnings remain diagnostic.
        // Stability is determined by spatial matches.
        print("Spacing warnings:", warnings.count)

        let centers = frets.map {
            CGPoint(
                x: $0.center.x / imageSize.width,
                y: $0.center.y / imageSize.height
            )
        }

        guard !referenceCenters.isEmpty else {
            referenceCenters = centers
            acceptedFrames = 1
            rejectedFrames = 0

            return makeResult(
                status: .scanning,
                detectedFrets: frets.count,
                message: "Reference frame captured.",
                frameAccepted: true
            )
        }

        let matches = countMatchingFrets(
            current: centers,
            previous: referenceCenters
        )

        let matchRatio = CGFloat(matches) /
            CGFloat(max(
                centers.count,
                referenceCenters.count
            ))

        print("\n=== AUTO CALIBRATION DIAGNOSTICS ===")
        print("Current frets:", centers.count)
        print("Reference frets:", referenceCenters.count)
        print("Matched frets:", matches)
        print("Match ratio:", matchRatio)

        guard matchRatio >= minimumMatchRatio,
              matches >= minimumFrets else {

            return reject(
                detectedFrets: frets.count,
                message: "Checking fretboard stability..."
            )
        }

        rejectedFrames = 0
        acceptedFrames += 1

        // Retain the original reference to avoid
        // gradual drift between accepted frames.

        print("Stable frames:", acceptedFrames)

        if acceptedFrames >= requiredFrames {
            stable = true

            return makeResult(
                status: .stable,
                detectedFrets: frets.count,
                message: "Stable fretboard detected!",
                frameAccepted: true
            )
        }

        return makeResult(
            status: .scanning,
            detectedFrets: frets.count,
            message: "Keep the guitar steady...",
            frameAccepted: true
        )
    }

    // MARK: - Handle Rejected Frames

    private func reject(
        detectedFrets: Int,
        message: String
    ) -> FretboardScanResult {

        rejectedFrames += 1

        if rejectedFrames > maximumRejectedFrames {
            reset()

            return makeResult(
                status: .searching,
                detectedFrets: detectedFrets,
                message: "Restarting calibration..."
            )
        }

        return makeResult(
            status: acceptedFrames > 0
                ? .scanning
                : .searching,
            detectedFrets: detectedFrets,
            message: message
        )
    }

    // MARK: - Automatic Direction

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

        return leftWarnings.count < rightWarnings.count
            ? leftGeometry
            : rightGeometry
    }

    // MARK: - Spatial Matching

    private func countMatchingFrets(
        current: [CGPoint],
        previous: [CGPoint]
    ) -> Int {

        // Match the closest available pair first.
        // Each point can only participate once.
        var pairs: [(Int, Int, CGFloat)] = []

        for (i, point) in current.enumerated() {
            for (j, candidate) in previous.enumerated() {

                let distance = hypot(
                    point.x - candidate.x,
                    point.y - candidate.y
                )

                if distance <= positionTolerance {
                    pairs.append((i, j, distance))
                }
            }
        }

        pairs.sort { $0.2 < $1.2 }

        var usedCurrent = Set<Int>()
        var usedPrevious = Set<Int>()
        var matches = 0

        for (i, j, _) in pairs {
            guard !usedCurrent.contains(i),
                  !usedPrevious.contains(j) else {
                continue
            }

            usedCurrent.insert(i)
            usedPrevious.insert(j)
            matches += 1
        }

        return matches
    }

    private func makeResult(
        status: FretboardScanStatus,
        detectedFrets: Int,
        message: String,
        frameAccepted: Bool = false
    ) -> FretboardScanResult {

        FretboardScanResult(
            status: status,
            acceptedFrames: acceptedFrames,
            requiredFrames: requiredFrames,
            detectedFrets: detectedFrets,
            message: message,
            frameAccepted: frameAccepted
        )
    }
}
