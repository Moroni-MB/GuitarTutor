//
//  CameraPracticeView.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 11/5/26.
//



import SwiftUI

struct CameraPracticeView: View {

    @StateObject private var camera = CameraManager()
    
    @State private var calibration = FretboardCalibration()
    @State private var isCalibrating = false
    @State private var calibrationRequestID = 0
    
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
            camera.startCamera()
        }
        .onDisappear {
            camera.stopCamera()
        }
        .sheet(isPresented: $showCoreMLDebug) {
            CoreMLDebugView()
        }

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

                Text("AUTOMATIC FRETBOARD SCAN")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(camera.scanResult.status.rawValue)
                    .font(.headline)

                Text(camera.scanResult.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                ProgressView(
                    value: Double(camera.scanResult.acceptedFrames),
                    total: Double(camera.scanResult.requiredFrames)
                )

                Text(
                    "Stable frames: " +
                    "\(camera.scanResult.acceptedFrames)/" +
                    "\(camera.scanResult.requiredFrames)"
                )
                .font(.caption)

                Text(
                    "Detected fret candidates: " +
                    "\(camera.scanResult.detectedFrets)"
                )
                .font(.caption)

                // Scan Fretboard button
                Button {

                    if camera.scanResult.status == .scanning ||
                       camera.scanResult.status == .searching {

                        camera.stopAutoScan()

                    } else {
                        
                        reverseFretDirection = false
                        firstFretConfirmed = false
                        
                        camera.clearFirstPositionConfirmation()

                        camera.startAutoScan()
                    }

                } label: {

                    Label(
                        camera.scanResult.status == .scanning ||
                        camera.scanResult.status == .searching
                            ? "Stop Scan"
                            : "Scan Fretboard",
                        systemImage: "viewfinder"
                    )
                }
                .buttonStyle(.borderedProminent)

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

            
            // MARK: - C Major Fret Confirmation

            if let readiness = cMajorReadiness {

                VStack(alignment: .leading, spacing: 12) {

                    Text("C MAJOR CALIBRATION")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Confirm First Three Frets")
                        .font(.headline)

                    Text(
                        "Check the numbered markers on your guitar. " +
                        "Fret 1 must be closest to the nut."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    Toggle(
                        "Reverse Fret Direction",
                        isOn: $reverseFretDirection
                    )
                    .onChange(of: reverseFretDirection) { _, _ in
                        firstFretConfirmed = false
                        camera.clearFirstPositionConfirmation()
                    }

                    Text(
                        reverseFretDirection
                            ? "Using reversed fret order."
                            : "Using automatically detected order."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if !readiness.firstThreeFrets.isEmpty {

                        HStack(spacing: 12) {
                            ForEach(0..<readiness.firstThreeFrets.count,
                                    id: \.self) { index in

                                VStack(spacing: 4) {

                                    Text("Fret \(index + 1)")
                                        .font(.caption)
                                        .bold()

                                    Text(
                                        "Candidate " +
                                        "\(readiness.firstThreeFrets[index].provisionalNumber)"
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    
                    Toggle(
                        "I verified physical fret 1",
                        isOn: $firstFretConfirmed
                    )
                    .disabled(
                        readiness.status == .needsRescan
                    )
                    .onChange(of: firstFretConfirmed) { _, confirmed in

                        if confirmed {
                            camera.confirmFirstPosition(
                                reverseDirection: reverseFretDirection
                            )
                        } else {
                            camera.clearFirstPositionConfirmation()
                        }
                    }

                    Text(readiness.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    if let confirmation = camera.confirmedFirstPosition {

                        VStack(alignment: .leading, spacing: 4) {

                            Label(
                                "Physical Frets Confirmed",
                                systemImage: "checkmark.circle.fill"
                            )
                            .foregroundStyle(.green)

                            Text(
                                "Fret 1 → Candidate " +
                                "\(confirmation.fret1Candidate)"
                            )

                            Text(
                                "Fret 2 → Candidate " +
                                "\(confirmation.fret2Candidate)"
                            )

                            Text(
                                "Fret 3 → Candidate " +
                                "\(confirmation.fret3Candidate)"
                            )

                            Text(
                                "Live fret positions: " +
                                "\(camera.liveFirstThreeFrets.count)/3"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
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

                    Text("Physical numbering: Not yet verified")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(
                        "The fretboard map is saved for this " +
                        "practice session. Neck tracking " +
                        "will be connected next."
                    )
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

            Text("Audio feedback coming next")
                .font(.caption)
                .foregroundStyle(.secondary)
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
