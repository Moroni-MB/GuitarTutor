//
//  CMajorCalibrationValidator.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/9/26.
//  Checks whether the calibrated fretboard
//  is ready for first-position chord practice.
//

import Foundation
import CoreGraphics

enum CMajorCalibrationStatus {
    case ready
    case needsConfirmation
    case needsRescan
}

struct CMajorCalibrationResult {
    let status: CMajorCalibrationStatus
    let firstThreeFrets: [MappedFret]
    let message: String
}

struct CMajorCalibrationValidator {

    private let analyzer = FretboardMapGeometryAnalyzer()

    func validate(
        map: CalibratedFretboardMap,
        nutConfirmed: Bool = false,
        firstFretConfirmed: Bool = false
    ) -> CMajorCalibrationResult {

        guard map.frets.count >= 3 else {
            return CMajorCalibrationResult(
                status: .needsRescan,
                firstThreeFrets: [],
                message: "At least three frets must be visible."
            )
        }

        let analysis = analyzer.analyze(
            frets: map.frets
        )

        // Do not silently reverse an uncertain map.
        guard analysis.nutDirection != .uncertain else {
            return CMajorCalibrationResult(
                status: .needsConfirmation,
                firstThreeFrets: [],
                message: "Confirm which end contains the nut."
            )
        }

        let ordered = analysis.orderedFrets

        guard ordered.count >= 3 else {
            return CMajorCalibrationResult(
                status: .needsRescan,
                firstThreeFrets: [],
                message: "The first three fret regions are unavailable."
            )
        }

        // A possible missing fret between the
        // first three candidates makes their
        // physical numbering unreliable.
        let earlyGap = analysis.missingGaps.contains {
            $0.beforeIndex < 2
        }

        guard !earlyGap else {
            return CMajorCalibrationResult(
                status: .needsRescan,
                firstThreeFrets: [],
                message: "A possible fret is missing near the nut."
            )
        }

        // Automatic geometry cannot prove that
        // the first visible candidate is physical fret 1.
        guard nutConfirmed && firstFretConfirmed else {
            return CMajorCalibrationResult(
                status: .needsConfirmation,
                firstThreeFrets: Array(ordered.prefix(3)),
                message: "Confirm the nut and physical fret 1."
            )
        }

        return CMajorCalibrationResult(
            status: .ready,
            firstThreeFrets: Array(ordered.prefix(3)),
            message: "First-position fretboard ready."
        )
    }
}
