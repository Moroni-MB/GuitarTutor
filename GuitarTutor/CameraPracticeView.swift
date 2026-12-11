//
//  CameraPracticeView.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 11/5/26.
//



import SwiftUI

struct CameraPracticeView: View {

    @StateObject private var camera = CameraManager()
    @StateObject private var chordAudio = CMajorAudioPracticeModel()
    
    @State private var calibration = FretboardCalibration()
    @State private var isCalibrating = false
    @State private var calibrationRequestID = 0
    @State private var hasStartedPractice = false
    
    @State private var showCoreMLDebug = false
    
    // MARK: - C Major Calibration Confirmation

    @State private var reverseFretDirection = false
    @State private var firstFretConfirmed = false

    private let cMajorValidator = CMajorCalibrationValidator()

    private var cMajorReadiness: CMajorCalibrationResult? {
        guard let map = camera.calibratedFretboardMap else {
            return nil
        }

        return cMajorValidator.validate(
            map: map,
            reverseDirection: reverseFretDirection,
            firstFretConfirmed: firstFretConfirmed
        )
    }

    private var practiceGuidance: String {
        if let error = camera.errorMessage {
            return error
        }

        if camera.confirmedFirstPosition != nil {
            return "Fretboard detected! Ready to practice."
        }

        if let readiness = cMajorReadiness {
            switch readiness.status {
            case .ready:
                return "Fretboard detected! Ready to practice."
            case .needsConfirmation:
                return "Check which end has the nut and confirm physical fret 1."
            case .needsRescan:
                return "The first three frets are unclear. Rescan with the nut and frets 1–3 visible."
            }
        }

        return camera.scanResult.message
    }

    private var audioStatusColor: Color {
        switch chordAudio.displayState {
        case .cMajorDetected:
            return .green
        case .notConfidentC, .permissionRequired, .setupError:
            return .orange
        case .starting, .listening, .soundDetected, .analyzing, .unclear:
            return .secondary
        }
    }


    var body: some View {

        GeometryReader { geometry in

            let isLandscape =
                geometry.size.width > geometry.size.height

            Group {
                if isLandscape {
                    landscapeLayout
                } else {
                    portraitLayout
                }
            }
            .frame(
                width: geometry.size.width,
                height: geometry.size.height
            )
            
            .onAppear {
                camera.updateCoreMLRotation(
                    isLandscape: isLandscape
                )
            }
            .onChange(of: isLandscape) { _, newValue in
                camera.updateCoreMLRotation(
                    isLandscape: newValue
                )
            }
        }
        .onAppear {
            guard !hasStartedPractice else { return }
            hasStartedPractice = true
            camera.startCamera()
            camera.startAutoScan()
            chordAudio.startListening()
        }
        .onChange(of: camera.calibratedFretboardMap?.createdAt) { _, _ in
            automaticallyConfirmFirstPositionWhenCertain()
        }
        .onDisappear {
            hasStartedPractice = false
            camera.stopCamera()
            chordAudio.stopListening()
        }
        .sheet(isPresented: $showCoreMLDebug) {
            CoreMLDebugView()
        }

    }

    private func automaticallyConfirmFirstPositionWhenCertain() {
        guard let map = camera.calibratedFretboardMap else { return }

        let geometry = FretboardMapGeometryAnalyzer().analyze(frets: map.frets)
        let firstThreeHaveNoDetectedGap = !geometry.missingGaps.contains {
            $0.beforeIndex < 2
        }
        let firstPositionIsReady = cMajorValidator.validate(
            map: map,
            firstFretConfirmed: true
        ).status == .ready

        guard geometry.nutDirection != .uncertain,
              geometry.directionConfidence >= 0.25,
              firstThreeHaveNoDetectedGap,
              firstPositionIsReady else {
            return
        }

        // Automatic readiness is an inference. It keeps the map's
        // physicalNumberingVerified flag unchanged.
        reverseFretDirection = false
        camera.confirmFirstPosition(reverseDirection: false)
        firstFretConfirmed = true
    }

    // MARK: - Camera Preview

    
    private func cameraView(isLandscape: Bool) -> some View {

        GeometryReader { geometry in

            let width = geometry.size.width
            let height = geometry.size.height

            ZStack(alignment: .topLeading) {

                // Rotate the preview and its landmarks together.
                CameraPreview(
                    session: camera.session,
                    landmarks: camera.landmarks,
                    trackedRect: camera.trackedRect,
                    liveFretDetections: camera.liveFretDetections,
                    liveCameraBoxes: camera.liveCameraBoxes,
                    trackedFretboardMap: camera.trackedFretboardMap,
                    calibratedFretboardMap: camera.calibratedFretboardMap,
                    calibration: calibration,
                    isLandscape: isLandscape,
                    calibrationRequestID: calibrationRequestID,
                    onCalibrationConverted: { rect in
                        guard let rect else {
                            print("Calibration conversion failed")
                            return
                        }

                        camera.startObjectTracking(rect: rect)
                        isCalibrating = false
                    }
                )
                .frame(
                    width: isLandscape ? height : width,
                    height: isLandscape ? width : height
                )
                .rotationEffect(
                    .degrees(isLandscape ? 90 : 0)
                )
                .position(
                    x: width / 2,
                    y: height / 2
                )
                if isCalibrating {
                    FretboardCalibrationOverlay(
                        calibration: $calibration
                    )
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(
                            camera.landmarks.isEmpty
                                ? Color.orange
                                : Color.green
                        )
                        .frame(width: 9, height: 9)

                    Text(
                        camera.landmarks.isEmpty
                            ? "Searching for hand"
                            : "Hand detected"
                    )
                    .font(.caption)
                    .foregroundStyle(Color.white)
                }
                .padding(10)
                .background(
                    Color.black.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipped()
            .clipShape(
                RoundedRectangle(cornerRadius: 16)
            )
        }
    }


    // MARK: - Practice Controls

    private var practiceControls: some View {

        VStack(alignment: .leading, spacing: 12) {

            Text("Guitar Tutor")
                .font(.title2)
                .bold()

            
            // MARK: - Guided Practice

            VStack(alignment: .leading, spacing: 8) {

                Text("GUIDED PRACTICE")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("C Major")
                    .font(.largeTitle)
                    .bold()

                Text("Position your fingers on the fretboard.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(
                maxWidth: .infinity,
                alignment: .leading
            )
            .background(
                Color.secondary.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 14)
            )


            // MARK: - Automatic Fretboard Scan

            VStack(alignment: .leading, spacing: 10) {
                Label("CAMERA PRACTICE", systemImage: "camera")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(practiceGuidance)
                    .font(.headline)

                if camera.calibratedFretboardMap == nil {
                    Text(camera.scanResult.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if camera.scanResult.status == .searching ||
                       camera.scanResult.status == .scanning {
                        ProgressView(
                            value: Double(camera.scanResult.acceptedFrames),
                            total: Double(camera.scanResult.requiredFrames)
                        )
                        .accessibilityLabel(
                            "Calibration progress, \(camera.scanResult.acceptedFrames) of \(camera.scanResult.requiredFrames) stable frames"
                        )
                    }
                }

                Button {
                    reverseFretDirection = false
                    firstFretConfirmed = false
                    camera.clearFirstPositionConfirmation()
                    camera.startAutoScan()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .frame(
                maxWidth: .infinity,
                alignment: .leading
            )
            .background(
                Color.secondary.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 14)
            )


            // MARK: - Experimental C Major Audio Recognition

            VStack(alignment: .leading, spacing: 8) {
                Label("AUDIO PRACTICE", systemImage: "waveform")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(chordAudio.displayState.message)
                    .font(.headline)
                    .foregroundStyle(audioStatusColor)

                Text("Strum C major. Audio checks pitch classes; it does not verify each string or the exact fingering.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.secondary.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 14)
            )

            
            // MARK: - C Major Fret Confirmation

            if let readiness = cMajorReadiness {

                VStack(alignment: .leading, spacing: 12) {

                    Text("C MAJOR CALIBRATION")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if readiness.status == .needsConfirmation {
                        Text("Confirm physical fret 1")
                            .font(.headline)

                        Text(
                            "Check that fret 1 is the first space after the nut. " +
                            "Reverse the detected direction if the labels run the wrong way."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                        Toggle(
                            "Reverse fret direction",
                            isOn: $reverseFretDirection
                        )
                        .onChange(of: reverseFretDirection) { _, _ in
                            firstFretConfirmed = false
                            camera.clearFirstPositionConfirmation()
                        }

                        Button {
                            camera.confirmFirstPosition(
                                reverseDirection: reverseFretDirection
                            )
                            firstFretConfirmed =
                                camera.confirmedFirstPosition != nil
                        } label: {
                            Label(
                                "Confirm physical fret 1",
                                systemImage: "checkmark.circle"
                            )
                        }
                        .buttonStyle(.borderedProminent)

                        Text(readiness.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if camera.confirmedFirstPosition != nil {
                        Label(
                            "First-position mapping ready",
                            systemImage: "checkmark.circle.fill"
                        )
                        .foregroundStyle(.green)
                    }

                    if readiness.status == .ready {

                        Label(
                            "Ready for C Major Finger Mapping",
                            systemImage: "checkmark.circle.fill"
                        )
                        .foregroundStyle(.green)

                    } else if readiness.status == .needsRescan {

                        Label(
                            "Please rescan the fretboard",
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)
                    }
                    
                    // MARK: - Finger-to-Fret Diagnostics

                    if camera.confirmedFirstPosition != nil {

                        Divider()

                        
                        HStack(spacing: 8) {

                            switch camera.trackingQuality {

                            case .reliable:
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)

                            case .uncertain:
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)

                            case .lost:
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red)
                            }

                            Text(camera.trackingQuality.message)
                                .font(.caption)
                        }

                        Text("LIVE FINGER POSITION")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if camera.fingerFretMatches.isEmpty {

                            Text("Position your fretting hand on the neck.")
                                .font(.subheadline)
                                .foregroundStyle(.orange)

                        } else {

                            ForEach(camera.fingerFretMatches) { match in

                                HStack {

                                    Text(match.finger.rawValue)

                                    Spacer()

                                    if let fret = match.fretNumber {

                                        Text("Fret \(fret)")
                                            .foregroundStyle(.green)

                                    } else {

                                        Text("Outside confirmed frets")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .font(.subheadline)
                            }
                        }
                    }

                }
                .padding()
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
                .background(
                    Color.blue.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 14)
                )
            }


            DisclosureGroup("Advanced and diagnostics") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("CHORD AUDIO DIAGNOSTICS")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(chordAudio.diagnosticSummary)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)

                    if let analysis = chordAudio.latestAnalysis {
                        Text("C/E/G pitch classes: \(analysis.presentPitchClasses.joined(separator: ", "))")
                            .font(.caption)
                        Text("Confidence: \(Int(analysis.confidence * 100))% · Input RMS: \(String(format: "%.3f", analysis.rms))")
                            .font(.caption)
                    }

                    Divider()

                    Text("FRETTING HAND SELECTION")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(camera.handSelectionDiagnostic)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)

                    Text("Core ML hand detections: \(camera.coreMLHandDetectionCount) (visualization only)")
                        .font(.caption)

                    Divider()

            // MARK: - Saved Fretboard Map

            if let map = camera.calibratedFretboardMap {

                VStack(alignment: .leading, spacing: 10) {

                    Label(
                        "Fretboard Map Created",
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.headline)
                    .foregroundStyle(.green)

                    Text(
                        "Mapped fret candidates: \(map.frets.count)"
                    )

                    Text(
                        "Accepted frames: \(map.acceptedFrames)"
                    )

                    Text(
                        map.physicalNumberingVerified
                            ? "Physical numbering: verified"
                            : "Physical numbering: provisional"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Text("Live neck tracking is active for this practice session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                }
                .padding()
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
                .background(
                    Color.green.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 14)
                )
            }

            
            Button {
                isCalibrating.toggle()
            } label: {
                Label(
                    isCalibrating
                        ? "Finish Calibration"
                        : "Calibrate Fretboard",
                    systemImage: "viewfinder"
                )
            }
            .buttonStyle(.borderedProminent)

            Button {
                calibration.reset()
                isCalibrating = true
            } label: {
                Label(
                    "Reset Calibration",
                    systemImage: "arrow.counterclockwise"
                )
            }
            .buttonStyle(.bordered)
            
            Button {
                if camera.isTracking {
                    camera.stopObjectTracking()
                } else {
                    calibrationRequestID += 1
                }
            } label: {
                Label(
                    camera.isTracking
                        ? "Stop Tracking"
                        : "Start Tracking",
                    systemImage: "viewfinder"
                )
            }
            .buttonStyle(.borderedProminent)
            
            
            Button {
                Task.detached(priority: .userInitiated) {
                    do {
                        let validator = try CoreMLModelValidator()

                        try validator.testImage(
                            named: "GuitarTest"
                        )

                        print("Core ML validation succeeded!")

                    } catch {
                        print(
                            "Core ML validation failed:",
                            error.localizedDescription
                        )
                    }
                }
            } label: {
                Label(
                    "Test Core ML Model",
                    systemImage: "brain"
                )
            }
            .buttonStyle(.bordered)

            
            Button {
                showCoreMLDebug = true
            } label: {
                Label(
                    "View Core ML Predictions",
                    systemImage: "eye"
                )
            }
            .buttonStyle(.borderedProminent)


            Label(
                camera.landmarks.isEmpty
                    ? "No hand detected"
                    : "Tracking \(camera.landmarks.count) landmarks",
                systemImage: "hand.raised"
            )
            .font(.subheadline)

            if let error = camera.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.red)
            }

            Text("Audio feedback is available in Audio Practice.")
                .font(.caption)
                .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
    }
    
    

    // MARK: - Landscape Layout

    private var landscapeLayout: some View {

        GeometryReader { geometry in

            let controlsWidth = min(
                250,
                geometry.size.width * 0.35
            )

            HStack(spacing: 12) {

                cameraView(isLandscape: true)

                ScrollView {
                    practiceControls
                }
                .frame(
                    width: controlsWidth,
                    height: geometry.size.height
                )
            }
        }
        .padding(8)
    }

    // MARK: - Portrait Layout

    
    private var portraitLayout: some View {

        GeometryReader { geometry in

            VStack(spacing: 12) {

                cameraView(isLandscape: false)
                    .frame(
                        height: min(
                            300,
                            geometry.size.height * 0.48
                        )
                    )

                ScrollView {
                    practiceControls
                }
                .frame(maxHeight: .infinity)
            }
            .frame(
                width: geometry.size.width,
                height: geometry.size.height
            )
        }
        .padding(8)
    }
}
