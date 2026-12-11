//
//  ConfirmedFirstPosition.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/9/26.
//


import Foundation
import CoreGraphics

struct ConfirmedFirstPosition {

    // Candidate identifiers from the original
    // calibrated map. These remain stable
    // even when the guitar moves.
    let fret1Candidate: Int
    let fret2Candidate: Int
    let fret3Candidate: Int

    // Identifies the calibration this belongs to.
    let calibrationID: Date

    let confirmedAt: Date

    func resolve(
        in map: CalibratedFretboardMap
    ) -> [MappedFret]? {

        let ids = [
            fret1Candidate,
            fret2Candidate,
            fret3Candidate
        ]

        let resolved = ids.compactMap { id in
            map.frets.first {
                $0.provisionalNumber == id
            }
        }

        guard resolved.count == 3 else {
            return nil
        }

        return resolved
    }
}
