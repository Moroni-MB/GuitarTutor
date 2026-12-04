//
//  FretboardReferenceCalibration.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/2/26.
//


import CoreGraphics
import Foundation

struct FretboardReferenceCalibration {
    // Both positions are normalized to the original photo.
    var nutPosition: CGPoint
    var knownFretPosition: CGPoint
    var knownFretNumber: Int
}

// Converts a reference point from the original photograph
// to the 640 x 640 letterboxed model image.
struct FretboardReferenceMapper {

    static func modelPoint(
        from point: CGPoint,
        imageSize: CGSize,
        cropRegion: CGRect,
        isCropped: Bool
    ) -> CGPoint? {

        guard imageSize.width > 0,
              imageSize.height > 0 else {
            return nil
        }

        let region = isCropped
            ? cropRegion
            : CGRect(x: 0, y: 0, width: 1, height: 1)

        guard region.width > 0,
              region.height > 0 else {
            return nil
        }

        // Position relative to the selected source region.
        let localX = (point.x - region.minX) / region.width
        let localY = (point.y - region.minY) / region.height

        // The initial implementation requires both
        // reference points to lie inside the crop.
        guard (0...1).contains(localX),
              (0...1).contains(localY) else {
            return nil
        }

        let sourceWidth = imageSize.width * region.width
        let sourceHeight = imageSize.height * region.height

        let scale = min(
            640 / sourceWidth,
            640 / sourceHeight
        )

        let scaledWidth = sourceWidth * scale
        let scaledHeight = sourceHeight * scale

        let offsetX = (640 - scaledWidth) / 2
        let offsetY = (640 - scaledHeight) / 2

        return CGPoint(
            x: offsetX + localX * scaledWidth,
            y: offsetY + localY * scaledHeight
        )
    }
}
