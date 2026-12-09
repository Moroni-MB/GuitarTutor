//
//  CalibratedFretboardMap.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/6/26.
//  Stage B.3.2 - Improved fretboard map
//

import Foundation
import CoreGraphics

struct MappedFret {
    let provisionalNumber: Int
    let center: CGPoint
    let boundingBox: CGRect
    let observations: Int
}

struct CalibratedFretboardMap {
    let frets: [MappedFret]
    let neckRegion: CGRect
    let acceptedFrames: Int
    let createdAt: Date
    let physicalNumberingVerified: Bool
}

final class FretboardMapBuilder {
    private let geometryAnalyzer = FretboardMapGeometryAnalyzer()
    
    private struct Observation {
        let boxes: [CGRect]
    }

    private var observations: [Observation] = []

    private let maximumFrames = 5
    private let matchingTolerance: CGFloat = 0.035
    private let minimumObservations = 4
    private let minimumMappedFrets = 8

    func reset() {
        observations.removeAll()
    }

    func addFrame(
        detections: [FretDetection],
        cameraBoxes: [CGRect]
    ) {

        let boxes = detections.enumerated().compactMap {
            index, detection -> CGRect? in

            guard detection.className.hasPrefix("fret"),
                  cameraBoxes.indices.contains(index) else {
                return nil
            }

            let box = cameraBoxes[index]

            guard box.width > 0,
                  box.height > 0 else {
                return nil
            }

            return box
        }

        guard !boxes.isEmpty else { return }

        observations.append(
            Observation(boxes: boxes)
        )

        if observations.count > maximumFrames {
            observations.removeFirst()
        }
    }

    func buildMap() -> CalibratedFretboardMap? {

        guard observations.count == maximumFrames,
              let reference = observations.first else {
            return nil
        }

        // Each reference fret accumulates observations
        // from the other accepted frames.
        var tracks: [[CGRect]] = reference.boxes.map {
            [$0]
        }

        for observation in observations.dropFirst() {

            var pairs: [(Int, Int, CGFloat)] = []

            for (referenceIndex, referenceBox)
                in reference.boxes.enumerated() {

                for (candidateIndex, candidateBox)
                    in observation.boxes.enumerated() {

                    let d = distance(
                        referenceBox,
                        candidateBox
                    )

                    if d <= matchingTolerance {
                        pairs.append(
                            (referenceIndex, candidateIndex, d)
                        )
                    }
                }
            }

            // Match nearest pairs first, without
            // reusing a detection in the same frame.
            pairs.sort { $0.2 < $1.2 }

            var usedReferences = Set<Int>()
            var usedCandidates = Set<Int>()

            for (referenceIndex, candidateIndex, _)
                in pairs {

                guard !usedReferences.contains(referenceIndex),
                      !usedCandidates.contains(candidateIndex) else {
                    continue
                }

                tracks[referenceIndex].append(
                    observation.boxes[candidateIndex]
                )

                usedReferences.insert(referenceIndex)
                usedCandidates.insert(candidateIndex)
            }
        }

        var mappedFrets: [MappedFret] = []

        for track in tracks {

            guard track.count >= minimumObservations else {
                continue
            }

            let count = CGFloat(track.count)

            let average = CGRect(
                x: track.map(\.minX).reduce(0, +) / count,
                y: track.map(\.minY).reduce(0, +) / count,
                width: track.map(\.width).reduce(0, +) / count,
                height: track.map(\.height).reduce(0, +) / count
            )

            mappedFrets.append(
                MappedFret(
                    provisionalNumber: 0,
                    center: CGPoint(
                        x: average.midX,
                        y: average.midY
                    ),
                    boundingBox: average,
                    observations: track.count
                )
            )
        }

        guard mappedFrets.count >= minimumMappedFrets else {
            return nil
        }

        // MARK: - Estimate Neck Direction

        let centers = mappedFrets.map(\.center)

        let meanX = centers.map(\.x).reduce(0, +) /
            CGFloat(centers.count)

        let meanY = centers.map(\.y).reduce(0, +) /
            CGFloat(centers.count)

        let covarianceXX = centers.reduce(CGFloat.zero) {
            $0 + pow($1.x - meanX, 2)
        }

        let covarianceYY = centers.reduce(CGFloat.zero) {
            $0 + pow($1.y - meanY, 2)
        }

        let covarianceXY = centers.reduce(CGFloat.zero) {
            $0 + ($1.x - meanX) * ($1.y - meanY)
        }

        // Principal axis of the fret-center positions.
        let angle = 0.5 * atan2(
            2 * covarianceXY,
            covarianceXX - covarianceYY
        )

        let axisX = cos(angle)
        let axisY = sin(angle)

        let ordered = mappedFrets.sorted {
            let firstProjection =
                ($0.center.x - meanX) * axisX +
                ($0.center.y - meanY) * axisY

            let secondProjection =
                ($1.center.x - meanX) * axisX +
                ($1.center.y - meanY) * axisY

            return firstProjection < secondProjection
        }

        
        // MARK: - Analyze Fret Direction

        let analysis = geometryAnalyzer.analyze(
            frets: ordered
        )

        print("\n=== AUTOMATIC FRET DIRECTION ===")
        print("Direction:", analysis.nutDirection.rawValue)
        print("Confidence:", analysis.directionConfidence)
        print("Possible missing gaps:", analysis.missingGaps.count)
        print("Message:", analysis.message)

        for gap in analysis.missingGaps {
            print(
                "Possible missing fret between candidates",
                gap.beforeIndex + 1,
                "and",
                gap.afterIndex + 1
            )
        }

        // Preserve the detected sequence.
        // These are still provisional numbers.
        let numbered = analysis.orderedFrets.enumerated().map {
            index, fret in

            MappedFret(
                provisionalNumber: index + 1,
                center: fret.center,
                boundingBox: fret.boundingBox,
                observations: fret.observations
            )
        }


        // MARK: - Estimate Neck Region

        let boxes = numbered.map(\.boundingBox)

        let margin: CGFloat = 0.025

        let minX = boxes.map(\.minX).min() ?? 0
        let minY = boxes.map(\.minY).min() ?? 0
        let maxX = boxes.map(\.maxX).max() ?? 1
        let maxY = boxes.map(\.maxY).max() ?? 1

        let left = max(0, minX - margin)
        let top = max(0, minY - margin)
        let right = min(1, maxX + margin)
        let bottom = min(1, maxY + margin)

        let region = CGRect(
            x: left,
            y: top,
            width: right - left,
            height: bottom - top
        )

        guard region.width > 0,
              region.height > 0 else {
            return nil
        }

        return CalibratedFretboardMap(
            frets: numbered,
            neckRegion: region,
            acceptedFrames: observations.count,
            createdAt: Date(),
            physicalNumberingVerified: false
        )
    }

    private func distance(
        _ first: CGRect,
        _ second: CGRect
    ) -> CGFloat {
        hypot(
            first.midX - second.midX,
            first.midY - second.midY
        )
    }
}
