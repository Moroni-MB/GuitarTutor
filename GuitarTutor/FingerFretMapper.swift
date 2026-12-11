//
//  FingerFretMapper.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/9/26.
//


import Foundation
import CoreGraphics
import Vision

enum GuitarFinger: String, CaseIterable {
    case index = "Index"
    case middle = "Middle"
    case ring = "Ring"

    var visionJoint: VNHumanHandPoseObservation.JointName {
        switch self {
        case .index: return .indexTip
        case .middle: return .middleTip
        case .ring: return .ringTip
        }
    }
}

struct FingerFretMatch: Identifiable {
    var id: GuitarFinger { finger }

    let finger: GuitarFinger
    let cameraPoint: CGPoint
    let fretNumber: Int?
    let confidence: Float
}

struct FingerFretMapper {

    private let minimumConfidence: Float = 0.5

    func map(
        landmarks: [HandLandmark],
        frets: [MappedFret]
    ) -> [FingerFretMatch] {

        guard frets.count == 3 else {
            return []
        }

        return GuitarFinger.allCases.compactMap { finger in

            let jointID = String(
                describing: finger.visionJoint
            )

            guard let landmark = landmarks.first(
                where: { $0.id == jointID }
            ),
            landmark.confidence >= minimumConfidence else {
                return nil
            }

            // Match the conversion already used
            // by CameraPreview.drawLandmarks().
            let point = CGPoint(
                x: landmark.x,
                y: 1 - landmark.y
            )

            // Find which confirmed fret region
            // contains the fingertip.
            let matchingFret = frets.enumerated()
                .filter { _, fret in
                    fret.boundingBox.contains(point)
                }
                .min { first, second in
                    distance(point, first.element.center) <
                    distance(point, second.element.center)
                }

            return FingerFretMatch(
                finger: finger,
                cameraPoint: point,
                fretNumber: matchingFret.map {
                    $0.offset + 1
                },
                confidence: landmark.confidence
            )
        }
    }

    private func distance(
        _ first: CGPoint,
        _ second: CGPoint
    ) -> CGFloat {
        hypot(
            first.x - second.x,
            first.y - second.y
        )
    }
}
