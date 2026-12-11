# GuitarTutor — Repository Guide for Coding Agents

> **Purpose:** Authoritative working context and development contract for agents contributing to GuitarTutor. Treat current source, tests, build settings, and the latest user instructions as authoritative where they differ from this guide. Historical observations are labeled as such and must be verified against the current checkout before being treated as current behavior.
>
> **Last context update:** December 11, 2026.

## 1. Project vision

GuitarTutor is an iOS guitar-learning app intended to give beginners clear, actionable feedback about both finger placement and the sound their guitar produces. The long-term flow is: open Camera Practice, position the guitar, let the app calibrate the fretboard, play, and receive useful visual and audio guidance without complicated setup.

The initial proof of concept focuses on standard C major in first position (`x32010`):

| Finger | String | Physical fret | Expected note |
|---|---|---:|---|
| Index | B (2nd) | 1 | C4 (~261.63 Hz) |
| Middle | D (4th) | 2 | E3 (~164.81 Hz) |
| Ring | A (5th) | 3 | C3 (~130.81 Hz) |

The G (3rd) and high E (1st) strings are open; the low E (6th) string is normally muted. Visual proximity to a fret does not prove that the right string is fretted or that it sounds clean. Keep detected, provisional, user-confirmed, and audio-verified information distinct. Full-neck recognition is not a prerequisite for first-position practice.

## 2. Current roadmap and verified progress

Phases are performed sequentially. Stop after each phase for review and device testing; do not begin a later phase unless requested.

Before Phase 1, the user also exercised Core ML fret candidates, five-frame calibration, map creation, geometric fret numbering, manual first-position confirmation, and Apple Vision landmarks with a physical guitar. Index/middle/ring fingertip-to-fret recognition for first-position C major was demonstrated as a prototype. This does not establish reliable string assignment or full C-major chord recognition; audio and combined feedback remain future phases.

- [x] **Phase 1 — Automatic camera-practice entry and simplified calibration.** Camera Practice starts the existing camera and automatic scan once per appearance, presents live positioning/scanning/ready guidance, offers Rescan, places developer controls in Advanced/diagnostics, and stops resources on exit. Ambiguous first-position numbering retains a manual confirmation path. Automatic readiness does not itself set `physicalNumberingVerified`. The Xcode build passed on December 11, 2026, and the user confirmed the physical-guitar checklist passed on December 11, 2026. The build emitted the existing Swift concurrency warning noted below.
- [x] **Phase 2 — Stable fretting-hand selection and occlusion-tolerant first-position tracking.** Two-hand Vision selection, first-position geometry scoring, temporal continuity, uncertain/lost landmark withholding, diagnostics, and removal of the Core ML hand box are implemented. The Xcode build passed, all 23 then-available tests passed (10 selector tests), and the user subsequently confirmed successful physical-iPhone fretting-hand selection while strumming. Edge cases such as sustained occlusion, unusual camera angles, and extended tracking loss remain unverified and documented.
- [ ] **Phase 3 — C major audio recognition and sensitivity.** Validate individual plucked C3, E3, G3, C4, and E4 notes in standard tuning; improve separate polyphonic/spectral analysis for a strummed C major; account for onset/energy gating, harmonics, tuning tolerance, noise, temporal smoothing, and explicit uncertain outcomes. Do not infer each string's quality from a mixed chord spectrum. **Implementation progress (December 11, 2026):** Shared microphone capture and experimental Goertzel chord analysis are implemented. Physical testing confirmed the tuner and camera calibration worked, but C-major feedback did not update during the strum test. The likely cause was a fixed 0.01 RMS gate followed by a 0.004 per-note amplitude floor: observed input RMS values around 0.0005–0.0047 were rejected before or during spectral evidence scoring. This update adds a bounded noise-relative activity gate, lowers the absolute tone floor while retaining the relative RMS threshold and C/E/G evidence requirement, keeps the existing 8,192-sample window and 50% overlap, and reports RMS/noise/gate/classification diagnostics. The Xcode build succeeded, and all 29 unit/UI tests passed, including synthetic normal/loud C major, quiet noise, silence, incorrect chord, detuning, a 100 ms transient window, smoothing, and shared capture-consumer bookkeeping. Synthetic tests do not establish physical-guitar accuracy. **Physical-device validation remains pending.**
- [ ] **Phase 4 — Fuse camera and audio feedback.** Treat audio as evidence of sounding chord quality and Vision as support for finger/fret coaching. Preserve useful audio feedback when video is uncertain and avoid claiming success when audio is uncertain. Keep beginner-facing feedback simple and do not require six-string vision mapping for the initial prototype.
- [ ] **Phase 5 — Regression testing and usability polish.** Cover opening/closing practice, startup, first-three-fret mapping, occlusion, nut direction/mirroring, guitar movement, rescan, permissions, camera/audio coexistence, and device performance. Record what was actually tested.

Deferred beyond these phases unless explicitly reprioritized: progressive multi-frame/full 12-fret reconstruction, robust six-string visual mapping, broad guitar/viewpoint/lighting coverage, and mature polyphonic chord recognition.

## 3. Architecture and responsibilities

The app uses Swift and SwiftUI for the iOS user experience; AVFoundation for camera capture and audio input; Core ML for on-device fret candidates; and Apple Vision for hand landmarks and object tracking. Keep detection, calibration, physical numbering, tracking, hand landmarks, string mapping, and audio evaluation as distinct responsibilities.

| Component | Responsibility and guardrails |
|---|---|
| `CameraPracticeView.swift` | Practice UI, camera lifecycle entry/exit, calibration guidance, Rescan, and access to advanced controls. Keep auto-start idempotent across SwiftUI view updates. |
| `CameraManager.swift` | Owns capture session/frame processing, Core ML and Vision paths, auto-scan/map creation, tracking and recovery, and published camera-practice state. Sensitive to queue ownership; make small changes rather than rewriting it. |
| `CameraPreview.swift` | Camera preview and detection/map/tracking/hand overlays. Preserve established transforms and overlay alignment. |
| `LiveFretboardDetector.swift`, `FretboardDetectionDecoder.swift` | Core ML model loading/preprocessing and decoding detections. Verify model/resource names and target membership in the current project. |
| `FretboardAutoCalibrator.swift`, `CalibratedFretboardMap.swift` | Stable-frame acceptance and aggregation into a calibrated map. A map is not by itself proof of physical fret numbering. |
| `FretboardGeometryAnalyzer.swift`, `FretboardMapGeometryAnalyzer.swift`, `CMajorCalibrationValidator.swift` | Geometric ordering, spacing/direction diagnostics, and first-position readiness. Direction confidence is not a calibrated probability. |
| `FretboardTracker.swift` | Vision tracking and movement safeguards. Preserve geometry and reject ambiguous recovery. |
| `HandPoseDetector.swift`, `FrettingHandSelector.swift` | Vision requests up to two hand poses; the selector uses first-position fret geometry and temporal continuity to choose which landmarks represent the fretting hand. Nonzero landmarks do not establish string mapping. |
| `AudioCaptureService.swift` | Owns the shared AVAudioEngine input/tap and fans frames to registered consumers; only stops the session after the last consumer releases it. |
| `AudioManager.swift`, `PitchDetector.swift` | Monophonic pitch/tuner path. Preserve it for single-note Audio Practice. |
| `CMajorAudioPracticeModel.swift`, `CMajorChordAnalyzer.swift` | Camera Practice audio lifecycle/UI state and separate Goertzel-based pitch-class evidence for experimental C-major recognition. It cannot verify each string or the exact voicing. |
| `CoreMLDebugView.swift`, `CoreMLModelValidator.swift` | Still-image/model/crop diagnostics. Keep diagnostic tools from blocking or cluttering primary practice. |

The current C-major readiness validator should establish that the first three positions are suitable for the task; do not make detection of all 12 frets mandatory. Confirm exact symbols, files, and target membership from the checkout before changing them.

## 4. Architecture decisions and invariants

- **On-device Core ML:** fret candidates are processed locally for interactive use and privacy. YOLO class labels for individual fret numbers have been inconsistent; spatial candidates plus geometric ordering have been more useful.
- **Geometry-based ordering:** order candidate frets along the neck axis and use approximate equal-tempered spacing (`2^(-1/12) ≈ 0.943874`) to assess sequence/gaps. Geometry may infer the nut direction incorrectly, so treat physical numbering as uncertain unless confirmed or sufficiently supported by the current readiness flow.
- **Apple Vision for hand landmarks:** prefer Vision landmarks over the YOLO `hand` box for finger positions. The YOLO hand class has sometimes mistaken a player's head for a hand or missed a fretting hand wrapped beneath the neck.
- **Geometry-preserving tracking:** preserve the calibrated map's fret spacing. Historical work found arbitrary scaling from a resized Vision tracking rectangle distorted fret positions; translation from neck-center movement, with cautious Core ML alignment corrections, was preferred. Any changes must be checked against current source and device behavior.
- **Queue ownership:** use `sessionQueue` for capture-session operations, `visionQueue` for frame/Vision/calibration work, and the main actor/queue for SwiftUI-published state. Avoid duplicate sessions, repeated scan requests, stale lifecycle callbacks, and synchronous dispatch onto the same serial queue.
- **Preserve successful behavior:** do not alter Core ML landscape rotation, preview mirroring, coordinate conversions, geometry-preserving tracking, or recovery without a demonstrated need and appropriate device verification.
- **Tracking reliability must not hard-gate finger mapping:** a strict `frameTrackingQuality == .reliable` condition in the experimental finger-to-fret mapping suppressed useful matches when the hand covered fret wires. Removing that condition restored finger recognition. Do not reintroduce it as a hard requirement; tracking quality may inform confidence, but should not eliminate otherwise useful occlusion-tolerant estimates.
- **Privacy:** process camera and microphone data on-device where possible. Do not upload or persist user audio/video without an explicit product requirement and consent.

### Coordinate contract

The calibrated map and preview overlays have historically used normalized camera coordinates with a top-left origin. Vision observations use oriented coordinates with a different origin/orientation. The preview can be mirrored while video output is not. Preserve the conversions at each boundary and test overlays on a physical device when changing orientation, mirroring, aspect-fill, letterboxing, or preview-layer conversion. Algebraic round-trip correctness alone does not establish physical alignment.

Historical configuration included unmirrored video output, a mirrored preview, Core ML rotation of 90 degrees for landscape and 0 degrees for portrait, Vision hand detection with `.up`, and tracking with `.right`; verify all of these in source before relying on them. Previous overlay bugs included a tracked box below or vertical to the neck and distorted after tracking. Green overlays represented live Core ML detections, orange markers calibrated/tracked fret positions, purple the original calibration region, yellow the tracked region, and hand landmarks Vision points.

## 5. Known limitations and historical lessons

### Current or previously observed limitations

- Hand occlusion can reduce Core ML fret detections and degrade Vision object tracking confidence, even while Apple Vision landmark dots remain visible.
- Tracking may drift; repetitive fret geometry can make a one-fret-shift recovery plausible. Large motion may exceed safeguards, and complete loss/reacquisition has historically been limited. Recovery remains experimental.
- Fret candidates may be missed or hidden by the hand, especially near the nut. Historical map aggregation started tracks from the first accepted frame, so a fret absent in that frame could not be added later. Verify whether this remains true before changing calibration.
- Geometry may infer the wrong nut direction or flag a missing gap. A stable map and candidate count do not prove verified physical numbering or complete coverage.
- Vision landmarks can be intermittent (historically up to 21 landmarks in some frames and often none), and do not by themselves prove fingertip identity, string intersection, or correct fretting-hand detection.
- Physical fret numbering, reliable 1–12 reconstruction, six-string perspective mapping, broad guitar/viewpoint/lighting coverage, and robust polyphonic chord recognition remain unresolved/deferred.
- **Swift concurrency/build warnings observed December 11, 2026:** the `AVCaptureVideoDataOutputSampleBufferDelegate` main-actor-isolated conformance warning in `CameraManager.swift` remains. The build also reports existing isolation/concurrency warnings in `CameraPracticeView.swift` and `CoreMLDebugView.swift`, plus a deprecated `UIScreen.main` use in `CameraPreview.swift`. These warnings were not addressed by the audio implementation; recheck diagnostics before claiming them fixed.

### Lessons from previous experiments

- A PyTorch/Colab versus Core ML comparison initially appeared to show poor model parity and zero crop detections. The crop box was not positioned over the guitar; a valid crop later produced 13 detections including hand and a 12-candidate geometric map. Validate crop, preprocessing, and rotation before attributing failures to model conversion.
- Landscape detection initially failed while portrait worked. Core ML input rotation restored landscape detections; a negative-90-degree experiment appeared upside down, while +90 degrees worked in the tested setup. Avoid casual rotation/preview-transform changes.
- YOLO spatial fret detections can be useful even when class predictions are wrong; geometry is a separate numbering responsibility.
- Strict spacing validation initially rejected many calibration frames. Direction-sensitive geometry and more tolerant frame matching improved calibration.
- Vision tracker resizing distorted saved fret geometry. Translation of the saved map preserved fret spacing better than scaling individual fret distances.
- The strict `frameTrackingQuality == .reliable` finger-mapping gate suppressed otherwise useful matches during hand occlusion. Removing just that condition restored finger tracking. Never restore it as a hard gate.
- Historical physical-guitar scans often reached five accepted frames and produced roughly 8–11 map candidates; direction sometimes reversed, and occasional missing-gap warnings remained. These observations are historical evidence, not a guarantee of current accuracy.
- PhotosPicker/crop tooling enabled deterministic still-image diagnostics across guitar types and viewpoints, but cannot validate live occlusion, movement, hand placement, or audio.

## 6. Validation and testing guidance

- Build with the available Xcode scheme and report the actual result, warnings, and errors. Prefer the Xcode `BuildProject` integration when available. Do not claim a build passed without running it.
- Device testing is required for camera orientation/mirroring, overlays, hand occlusion, movement/recovery, and camera/audio coexistence. Do not claim device validation from a still image or simulator alone.
- For calibration checks, keep the nut and at least frets 1–5 visible, hold steady, record meaningful scan diagnostics (candidate counts, accepted frames, final map size, direction/gaps, and readiness), and repeat scans to assess consistency.
- Check both displayed nut directions when feasible, gentle guitar movement, hand-above/under-neck playing posture, Rescan, rapid exit/re-entry, camera permissions, portrait/landscape, and full-image/crop behavior as relevant to the change.
- For audio work, test individual notes and silence/noise before chord claims. Test correct C, wrong chords, muted strings, tuning deviations, and background noise. A monophonic detector cannot validate every note in a strummed chord.
- Record expected behavior, observed behavior, and pass/fail/uncertain conclusions. Do not infer accuracy percentages from anecdotal tests. Prefer meaningful state-transition diagnostics over per-frame log spam.

## 7. Development and Git safety guidelines

1. Before any changes, check the active branch and working-tree status. Follow the user's required branch. If the branch is wrong or unexpected local changes are present, stop and ask before proceeding. Preserve unrelated local changes, especially Xcode user interface state files.
2. Never switch to, modify, or merge into `main` when prohibited by the user. Do not force-push, reset, discard existing changes, commit, or push unless explicitly authorized.
3. Read this guide and inspect relevant source, tests, target/build settings, and project structure before editing. Current checkout and test results override historical notes here.
4. Make small, maintainable, reversible changes scoped to the request. Do not rewrite `CameraManager.swift` wholesale or modify unrelated app behavior.
5. Preserve working Core ML, Vision, calibration, coordinate, mirroring, tracking/recovery, and audio behavior unless the task explicitly requires a change.
6. Audit queue ownership and lifecycle races. Ensure camera startup is idempotent and that camera/scanning stop when Camera Practice exits.
7. Keep uncertainty explicit; do not silently promote provisional detections to confirmed physical numbering or audio-verified notes.
8. Do not fabricate validation. State what was built/tested, what warnings remain, and what still needs physical-device confirmation.
9. After work, summarize modified files, behavior, validation and remaining limitations. Update this guide after confirmed milestones, but do not mark a phase physically tested until the user confirms the device results.
10. Stop after the requested phase. Do not begin later audio, tracking, or integration phases without authorization.

## 8. Historical project context

The original roadmap emphasized first-position C-major chord recognition before progressive 12-fret calibration. An earlier readiness test on December 9, 2026 reached five accepted calibration frames and maps of 8–9 candidates; logs said `needsConfirmation` with three candidate first-position frets. A screenshot showed the headstock on the left and labels increasing left-to-right, but this did not verify physical numbering. A possible gap between candidates 6 and 7 was observed in one run. Phase 1 automation and device confirmation were subsequently completed as recorded above.

Historical still-image tests reported a valid crop with 13 detections including a hand and a geometric 12-candidate map. Historical live tests found roughly 9–12 fret detections after landscape rotation was corrected. These results explain design choices but should not substitute for current source inspection or fresh validation.

## 9. Useful Apple documentation

- [AVFoundation](https://developer.apple.com/documentation/avfoundation)
- [Core ML](https://developer.apple.com/documentation/coreml)
- [Vision](https://developer.apple.com/documentation/vision)
- [VNDetectHumanHandPoseRequest](https://developer.apple.com/documentation/vision/vndetecthumanhandposerequest)
- [VNTrackObjectRequest](https://developer.apple.com/documentation/vision/vntrackobjectrequest)
- [AVCaptureVideoPreviewLayer](https://developer.apple.com/documentation/avfoundation/avcapturevideopreviewlayer)
