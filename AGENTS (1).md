# GuitarTutor — Repository Guide for Coding Agents

> **Purpose:** This file is the working context and development contract for Codex and other coding agents contributing to GuitarTutor. Read it before making changes. Treat the actual repository source code, tests, build settings, and current user instructions as authoritative when they differ from this historical project summary.
>
> **Last context update:** December 11, 2026. This document summarizes development discussions and selected Swift files/logs shared through that date. It is **not** a claim that every file or feature has been verified against the current checkout.


## CURRENT IMPLEMENTATION CONTRACT — December 11, 2026 (supersedes older roadmap and "NEXT" instructions below)

**Read this section first.** Older sections document history and may refer to milestones as unfinished that have since been demonstrated. The real Xcode project is authoritative; uploaded Swift files may include historical versions and duplicate names. Identify the files actually in the Xcode target before editing. Do not copy all uploaded variants into the target.

### Verified progress and known limitations

- Core ML fret candidates, five-frame automatic calibration, map creation, geometric fret numbering, manual first-position confirmation, and Apple Vision hand landmarks have been exercised with a **physical guitar**. The user demonstrated index/middle/ring fingertip-to-fret recognition for first-position C major. This is a successful prototype test, **not** proof of reliable string assignment or full C chord recognition.
- Apple Vision hand landmark dots remained visible even when fingers covered fret wires. When fingers occluded frets, Core ML fret counts and Vision object tracking could degrade, so fretboard position confidence fell.
- A strict reliability condition `frameTrackingQuality == .reliable` added to the experimental finger-to-fret mapping `if` in `CameraManager.captureOutput()` suppressed otherwise useful finger matches. **Removing only that condition restored finger tracking. Do not reintroduce it as a hard gate.** Treat tracking quality as advisory, allow short-lived occlusion-tolerant estimates, and distinguish provisional from verified feedback.
- The current UI requires too many actions: enter Camera Practice, start scan/tracking, wait, confirm direction/first fret, then practice. This forces the player to reposition their guitar after calibration. Goal: **opening Camera Practice automatically starts the camera and scanning**, gives actionable on-screen guidance, and enters C-major practice as soon as first-position calibration is sufficiently trustworthy. Keep manual override for ambiguous nut/first-fret identification and developer controls in a debug/advanced area.
- The `PitchDetector.swift` implementation is a **monophonic YIN-style detector**; it cannot validate all notes of a strummed chord. `GuitarNote` and `MusicNote` map single frequencies to notes. Design a separate polyphonic/chroma or spectral chord analyzer; test against actual strums and harmonics. Do not claim individual-string diagnosis from a mixed spectrum alone.
- Full 12-fret reconstruction, multi-view accumulated calibration, and precise six-string visual mapping are **deferred**, not blockers for first-position C major.

### Active phases and acceptance criteria (complete sequentially; stop after each phase for review/device test)

- [x] **Phase 1 — Automatic camera-practice entry and reduced-friction calibration.** Trace `ContentView` → `CameraPracticeView` → `CameraManager` lifecycle; start camera and auto-scan once on appearance (not repeatedly on SwiftUI body updates), stop/release resources on exit, show searching/positioning/scanning/ready messages, preserve restart/rescan and errors. Do not automatically mark physical fret 1 verified merely because candidates were found. If direction is ambiguous, show minimal confirmation; otherwise proceed without a mandatory button. Preserve user-confirmed first-position mapping across brief occlusions; invalidate appropriately on true rescan. **Implementation and Xcode build completed; user confirmed the physical-guitar checklist passed on December 11, 2026.**
- [ ] **Phase 2 — Occlusion-tolerant first-position tracking.** Keep a last-good verified fretboard map for a bounded interval when hand covers fret wires; use Vision hand landmarks independently of Core ML fret visibility; show estimated/uncertain placement instead of deleting all matches immediately. Expire stale estimates, detect actual tracking loss, recover when possible, and prevent false "correct chord" visual claims. Avoid moving the stored map with unverified tracker jumps. Retain working coordinate conversions, mirroring, and overlay alignment.
- [ ] **Phase 3 — C major audio recognition.** First validate individual plucked C3 (~130.81 Hz), E3 (~164.81 Hz), G3 (196 Hz), C4 (~261.63 Hz), E4 (~329.63 Hz) notes in standard tuning, then add a separate simultaneous-note/chroma analysis of a strummed C major. Include strum onset/energy gating, harmonic interference, tuning tolerance, noise handling, temporal smoothing, and explicit unknown/low-confidence outcomes. Test correct C, wrong chords, muted strings, silence, and background noise. Avoid falsely reporting that every string rang clearly based only on chord-class evidence.
- [ ] **Phase 4 — Fuse camera and audio feedback.** Audio is primary evidence of sounding chord quality; Vision supports finger/fret coaching. If video is uncertain, audio still works and UI should say placement is uncertain. If audio is uncertain, do not claim chord success from finger position. Provide simple beginner feedback, no verbose debug UI by default. Do not require six-string vision mapping for the initial prototype.
- [ ] **Phase 5 — Regression tests and usability polish.** Repeat opening/closing practice, automatic startup, successful first-three-fret mapping, occlusion, left/right nut and preview mirroring, moving guitar, rescan, permissions, audio session interaction, and device performance. Log meaningful state transitions instead of every frame. Document what was actually tested.

### Architecture and implementation guardrails

1. **Start with Phase 1 only.** Before editing, inspect the current Xcode target's `CameraManager.swift`, `CameraPracticeView.swift`, `ContentView.swift`, `CameraPreview.swift`, and calibration helpers. Produce a short implementation plan and then make a minimal diff. Do not implement Phases 2–4 in the same change unless explicitly asked.
2. Preserve the successful experimental finger-mapping condition **without** the strict `frameTrackingQuality == .reliable` hard gate. Do not revert this behavior while simplifying startup.
3. Maintain queue ownership: `sessionQueue` for capture session operations, `visionQueue` for frame/vision/calibration state, main actor/queue for published SwiftUI state. Ensure auto-start is idempotent, and guard against races on appearance/disappearance and scan reset.
4. Avoid duplicate `AVAudioEngine` taps, conflicting `AVAudioSession` configurations, and expensive FFT work on the audio callback. If audio and camera run together, explicitly test microphone/camera coexistence.
5. Use consistent coordinate systems; validate preview-layer mirroring and aspect-fill transformations on device. Treat physical fret labels as user-confirmed or inferred, not guaranteed.
6. Never fabricate test results. If Xcode/device testing is unavailable, report that and provide exact manual test instructions. Keep each phase in a separate small change/commit where practical.
7. At the end of each phase: summarize changed files, behavior, build/test results, risks, and next device test; update this section's checkboxes only after verification.

### Current first-run UX target

`Open Camera Practice` → `camera + automatic scan start` → `live guidance (move guitar closer / show nut and frets 1–3 / hold steady)` → `automatic first-position readiness or minimal ambiguity confirmation` → `finger placement + microphone chord practice`. A visible **Rescan** action and advanced debug controls remain available. Do not require the player to identify all 12 frets.

### Phase 1 implementation progress — December 11, 2026

- The view now starts the existing camera session and automatic scan once per appearance. Camera lifecycle generation checks prevent a delayed stop or permission callback from overriding a newer entry.
- Calibration guidance and Rescan are in the primary UI. Developer calibration/model tools and candidate counts are under a collapsed Advanced and diagnostics disclosure.
- First-position auto-readiness requires a confident geometric nut direction, no detected missing gap among the first three candidates, and a successful existing C-major first-three-fret validation. Otherwise the existing manual direction and physical-fret-1 confirmation remains available.
- Automatic readiness does not change `CalibratedFretboardMap.physicalNumberingVerified`; physical numbering is still represented as provisional unless the map itself says otherwise.
- Xcode build passed on December 11, 2026. The build reports a Swift concurrency warning at the existing `AVCaptureVideoDataOutputSampleBufferDelegate` registration in `CameraManager.swift` about main-actor-isolated conformance; this phase did not change the frame callback architecture.
- The user confirmed the physical iPhone checklist passed on December 11, 2026, including camera startup, scan, rescan, and exit/re-entry. Phase 1 verification is complete; Phases 2–5 remain unchecked.

## 1. Mission and product vision

GuitarTutor is an iOS guitar-learning app intended to give actionable feedback about **what a player does with their fingers** and **what the guitar actually sounds like**. The long-term experience is: place the guitar in the camera, calibrate the fretboard, begin playing, and receive clear guidance about finger placement, strings, frets, and notes/chords. Keep the experience accessible to beginners and avoid unnecessary manual setup.

The current proof-of-concept target is **C major in first position**, not perfect full-neck recognition. Standard open C major is `x32010`:

| Finger | String | Physical fret | Expected sounding note |
|---|---|---:|---|
| Index | B (2nd) | 1 | C4 (~261.63 Hz) |
| Middle | D (4th) | 2 | E3 (~164.81 Hz) |
| Ring | A (5th) | 3 | C3 (~130.81 Hz) |

The G (3rd) and high E (1st) strings ring open; the low E (6th) string is normally muted. A finger visually near a fret does **not** prove the correct string is pressed or the note sounds clean. Start by checking individually plucked strings with audio, then expand to simultaneous chord recognition.

## 2. Current priority and roadmap

**Decision:** Deliver an end-to-end first C-major chord experiment before implementing progressive 12-fret calibration. Preserve existing working components. Favor narrow, testable changes over a large rewrite.

### Current milestone: Stage B.4 — First C major chord recognition

- [x] **B.4.1a — Initial first-position readiness diagnostics.** `CMajorCalibrationValidator` was introduced and connected after map creation; logs show `needsConfirmation` and three candidate positions. This does **not** verify physical numbering.
- [ ] **B.4.1b — Nut and first-fret confirmation UI (NEXT).** After automatic calibration, confirm which displayed end contains the nut and whether the first marker is physical fret 1. Use that input to correct ordering and persist a *verified* mapping. Do not simply flip booleans while leaving incorrectly ordered geometry.
- [ ] **B.4.1c — Validate frets 1–3.** Confirm distinct consecutive physical fret spaces, check missing-gap warnings near the nut, and expose an explicit ready/not-ready state.
- [ ] **B.4.2 — Apple Vision fingertip-to-fret mapping.** Display individual landmarks with correct preview transforms, determine likely fret regions for index/middle/ring fingers, and expose confidence/unknown states.
- [ ] **B.4.3 — String mapping.** Estimate six string paths and determine finger/string intersection; account for camera perspective and finger occlusion.
- [ ] **B.4.4 — Audio + vision integration.** Reuse existing AVFoundation pitch detection; start with one string plucked at a time, compare expected vs detected notes, then attempt multi-note chord analysis.
- [ ] **B.4.5 — First C-major feedback experiment.** Give specific, uncertainty-aware feedback about placement and sounding notes.

### Future work, intentionally deferred

- [ ] Progressive calibration that **accumulates distinct fret observations across frames**, rather than demanding all 12 at once.
- [ ] Motion-compensated merging when the guitar moves during calibration; avoid duplicate tracks.
- [ ] Reliable identification of **physical frets 1–12**, nut detection/confirmation, and gap reconstruction with uncertainty.
- [ ] Better calibration progress UI and graceful partial-map readiness for chords using only a few frets.
- [ ] Tracking across large rotations, changes in depth/scale, occlusions, and complete loss/reacquisition.
- [ ] Broader guitar types, camera viewpoints, and challenging lighting; evaluate with repeatable datasets.
- [ ] More robust polyphonic chord recognition and pedagogical feedback.

**Do not turn the 12-fret target into a mandatory prerequisite for first-position C-major practice.**

## 3. Platform, technologies, and why we chose them

- **Swift / SwiftUI, iOS / Xcode:** native camera/audio access and a responsive practice UI.
- **AVFoundation:** camera capture (`AVCaptureSession`, `AVCaptureVideoDataOutput`) and microphone/audio processing (`AVAudioEngine`). Existing audio experiments detected frequency/note; background noise and multi-note chord detection remain challenges.
- **Core ML:** on-device inference for guitar fret candidates, using a converted YOLO segmentation/detection model. On-device processing avoids requiring network inference for every frame and is appropriate for interactive practice. Model file used in shared code: `guitartutor_frets.mlmodelc` (compiled resource name; verify actual model bundle and generated interfaces in repo).
- **Apple Vision:** hand-pose landmarks and `VNTrackObjectRequest`/`VNSequenceRequestHandler` for tracking. We deliberately prefer Vision landmarks for finger positions over the YOLO `hand` box because the YOLO hand class sometimes confused the player's head with a hand and missed a fretting hand wrapped underneath the neck.
- **Geometry post-processing:** order fret candidates along a principal neck axis; exploit approximate equal-tempered spacing ratio `2^(-1/12) ≈ 0.943874`; detect implausible gaps; maintain a calibrated fret map. Geometry is useful because YOLO class labels for individual fret numbers have often been wrong despite good spatial detections.
- **Manual PhotosPicker/crop test tooling:** used to test multiple photographs without hardcoding images. This was diagnostic infrastructure and should not block or interfere with live camera practice.

The architecture intentionally separates **model detections**, **calibration**, **physical numbering**, **tracking**, **hand landmarks**, **string mapping**, and **audio evaluation**. Avoid treating provisional candidate indices as verified physical fret numbers.

## 4. Important source files and responsibilities

These names come from previously shared source; confirm exact paths, types, and signatures in the current repository before editing.

| File | Role / important notes |
|---|---|
| `CameraManager.swift` | Owns `AVCaptureSession`, camera frame processing, Core ML invocation, Vision hand landmarks, auto-scan, map creation, tracking, verification, recovery, and SwiftUI-published state. Complex and sensitive to queue/threading issues. |
| `CameraPreview.swift` | `AVCaptureVideoPreviewLayer` plus green detection boxes, orange numbered markers, purple original calibration region, and yellow tracked region. Coordinate conventions are critical. |
| `CameraPracticeView.swift` | Camera practice UI, scan button, calibration status, map display, and forthcoming nut/first-fret confirmation controls. |
| `LiveFretboardDetector.swift` | Loads Core ML model, preprocesses camera frames, handles rotation/letterboxing and model output; some variants expose `detectWithCameraBoxes(...)`. |
| `FretboardDetectionDecoder.swift` | Decodes YOLO output to `FretDetection`, confidence threshold, class IDs, bounding boxes, mask coefficients, and NMS. |
| `FretboardGeometryAnalyzer.swift` | Geometric ordering, neck angle, spacing ratios/warnings, early one-missing-fret experiment. |
| `FretboardAutoCalibrator.swift` | Accepts/rejects stable calibration frames; previous target five accepted frames with at least eight candidates. |
| `CalibratedFretboardMap.swift` | `MappedFret`, `CalibratedFretboardMap`, `FretboardMapBuilder`; collects accepted frames and creates map. `physicalNumberingVerified` is available. |
| `FretboardMapGeometryAnalyzer.swift` | Estimates nut direction from spacing and flags possible missing gaps; can be confidently **wrong**. |
| `CMajorCalibrationValidator.swift` | First-position readiness diagnostic; currently distinguishes `ready`, `needsConfirmation`, `needsRescan`. Verify current implementation. |
| `FretboardTracker.swift` | Vision object tracker and movement safeguards. |
| `HandPoseDetector.swift` | Vision hand landmark extraction; verify exact landmark names and coordinate convention. |
| `AudioManager.swift` | AVFoundation microphone, frequency and musical note detection. Inspect current state before connecting audio to camera practice. |
| `CoreMLDebugView.swift`, `CoreMLModelValidator.swift` | Earlier still-image testing, cropping, segmentation and geometry diagnostics; retain as regression/debug tools. |

### Types observed in shared code

```swift
struct MappedFret {
    let provisionalNumber: Int
    let center: CGPoint
    let boundingBox: CGRect
    let observations: Int
}

struct CalibratedFretboardMap {
    let frets: [MappedFret]
    let neckRegion: CGRect
    let acceptedFrames: Int
    let createdAt: Date
    let physicalNumberingVerified: Bool
}
```

These structs use immutable fields; any confirmation/reordering likely requires constructing a **new map** and publishing it, not mutating fields in place. Preserve metadata and tracking synchronization.

## 5. Camera pipeline and coordinate contract — READ BEFORE EDITING

Historical implementation (verify against checkout):

1. Front camera uses `AVCaptureVideoDataOutput`, `sessionPreset = .vga640x480`, and processing on a dedicated `visionQueue`.
2. Video data output has `videoRotationAngle = 0` and `isVideoMirrored = false`; **preview may be mirrored**. This distinction caused major overlay bugs.
3. `CameraManager.updateCoreMLRotation(isLandscape:)` sets Core ML preprocessing rotation to `90` for landscape, `0` otherwise.
4. Vision hand detection was invoked with `.up`; object tracking with `.right` in recent tests. **Do not assume these orientations are interchangeable.**
5. The calibrated map and `CameraPreview` overlay rectangle use **normalized camera coordinates with a top-left origin**. Vision observations use a different oriented, bottom-left-based coordinate convention. The historical `.right` conversion helpers were:

```swift
private func visionRect(fromCameraRect rect: CGRect) -> CGRect {
    CGRect(x: 1 - rect.maxY, y: 1 - rect.maxX,
           width: rect.height, height: rect.width)
}

private func cameraRect(fromVisionRect rect: CGRect) -> CGRect {
    CGRect(x: 1 - rect.maxY, y: 1 - rect.maxX,
           width: rect.height, height: rect.width)
}
```

These functions round-trip algebraically, but a zero round-trip error **does not prove** orientation is physically correct. Verify with an actual screenshot and reference points. Changes to mirroring, orientation, `AVCaptureVideoPreviewLayer.layerPointConverted(fromCaptureDevicePoint:)`, letterboxing, or coordinate conversion must be tested together.

**Overlay semantics:**

- **Green:** live Core ML fret detections.
- **Orange:** numbered positions from calibrated/tracked map (historically provisional, not verified).
- **Purple dashed:** original calibrated neck region.
- **Yellow:** current tracked neck region; it should use the same camera/preview coordinate convention as purple and orange.
- **Hand landmarks:** Vision points; do not assume that nonzero count means the fretting hand is correctly identified.

Previous failures: yellow box below the neck, vertical while purple was horizontal, and squished after tracking. The best fix was to keep preview overlays in normalized camera coordinates and convert Vision rectangles **before publishing**. Preserve this contract.

## 6. Calibration and tracking design

### Existing five-frame calibration

- `FretboardAutoCalibrator` seeks stable geometry; previous configuration required five accepted frames and a minimum of eight fret candidates.
- `FretboardMapBuilder` historically stored at most five frames, started tracks **only from the first accepted frame**, matched later detections to those tracks, required four observations per mapped fret, and required eight mapped frets. Consequently, a fret absent from the first frame could never be added, even if seen in the next four frames. This is a known limitation, not proof that Core ML failed.
- `FretboardMapGeometryAnalyzer` estimates direction from ordered fret-spacing ratios and flags large gaps. It may select the wrong direction with high internal confidence. Do not interpret the score as a calibrated probability.
- A stable scan/map is **not equivalent** to verified physical fret numbering or complete fret coverage.

### Tracking evolution

- Early Vision tracking distorted the saved map when the tracker resized its box. Geometry-preserving tracking was adopted: **translate the original saved map using neck-center displacement; do not scale individual fret distances using arbitrary Vision width/height changes**.
- Core ML periodically detects frets, matches multiple positions against the translated map, and applies small, robust median-offset corrections. This works for small drift but may fail when alignment is too far off.
- A later recovery experiment generates translation hypotheses from multiple fret pairs, scores one-to-one matches, rejects ambiguous offsets, requires repeated confirmations, and can restart Vision from a recovered region.
- Recovery and movement safeguards are experimental. Repeated frets are geometrically similar, so an incorrect one-fret shift is possible. Large legitimate movement can exceed thresholds.
- The historical manager clears tracking reference when tracking ends, so complete loss/reacquisition may remain unsupported.

**Avoid piling on arbitrary thresholds.** Prefer tests that show exactly where a detection is dropped or which coordinate frame is wrong.

## 7. Experimental results and lessons learned

### Still-image / Core ML parity

- A PyTorch/Colab vs iPhone comparison initially appeared to show severe Core ML degradation, including zero cropped detections. It turned out the crop box had not been moved over the guitar. With a valid crop, a test produced **13 detections including hand** and a geometric map of **12 numbered candidates**, with no suspicious spacing ratios. The lesson: validate preprocessing/crop/rotation before blaming model conversion.
- The YOLO model's **spatial fret detections** can be useful even when its `fretN` class predictions are inconsistent. Geometric ordering is a separate responsibility.
- PhotosPicker and manual crop allowed testing electric and classical guitars and different perspectives. Difficulties included barre chords/hand occlusion, angled classical guitars, electric guitar missed frets, and first-fret occlusion causing numbering to start incorrectly.

### Live camera orientation

- Initial landscape camera tests reported zero frets; portrait worked, reporting roughly **9–12 frets** in several samples. Rotating the Core ML input appropriately restored landscape detection. A `-90°` experiment appeared upside down; the working landscape preprocessing used `+90°`.
- Do not casually change the successful rotation and preview transformations.

### Hand detection

- YOLO `hand` detection sometimes classified the player's head as a hand and missed the actual fretting hand, particularly when wrapped underneath the neck.
- Apple Vision returned up to **21 landmarks** in some frames, but also frequently zero. That proves intermittent landmark extraction, **not** correct fingertip identity, string mapping, or robust occlusion handling.
- Future tests should visually label each fingertip and confidence and ensure it is the **fretting** hand.

### Auto-scan and map creation

- Early calibration failed to reach stable frames because strict spacing validation rejected most frames. Direction-sensitive geometry and tolerant frame matching improved it.
- Multiple successful physical-guitar scans reached **5/5** and saved approximately **8–11** fret candidates; some frames had more raw detections than final mapped candidates.
- Geometry-preserving tracking kept first-to-last fret distance effectively constant in logged samples (e.g. `0.3184237`, `0.3937584`, `0.4133208` normalized units, each from different runs).
- Core ML verification often matched **6–10** saved/live frets and applied small corrections.
- Vision could still drift or report shape ratios significantly different from 1.0; recovery sometimes succeeded and sometimes reported ambiguity or tracking loss.
- Nut direction sometimes reversed between calibrations, even with high reported confidence. This motivated **explicit user confirmation** for first-position practice.

### Most recent C-major readiness test (Dec 9, 2026)

- Live calibration reached **5/5** and created maps of **8 and 9** candidates in two successful runs.
- The diagnostic printed:

```text
=== C MAJOR CALIBRATION ===
Status: needsConfirmation
Message: Confirm the nut and physical fret 1.
Candidate first-position frets: 3
```

- The provided screenshot showed headstock on the **left**, orange labels increasing from left to right, and yellow/purple regions nearly aligned. This was a visually correct *direction* in that screenshot, **not a confirmed physical numbering result**.
- One run flagged a possible missing gap between candidates 6 and 7. Other scans had no clear missing gaps.
- Physical numbering remained `Not yet verified`.

## 8. Immediate implementation brief: nut and first-fret confirmation

**Next user-requested feature (not yet completed):** add a lightweight confirmation flow in `CameraPracticeView.swift`, backed by `CameraManager.swift` and `CMajorCalibrationValidator.swift`.

Expected behavior:

1. After a successful automatic scan, show the map and provisional labels.
2. Ask which **displayed side** contains the nut/headstock (left/right); handle mirrored preview correctly. Do not infer camera coordinates from a UI label without conversion.
3. Ask the player to confirm that the first candidate is truly the **first physical fret space**, between nut and first fret wire. If not, offer rescan or a clear way to identify the actual first fret; do not silently approve a shifted sequence.
4. Reorder candidate positions as necessary and build a **new** confirmed map. Check consecutive spacing and any early missing-gap warning before marking `physicalNumberingVerified = true`.
5. Publish confirmed state to the UI and tracking map **without breaking the active Vision reference**. Preserve consistency between yellow neck box and orange markers.
6. Show `Ready for C major` only when frets 1–3 are actually established; otherwise `Needs confirmation` or `Rescan`.
7. Keep this confirmation minimal; no manual nut-plus-third-fret point selection unless unavoidable.

**Known validator caution:** the first draft of `CMajorCalibrationValidator.validate(map:nutConfirmed:firstFretConfirmed:)` checks `FretboardMapGeometryAnalyzer` direction and early gaps, then returns the first three ordered candidates if two booleans are true. **That is not sufficient** to apply the user's confirmed side or fix a reversed map. Update the data flow so confirmation changes the actual ordered mapping, not only the status.

**Integration point observed in `CameraManager.swift`:** after `fretboardMapBuilder.buildMap()` returns a non-nil `completedMap` inside `captureOutput`, the manager calls `startTrackingCalibratedMap(completedMap)` and prints `=== C MAJOR CALIBRATION ===`. Keep existing map creation and diagnostic logs while adding confirmation state. Inspect current source before choosing exact insertion points.

## 9. Testing protocol for each change

Prefer physical-guitar testing now; the user has their guitar. A photograph is useful for deterministic diagnostics but cannot validate real hand occlusion, motion, finger placement, or audio.

1. **Build:** verify target membership, model resource, and Xcode compilation. Use `xcodebuild` with an available scheme/destination; do not claim a build passed without running it.
2. **Stationary calibration:** keep nut and at least frets 1–5 visible, hold steady, scan. Record raw Core ML candidate count, accepted frames, final map count, geometry direction, gaps, and C-major readiness.
3. **Repeatability:** run at least three scans in the same setup. Compare direction, first three positions, count, and visual overlays.
4. **Mirroring/direction:** test nut/headstock on both displayed sides when possible; confirm labels increase away from nut.
5. **Tracking:** move guitar gently left/right and cover several frets. Verify orange positions preserve spacing and yellow box follows neck; avoid assuming a stable box proves accurate fret positions.
6. **Hand:** test hand above and underneath neck in actual playing posture; count and visualize individual Vision fingertips, not only total landmarks.
7. **Audio:** pluck strings individually and compare expected note/frequency, allow for tuning deviations and room noise. Do not label a full chord correct based on single-frequency detection.
8. **Regressions:** check full-image vs cropped Core ML behavior, portrait/landscape orientation, overlay mirroring, scan reset, stop/start camera, manual tracking (if retained), and rapid rescans.

For each experiment, provide: screenshot or short video, console logs for relevant diagnostic headings, expected behavior, actual behavior, and a clear pass/fail/uncertain conclusion. Do not equate anecdotal improvement with a measured accuracy percentage.

## 10. Agent operating rules

1. **Read before editing:** inspect `AGENTS.md`, repository tree, the relevant Swift files, target/build settings, and any existing tests. Do not ask the user to paste files that are already in the workspace.
2. **Treat repo as source of truth:** this guide summarizes history; if symbols, APIs, or line numbers differ, use the current code. Report discrepancies rather than guessing.
3. **Small, reversible diffs:** implement one feature or bug fix at a time. Do not rewrite `CameraManager.swift` wholesale unless requested and justified. Avoid duplicating properties, extensions, or methods.
4. **Protect working behavior:** preserve Core ML landscape rotation, camera mirroring transforms, geometry-preserving tracking, auto-scan, and existing audio practice unless the task explicitly requires changes.
5. **Respect concurrency:** camera session changes on `sessionQueue`, frame/vision state on `visionQueue`, and `@Published` UI state on main actor/queue. Audit state transitions and potential races; do not call synchronous work on the same serial queue.
6. **Coordinate discipline:** document the coordinate system at each API boundary. Never mix raw Vision rectangles with camera-space rectangles in `CameraPreview`.
7. **Explicit uncertainty:** distinguish `detected`, `provisional`, `user-confirmed`, and `audio-verified`. Do not silently fill missing frets or assume a correct chord from finger proximity alone.
8. **No fabricated validation:** if you cannot run an iOS build or device test, say so and provide precise user test steps and expected logs.
9. **Keep tests/diagnostics useful:** favor structured diagnostic logging over repetitive per-frame spam; guard noisy logs behind a debug flag if practical.
10. **Communicate changes:** summarize files changed, rationale, commands run, test results, remaining limitations, and the next minimal test.
11. **Update this file:** after each confirmed milestone, revise the status, architecture decisions, known bugs, and test evidence. Do not mark a feature complete based only on code compiling.
12. **Privacy:** camera/microphone data is sensitive. Prefer on-device processing; do not upload or persist user audio/video without an explicit product requirement and consent.

## 11. Suggested starting workflow for Codex

1. Inspect `AGENTS.md`, `CameraPracticeView.swift`, `CameraManager.swift`, `CMajorCalibrationValidator.swift`, `CalibratedFretboardMap.swift`, `FretboardMapGeometryAnalyzer.swift`, and `CameraPreview.swift`.
2. Trace the successful scan flow: `FretboardAutoCalibrator` → `FretboardMapBuilder` → `completedMap` → `startTrackingCalibratedMap` → published map/preview.
3. Implement the **nut-side + first-fret confirmation** as a small feature, including correct reordered map and verified-state publishing. Do not require all 12 frets.
4. Add focused tests for left/right nut direction, reversed provisional numbering, missing first fret, and uncertain geometry; test pure Swift geometry/validation independently of the camera where possible.
5. Build and report what can/cannot be verified locally. Ask the user for a physical-device test only after code and local checks are complete.
6. Once B.4.1 passes, proceed to Apple Vision fingertip overlay and first-three-fret mapping.

## 12. Useful external documentation

- [Apple AVFoundation](https://developer.apple.com/documentation/avfoundation)
- [Apple Core ML](https://developer.apple.com/documentation/coreml)
- [Apple Vision](https://developer.apple.com/documentation/vision)
- [VNDetectHumanHandPoseRequest](https://developer.apple.com/documentation/vision/vndetecthumanhandposerequest)
- [VNTrackObjectRequest](https://developer.apple.com/documentation/vision/vntrackobjectrequest)
- [AVCaptureVideoPreviewLayer](https://developer.apple.com/documentation/avfoundation/avcapturevideopreviewlayer)
- [SwiftUI](https://developer.apple.com/documentation/swiftui)

---

**Historical milestone definition (superseded by the current implementation contract above):** first-position confirmation and initial finger mapping have since been demonstrated; the next milestone is hands-free camera startup and smooth C-major practice flow.
