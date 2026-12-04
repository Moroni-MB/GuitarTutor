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
    
    
    // MARK: - Draw Segmentation Masks

    static func drawMasks(
        on image: UIImage,
        masks: [FretSegmentationMask]
    ) -> UIImage {

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let renderer = UIGraphicsImageRenderer(
            size: image.size,
            format: format
        )

        return renderer.image { rendererContext in

            image.draw(
                in: CGRect(
                    origin: .zero,
                    size: image.size
                )
            )

            for mask in masks {

                let isHand =
                    mask.detection.className == "hand"

                let color: UIColor = isHand
                    ? .systemOrange
                    : .systemGreen

                // Build a transparent 160x160 overlay.
                let maskRenderer = UIGraphicsImageRenderer(
                    size: CGSize(
                        width: mask.width,
                        height: mask.height
                    ),
                    format: format
                )

                let maskImage = maskRenderer.image { context in

                    let cgContext = context.cgContext
                    cgContext.setFillColor(
                        color.withAlphaComponent(0.40).cgColor
                    )

                    // Draw horizontal runs rather than
                    // thousands of separate rectangles.
                    for y in 0..<mask.height {

                        var x = 0

                        while x < mask.width {

                            if mask.pixels[y * mask.width + x] == 0 {
                                x += 1
                                continue
                            }

                            let startX = x

                            while x < mask.width &&
                                mask.pixels[y * mask.width + x] != 0 {
                                x += 1
                            }

                            cgContext.fill(
                                CGRect(
                                    x: startX,
                                    y: y,
                                    width: x - startX,
                                    height: 1
                                )
                            )
                        }
                    }
                }

                maskImage.draw(
                    in: CGRect(
                        origin: .zero,
                        size: image.size
                    )
                )

                // Draw a thin bounding box for reference.
                let box = mask.detection.boundingBox

                let scaleX = image.size.width / 640
                let scaleY = image.size.height / 640

                let displayBox = CGRect(
                    x: box.minX * scaleX,
                    y: box.minY * scaleY,
                    width: box.width * scaleX,
                    height: box.height * scaleY
                )

                let path = UIBezierPath(rect: displayBox)
                path.lineWidth = 1

                color.setStroke()
                path.stroke()
            }
        }
    }

    
    // MARK: - Draw Geometric Fret Numbers

    static func drawGeometry(
        on image: UIImage,
        geometry: FretboardGeometryResult
    ) -> UIImage {

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let renderer = UIGraphicsImageRenderer(
            size: image.size,
            format: format
        )

        return renderer.image { rendererContext in

            image.draw(
                in: CGRect(
                    origin: .zero,
                    size: image.size
                )
            )

            let context = rendererContext.cgContext

            let scaleX = image.size.width / 640
            let scaleY = image.size.height / 640

            // MARK: Draw Neck Centerline

            if let first = geometry.frets.first,
               let last = geometry.frets.last {

                let start = CGPoint(
                    x: first.center.x * scaleX,
                    y: first.center.y * scaleY
                )

                let end = CGPoint(
                    x: last.center.x * scaleX,
                    y: last.center.y * scaleY
                )

                context.setStrokeColor(
                    UIColor.systemYellow.cgColor
                )

                context.setLineWidth(2)
                context.setLineDash(
                    phase: 0,
                    lengths: [6, 4]
                )

                context.move(to: start)
                context.addLine(to: end)
                context.strokePath()

                context.setLineDash(
                    phase: 0,
                    lengths: []
                )
            }

            // MARK: Draw Numbered Fret Markers

            for fret in geometry.frets {

                let center = CGPoint(
                    x: fret.center.x * scaleX,
                    y: fret.center.y * scaleY
                )

                let radius: CGFloat = 11

                let circle = CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )

                context.setFillColor(
                    UIColor.systemGreen.cgColor
                )

                context.fillEllipse(in: circle)

                context.setStrokeColor(
                    UIColor.white.cgColor
                )

                context.setLineWidth(1)
                context.strokeEllipse(in: circle)

                let number = "\(fret.number)" as NSString

                let attributes: [
                    NSAttributedString.Key: Any
                ] = [
                    .font: UIFont.boldSystemFont(
                        ofSize: 12
                    ),
                    .foregroundColor: UIColor.white
                ]

                let textSize = number.size(
                    withAttributes: attributes
                )

                let textPoint = CGPoint(
                    x: center.x - textSize.width / 2,
                    y: center.y - textSize.height / 2
                )

                number.draw(
                    at: textPoint,
                    withAttributes: attributes
                )
            }

            // MARK: Draw Angle Label

            let angleText = String(
                format: "Neck angle: %.2f°",
                Double(geometry.neckAngleDegrees)
            )

            let labelAttributes: [
                NSAttributedString.Key: Any
            ] = [
                .font: UIFont.boldSystemFont(
                    ofSize: 14
                ),
                .foregroundColor: UIColor.systemYellow,
                .backgroundColor: UIColor.black
                    .withAlphaComponent(0.65)
            ]

            angleText.draw(
                at: CGPoint(x: 12, y: 12),
                withAttributes: labelAttributes
            )
        }
    }

}
