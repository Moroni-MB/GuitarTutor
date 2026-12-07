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

    // MARK: - Properties

    private let model: MLModel

    private let context = CIContext()

    // MARK: - Image Mode

    enum ImageMode {

        case fullImage

        case fretboardCrop

    }

    // MARK: - Visualization Mode

    enum VisualizationMode {

        case boundingBoxes

        case segmentationMasks

        case geometricNumbers

    }

    // MARK: - Initialize Core ML Model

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

        image: UIImage,

        cropRegion: CGRect,

        nutOnRight: Bool,

        referenceCalibration: FretboardReferenceCalibration? = nil,

        mode: ImageMode,

        visualization: VisualizationMode = .boundingBoxes

    ) throws -> UIImage {

        // Normalize the photo orientation before cropping.

        // This is important for images from the photo library.

        let format = UIGraphicsImageRendererFormat()

        format.scale = 1

        let renderer = UIGraphicsImageRenderer(

            size: image.size,

            format: format

        )

        let normalizedImage = renderer.image { _ in

            image.draw(

                in: CGRect(origin: .zero, size: image.size)

            )

        }

        guard let cgImage = normalizedImage.cgImage else {

            throw NSError(

                domain: "CoreMLValidator",

                code: 4,

                userInfo: [

                    NSLocalizedDescriptionKey:

                        "Could not prepare selected photograph."

                ]

            )

        }

        let selectedImage: CGImage

        switch mode {

        case .fullImage:

            selectedImage = cgImage

        case .fretboardCrop:

            let roi = cropRegion.standardized

            guard roi.width > 0,

                  roi.height > 0,

                  roi.minX >= 0,

                  roi.minY >= 0,

                  roi.maxX <= 1,

                  roi.maxY <= 1 else {

                throw NSError(

                    domain: "CoreMLValidator",

                    code: 5,

                    userInfo: [

                        NSLocalizedDescriptionKey:

                            "Invalid fretboard crop."

                    ]

                )

            }

            let cropRect = CGRect(

                x: roi.minX * CGFloat(cgImage.width),

                y: roi.minY * CGFloat(cgImage.height),

                width: roi.width * CGFloat(cgImage.width),

                height: roi.height * CGFloat(cgImage.height)

            ).integral

            guard let cropped = cgImage.cropping(

                to: cropRect

            ) else {

                throw NSError(

                    domain: "CoreMLValidator",

                    code: 5,

                    userInfo: [

                        NSLocalizedDescriptionKey:

                            "Could not crop fretboard."

                    ]

                )

            }

            selectedImage = cropped

        }

        // Resize selected image to model input.

        let pixelBuffer = try makePixelBuffer(

            from: selectedImage

        )

        let input = try MLDictionaryFeatureProvider(

            dictionary: [

                "image": MLFeatureValue(

                    pixelBuffer: pixelBuffer

                )

            ]

        )

        // Run Core ML inference.

        let output = try model.prediction(

            from: input

        )

        guard let detectionArray = output.featureValue(

            for: "var_1559"

        )?.multiArrayValue else {

            throw NSError(

                domain: "CoreMLValidator",

                code: 6,

                userInfo: [

                    NSLocalizedDescriptionKey:

                        "Detection output not found."

                ]

            )

        }

        let decoder = FretboardDetectionDecoder()
        let detections = decoder.decode(detectionArray)
        
        
        print("\n=== CORE ML COMPARISON RESULTS ===")

        print("Total detections:", detections.count)

        for detection in detections {

            let box = detection.boundingBox

            print(
                detection.className,
                "| confidence:",
                String(
                    format: "%.4f",
                    detection.confidence
                ),
                "| x1:",
                String(format: "%.2f", Double(box.minX)),
                "| y1:",
                String(format: "%.2f", Double(box.minY)),
                "| x2:",
                String(format: "%.2f", Double(box.maxX)),
                "| y2:",
                String(format: "%.2f", Double(box.maxY))
            )
        }


        let geometryAnalyzer = FretboardGeometryAnalyzer(

            nutOnRight: nutOnRight

        )

        let geometry = geometryAnalyzer.analyze(

            detections: detections

        )

        let spacingWarnings = geometryAnalyzer.validateSpacing(

            geometry: geometry

        )

        print("\n=== FRET SPACING VALIDATION ===")

        if spacingWarnings.isEmpty {

            print("No suspicious spacing ratios detected.")

        } else {

            print(

                "Potential spacing issues:",

                spacingWarnings.count

            )

            for warning in spacingWarnings {

                print(

                    "Between geometric frets",

                    warning.fromFret,

                    "and",

                    warning.toFret

                )

                print(

                    "Measured ratio:",

                    String(

                        format: "%.4f",

                        Double(warning.measuredRatio)

                    )

                )

                print(

                    "Expected ratio:",

                    String(

                        format: "%.4f",

                        Double(warning.expectedRatio)

                    )

                )

                print(warning.message)

            }

        }

print("\n=== GEOMETRIC FRET ANALYSIS ===")

        print(

            "Estimated neck angle:",

            String(

                format: "%.2f",

                Double(geometry.neckAngleDegrees)

            ),

            "degrees"

        )

        for fret in geometry.frets {

            let spacing = fret.distanceFromPrevious.map {

                String(format: "%.2f", Double($0))

            } ?? "N/A"

            print(

                "Geometric fret \(fret.number)",

                "| Predicted: \(fret.detection.className)",

                "| Confidence:",

                String(

                    format: "%.2f",

                    fret.detection.confidence

                ),

                "| Spacing: \(spacing)"

            )

        }

        print("Spacing ratios:")

        for ratio in geometry.spacingRatios {

            print(String(format: "%.4f", Double(ratio)))

        }

        print("\n=== CROP DIAGNOSTICS ===")

        let modeName = mode == .fullImage

            ? "Full Image"

            : "Fretboard Crop"

        print("Mode:", modeName)

        print("Detections above 25%:", detections.count)

        // Inspect confidence scores before NMS.

        let scores = (0..<300).map { index in

            detectionArray[

                [0, index, 4] as [NSNumber]

            ].floatValue

        }

        let sortedScores = scores.sorted(by: >)

        print("Top 10 confidence scores:")

        for score in sortedScores.prefix(10) {

            print(String(format: "%.4f", score))

        }

        print(

            mode == .fullImage

                ? "Full image detections: \(detections.count)"

                : "Cropped image detections: \(detections.count)"

        )

        // Convert the processed input back to UIImage.

        let processedImage = CIImage(

            cvPixelBuffer: pixelBuffer

        )

        guard let processedCGImage = context.createCGImage(

            processedImage,

            from: processedImage.extent

        ) else {

            throw NSError(

                domain: "CoreMLValidator",

                code: 7,

                userInfo: [

                    NSLocalizedDescriptionKey:

                        "Could not create processed image."

                ]

            )

        }

        let displayImage = UIImage(

            cgImage: processedCGImage

        )

        switch visualization {

        case .boundingBoxes:

            return FretboardDetectionVisualizer.draw(

                on: displayImage,

                detections: detections

            )

        case .segmentationMasks:

            guard let prototypeArray = output.featureValue(

                for: "var_1635"

            )?.multiArrayValue else {

                throw NSError(

                    domain: "CoreMLValidator",

                    code: 8,

                    userInfo: [

                        NSLocalizedDescriptionKey:

                            "Segmentation prototypes not found."

                    ]

                )

            }

            let segmentationDecoder =

                FretboardSegmentationDecoder()

            let masks = segmentationDecoder.decode(

                detections: detections,

                prototypes: prototypeArray

            )

            print("Segmentation masks:", masks.count)

            return FretboardDetectionVisualizer.drawMasks(

                on: displayImage,

                masks: masks

            )

        case .geometricNumbers:

            // Restore the original geometric labeling.
            // Manual reference calibration is not applied.
            print("\n=== GEOMETRIC VISUALIZATION ===")
            print("Numbered frets:", geometry.frets.count)

            return FretboardDetectionVisualizer.drawGeometry(
                on: displayImage,
                geometry: geometry
            )
        }
    }

    // MARK: - Prepare Model Input

    private func makePixelBuffer(

        from cgImage: CGImage

    ) throws -> CVPixelBuffer {

        let targetWidth = 640

        let targetHeight = 640

        var optionalBuffer: CVPixelBuffer?

        let attributes: [String: Any] = [

            kCVPixelBufferCGImageCompatibilityKey as String: true,

            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,

            kCVPixelBufferIOSurfacePropertiesKey as String: [:]

        ]

        let status = CVPixelBufferCreate(

            kCFAllocatorDefault,

            targetWidth,

            targetHeight,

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

        let imageWidth = CGFloat(cgImage.width)

        let imageHeight = CGFloat(cgImage.height)

        // Preserve the original aspect ratio.

        let scale = min(

            CGFloat(targetWidth) / imageWidth,

            CGFloat(targetHeight) / imageHeight

        )

        let scaledWidth = imageWidth * scale

        let scaledHeight = imageHeight * scale

        let offsetX = (

            CGFloat(targetWidth) - scaledWidth

        ) / 2

        let offsetY = (

            CGFloat(targetHeight) - scaledHeight

        ) / 2

        let source = CIImage(cgImage: cgImage)

        let scaled = source.transformed(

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

        // Match Ultralytics' approximate gray padding.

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

                width: targetWidth,

                height: targetHeight

            )

        )

        let finalImage = positioned.composited(

            over: background

        )

        context.render(

            finalImage,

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
