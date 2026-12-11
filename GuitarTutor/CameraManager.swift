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
    @Published private(set) var handSelectionDiagnostic =
        "Waiting for Vision hand candidates."
    @Published private(set) var coreMLHandDetectionCount = 0
    @Published var isRunning = false
    @Published var errorMessage: String?
    
    @Published private(set) var trackedRect: CGRect?
    @Published private(set) var isTracking = false
    
    let session = AVCaptureSession()
    
    private let lifecycleLock = NSLock()
    private var cameraLifecycleGeneration = 0

    private let sessionQueue = DispatchQueue(
        label: "com.guitartutor.camera.session"
    )
    
    private let visionQueue = DispatchQueue(
        label: "com.guitartutor.camera.vision",
        qos: .userInitiated
    )
    
    private let detector = HandPoseDetector()
    private var frettingHandSelector = FrettingHandSelector()

    // The confirmation snapshot is owned by visionQueue.
    private var visionConfirmedFirstPosition: ConfirmedFirstPosition?

    // MARK: - Finger-to-Fret Mapping

    private let fingerFretMapper = FingerFretMapper()

    @Published private(set) var fingerFretMatches:
        [FingerFretMatch] = []

    private let fretboardTracker = FretboardTracker()
    
    private var liveFretDetector: LiveFretboardDetector?
    
    private let autoCalibrator = FretboardAutoCalibrator()
    
    private let fretboardMapBuilder = FretboardMapBuilder()
    
    private let cMajorValidator = CMajorCalibrationValidator()
    
    @Published private(set) var calibratedFretboardMap:
    CalibratedFretboardMap?
    
    // MARK: - Confirmed C Major Position

    @Published private(set) var confirmedFirstPosition:
        ConfirmedFirstPosition?

    // The three physical fret positions, updated
    // from the latest tracked map.
    @Published private(set) var liveFirstThreeFrets:
        [MappedFret] = []

    
    // The original map captured during calibration.
    // Access these properties only on visionQueue.
    private var trackingReferenceMap: CalibratedFretboardMap?
    private var trackingReferenceRegion: CGRect?
    
    @Published private(set) var trackingQuality:
        FretboardTrackingQuality = .lost
    
    // MARK: - Tracking Recovery State

    // Offset from the original calibrated fretboard.
    private var validatedTrackingOffset = CGPoint.zero

    // Count consecutive frames where Core ML provides
    // a consistent position that disagrees with Vision.
    private var recoveryCandidateOffset: CGPoint?
    private var recoveryConfirmationCount = 0

    private let recoveryRequiredFrames = 3

    // MARK: - Tracking Reliability

    // These properties are accessed on visionQueue.
    private var trackingQualityState:
        FretboardTrackingQuality = .lost

    private var lastVerifiedFrame: Int?

    // Experimental thresholds.
    // Revisit these after physical-guitar testing.
    private let maximumReliableDisagreement: CGFloat = 0.035
    private let maximumVerificationAge = 30

    
    // Updated positions while the neck is tracked.
    @Published private(set) var trackedFretboardMap:
    CalibratedFretboardMap?
    
    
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
        let generation = advanceCameraLifecycle()

        switch AVCaptureDevice.authorizationStatus(for: .video) {
            
        case .authorized:
            configureAndStart(generation: generation)
            
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) {
                [weak self] granted in
                
                guard let self,
                      self.isCurrentCameraLifecycle(generation) else {
                    return
                }

                if granted {
                    self.configureAndStart(generation: generation)
                } else {
                    DispatchQueue.main.async {
                        guard self.isCurrentCameraLifecycle(generation) else {
                            return
                        }
                        self.errorMessage = "Camera permission was denied."
                    }
                }
            }
            
        default:
            DispatchQueue.main.async {
                guard self.isCurrentCameraLifecycle(generation) else {
                    return
                }
                self.errorMessage = "Enable camera access in Settings."
            }
        }
    }
    
    private func configureAndStart(generation: Int) {
        sessionQueue.async { [weak self] in
            guard let self,
                  self.isCurrentCameraLifecycle(generation) else {
                return
            }
            
            
            if self.liveFretDetector == nil {
                
                do {
                    self.liveFretDetector =
                    try LiveFretboardDetector()
                } catch {
                    self.showError(
                        "Core ML initialization failed: \(error.localizedDescription)",
                        generation: generation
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
                    self.showError(
                        "Front camera unavailable.",
                        generation: generation
                    )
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
                    self.showError(
                        "Video output unavailable.",
                        generation: generation
                    )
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
            
            
            guard self.isCurrentCameraLifecycle(generation),
                  !self.session.isRunning else {
                return
            }

            self.session.startRunning()

            DispatchQueue.main.async {
                guard self.isCurrentCameraLifecycle(generation) else {
                    return
                }
                self.isRunning = true
                self.errorMessage = nil
            }
        }
    }
    
    private func showError(
        _ message: String,
        generation: Int
    ) {
        DispatchQueue.main.async {
            guard self.isCurrentCameraLifecycle(generation) else {
                return
            }
            self.errorMessage = message
            self.isRunning = false
        }
    }

    private func advanceCameraLifecycle() -> Int {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        cameraLifecycleGeneration += 1
        return cameraLifecycleGeneration
    }

    private func isCurrentCameraLifecycle(_ generation: Int) -> Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        return cameraLifecycleGeneration == generation
    }
    
    func stopCamera() {
        let generation = advanceCameraLifecycle()

        sessionQueue.async { [weak self] in
            guard let self,
                  self.isCurrentCameraLifecycle(generation) else {
                return
            }

            if self.session.isRunning {
                self.session.stopRunning()
            }

            self.visionQueue.async { [weak self] in
                guard let self,
                      self.isCurrentCameraLifecycle(generation) else {
                    return
                }

                self.isAutoScanEnabled = false
                self.autoCalibrator.reset()
                self.fretboardMapBuilder.reset()
                self.fretboardTracker.stopTracking()
                self.trackingReferenceMap = nil
                self.trackingReferenceRegion = nil
                self.visionConfirmedFirstPosition = nil
                self.frettingHandSelector.reset()
                self.lastVerifiedFrame = nil
                self.trackingQualityState = .lost
                self.validatedTrackingOffset = .zero
                self.recoveryCandidateOffset = nil
                self.recoveryConfirmationCount = 0

                DispatchQueue.main.async {
                    guard self.isCurrentCameraLifecycle(generation) else {
                        return
                    }

                    self.isRunning = false
                    self.landmarks = []
                    self.liveFretDetections = []
                    self.liveCameraBoxes = []
                    self.calibratedFretboardMap = nil
                    self.trackedFretboardMap = nil
                    self.trackedRect = nil
                    self.isTracking = false
                    self.trackingQuality = .lost
                    self.fingerFretMatches = []
                    self.clearFirstPositionConfirmation()
                    self.scanResult = FretboardScanResult(
                        status: .idle,
                        acceptedFrames: 0,
                        requiredFrames: 5,
                        detectedFrets: 0,
                        message: "Camera stopped."
                    )
                }
            }
        }
    }
    
    
    
    func startObjectTracking(rect: CGRect) {
        
        visionQueue.async { [weak self] in
            guard let self else { return }
            
            self.trackingReferenceMap = nil
            self.trackingReferenceRegion = nil
            
            self.lastVerifiedFrame = nil
            self.trackingQualityState = .lost
            self.validatedTrackingOffset = .zero
            self.recoveryCandidateOffset = nil
            self.recoveryConfirmationCount = 0

            
            DispatchQueue.main.async {
                self.trackedFretboardMap = nil
                self.trackingQuality = .lost
                self.fingerFretMatches = []
                self.liveFirstThreeFrets = []
            }
            
            self.fretboardTracker.startTracking(
                rect: rect
            )
            
            // Read the tracker state on the Vision queue.
            let trackingStarted =
            self.fretboardTracker.isTracking
            
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                
                self.isTracking = trackingStarted
                
                self.trackedRect = trackingStarted
                    ? self.cameraRect(fromVisionRect: rect)
                    : nil

            }
        }
    }
    
    
    func stopObjectTracking() {
        
        visionQueue.async { [weak self] in
            guard let self else { return }
            
            self.fretboardTracker.stopTracking()
            self.trackingReferenceMap = nil
            self.trackingReferenceRegion = nil
            
            self.lastVerifiedFrame = nil
            self.trackingQualityState = .lost
            
            DispatchQueue.main.async {
                self.isTracking = false
                self.trackedRect = nil
                self.trackedFretboardMap = nil
                self.trackingQuality = .lost
                
                self.fingerFretMatches = []
                self.liveFirstThreeFrets = []
            }
        }
    }
    
    
    
    
    // MARK: - Vision Tracking Coordinate Conversion

    // Camera map coordinates:
    // Normalized, top-left origin.
    //
    // Vision coordinates:
    // Normalized, bottom-left origin.
    //
    // The tracker processes the camera image
    // using orientation .right.

    private func visionRect(
        fromCameraRect rect: CGRect
    ) -> CGRect {

        // Convert the camera rectangle into
        // Vision's 90-degree rotated coordinates.
        CGRect(
            x: 1 - rect.maxY,
            y: 1 - rect.maxX,
            width: rect.height,
            height: rect.width
        )
    }

    private func cameraRect(
        fromVisionRect rect: CGRect
    ) -> CGRect {

        // Reverse the rotation and convert
        // back to top-left camera coordinates.
        CGRect(
            x: 1 - rect.maxY,
            y: 1 - rect.maxX,
            width: rect.height,
            height: rect.width
        )
    }

    
    // MARK: - Initialize Tracking From Map
    
    private func startTrackingCalibratedMap(
        _ map: CalibratedFretboardMap
    ) {
        
        // Called on visionQueue.
        let region = map.neckRegion
        
        guard region.width > 0,
              region.height > 0,
              region.minX >= 0,
              region.minY >= 0,
              region.maxX <= 1,
              region.maxY <= 1 else {
            print("Invalid calibrated neck region.")
            return
        }
        
        let visionRegion = visionRect(
            fromCameraRect: region
        )
        
        print("\n=== TRACKING COORDINATE CHECK ===")
        print("Camera region:", region)
        print("Converted Vision region:", visionRegion)

        let restoredCameraRegion = cameraRect(
            fromVisionRect: visionRegion
        )

        print("Restored camera region:", restoredCameraRegion)

        let conversionError = hypot(
            region.midX - restoredCameraRegion.midX,
            region.midY - restoredCameraRegion.midY
        )

        print("Round-trip error:", conversionError)

        
        fretboardTracker.startTracking(
            rect: visionRegion
        )
        
        guard fretboardTracker.isTracking else {
            print("Automatic tracking could not start.")
            return
        }
        
        trackingReferenceMap = map
        trackingReferenceRegion = region
        
        validatedTrackingOffset = .zero
        recoveryCandidateOffset = nil
        recoveryConfirmationCount = 0
        
        lastVerifiedFrame = nil
        trackingQualityState = .uncertain
        
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            
            self.trackedFretboardMap = map
            self.trackedRect = region
            self.isTracking = true
        }
        
        print("\n=== AUTOMATIC NECK TRACKING ===")
        print("Tracking initialized.")
        print("Initial region:", visionRegion)
        print("Mapped candidates:", map.frets.count)
    }
    
    // MARK: - Translate Calibrated Fretboard

    private func translatedMap(
        from original: CalibratedFretboardMap,
        offset: CGPoint
    ) -> CalibratedFretboardMap {

        let translatedFrets = original.frets.map { fret in

            MappedFret(
                provisionalNumber: fret.provisionalNumber,
                center: CGPoint(
                    x: fret.center.x + offset.x,
                    y: fret.center.y + offset.y
                ),
                boundingBox: fret.boundingBox.offsetBy(
                    dx: offset.x,
                    dy: offset.y
                ),
                observations: fret.observations
            )
        }

        return CalibratedFretboardMap(
            frets: translatedFrets,
            neckRegion: original.neckRegion.offsetBy(
                dx: offset.x,
                dy: offset.y
            ),
            acceptedFrames: original.acceptedFrames,
            createdAt: original.createdAt,
            physicalNumberingVerified:
                original.physicalNumberingVerified
        )
    }

    
    
    // MARK: - Update Fret Positions From Tracking

    private func updatedMap(
        using trackedVisionRect: CGRect
    ) -> CalibratedFretboardMap? {

        guard let originalMap = trackingReferenceMap,
              let originalRegion = trackingReferenceRegion else {
            return nil
        }

        let trackedRegion = cameraRect(
            fromVisionRect: trackedVisionRect
        )

        // Vision provides a movement estimate.
        let visionOffset = CGPoint(
            x: trackedRegion.midX - originalRegion.midX,
            y: trackedRegion.midY - originalRegion.midY
        )

        // Prevent a large Vision displacement from
        // immediately moving the saved fretboard map.
        let disagreement = hypot(
            visionOffset.x - validatedTrackingOffset.x,
            visionOffset.y - validatedTrackingOffset.y
        )

        // Experimental threshold for normalized
        // camera coordinates.
        if disagreement > maximumReliableDisagreement {

            trackingQualityState = .uncertain
            
            print("\n=== VISION DRIFT WARNING ===")
            print("Disagreement:", disagreement)

            return translatedMap(
                from: originalMap,
                offset: validatedTrackingOffset
            )
        }

        // Accept plausible movement provisionally.
        // Core ML will verify or correct it.
        return translatedMap(
            from: originalMap,
            offset: visionOffset
        )
    }


    // MARK: - Verify Tracked Map With Core ML

    private func verifyTrackedMap(
        _ map: CalibratedFretboardMap,
        detections: [FretDetection],
        cameraBoxes: [CGRect]
    ) -> CalibratedFretboardMap {

        let liveCenters = detections.enumerated().compactMap {
            index, detection -> CGPoint? in

            guard detection.className.hasPrefix("fret"),
                  cameraBoxes.indices.contains(index)
            else {
                return nil
            }

            let box = cameraBoxes[index]

            guard box.width > 0,
                  box.height > 0 else {
                return nil
            }

            return CGPoint(
                x: box.midX,
                y: box.midY
            )
        }

        // Do not correct the map when Core ML
        // has too few visible fret candidates.
        guard liveCenters.count >= 6,
              map.frets.count >= 6 else {
            return map
        }

        // Use a one-to-one nearest-neighbor match.
        // Each live detection and mapped fret can
        // contribute to only one match.
        let tolerance: CGFloat = 0.025

        var pairs: [(Int, Int, CGFloat)] = []

        for (mapIndex, fret) in map.frets.enumerated() {
            for (liveIndex, center) in liveCenters.enumerated() {

                let distance = hypot(
                    fret.center.x - center.x,
                    fret.center.y - center.y
                )

                if distance <= tolerance {
                    pairs.append(
                        (mapIndex, liveIndex, distance)
                    )
                }
            }
        }

        pairs.sort { $0.2 < $1.2 }

        var usedMap = Set<Int>()
        var usedLive = Set<Int>()
        var offsets: [CGPoint] = []

        for (mapIndex, liveIndex, _) in pairs {

            guard !usedMap.contains(mapIndex),
                  !usedLive.contains(liveIndex) else {
                continue
            }

            usedMap.insert(mapIndex)
            usedLive.insert(liveIndex)

            let mapped = map.frets[mapIndex].center
            let detected = liveCenters[liveIndex]

            offsets.append(
                CGPoint(
                    x: detected.x - mapped.x,
                    y: detected.y - mapped.y
                )
            )
        }

        let requiredMatches = max(
            6,
            Int(ceil(Double(map.frets.count) * 0.65))
        )

        guard offsets.count >= requiredMatches else {
            return map
        }

        // Median offset is less sensitive to
        // individual incorrect fret detections.
        let sortedX = offsets.map(\.x).sorted()
        let sortedY = offsets.map(\.y).sorted()

        let middle = offsets.count / 2

        let medianX = sortedX[middle]
        let medianY = sortedY[middle]

        // Reject inconsistent matches.
        let residuals = offsets.map {
            hypot(
                $0.x - medianX,
                $0.y - medianY
            )
        }.sorted()

        guard residuals[middle] <= 0.008 else {
            return map
        }

        // Only make small corrections.
        let correctionMagnitude = hypot(
            medianX,
            medianY
        )

        guard correctionMagnitude <= 0.025 else {
            return map
        }

        // Apply half the measured offset to avoid
        // abrupt changes between camera frames.
        let correctionX = medianX * 0.5
        let correctionY = medianY * 0.5

        let correctedFrets = map.frets.map { fret in

            MappedFret(
                provisionalNumber: fret.provisionalNumber,
                center: CGPoint(
                    x: fret.center.x + correctionX,
                    y: fret.center.y + correctionY
                ),
                boundingBox: fret.boundingBox.offsetBy(
                    dx: correctionX,
                    dy: correctionY
                ),
                observations: fret.observations
            )
        }

        let correctedRegion = map.neckRegion.offsetBy(
            dx: correctionX,
            dy: correctionY
        )

        print("\n=== CORE ML TRACKING VERIFICATION ===")
        print("Matched frets:", offsets.count)
        print("Correction X:", correctionX)
        print("Correction Y:", correctionY)
        
        // All verification guards passed.
        lastVerifiedFrame = frameCounter

        return CalibratedFretboardMap(
            frets: correctedFrets,
            neckRegion: correctedRegion,
            acceptedFrames: map.acceptedFrames,
            createdAt: map.createdAt,
            physicalNumberingVerified:
                map.physicalNumberingVerified
        )
    }

    
    // MARK: - Find Core ML Recovery Position

    private func coreMLRecoveryOffset(
        detections: [FretDetection],
        cameraBoxes: [CGRect]
    ) -> CGPoint? {

        guard let reference = trackingReferenceMap,
              reference.frets.count >= 8 else {
            return nil
        }

        let liveCenters = detections.enumerated().compactMap {
            index, detection -> CGPoint? in

            guard detection.className.hasPrefix("fret"),
                  cameraBoxes.indices.contains(index) else {
                return nil
            }

            let box = cameraBoxes[index]

            guard box.width > 0, box.height > 0 else {
                return nil
            }

            return CGPoint(x: box.midX, y: box.midY)
        }

        guard liveCenters.count >= 8 else {
            return nil
        }

        // Each pair proposes a possible translation.
        // We score every proposal against all visible frets.
        let tolerance: CGFloat = 0.009
        let maximumRecoveryDistance: CGFloat = 0.15

        var hypotheses: [CGPoint] = []

        for fret in reference.frets {
            for live in liveCenters {

                let offset = CGPoint(
                    x: live.x - fret.center.x,
                    y: live.y - fret.center.y
                )

                let distance = hypot(
                    offset.x - validatedTrackingOffset.x,
                    offset.y - validatedTrackingOffset.y
                )

                if distance <= maximumRecoveryDistance {
                    hypotheses.append(offset)
                }
            }
        }

        struct RecoveryMatch {
            let offset: CGPoint
            let count: Int
            let error: CGFloat
        }

        func evaluate(_ offset: CGPoint) -> RecoveryMatch {

            var candidates: [(Int, Int, CGFloat)] = []

            for (i, fret) in reference.frets.enumerated() {
                let expected = CGPoint(
                    x: fret.center.x + offset.x,
                    y: fret.center.y + offset.y
                )

                for (j, live) in liveCenters.enumerated() {
                    let distance = hypot(
                        expected.x - live.x,
                        expected.y - live.y
                    )

                    if distance <= tolerance {
                        candidates.append((i, j, distance))
                    }
                }
            }

            candidates.sort { $0.2 < $1.2 }

            var usedFrets = Set<Int>()
            var usedLive = Set<Int>()
            var totalError: CGFloat = 0

            for (i, j, distance) in candidates {
                if usedFrets.contains(i) ||
                   usedLive.contains(j) {
                    continue
                }

                usedFrets.insert(i)
                usedLive.insert(j)
                totalError += distance
            }

            return RecoveryMatch(
                offset: offset,
                count: usedFrets.count,
                error: totalError /
                    CGFloat(max(usedFrets.count, 1))
            )
        }

        let ranked = hypotheses.map(evaluate).sorted {
            if $0.count != $1.count {
                return $0.count > $1.count
            }
            return $0.error < $1.error
        }

        guard let best = ranked.first else {
            return nil
        }

        let minimumMatches = max(
            8,
            Int(ceil(Double(reference.frets.count) * 0.70))
        )

        guard best.count >= minimumMatches,
              best.error <= 0.006 else {
            return nil
        }

        // Reject a different translation that explains
        // almost as many frets. This helps avoid shifting
        // the map by one physical fret.
        let ambiguous = ranked.contains { candidate in
            let separation = hypot(
                candidate.offset.x - best.offset.x,
                candidate.offset.y - best.offset.y
            )

            return separation > 0.012 &&
                candidate.count >= best.count - 1 &&
                candidate.error <= 0.006
        }

        guard !ambiguous else {
            print("Recovery ambiguous. Keeping existing map.")
            return nil
        }

        return best.offset
    }
    
    // MARK: - Confirm and Apply Recovery

    private func recoverTrackedMap(
        currentMap: CalibratedFretboardMap?,
        detections: [FretDetection],
        cameraBoxes: [CGRect]
    ) -> CalibratedFretboardMap? {

        guard let reference = trackingReferenceMap else {
            return currentMap
        }

        guard let proposedOffset = coreMLRecoveryOffset(
            detections: detections,
            cameraBoxes: cameraBoxes
        ) else {
            recoveryCandidateOffset = nil
            recoveryConfirmationCount = 0
            return currentMap
        }

        let currentOffset = CGPoint(
            x: currentMap?.neckRegion.midX ?? (
                reference.neckRegion.midX +
                validatedTrackingOffset.x
            ),
            y: currentMap?.neckRegion.midY ?? (
                reference.neckRegion.midY +
                validatedTrackingOffset.y
            )
        )

        let currentDisagreement = hypot(
            proposedOffset.x -
                (currentOffset.x - reference.neckRegion.midX),
            proposedOffset.y -
                (currentOffset.y - reference.neckRegion.midY)
        )

        // Small corrections are handled by
        // verifyTrackedMap().
        guard currentDisagreement > 0.025 else {
            recoveryCandidateOffset = nil
            recoveryConfirmationCount = 0
            return currentMap
        }

        if let previous = recoveryCandidateOffset {

            let difference = hypot(
                previous.x - proposedOffset.x,
                previous.y - proposedOffset.y
            )

            if difference <= 0.012 {
                recoveryConfirmationCount += 1
            } else {
                recoveryConfirmationCount = 1
            }

        } else {
            recoveryConfirmationCount = 1
        }

        recoveryCandidateOffset = proposedOffset

        print("\n=== TRACKING RECOVERY CHECK ===")
        print("Confirmations:", recoveryConfirmationCount)
        print("Required:", recoveryRequiredFrames)

        guard recoveryConfirmationCount >=
                recoveryRequiredFrames else {
            return currentMap
        }

        // Accept the independently verified location.
        validatedTrackingOffset = proposedOffset
        
        // Recovery was confirmed across multiple
        // Core ML observations.
        lastVerifiedFrame = frameCounter
        trackingQualityState = .reliable

        let recovered = translatedMap(
            from: reference,
            offset: proposedOffset
        )

        // Reinitialize Vision from the corrected region.
        // This method is called on visionQueue.
        fretboardTracker.stopTracking()

        fretboardTracker.startTracking(
            rect: visionRect(
                fromCameraRect: recovered.neckRegion
            )
        )
        
        guard fretboardTracker.isTracking else {
            print("Tracking recovery failed to restart Vision.")

            lastVerifiedFrame = nil
            trackingQualityState = .lost

            return nil
        }


        recoveryCandidateOffset = nil
        recoveryConfirmationCount = 0

        print("\n=== TRACKING RECOVERED ===")
        print("Offset:", proposedOffset)
        print("New neck region:", recovered.neckRegion)

        return recovered
    }

    
    // MARK: - Confirm First Position

    func confirmFirstPosition(
        reverseDirection: Bool
    ) {

        // This method is called by SwiftUI
        // on the main thread.
        guard let map = calibratedFretboardMap else {
            return
        }

        let validator = CMajorCalibrationValidator()

        let result = validator.validate(
            map: map,
            reverseDirection: reverseDirection,
            firstFretConfirmed: true
        )

        guard result.status == .ready,
              result.firstThreeFrets.count == 3 else {
            print("C major confirmation rejected.")
            return
        }

        let frets = result.firstThreeFrets

        if confirmedFirstPosition?.calibrationID == map.createdAt {
            return
        }

        let confirmation = ConfirmedFirstPosition(
            fret1Candidate: frets[0].provisionalNumber,
            fret2Candidate: frets[1].provisionalNumber,
            fret3Candidate: frets[2].provisionalNumber,
            calibrationID: map.createdAt,
            confirmedAt: Date()
        )

        confirmedFirstPosition = confirmation
        visionQueue.async { [weak self] in
            self?.visionConfirmedFirstPosition = confirmation
        }

        // Resolve against the most recent map
        // when tracking is available.
        let currentMap = trackedFretboardMap ?? map

        liveFirstThreeFrets =
            confirmation.resolve(in: currentMap) ?? []

        print("\n=== C MAJOR POSITION CONFIRMED ===")
        print("Physical fret 1:", confirmation.fret1Candidate)
        print("Physical fret 2:", confirmation.fret2Candidate)
        print("Physical fret 3:", confirmation.fret3Candidate)
    }

    func clearFirstPositionConfirmation() {
        confirmedFirstPosition = nil
        liveFirstThreeFrets = []
        fingerFretMatches = []
        visionQueue.async { [weak self] in
            self?.visionConfirmedFirstPosition = nil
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
        let handCandidates = detector.detect(
            pixelBuffer: pixelBuffer,
            orientation: .up
        )
        
        // Step 2: Track the calibrated object.
        let trackedRegion: CGRect?
        
        if fretboardTracker.isTracking {
            trackedRegion = fretboardTracker.track(
                pixelBuffer: pixelBuffer,
                orientation: .right
            )
        } else {
            trackedRegion = nil
        }
        
        if let trackedRegion,
           let referenceRegion = trackingReferenceRegion {

            
            let trackedCameraRegion = cameraRect(
                fromVisionRect: trackedRegion
            )

            let widthRatio =
                trackedCameraRegion.width / referenceRegion.width

            let heightRatio =
                trackedCameraRegion.height / referenceRegion.height

            if frameCounter % 30 == 0 {
                print("\n=== TRACKING SHAPE CHECK ===")
                print("Width ratio:", widthRatio)
                print("Height ratio:", heightRatio)
            }


            let centerMovement = hypot(
                trackedCameraRegion.midX - referenceRegion.midX,
                trackedCameraRegion.midY - referenceRegion.midY
            )

            if frameCounter % 30 == 0 {
                print("\n=== VISION TRACKING ALIGNMENT ===")
                print("Reference region:", referenceRegion)
                print("Tracked camera region:", trackedCameraRegion)
                print("Center displacement:", centerMovement)
            }
        }

        
        // Capture state on the Vision processing queue.
        let trackingActive = fretboardTracker.isTracking
        
        // Update calibrated fret positions when
        // Vision returns a valid tracking region.
        var movingFretboardMap: CalibratedFretboardMap?

        if let trackedRegion {
            movingFretboardMap = updatedMap(
                using: trackedRegion
            )
        }

        // If tracking has ended, stop using the
        // old map as a live position reference.
        if !trackingActive {
            trackingReferenceMap = nil
            trackingReferenceRegion = nil
        }

        let handSelection = frettingHandSelector.select(
            candidates: handCandidates,
            fretboardMap: movingFretboardMap ?? trackingReferenceMap,
            confirmedFirstPosition: visionConfirmedFirstPosition
        )
        let points = handSelection.landmarks

        if frameCounter % 30 == 0 {
            print("\n=== FRETTING HAND SELECTION ===")
            print(handSelection.diagnosticMessage)
        }

        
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
                
                
                // MARK: - Verify and Recover Fretboard Tracking

                if let currentMap = movingFretboardMap {

                    let verifiedMap = verifyTrackedMap(
                        currentMap,
                        detections: fretDetections,
                        cameraBoxes: cameraBoxes
                    )

                    movingFretboardMap = verifiedMap
                }

                // Attempt independent Core ML recovery.
                // This may correct larger tracking errors
                // and reinitialize the Vision tracker.
                movingFretboardMap = recoverTrackedMap(
                    currentMap: movingFretboardMap,
                    detections: fretDetections,
                    cameraBoxes: cameraBoxes
                )

                // Keep the latest corrected position as our
                // validated reference only when enough live
                // detections support it.
                if let map = movingFretboardMap,
                   let reference = trackingReferenceMap {

                    let liveFretCount = fretDetections.filter {
                        $0.className.hasPrefix("fret")
                    }.count

                    if liveFretCount >= 8 {

                        // Recovery itself updates this offset.
                        // Ordinary Vision movement remains provisional
                        // until we have stronger verification.
                        print(
                            "Map center:",
                            map.neckRegion.midX,
                            map.neckRegion.midY
                        )

                        print(
                            "Reference center:",
                            reference.neckRegion.midX,
                            reference.neckRegion.midY
                        )
                    }
                }

                
                if frameCounter % 30 == 0,
                   let map = movingFretboardMap {

                    print("\n=== GEOMETRY-PRESERVING TRACKING ===")
                    print("Tracked frets:", map.frets.count)
                    print("Tracked neck region:", map.neckRegion)

                    if map.frets.count >= 2 {

                        let first = map.frets[0].center
                        let last = map.frets[
                            map.frets.count - 1
                        ].center

                        let distance = hypot(
                            last.x - first.x,
                            last.y - first.y
                        )

                        print("First-to-last fret distance:", distance)
                    }
                }

                
                if isAutoScanEnabled {

                    let newScanResult = autoCalibrator.process(
                        detections: fretDetections
                    )
                    
                    // Add only frames accepted by the calibrator.
                    if newScanResult.frameAccepted {

                        // A new reference sequence starts at 1/5.
                        if newScanResult.acceptedFrames == 1 {
                            fretboardMapBuilder.reset()
                        }

                        fretboardMapBuilder.addFrame(
                            detections: fretDetections,
                            cameraBoxes: cameraBoxes
                        )

                    } else if newScanResult.acceptedFrames == 0 {

                        // The calibrator has fully reset.
                        // Discard the previous observation sequence.
                        fretboardMapBuilder.reset()
                    }

                    // Temporarily rejected frames do not enter
                    // the map, but they also don't erase it.


                    var completedMap: CalibratedFretboardMap?

                    if newScanResult.status == .stable {

                        completedMap = fretboardMapBuilder.buildMap()

                        if let completedMap {

                            isAutoScanEnabled = false
                            
                            // Automatically initialize the existing
                            // Vision tracker from the calibrated map.
                            startTrackingCalibratedMap(completedMap)
                            
                            
                            // MARK: - C Major Calibration Diagnostics

                            let readiness = cMajorValidator.validate(
                                map: completedMap
                            )

                            print("\n=== C MAJOR CALIBRATION ===")
                            print("Status:", readiness.status)
                            print("Message:", readiness.message)

                            print(
                                "Candidate first-position frets:",
                                readiness.firstThreeFrets.count
                            )

                            for fret in readiness.firstThreeFrets {
                                print(
                                    "Candidate:",
                                    fret.provisionalNumber,
                                    "| Center:",
                                    fret.center,
                                    "| Observations:",
                                    fret.observations
                                )
                            }

                            // Tracking was initialized during this frame.
                            // The next camera frame will update its position.


                            print("\n=== FRETBOARD MAP CREATED ===")
                            print(
                                "Mapped frets:",
                                completedMap.frets.count
                            )
                            print(
                                "Accepted frames:",
                                completedMap.acceptedFrames
                            )
                            print(
                                "Neck region:",
                                completedMap.neckRegion
                            )

                            for fret in completedMap.frets {
                                print(
                                    "Candidate:",
                                    fret.provisionalNumber,
                                    "| Center:",
                                    fret.center,
                                    "| Observations:",
                                    fret.observations
                                )
                            }

                        } else {

                            // Stability passed, but map coverage
                            // was insufficient. Start scanning again.
                            autoCalibrator.reset()
                            fretboardMapBuilder.reset()

                            print(
                                "Stable scan found, but map " +
                                "construction needs another attempt."
                            )
                        }
                    }

                    let displayResult: FretboardScanResult

                    if newScanResult.status == .stable,
                       completedMap == nil {

                        displayResult = FretboardScanResult(
                            status: .searching,
                            acceptedFrames: 0,
                            requiredFrames: 5,
                            detectedFrets: newScanResult.detectedFrets,
                            message: "Improving fretboard map. Hold steady."
                        )

                    } else {

                        displayResult = newScanResult
                    }

                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }

                        self.scanResult = displayResult

                        if let completedMap {
                            self.calibratedFretboardMap = completedMap
                        }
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
        
        
        // MARK: - Evaluate Tracking Reliability

        let frameTrackingQuality: FretboardTrackingQuality

        if !trackingActive || movingFretboardMap == nil {

            frameTrackingQuality = .lost

        } else {

            let verificationIsRecent: Bool

            if let lastVerifiedFrame {
                verificationIsRecent =
                    frameCounter - lastVerifiedFrame <=
                    maximumVerificationAge
            } else {
                verificationIsRecent = false
            }

            let visionAgrees: Bool

            if let trackedRegion,
               let referenceRegion = trackingReferenceRegion {

                let cameraRegion = cameraRect(
                    fromVisionRect: trackedRegion
                )

                let visionOffset = CGPoint(
                    x: cameraRegion.midX - referenceRegion.midX,
                    y: cameraRegion.midY - referenceRegion.midY
                )

                let disagreement = hypot(
                    visionOffset.x - validatedTrackingOffset.x,
                    visionOffset.y - validatedTrackingOffset.y
                )

                visionAgrees =
                    disagreement <= maximumReliableDisagreement

            } else {
                visionAgrees = false
            }

            frameTrackingQuality =
                verificationIsRecent && visionAgrees
                ? .reliable
                : .uncertain
        }

        // Keep the queue-owned state synchronized
        // with the result for this frame.
        trackingQualityState = frameTrackingQuality

        
        // Publish results to SwiftUI.
        
        DispatchQueue.main.async { [weak self] in

                    guard let self else { return }

                    self.landmarks = points
                    self.handSelectionDiagnostic = handSelection.diagnosticMessage
                    self.trackingQuality = frameTrackingQuality

                    // Avoid overwriting a newly initialized tracker
                    // with state captured earlier in this frame.
                    if trackingActive || !self.isTracking {
                        
                        if let movingFretboardMap {

                            // The preview receives normalized camera
                            // coordinates, not Vision coordinates.
                            self.trackedRect = movingFretboardMap.neckRegion

                        } else if let trackedRegion {

                            self.trackedRect = self.cameraRect(
                                fromVisionRect: trackedRegion
                            )

                        } else {

                            self.trackedRect = nil
                        }

                        self.isTracking = trackingActive
                        self.trackedFretboardMap = movingFretboardMap
                        
                        // MARK: - Update Confirmed Physical Frets

                        if let confirmation = self.confirmedFirstPosition {

                            let currentMap =
                                movingFretboardMap ??
                                self.calibratedFretboardMap

                            if let currentMap,
                               currentMap.createdAt == confirmation.calibrationID {

                                self.liveFirstThreeFrets =
                                    confirmation.resolve(in: currentMap) ?? []

                            } else {

                                self.liveFirstThreeFrets = []
                            }

                        }

                    }



                    if shouldRunInference {
                        self.liveFretDetections = fretDetections
                        self.liveCameraBoxes = cameraBoxes
                        self.coreMLHandDetectionCount = fretDetections.filter {
                            $0.className == "hand"
                        }.count
                    }
            
                    
            
            // MARK: - Experimental Finger-to-Fret Mapping

            if trackingActive,
               (handSelection.status == .selected ||
                handSelection.status == .stable),
               let confirmation = self.confirmedFirstPosition,
               let currentMap = movingFretboardMap,
               currentMap.createdAt == confirmation.calibrationID,
               let confirmedFrets = confirmation.resolve(
                   in: currentMap
               ) {

                self.fingerFretMatches = self.fingerFretMapper.map(
                    landmarks: points,
                    frets: confirmedFrets
                )

            } else {

                self.fingerFretMatches = []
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
                self.fretboardMapBuilder.reset()
                self.isAutoScanEnabled = true
                self.visionConfirmedFirstPosition = nil
                self.frettingHandSelector.reset()
                
                self.fretboardTracker.stopTracking()
                self.trackingReferenceMap = nil
                self.trackingReferenceRegion = nil
                
                self.validatedTrackingOffset = .zero
                self.recoveryCandidateOffset = nil
                self.recoveryConfirmationCount = 0
                
                lastVerifiedFrame = nil
                trackingQualityState = .lost

                DispatchQueue.main.async {
                    self.trackedFretboardMap = nil
                    self.trackedRect = nil
                    self.isTracking = false
                    self.trackingQuality = .lost
                    
                    // Clear the previous C major confirmation
                    self.clearFirstPositionConfirmation()
                }

                
                DispatchQueue.main.async {
                    self.calibratedFretboardMap = nil
                }
                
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

