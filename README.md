# GuitarTutor

GuitarTutor is an iPhone app that helps people learn guitar by watching their fretting hand and listening to what they play.

The goal is to create a useful guitar practice assistant while learning more about Swift, iOS development, audio processing, and computer vision.

## The Problem

Beginning guitar players often do not know why a chord sounds wrong. A note may be muted, a finger may be in the wrong place, or the player may be pressing too lightly. A normal tuner can identify a single note, but it usually cannot explain what the player should fix.

GuitarTutor is intended to help by answering questions such as:

- What chord is the player trying to play?
- Did the player press the correct strings and frets?
- Which notes sounded correctly?
- Is a string muted, buzzing, or out of tune?
- What is one simple thing the player should fix next?

## How We Plan to Solve It

GuitarTutor will use two types of information:

1. **Camera information** — The iPhone camera will track the player’s fretting hand and estimate where the fingers are placed.
2. **Audio information** — The microphone will listen to the guitar and analyze the notes that were played.

The app will first support **guided practice**. The player will choose a target chord, such as G, C, D, Em, or Am. GuitarTutor will then compare the target chord with the player’s hand position and the sound of the guitar. Later, the app may support automatic chord prediction without requiring the player to choose a target first.

Most of the first version is planned to run on the iPhone. This keeps the app fast, helps protect the player’s recordings and camera data, and avoids requiring a paid cloud service. A cloud backend may be added later for optional progress storage if it can remain free or very low cost.

## Current Status

The project currently has these working pieces:

- A SwiftUI iPhone app foundation
- Microphone input through Apple’s audio tools
- A working single-note audio prototype
- Basic audio level and frequency analysis
- Front-camera hand tracking with Vision
- A landscape-first practice layout with the camera on the right side

## Project Plan

### Phase 1: Audio Foundation

The first phase is about allowing the app to listen to the guitar and recognize individual notes.

- [x] **1.1** Create the SwiftUI iPhone app and basic practice screen.
- [x] **1.2** Request microphone permission and connect to the iPhone microphone.
- [x] **1.3** Display a live audio-level meter.
- [x] **1.4** Build an initial single-note frequency detector.
- [x] **1.5** Convert detected frequencies into musical notes.
- [ ] **1.6** Improve noise filtering so sounds from the room are less likely to be mistaken for guitar notes.
- [ ] **1.7** Add timing and stability checks so the app waits for a reliable note before giving feedback.
- [ ] **1.8** Test all six open guitar strings consistently.
- [ ] **1.9** Add simple tuning feedback for notes that are sharp or flat.
- [ ] **1.10** Detect common problems such as muted notes, buzzing, or notes that stop too quickly.
- [ ] **1.11** Expand from single notes to groups of notes played as chords.

### Phase 2: Hand and Fretboard Detection

The second phase is about using the camera to understand where the player’s hand and fingers are located.

- [x] **2.1** Add a live front-camera preview.
- [x] **2.2** Support a landscape practice layout with the camera on the right side.
- [x] **2.3** Add Apple Vision hand-pose detection.
- [x] **2.4** Display and align the detected hand landmarks with the camera image.
- [ ] **2.5** Identify the guitar neck and fretboard area.
- [ ] **2.6** Estimate which strings and frets are being touched.
- [ ] **2.7** Handle different hand sizes, guitar positions, lighting, and camera distances.
- [ ] **2.8** Collect labeled examples of common chord finger positions.
- [ ] **2.9** Train and test a custom model for recognizing chord hand positions.

### Phase 3: Chord Recognition

The third phase combines what the camera sees with what the microphone hears.

- [ ] **3.1** Create a target-chord system for guided practice.
- [ ] **3.2** Add the first target chords: G, C, D, Em, and Am.
- [ ] **3.3** Compare the detected hand position with the target chord shape.
- [ ] **3.4** Compare the notes heard by the microphone with the expected chord notes.
- [ ] **3.5** Decide whether a chord was played correctly, partly correctly, or incorrectly.
- [ ] **3.6** Add automatic chord prediction as a later option.
- [ ] **3.7** Test recognition with different guitars, rooms, microphones, and playing styles.

### Phase 4: Combined Coaching and Feedback

The fourth phase turns the audio and camera results into helpful practice advice.

- [ ] **4.1** Show the target chord and a simple finger-position guide.
- [ ] **4.2** Tell the player which strings or notes were correct.
- [ ] **4.3** Identify likely muted, buzzing, sharp, or flat strings.
- [ ] **4.4** Give one clear correction at a time, such as “Move your index finger closer to the fret.”
- [ ] **4.5** Add a simple success message when the chord sounds clean.
- [ ] **4.6** Add practice timing and repeated attempts.
- [ ] **4.7** Improve feedback so it is helpful without overwhelming a beginner.
- [ ] **4.8** Test the complete guided-practice experience with real players.

### Phase 5: Personalized Learning

The final planned phase is about helping the player practice over time.

- [ ] **5.1** Save basic practice results on the device.
- [ ] **5.2** Track which chords are easy and which chords need more practice.
- [ ] **5.3** Create short practice sessions based on the player’s progress.
- [ ] **5.4** Add song or chord-progression practice.
- [ ] **5.5** Add optional progress synchronization if a free backend is practical.
- [ ] **5.6** Explore a cloud service such as AWS only if it is needed and can remain within the project’s free-cost goal.
- [ ] **5.7** Add more advanced real-time coaching after the core experience is reliable.

## Planned Technology

- **Swift and SwiftUI** — Build the iPhone app and user interface.
- **AVFoundation** — Capture microphone audio and camera video.
- **AVAudioEngine** — Process live microphone input.
- **Vision** — Detect hand landmarks from the camera.
- **Accelerate and custom audio processing** — Help analyze guitar frequencies efficiently.
- **Core ML and Create ML** — Possible tools for recognizing chord hand positions after enough training examples are collected.
- **AWS or another free option** — Possible future storage for progress, but not required for the first version.

## Basic App Flow

```mermaid
flowchart LR
    A[Choose a target chord] --> B[Camera watches hand]
    A --> C[Microphone listens to guitar]
    B --> D[Compare hand position]
    C --> E[Compare played notes]
    D --> F[Give simple feedback]
    E --> F
```

## Useful Documentation

Apple documentation:

- [AVFoundation](https://developer.apple.com/documentation/avfoundation/)
- [AVAudioEngine](https://developer.apple.com/documentation/avfaudio/avaudioengine)
- [AVAudioSession](https://developer.apple.com/documentation/avfaudio/avaudiosession)
- [Vision](https://developer.apple.com/documentation/vision)
- [Sound Analysis](https://developer.apple.com/documentation/soundanalysis)
- [Core ML](https://developer.apple.com/documentation/coreml)
- [Create ML](https://developer.apple.com/documentation/createml)
- [Apple machine learning resources](https://developer.apple.com/machine-learning/resources/)

## Long-Term Goal

The long-term goal is to make GuitarTutor feel like a patient guitar teacher in the player’s pocket. It should listen, look at the player’s hand, explain what may be wrong, and suggest a practical next step.

The project will focus on building a small, reliable experience first. More advanced features will be added only after the basic audio recognition, hand tracking, and feedback are working well.
