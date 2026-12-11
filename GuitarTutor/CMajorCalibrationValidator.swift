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

    func validate(
        map: CalibratedFretboardMap,
        reverseDirection: Bool = false,
        firstFretConfirmed: Bool = false
    ) -> CMajorCalibrationResult {

        guard map.frets.count >= 3 else {
            return CMajorCalibrationResult(
                status: .needsRescan,
                firstThreeFrets: [],
                message: "At least three fret regions are required."
            )
        }

        // The saved map is already ordered by
        // FretboardMapGeometryAnalyzer.
        let ordered = map.frets.sorted {
            $0.provisionalNumber < $1.provisionalNumber
        }

        let selectedOrder = reverseDirection
            ? Array(ordered.reversed())
            : ordered

        let firstThree = Array(selectedOrder.prefix(3))

        // Check that the selected positions are distinct.
        let firstGap = hypot(
            firstThree[1].center.x - firstThree[0].center.x,
            firstThree[1].center.y - firstThree[0].center.y
        )

        let secondGap = hypot(
            firstThree[2].center.x - firstThree[1].center.x,
            firstThree[2].center.y - firstThree[1].center.y
        )

        guard firstGap > 0.0001,
              secondGap > 0.0001 else {
            return CMajorCalibrationResult(
                status: .needsRescan,
                firstThreeFrets: [],
                message: "The first three candidates overlap."
            )
        }

        // Warn about an unusually large gap.
        // This is only a preliminary geometry check.
        let gapRatio = max(
            firstGap / secondGap,
            secondGap / firstGap
        )

        guard gapRatio < 1.7 else {
            return CMajorCalibrationResult(
                status: .needsRescan,
                firstThreeFrets: firstThree,
                message: "Check for a missing fret near the nut."
            )
        }

        guard firstFretConfirmed else {
            return CMajorCalibrationResult(
                status: .needsConfirmation,
                firstThreeFrets: firstThree,
                message: "Verify the nut end and physical fret 1."
            )
        }

        return CMajorCalibrationResult(
            status: .ready,
            firstThreeFrets: firstThree,
            message: "C major fret positions confirmed."
        )
    }
}
