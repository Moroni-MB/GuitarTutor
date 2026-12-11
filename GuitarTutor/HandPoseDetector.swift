import Foundation
import Vision
import CoreVideo
import ImageIO

struct HandLandmark: Identifiable {
    let id: String
    let x: CGFloat
    let y: CGFloat
    let confidence: Float
}

final class HandPoseDetector {
    private let request = VNDetectHumanHandPoseRequest()

    init() {
        request.maximumHandCount = 2
    }

    func detect(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .up
    ) -> [HandPoseCandidate] {
        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: orientation,
            options: [:]
        )

        do {
            try handler.perform([request])

            return (request.results ?? []).enumerated().compactMap {
                index, observation in
                guard let points = try? observation.recognizedPoints(.all) else {
                    return nil
                }

                let landmarks = points.compactMap { name, point -> HandLandmark? in
                    guard point.confidence > 0.4 else { return nil }
                    return HandLandmark(
                        id: String(describing: name),
                        x: point.location.x,
                        y: point.location.y,
                        confidence: point.confidence
                    )
                }

                guard !landmarks.isEmpty else { return nil }
                return HandPoseCandidate(id: index, landmarks: landmarks)
            }
        } catch {
            print("Vision hand detection error: \(error)")
            return []
        }
    }
}
