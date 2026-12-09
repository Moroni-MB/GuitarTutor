//
//  CameraPreview.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 11/5/26.
//


import SwiftUI
import AVFoundation
import UIKit

final class CameraPreviewUIView: UIView {
    private let trackingLayer = CAShapeLayer()
    private let calibrationRegionLayer = CAShapeLayer()
    private var currentTrackedRect: CGRect?
    
    private let fretBoxLayer = CAShapeLayer()
    private let handBoxLayer = CAShapeLayer()
    
    private let mappedFretLayer = CAShapeLayer()
    private var currentTrackedFretboardMap: CalibratedFretboardMap?
    
    private var fretNumberLayers: [CATextLayer] = []


    private var currentCameraBoxes: [CGRect] = []
    private var currentFretDetections: [FretDetection] = []

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    private let landmarkLayer = CAShapeLayer()
    private var currentLandmarks: [HandLandmark] = []

    override init(frame: CGRect) {
        super.init(frame: frame)

        previewLayer.videoGravity = .resizeAspectFill

        landmarkLayer.fillColor = UIColor.systemGreen.cgColor
        landmarkLayer.strokeColor = UIColor.white.cgColor
        landmarkLayer.lineWidth = 1

        previewLayer.addSublayer(landmarkLayer)
        
        trackingLayer.strokeColor = UIColor.systemYellow.cgColor
        trackingLayer.fillColor = UIColor.clear.cgColor
        trackingLayer.lineWidth = 3

        previewLayer.addSublayer(trackingLayer)
        
        calibrationRegionLayer.strokeColor =
            UIColor.systemPurple.cgColor

        calibrationRegionLayer.fillColor =
            UIColor.clear.cgColor

        calibrationRegionLayer.lineWidth = 2
        calibrationRegionLayer.lineDashPattern = [6, 4]

        previewLayer.addSublayer(calibrationRegionLayer)

        
        // Green boxes for Core ML fret regions.
        fretBoxLayer.strokeColor = UIColor.systemGreen.cgColor
        fretBoxLayer.fillColor = UIColor.clear.cgColor
        fretBoxLayer.lineWidth = 2

        // Blue boxes for Core ML hand detections.
        handBoxLayer.strokeColor = UIColor.systemBlue.cgColor
        handBoxLayer.fillColor = UIColor.clear.cgColor
        handBoxLayer.lineWidth = 2

        previewLayer.addSublayer(fretBoxLayer)
        previewLayer.addSublayer(handBoxLayer)
        
        // Orange markers for saved fret positions.
        mappedFretLayer.fillColor = UIColor.systemOrange.cgColor
        mappedFretLayer.strokeColor = UIColor.white.cgColor
        mappedFretLayer.lineWidth = 1.5

        previewLayer.addSublayer(mappedFretLayer)

    }
    
    
    func updateTrackedRect(_ rect: CGRect?) {
        currentTrackedRect = rect
        drawTrackedRect()
    }

    
    // MARK: - Draw Original Calibration Region

    func updateCalibrationRegion(
        _ map: CalibratedFretboardMap?
    ) {

        guard let map else {
            calibrationRegionLayer.path = nil
            return
        }

        let region = map.neckRegion

        let topLeft = previewLayer.layerPointConverted(
            fromCaptureDevicePoint: CGPoint(
                x: region.minX,
                y: region.minY
            )
        )

        let bottomRight = previewLayer.layerPointConverted(
            fromCaptureDevicePoint: CGPoint(
                x: region.maxX,
                y: region.maxY
            )
        )

        let rect = CGRect(
            x: min(topLeft.x, bottomRight.x),
            y: min(topLeft.y, bottomRight.y),
            width: abs(bottomRight.x - topLeft.x),
            height: abs(bottomRight.y - topLeft.y)
        )

        calibrationRegionLayer.frame = previewLayer.bounds
        calibrationRegionLayer.path =
            UIBezierPath(rect: rect).cgPath
    }

    
    private func drawTrackedRect() {

        guard let rect = currentTrackedRect else {
            trackingLayer.path = nil
            return
        }

        // The rectangle must be in normalized
        // camera coordinates with a top-left origin.

        let topLeft = previewLayer.layerPointConverted(
            fromCaptureDevicePoint: CGPoint(
                x: rect.minX,
                y: rect.minY
            )
        )

        let bottomRight = previewLayer.layerPointConverted(
            fromCaptureDevicePoint: CGPoint(
                x: rect.maxX,
                y: rect.maxY
            )
        )

        let displayRect = CGRect(
            x: min(topLeft.x, bottomRight.x),
            y: min(topLeft.y, bottomRight.y),
            width: abs(bottomRight.x - topLeft.x),
            height: abs(bottomRight.y - topLeft.y)
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        trackingLayer.frame = previewLayer.bounds
        trackingLayer.path =
            UIBezierPath(rect: displayRect).cgPath

        CATransaction.commit()
    }


    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configurePreview() {
        guard let connection = previewLayer.connection else {
            return
        }

        if connection.isVideoRotationAngleSupported(0) {
            connection.videoRotationAngle = 0
        }

        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    func updateLandmarks(_ landmarks: [HandLandmark]) {
        currentLandmarks = landmarks
        drawLandmarks()
    }
    
    func updateLiveDetections(
        _ detections: [FretDetection],
        cameraBoxes: [CGRect]
    ) {
        currentFretDetections = detections
        currentCameraBoxes = cameraBoxes

        drawLiveDetections()
    }
    
    // MARK: - Update Tracked Fretboard Map

    func updateTrackedFretboardMap(
        _ map: CalibratedFretboardMap?
    ) {
        currentTrackedFretboardMap = map
        drawTrackedFretMarkers()
    }

    
    // MARK: - Draw Live Core ML Detections

    private func drawLiveDetections() {

        let fretPath = UIBezierPath()
        let handPath = UIBezierPath()

        for (index, detection) in
            currentFretDetections.enumerated() {

            guard currentCameraBoxes.indices.contains(index) else {
                continue
            }

            let box = currentCameraBoxes[index]

            guard box.width > 0, box.height > 0 else {
                continue
            }

            // Camera boxes have normalized top-left coordinates.
            // The preview layer applies its aspect-fill crop
            // and front-camera mirroring.
            let topLeft = previewLayer.layerPointConverted(
                fromCaptureDevicePoint: CGPoint(
                    x: box.minX,
                    y: box.minY
                )
            )

            let bottomRight = previewLayer.layerPointConverted(
                fromCaptureDevicePoint: CGPoint(
                    x: box.maxX,
                    y: box.maxY
                )
            )

            let displayRect = CGRect(
                x: min(topLeft.x, bottomRight.x),
                y: min(topLeft.y, bottomRight.y),
                width: abs(bottomRight.x - topLeft.x),
                height: abs(bottomRight.y - topLeft.y)
            )

            if detection.className == "hand" {
                handPath.append(
                    UIBezierPath(rect: displayRect)
                )
            } else {
                fretPath.append(
                    UIBezierPath(rect: displayRect)
                )
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        fretBoxLayer.frame = previewLayer.bounds
        handBoxLayer.frame = previewLayer.bounds

        fretBoxLayer.path = fretPath.cgPath
        handBoxLayer.path = handPath.cgPath

        CATransaction.commit()
    }


    
    // MARK: - Draw Tracked Fret Markers

    private func drawTrackedFretMarkers() {

        // Remove previous text labels.
        fretNumberLayers.forEach {
            $0.removeFromSuperlayer()
        }
        fretNumberLayers.removeAll()

        let path = UIBezierPath()

        guard let map = currentTrackedFretboardMap else {
            mappedFretLayer.path = nil
            return
        }

        for fret in map.frets {

            let position = previewLayer.layerPointConverted(
                fromCaptureDevicePoint: fret.center
            )

            let circle = CGRect(
                x: position.x - 11,
                y: position.y - 11,
                width: 22,
                height: 22
            )

            path.append(
                UIBezierPath(ovalIn: circle)
            )

            let label = CATextLayer()

            label.string = "\(fret.provisionalNumber)"
            label.fontSize = 12
            label.alignmentMode = .center
            label.foregroundColor = UIColor.white.cgColor
            label.contentsScale = UIScreen.main.scale

            label.frame = CGRect(
                x: position.x - 11,
                y: position.y - 8,
                width: 22,
                height: 18
            )

            previewLayer.addSublayer(label)
            fretNumberLayers.append(label)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        mappedFretLayer.frame = previewLayer.bounds
        mappedFretLayer.path = path.cgPath

        CATransaction.commit()
    }



    override func layoutSubviews() {
        super.layoutSubviews()

        // Match the overlay to the preview's actual bounds.
        landmarkLayer.frame = previewLayer.bounds

        configurePreview()
        drawLandmarks()
        drawTrackedRect()
        drawLiveDetections()
        drawTrackedFretMarkers()
    }

    private func drawLandmarks() {
        let path = UIBezierPath()

        for point in currentLandmarks {

            // Convert Vision's bottom-left origin
            // into a top-left normalized coordinate.
            let capturePoint = CGPoint(
                x: point.x,
                y: 1 - point.y
            )

            // Preview layer handles scaling,
            // cropping, and display mirroring.
            let position = previewLayer.layerPointConverted(
                fromCaptureDevicePoint: capturePoint
            )

            let circle = CGRect(
                x: position.x - 4,
                y: position.y - 4,
                width: 8,
                height: 8
            )

            path.append(
                UIBezierPath(ovalIn: circle)
            )
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        landmarkLayer.path = path.cgPath
        CATransaction.commit()
    }
    
    
    func visionBoundingRect(
        from calibration: FretboardCalibration,
        isLandscape: Bool
    ) -> CGRect? {

        guard calibration.points.count == 4,
              bounds.width > 0,
              bounds.height > 0 else {
            return nil
        }

        let visionPoints = calibration.points.map { point in

            // Coordinates in the visible camera container.
            let displayedX = point.position.x
            let displayedY = point.position.y

            // Undo the clockwise 90-degree display rotation.
            let localX: CGFloat
            let localY: CGFloat

            if isLandscape {
                localX = displayedY
                localY = 1 - displayedX
            } else {
                localX = displayedX
                localY = displayedY
            }

            let layerPoint = CGPoint(
                x: localX * bounds.width,
                y: localY * bounds.height
            )

            let capturePoint =
                previewLayer.captureDevicePointConverted(
                    fromLayerPoint: layerPoint
                )

            // Convert to Vision's bottom-left origin.
            return CGPoint(
                x: capturePoint.x,
                y: 1 - capturePoint.y
            )
        }

        let xs = visionPoints.map(\.x)
        let ys = visionPoints.map(\.y)

        guard let minX = xs.min(),
              let maxX = xs.max(),
              let minY = ys.min(),
              let maxY = ys.max() else {
            return nil
        }

        let rect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY
        )

        // Reject invalid tracking regions.
        guard rect.width > 0,
              rect.height > 0,
              rect.minX >= 0,
              rect.minY >= 0,
              rect.maxX <= 1,
              rect.maxY <= 1 else {
            return nil
        }

        return rect
    }
}


struct CameraPreview: UIViewRepresentable {

    let session: AVCaptureSession
    let landmarks: [HandLandmark]
    let trackedRect: CGRect?
    
    let liveFretDetections: [FretDetection]
    let liveCameraBoxes: [CGRect]
    let trackedFretboardMap: CalibratedFretboardMap?
    let calibratedFretboardMap: CalibratedFretboardMap?

    let calibration: FretboardCalibration
    let isLandscape: Bool
    let calibrationRequestID: Int

    let onCalibrationConverted: (CGRect?) -> Void

    // MARK: - Coordinator

    class Coordinator {
        var lastRequestID = 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Create Camera View

    func makeUIView(
        context: Context
    ) -> CameraPreviewUIView {

        let view = CameraPreviewUIView()

        view.previewLayer.session = session
        view.configurePreview()

        return view
    }

    // MARK: - Update Camera View

    func updateUIView(
        _ uiView: CameraPreviewUIView,
        context: Context
    ) {

        uiView.configurePreview()

        uiView.updateLandmarks(landmarks)
        uiView.updateTrackedRect(trackedRect)
        
        uiView.updateLiveDetections(
            liveFretDetections,
            cameraBoxes: liveCameraBoxes
        )
        
        uiView.updateTrackedFretboardMap(
            trackedFretboardMap
        )
        uiView.updateCalibrationRegion(
            calibratedFretboardMap
        )


        // Only process new calibration requests.
        guard context.coordinator.lastRequestID
                != calibrationRequestID else {
            return
        }

        context.coordinator.lastRequestID =
            calibrationRequestID

        let rect = uiView.visionBoundingRect(
            from: calibration,
            isLandscape: isLandscape
        )

        DispatchQueue.main.async {
            onCalibrationConverted(rect)
        }
    }
}

