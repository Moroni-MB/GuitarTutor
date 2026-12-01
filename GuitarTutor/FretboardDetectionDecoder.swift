//
//  FretboardDetectionDecoder.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/1/26.
//


import Foundation
import CoreML
import CoreGraphics

// Represents one decoded YOLO detection.
struct FretDetection {
    let classID: Int
    let className: String
    let confidence: Float
    let boundingBox: CGRect

    // Used later to reconstruct segmentation masks.
    let maskCoefficients: [Float]
}

struct FretboardDetectionDecoder {

    let confidenceThreshold: Float = 0.25
    let iouThreshold: CGFloat = 0.50
    let inputSize: CGFloat = 640

    // Class IDs from our pretrained model.
    private let classNames = [
        "fret1", "fret10", "fret11", "fret12",
        "fret2", "fret3", "fret4", "fret5",
        "fret6", "fret7", "fret8", "fret9",
        "hand"
    ]

    // MARK: - Decode Detections

    func decode(_ array: MLMultiArray) -> [FretDetection] {

        guard array.shape.map(\.intValue) == [1, 300, 38]
        else {
            print("Unexpected YOLO detection shape.")
            return []
        }

        var detections: [FretDetection] = []

        for candidate in 0..<300 {

            let confidence = value(
                array,
                candidate: candidate,
                feature: 4
            )

            guard confidence.isFinite,
                  confidence >= confidenceThreshold else {
                continue
            }

            let classValue = value(
                array,
                candidate: candidate,
                feature: 5
            )

            guard classValue.isFinite else {
                continue
            }

            let classID = Int(classValue.rounded())

            guard classNames.indices.contains(classID),
                  abs(classValue - Float(classID)) < 0.01
            else {
                continue
            }

            let x1 = value(array, candidate: candidate, feature: 0)
            let y1 = value(array, candidate: candidate, feature: 1)
            let x2 = value(array, candidate: candidate, feature: 2)
            let y2 = value(array, candidate: candidate, feature: 3)

            guard [x1, y1, x2, y2].allSatisfy(\.isFinite),
                  x2 > x1,
                  y2 > y1 else {
                continue
            }

            // Clamp bounding boxes to model input dimensions.
            let left = max(0, min(CGFloat(x1), inputSize))
            let top = max(0, min(CGFloat(y1), inputSize))
            let right = max(0, min(CGFloat(x2), inputSize))
            let bottom = max(0, min(CGFloat(y2), inputSize))

            guard right > left, bottom > top else {
                continue
            }

            let box = CGRect(
                x: left,
                y: top,
                width: right - left,
                height: bottom - top
            )

            let coefficients = (6..<38).map {
                value(
                    array,
                    candidate: candidate,
                    feature: $0
                )
            }

            detections.append(
                FretDetection(
                    classID: classID,
                    className: classNames[classID],
                    confidence: confidence,
                    boundingBox: box,
                    maskCoefficients: coefficients
                )
            )
        }

        // Class-agnostic non-maximum suppression.
        return nonMaximumSuppression(detections)
    }

    // MARK: - Read MLMultiArray

    private func value(
        _ array: MLMultiArray,
        candidate: Int,
        feature: Int
    ) -> Float {

        let offset =
            candidate * array.strides[1].intValue +
            feature * array.strides[2].intValue

        switch array.dataType {
        case .float32:
            let pointer = array.dataPointer
                .assumingMemoryBound(to: Float.self)
            return pointer[offset]

        case .float16:
            let pointer = array.dataPointer
                .assumingMemoryBound(to: Float16.self)
            return Float(pointer[offset])

        case .double:
            let pointer = array.dataPointer
                .assumingMemoryBound(to: Double.self)
            return Float(pointer[offset])

        default:
            return array[
                [0, candidate, feature] as [NSNumber]
            ].floatValue
        }
    }

    // MARK: - Class-Agnostic NMS

    private func nonMaximumSuppression(
        _ detections: [FretDetection]
    ) -> [FretDetection] {

        let sorted = detections.sorted {
            $0.confidence > $1.confidence
        }

        var selected: [FretDetection] = []

        for detection in sorted {

            let overlaps = selected.contains { existing in
                intersectionOverUnion(
                    detection.boundingBox,
                    existing.boundingBox
                ) > iouThreshold
            }

            if !overlaps {
                selected.append(detection)
            }
        }

        return selected
    }

    // MARK: - Intersection Over Union

    private func intersectionOverUnion(
        _ first: CGRect,
        _ second: CGRect
    ) -> CGFloat {

        let intersection = first.intersection(second)

        guard !intersection.isNull else {
            return 0
        }

        let intersectionArea =
            intersection.width * intersection.height

        let unionArea =
            first.width * first.height +
            second.width * second.height -
            intersectionArea

        guard unionArea > 0 else {
            return 0
        }

        return intersectionArea / unionArea
    }
}
