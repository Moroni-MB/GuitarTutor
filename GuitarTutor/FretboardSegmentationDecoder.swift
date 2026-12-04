//
//  FretboardSegmentationDecoder.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/1/26.
//


import Foundation
import CoreML
import CoreGraphics
import UIKit

struct FretSegmentationMask {
    let detection: FretDetection
    let width: Int
    let height: Int

    // One foreground value per mask pixel.
    let pixels: [UInt8]
}

struct FretboardSegmentationDecoder {

    let maskWidth = 160
    let maskHeight = 160
    let modelInputSize: CGFloat = 640
    let maskThreshold: Float = 0.5

    // MARK: - Decode Segmentation Masks

    func decode(
        detections: [FretDetection],
        prototypes: MLMultiArray
    ) -> [FretSegmentationMask] {

        guard prototypes.shape.map(\.intValue)
            == [1, 32, 160, 160] else {

            print("Unexpected segmentation tensor shape.")
            return []
        }

        var results: [FretSegmentationMask] = []

        for detection in detections {

            guard detection.maskCoefficients.count == 32 else {
                continue
            }

            var mask = [UInt8](
                repeating: 0,
                count: maskWidth * maskHeight
            )

            // Convert the detection box from 640x640
            // coordinates to 160x160 mask coordinates.
            let scaleX = CGFloat(maskWidth) / modelInputSize
            let scaleY = CGFloat(maskHeight) / modelInputSize

            let left = max(
                0,
                Int(floor(detection.boundingBox.minX * scaleX))
            )

            let top = max(
                0,
                Int(floor(detection.boundingBox.minY * scaleY))
            )

            let right = min(
                maskWidth,
                Int(ceil(detection.boundingBox.maxX * scaleX))
            )

            let bottom = min(
                maskHeight,
                Int(ceil(detection.boundingBox.maxY * scaleY))
            )

            guard left < right, top < bottom else {
                continue
            }

            for y in top..<bottom {
                for x in left..<right {

                    var logit: Float = 0

                    // Weighted combination of 32 prototypes.
                    for channel in 0..<32 {

                        let prototype = value(
                            prototypes,
                            channel: channel,
                            y: y,
                            x: x
                        )

                        logit += detection.maskCoefficients[channel]
                            * prototype
                    }

                    // sigmoid(logit) >= 0.5 is equivalent
                    // to logit >= 0.
                    if logit >= 0 {
                        mask[y * maskWidth + x] = 255
                    }
                }
            }

            results.append(
                FretSegmentationMask(
                    detection: detection,
                    width: maskWidth,
                    height: maskHeight,
                    pixels: mask
                )
            )
        }

        return results
    }

    // MARK: - Read Prototype Tensor

    private func value(
        _ array: MLMultiArray,
        channel: Int,
        y: Int,
        x: Int
    ) -> Float {

        let strides = array.strides.map(\.intValue)

        let offset =
            channel * strides[1] +
            y * strides[2] +
            x * strides[3]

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
                [0, channel, y, x] as [NSNumber]
            ].floatValue
        }
    }
}
