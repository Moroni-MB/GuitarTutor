//
//  LiveFretboardDetector.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/3/26.
//  Runs Core ML fret detection on camera frames.
//


import Foundation
import CoreML
import CoreImage
import CoreVideo
import CoreGraphics


struct LiveFretboardResult {
    let detections: [FretDetection]

    // Bounding boxes normalized to the original
    // unrotated camera frame, with top-left origin.
    let cameraBoxes: [CGRect]
}


final class LiveFretboardDetector {

    // MARK: - Properties

    private let model: MLModel
    private let context = CIContext()
    private let decoder = FretboardDetectionDecoder()

    // MARK: - Initialize Model

    init() throws {

        guard let modelURL = Bundle.main.url(
            forResource: "guitartutor_frets",
            withExtension: "mlmodelc"
        ) else {
            throw NSError(
                domain: "LiveFretboardDetector",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Core ML model not found."
                ]
            )
        }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all

        model = try MLModel(
            contentsOf: modelURL,
            configuration: configuration
        )

        print("Live Core ML fret detector loaded!")
    }

    // MARK: - Detect Frets

    
    func detect(
        pixelBuffer: CVPixelBuffer,
        rotationDegrees: Int = 0
    ) throws -> [FretDetection] {

        let preparedBuffer = try prepareInput(
            pixelBuffer,
            rotationDegrees: rotationDegrees
        )

        let input = try MLDictionaryFeatureProvider(
            dictionary: [
                "image": MLFeatureValue(
                    pixelBuffer: preparedBuffer
                )
            ]
        )

        let output = try model.prediction(
            from: input
        )

        guard let detectionArray = output.featureValue(
            for: "var_1559"
        )?.multiArrayValue else {

            throw NSError(
                domain: "LiveFretboardDetector",
                code: 2,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Detection output missing."
                ]
            )
        }

        return decoder.decode(detectionArray)
    }

    
    func detectWithCameraBoxes(
        pixelBuffer: CVPixelBuffer,
        rotationDegrees: Int
    ) throws -> LiveFretboardResult {

        let detections = try detect(
            pixelBuffer: pixelBuffer,
            rotationDegrees: rotationDegrees
        )

        let sourceSize = CGSize(
            width: CVPixelBufferGetWidth(pixelBuffer),
            height: CVPixelBufferGetHeight(pixelBuffer)
        )

        let boxes = detections.map { detection in
            cameraBox(
                from: detection.boundingBox,
                sourceSize: sourceSize,
                rotationDegrees: rotationDegrees
            ) ?? .zero
        }

        return LiveFretboardResult(
            detections: detections,
            cameraBoxes: boxes
        )
    }
    
    // MARK: - Prepare Camera Frame

    private func prepareInput(
        _ pixelBuffer: CVPixelBuffer,
        rotationDegrees: Int
    ) throws -> CVPixelBuffer {

        let targetSize = 640

        var outputBuffer: CVPixelBuffer?

        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]

        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            targetSize,
            targetSize,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &outputBuffer
        )

        guard status == kCVReturnSuccess,
              let outputBuffer else {

            throw NSError(
                domain: "LiveFretboardDetector",
                code: 3,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Could not create input buffer."
                ]
            )
        }

        
        
        // MARK: - Prepare Image Orientation

        // Get the original camera frame.
        let source = CIImage(
            cvPixelBuffer: pixelBuffer
        )

        // Rotate the image for Core ML.
        let rotated: CIImage

        switch rotationDegrees {

        case 90:
            rotated = source.oriented(.right)

        case -90:
            rotated = source.oriented(.left)

        case 180:
            rotated = source.oriented(.down)

        default:
            rotated = source
        }

        // MARK: - Normalize Image Position

        // Ensure the image starts at (0, 0).
        // Rotation can change the image extent.
        let normalized = rotated.transformed(
            by: CGAffineTransform(
                translationX: -rotated.extent.minX,
                y: -rotated.extent.minY
            )
        )

        // MARK: - Calculate Letterbox Dimensions

        let sourceWidth = normalized.extent.width
        let sourceHeight = normalized.extent.height

        guard sourceWidth > 0,
              sourceHeight > 0 else {
            throw NSError(
                domain: "LiveFretboardDetector",
                code: 4,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Invalid camera frame dimensions."
                ]
            )
        }

        let scale = min(
            CGFloat(targetSize) / sourceWidth,
            CGFloat(targetSize) / sourceHeight
        )

        let scaledWidth = sourceWidth * scale
        let scaledHeight = sourceHeight * scale

        let offsetX = (
            CGFloat(targetSize) - scaledWidth
        ) / 2

        let offsetY = (
            CGFloat(targetSize) - scaledHeight
        ) / 2



        let scaled = normalized.transformed(
            by: CGAffineTransform(
                scaleX: scale,
                y: scale
            )
        )

        let positioned = scaled.transformed(
            by: CGAffineTransform(
                translationX: offsetX,
                y: offsetY
            )
        )

        let background = CIImage(
            color: CIColor(
                red: 114.0 / 255.0,
                green: 114.0 / 255.0,
                blue: 114.0 / 255.0
            )
        )
        .cropped(
            to: CGRect(
                x: 0,
                y: 0,
                width: targetSize,
                height: targetSize
            )
        )

        let finalImage = positioned.composited(
            over: background
        )

        context.render(
            finalImage,
            to: outputBuffer
        )

        return outputBuffer
    }
    
    // MARK: - Convert Model Boxes to Camera Coordinates

    private func cameraBox(
        from modelBox: CGRect,
        sourceSize: CGSize,
        rotationDegrees: Int
    ) -> CGRect? {

        let width = sourceSize.width
        let height = sourceSize.height

        guard width > 0, height > 0 else {
            return nil
        }

        let rotatedWidth: CGFloat =
            abs(rotationDegrees) == 90 ? height : width

        let rotatedHeight: CGFloat =
            abs(rotationDegrees) == 90 ? width : height

        let scale = min(
            640 / rotatedWidth,
            640 / rotatedHeight
        )

        let offsetX = (640 - rotatedWidth * scale) / 2
        let offsetY = (640 - rotatedHeight * scale) / 2

        // Convert each corner separately so the result
        // also works when the image is rotated.
        let corners = [
            CGPoint(x: modelBox.minX, y: modelBox.minY),
            CGPoint(x: modelBox.maxX, y: modelBox.minY),
            CGPoint(x: modelBox.maxX, y: modelBox.maxY),
            CGPoint(x: modelBox.minX, y: modelBox.maxY)
        ]

        let converted = corners.map { point -> CGPoint in

            let x = (point.x - offsetX) / scale
            let y = (point.y - offsetY) / scale

            let sourcePoint: CGPoint

            switch rotationDegrees {

            case 90:
                sourcePoint = CGPoint(
                    x: y,
                    y: height - x
                )

            case -90:
                sourcePoint = CGPoint(
                    x: width - y,
                    y: x
                )

            case 180:
                sourcePoint = CGPoint(
                    x: width - x,
                    y: height - y
                )

            default:
                sourcePoint = CGPoint(x: x, y: y)
            }

            return CGPoint(
                x: sourcePoint.x / width,
                y: sourcePoint.y / height
            )
        }

        guard let minX = converted.map(\.x).min(),
              let maxX = converted.map(\.x).max(),
              let minY = converted.map(\.y).min(),
              let maxY = converted.map(\.y).max() else {
            return nil
        }

        // Clip the rectangle to the camera image.
        let left = max(0, min(1, minX))
        let right = max(0, min(1, maxX))
        let top = max(0, min(1, minY))
        let bottom = max(0, min(1, maxY))

        guard right > left, bottom > top else {
            return nil
        }

        return CGRect(
            x: left,
            y: top,
            width: right - left,
            height: bottom - top
        )
    }

}
