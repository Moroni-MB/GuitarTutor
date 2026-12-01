//
//  CoreMLModelValidator.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 11/30/26.
//

 
import Foundation
import CoreML
import CoreImage
import CoreVideo
import UIKit

final class CoreMLModelValidator {

    private let model: MLModel
    private let context = CIContext()

    init() throws {

        guard let modelURL = Bundle.main.url(
            forResource: "guitartutor_frets",
            withExtension: "mlmodelc"
        ) else {
            throw NSError(
                domain: "CoreMLValidator",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Compiled Core ML model not found."
                ]
            )
        }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all

        model = try MLModel(
            contentsOf: modelURL,
            configuration: configuration
        )

        print("Core ML model loaded successfully!")
    }

    // MARK: - Test a Saved Photograph

    func testImage(named imageName: String) throws {

        guard let image = UIImage(named: imageName),
              let cgImage = image.cgImage else {
            throw NSError(
                domain: "CoreMLValidator",
                code: 2,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Test image not found."
                ]
            )
        }

        let pixelBuffer = try makePixelBuffer(
            from: cgImage
        )

        try validate(pixelBuffer: pixelBuffer)
    }
    
    
    // MARK: - Generate Annotated Test Image

    func annotatedImage(
        named imageName: String
    ) throws -> UIImage {

        guard let image = UIImage(named: imageName),
              let cgImage = image.cgImage else {

            throw NSError(
                domain: "CoreMLValidator",
                code: 4,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Could not load test image."
                ]
            )
        }

        // Prepare the same 640 x 640 input used by Core ML.
        let pixelBuffer = try makePixelBuffer(
            from: cgImage
        )

        let input = try MLDictionaryFeatureProvider(
            dictionary: [
                "image": MLFeatureValue(
                    pixelBuffer: pixelBuffer
                )
            ]
        )

        // Run the model.
        let output = try model.prediction(from: input)

        guard let detectionArray = output.featureValue(
            for: "var_1559"
        )?.multiArrayValue else {

            throw NSError(
                domain: "CoreMLValidator",
                code: 5,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Detection tensor not found."
                ]
            )
        }

        // Decode model predictions.
        let decoder = FretboardDetectionDecoder()

        let detections = decoder.decode(detectionArray)

        // Convert the processed pixel buffer into an image.
        let processedImage = CIImage(
            cvPixelBuffer: pixelBuffer
        )

        guard let processedCGImage =
            context.createCGImage(
                processedImage,
                from: processedImage.extent
            ) else {

            throw NSError(
                domain: "CoreMLValidator",
                code: 6,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Could not create processed image."
                ]
            )
        }

        let displayImage = UIImage(
            cgImage: processedCGImage
        )

        // Draw bounding boxes.
        return FretboardDetectionVisualizer.draw(
            on: displayImage,
            detections: detections
        )
    }


    // MARK: - Prepare Model Input

    private func makePixelBuffer(
        from cgImage: CGImage
    ) throws -> CVPixelBuffer {

        let width = 640
        let height = 640

        var optionalBuffer: CVPixelBuffer?

        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String:
                true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String:
                true,
            kCVPixelBufferIOSurfacePropertiesKey as String:
                [:]
        ]

        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &optionalBuffer
        )

        guard status == kCVReturnSuccess,
              let pixelBuffer = optionalBuffer else {
            throw NSError(
                domain: "CoreMLValidator",
                code: 3,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Could not create pixel buffer."
                ]
            )
        }

        let inputImage = CIImage(cgImage: cgImage)

        let scaleX = CGFloat(width) /
            CGFloat(cgImage.width)

        let scaleY = CGFloat(height) /
            CGFloat(cgImage.height)

        // Initial test: stretch to 640 x 640.
        let resized = inputImage.transformed(
            by: CGAffineTransform(
                scaleX: scaleX,
                y: scaleY
            )
        )

        context.render(
            resized,
            to: pixelBuffer
        )

        return pixelBuffer
    }

    // MARK: - Run Inference and Benchmark
    
    func validate(pixelBuffer: CVPixelBuffer) throws {

            // Create the input for our Core ML model.
            let input = try MLDictionaryFeatureProvider(
                dictionary: [
                    "image": MLFeatureValue(
                        pixelBuffer: pixelBuffer
                    )
                ]
            )

            print("=== CORE ML BENCHMARK ===")

            // MARK: Step 1 - Warm Up

            print("Warming up model...")

            for _ in 0..<2 {
                _ = try model.prediction(from: input)
            }

            print("Warm-up complete.")

            // MARK: Step 2 - Measure Inference

            var inferenceTimes: [Double] = []

            for iteration in 1...10 {

                let start = CFAbsoluteTimeGetCurrent()

                _ = try model.prediction(from: input)

                let elapsed =
                    CFAbsoluteTimeGetCurrent() - start

                inferenceTimes.append(elapsed)

                print(
                    "Prediction \(iteration):",
                    String(format: "%.3f", elapsed),
                    "seconds"
                )
            }

            // MARK: Step 3 - Calculate Statistics

            let average =
                inferenceTimes.reduce(0, +) /
                Double(inferenceTimes.count)

            let sortedTimes = inferenceTimes.sorted()

            let median = (
                sortedTimes[4] + sortedTimes[5]
            ) / 2

            let minimum = inferenceTimes.min() ?? 0
            let maximum = inferenceTimes.max() ?? 0

            print("\n=== PERFORMANCE RESULTS ===")

            print(
                "Average inference:",
                String(format: "%.3f", average),
                "seconds"
            )

            print(
                "Median inference:",
                String(format: "%.3f", median),
                "seconds"
            )

            print(
                "Minimum inference:",
                String(format: "%.3f", minimum),
                "seconds"
            )

            print(
                "Maximum inference:",
                String(format: "%.3f", maximum),
                "seconds"
            )

            // MARK: Step 4 - Inspect Model Outputs

            let output = try model.prediction(from: input)

            print("\n=== MODEL OUTPUTS ===")

            for name in output.featureNames.sorted() {

                guard let feature = output.featureValue(
                    for: name
                ) else {
                    continue
                }

                print("Output:", name)

                if let array = feature.multiArrayValue {

                    print("Shape:", array.shape)

                    print(
                        "Data type:",
                        array.dataType.rawValue
                    )

                    print(
                        "Element count:",
                        array.count
                    )
                    
                    if name == "var_1559",
                       let array = feature.multiArrayValue {

                        inspectDetections(array)
                    }
                }
            }
            // MARK: - Decode Fret Predictions

            print("\n=== DECODED FRET PREDICTIONS ===")

            guard let detectionArray = output.featureValue(
                for: "var_1559"
            )?.multiArrayValue else {

                print("Detection output not found.")
                return
            }

            let decoder = FretboardDetectionDecoder()

            let detections = decoder.decode(detectionArray)

            print("Detections after NMS:", detections.count)

            for detection in detections {

                print(
                    "\(detection.className):",
                    String(
                        format: "%.2f",
                        detection.confidence
                    ),
                    "Box:",
                    detection.boundingBox
                )
            }


            print("\n=== TEST COMPLETE ===")
        }
    
    
    // MARK: - Inspect Raw Detection Values

    private func inspectDetections(
        _ array: MLMultiArray
    ) {
        guard array.shape.map(\.intValue) == [1, 300, 38]
        else {
            print("Unexpected detection tensor shape.")
            return
        }

        print("\n=== RAW DETECTION INSPECTION ===")
        print("Shape:", array.shape)
        print("Strides:", array.strides)

        // Read using the actual MLMultiArray strides.
        // This works even if the tensor is not contiguous.
        func value(
            candidate: Int,
            feature: Int
        ) -> Double {
            let offset =
                candidate * array.strides[1].intValue +
                feature * array.strides[2].intValue

            switch array.dataType {
            case .float32:
                let pointer = array.dataPointer
                    .assumingMemoryBound(to: Float.self)
                return Double(pointer[offset])

            case .float16:
                let pointer = array.dataPointer
                    .assumingMemoryBound(to: Float16.self)
                return Double(pointer[offset])

            case .double:
                let pointer = array.dataPointer
                    .assumingMemoryBound(to: Double.self)
                return pointer[offset]

            default:
                return array[
                    [0, candidate, feature] as [NSNumber]
                ].doubleValue
            }
        }

        // Print the first five candidate rows.
        for candidate in 0..<5 {
            let values = (0..<8).map { feature in
                String(
                    format: "%.4f",
                    value(
                        candidate: candidate,
                        feature: feature
                    )
                )
            }

            print(
                "Candidate \(candidate):",
                values.joined(separator: ", ")
            )
        }

        // Inspect possible class and score fields.
        for feature in 0..<6 {
            let values = (0..<300).map {
                value(candidate: $0, feature: feature)
            }

            let minimum = values.min() ?? 0
            let maximum = values.max() ?? 0

            print(
                "Feature \(feature):",
                "min = \(minimum),",
                "max = \(maximum)"
            )
        }
    }

}

