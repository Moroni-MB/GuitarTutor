//
//  CameraManager.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 11/5/26.
//



import AVFoundation
import Combine
import Foundation
import ImageIO
import UIKit

final class CameraManager: NSObject, ObservableObject {

    @Published var landmarks: [HandLandmark] = []
    @Published var isRunning = false
    @Published var errorMessage: String?
    
    @Published private(set) var trackedRect: CGRect?
    @Published private(set) var isTracking = false

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(
        label: "com.guitartutor.camera.session"
    )

    private let visionQueue = DispatchQueue(
        label: "com.guitartutor.camera.vision",
        qos: .userInitiated
    )

    private let detector = HandPoseDetector()
    private let fretboardTracker = FretboardTracker()
    
    private var liveFretDetector: LiveFretboardDetector?
    
    private let autoCalibrator = FretboardAutoCalibrator()

    private var isAutoScanEnabled = false

    @Published private(set) var scanResult = FretboardScanResult(
        status: .idle,
        acceptedFrames: 0,
        requiredFrames: 5,
        detectedFrets: 0,
        message: "Start scanning when the guitar is ready."
    )

    @Published private(set) var liveFretDetections: [FretDetection] = []
    @Published private(set) var liveCameraBoxes: [CGRect] = []

    private var frameCounter = 0
    private var isConfigured = false

    // First test: native landscape-right camera orientation.
    // We will verify this on the physical iPhone.
    private let captureRotation: CGFloat = 0
    
    private var coreMLRotationDegrees = 0

    func updateCoreMLRotation(isLandscape: Bool) {

        visionQueue.async { [weak self] in
            self?.coreMLRotationDegrees =
                isLandscape ? 90 : 0
        }
    }

    func startCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {

        case .authorized:
            configureAndStart()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) {
                [weak self] granted in

                if granted {
                    self?.configureAndStart()
                } else {
                    DispatchQueue.main.async {
                        self?.errorMessage =
                            "Camera permission was denied."
                    }
                }
            }

        default:
            DispatchQueue.main.async {
                self.errorMessage =
                    "Enable camera access in Settings."
            }
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            
            if self.liveFretDetector == nil {

                do {
                    self.liveFretDetector =
                        try LiveFretboardDetector()
                } catch {
                    self.showError(
                        "Core ML initialization failed: \(error.localizedDescription)"
                    )
                    return
                }
            }
            
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .vga640x480

                guard let device = AVCaptureDevice.default(
                    .builtInWideAngleCamera,
                    for: .video,
                    position: .front
                ),
                let input = try? AVCaptureDeviceInput(
                    device: device
                ),
                self.session.canAddInput(input) else {

                    self.session.commitConfiguration()
                    self.showError("Front camera unavailable.")
                    return
                }

                self.session.addInput(input)

                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true

                output.setSampleBufferDelegate(
                    self,
                    queue: self.visionQueue
                )

                guard self.session.canAddOutput(output) else {
                    self.session.commitConfiguration()
                    self.showError("Video output unavailable.")
                    return
                }

                self.session.addOutput(output)

                if let connection = output.connection(
                    with: .video
                ) {
                    if connection.isVideoRotationAngleSupported(
                        self.captureRotation
                    ) {
                        connection.videoRotationAngle =
                            self.captureRotation
                    }

                    if connection.isVideoMirroringSupported {
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = false
                    }
                }

                self.session.commitConfiguration()
                self.isConfigured = true
            }
            

            guard !self.session.isRunning else { return }

            self.session.startRunning()

            DispatchQueue.main.async {
                self.isRunning = true
                self.errorMessage = nil
            }
        }
    }

    private func showError(_ message: String) {
        DispatchQueue.main.async {
            self.errorMessage = message
            self.isRunning = false
        }
    }

    func stopCamera() {

        sessionQueue.async { [weak self] in
            guard let self else { return }

            if self.session.isRunning {
                self.session.stopRunning()
            }

            self.stopObjectTracking()
            self.stopAutoScan()

            DispatchQueue.main.async {
                self.isRunning = false
                self.landmarks = []
                self.liveFretDetections = []
                self.liveCameraBoxes = []
            }
        }
    }
    
    
    
    func startObjectTracking(rect: CGRect) {

        visionQueue.async { [weak self] in
            guard let self else { return }

            self.fretboardTracker.startTracking(
                rect: rect
            )

            // Read the tracker state on the Vision queue.
            let trackingStarted =
                self.fretboardTracker.isTracking

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }

                self.isTracking = trackingStarted
                self.trackedRect =
                    trackingStarted ? rect : nil
            }
        }
    }


    func stopObjectTracking() {

        visionQueue.async { [weak self] in
            guard let self else { return }

            self.fretboardTracker.stopTracking()

            DispatchQueue.main.async {
                self.isTracking = false
                self.trackedRect = nil
            }
        }
    }

}

extension CameraManager:
    AVCaptureVideoDataOutputSampleBufferDelegate {

    
    
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        frameCounter += 1
        
        // Process every third camera frame.
        guard frameCounter % 3 == 0 else {
            return
        }
        
        guard let pixelBuffer =
                CMSampleBufferGetImageBuffer(sampleBuffer)
        else {
            return
        }
        
        // Step 1: Detect hand landmarks.
        let points = detector.detect(
            pixelBuffer: pixelBuffer,
            orientation: .up
        )
        
        // Step 2: Track the calibrated object.
        let trackedRegion: CGRect?
        
        if fretboardTracker.isTracking {
            trackedRegion = fretboardTracker.track(
                pixelBuffer: pixelBuffer,
                orientation: .up
            )
        } else {
            trackedRegion = nil
        }
        
        // Capture state on the Vision processing queue.
        let trackingActive = fretboardTracker.isTracking
        
        // MARK: - Live Core ML Fret Detection
        
        
        var fretDetections: [FretDetection] = []
        var cameraBoxes: [CGRect] = []
        
        let shouldRunInference = frameCounter % 6 == 0
        
        if shouldRunInference,
           let liveFretDetector {
            
            do {
                
                let result = try liveFretDetector.detectWithCameraBoxes(
                    pixelBuffer: pixelBuffer,
                    rotationDegrees: coreMLRotationDegrees
                )
                
                fretDetections = result.detections
                cameraBoxes = result.cameraBoxes
                
                if isAutoScanEnabled {
                    
                    let newScanResult = autoCalibrator.process(
                        detections: fretDetections
                    )
                    
                    DispatchQueue.main.async { [weak self] in
                        self?.scanResult = newScanResult
                    }
                    
                    if newScanResult.status == .stable {
                        isAutoScanEnabled = false
                        
                        print("\n=== AUTOMATIC FRETBOARD SCAN ===")
                        print("Stable fretboard detected!")
                        print("Fret candidates:", newScanResult.detectedFrets)
                        print(
                            "Accepted frames:",
                            newScanResult.acceptedFrames
                        )
                    }
                }
                
                
                let fretCount = fretDetections.filter {
                    $0.className.hasPrefix("fret")
                }.count
                
                let handCount = fretDetections.filter {
                    $0.className == "hand"
                }.count
                
                
                print("\n=== LIVE CORE ML ===")
                print("Fret detections:", fretCount)
                print("Hand detections:", handCount)
                
            } catch {
                
                print(
                    "Live Core ML error:",
                    error.localizedDescription
                )
            }
        }
        
        
        
        // Publish results to SwiftUI.
        
        DispatchQueue.main.async { [weak self] in

                    guard let self else { return }

                    self.landmarks = points
                    self.trackedRect = trackedRegion
                    self.isTracking = trackingActive

                    if shouldRunInference {
                        self.liveFretDetections = fretDetections
                        self.liveCameraBoxes = cameraBoxes
                    }
                }

            } // Closes captureOutput()

        } // Closes AVCaptureVideoDataOutputSampleBufferDelegate extension


    
    // MARK: - Automatic Fretboard Scan
    extension CameraManager {
        
        func startAutoScan() {
            
            visionQueue.async { [weak self] in
                
                guard let self else { return }
                
                self.autoCalibrator.reset()
                self.isAutoScanEnabled = true
                
                DispatchQueue.main.async {
                    self.scanResult = FretboardScanResult(
                        status: .searching,
                        acceptedFrames: 0,
                        requiredFrames: 5,
                        detectedFrets: 0,
                        message: "Position your guitar in the camera."
                    )
                }
            }
        }
        
        func stopAutoScan() {
            
            visionQueue.async { [weak self] in
                
                guard let self else { return }
                
                self.isAutoScanEnabled = false
                self.autoCalibrator.reset()
                
                DispatchQueue.main.async {
                    self.scanResult = FretboardScanResult(
                        status: .idle,
                        acceptedFrames: 0,
                        requiredFrames: 5,
                        detectedFrets: 0,
                        message: "Scan stopped."
                    )
                }
            }
        }
    }

