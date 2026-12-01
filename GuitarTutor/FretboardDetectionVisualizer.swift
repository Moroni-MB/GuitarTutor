//
//  FretboardDetectionVisualizer.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/1/26.
//


import UIKit
import CoreGraphics

struct FretboardDetectionVisualizer {

    static func draw(
        on image: UIImage,
        detections: [FretDetection]
    ) -> UIImage {

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let renderer = UIGraphicsImageRenderer(
            size: image.size,
            format: format
        )

        return renderer.image { context in

            // Draw the image analyzed by Core ML.
            image.draw(
                in: CGRect(
                    origin: .zero,
                    size: image.size
                )
            )

            let cgContext = context.cgContext

            let scaleX = image.size.width / 640
            let scaleY = image.size.height / 640

            for detection in detections {

                let isHand =
                    detection.className == "hand"

                let color: UIColor = isHand
                    ? .systemOrange
                    : .systemGreen

                let box = CGRect(
                    x: detection.boundingBox.minX * scaleX,
                    y: detection.boundingBox.minY * scaleY,
                    width: detection.boundingBox.width * scaleX,
                    height: detection.boundingBox.height * scaleY
                )

                cgContext.setStrokeColor(color.cgColor)
                cgContext.setLineWidth(2)
                cgContext.stroke(box)

                let label = String(
                    format: "%@ %.0f%%",
                    detection.className,
                    detection.confidence * 100
                )

                let attributes: [
                    NSAttributedString.Key: Any
                ] = [
                    .font: UIFont.boldSystemFont(
                        ofSize: 12
                    ),
                    .foregroundColor: UIColor.white,
                    .backgroundColor: color
                ]

                let labelPoint = CGPoint(
                    x: box.minX,
                    y: max(0, box.minY - 16)
                )

                label.draw(
                    at: labelPoint,
                    withAttributes: attributes
                )
            }
        }
    }
}
