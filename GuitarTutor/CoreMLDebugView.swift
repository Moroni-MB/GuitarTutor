
//
//  CoreMLDebugView.swift
//  GuitarTutor
//
//  Developer testing interface for Core ML predictions.
//

import SwiftUI
import PhotosUI
import UIKit

struct CoreMLDebugView: View {

    // MARK: - Photo Selection

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImage: UIImage?

    // MARK: - Fretboard Crop

    @State private var cropRegion = CGRect(
        x: 0.15,
        y: 0.35,
        width: 0.70,
        height: 0.30
    )

    // Direction of the guitar's nut.
    // Used by the geometric numbering algorithm.
    @State private var nutOnRight = true

    // MARK: - Visualization

    @State private var selectedImageMode = 1
    @State private var selectedVisualization = 2

    @State private var images: [String: UIImage] = [:]
    @State private var errorMessage: String?
    @State private var isLoading = false

    private var selectedKey: String {
        "\(selectedImageMode)-\(selectedVisualization)"
    }

    // MARK: - Main View

    var body: some View {

        ScrollView {

            VStack(spacing: 16) {

                Text("Core ML Fret Detection")
                    .font(.title2)
                    .bold()

                Text("Test fret recognition on guitar photographs.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                // MARK: Select Photograph

                PhotosPicker(
                    selection: $selectedPhoto,
                    matching: .images
                ) {
                    Label(
                        "Choose Guitar Photograph",
                        systemImage: "photo.on.rectangle"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading)

                if let selectedImage {

                    // MARK: Crop Selection

                    Text("SELECT FRETBOARD REGION")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    FretboardPhotoCropView(
                        image: selectedImage,
                        cropRegion: $cropRegion
                    )

                    Text(
                        "Drag the green rectangle over the guitar neck."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    // MARK: Crop Size Controls

                    VStack(spacing: 12) {

                        HStack {

                            Text("Crop Width")

                            Slider(
                                value: Binding(
                                    get: {
                                        Double(cropRegion.width)
                                    },
                                    set: { newValue in
                                        updateCropSize(
                                            width: CGFloat(newValue),
                                            height: cropRegion.height
                                        )
                                    }
                                ),
                                in: 0.10...1.0
                            )
                        }

                        HStack {

                            Text("Crop Height")

                            Slider(
                                value: Binding(
                                    get: {
                                        Double(cropRegion.height)
                                    },
                                    set: { newValue in
                                        updateCropSize(
                                            width: cropRegion.width,
                                            height: CGFloat(newValue)
                                        )
                                    }
                                ),
                                in: 0.10...1.0
                            )
                        }
                    }

                    // MARK: Guitar Orientation

                    Toggle(
                        "Nut on Right",
                        isOn: $nutOnRight
                    )

                    // MARK: Image Mode

                    Picker(
                        "Image Mode",
                        selection: $selectedImageMode
                    ) {
                        Text("Full Image").tag(0)
                        Text("Fretboard Crop").tag(1)
                    }
                    .pickerStyle(.segmented)

                    // MARK: Visualization Mode

                    Picker(
                        "Visualization",
                        selection: $selectedVisualization
                    ) {
                        Text("Boxes").tag(0)
                        Text("Masks").tag(1)
                        Text("Geometry").tag(2)
                    }
                    .pickerStyle(.segmented)

                    // MARK: Results

                    if isLoading {

                        ProgressView("Analyzing photograph...")

                    } else if let errorMessage {

                        Text(errorMessage)
                            .foregroundStyle(.red)

                    } else if let result = images[selectedKey] {

                        Image(uiImage: result)
                            .resizable()
                            .scaledToFit()
                            .clipShape(
                                RoundedRectangle(cornerRadius: 12)
                            )

                    } else {

                        Text(
                            "Adjust the crop and run Core ML detection."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    // MARK: Run Detection

                    Button {
                        runComparison()
                    } label: {
                        Label(
                            "Run Core ML Detection",
                            systemImage: "brain"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isLoading)
                }
            }
            .padding()
        }

        // MARK: - State Changes

        .onChange(of: selectedPhoto) {
            loadSelectedPhoto()
        }

        .onChange(of: cropRegion) {
            images = [:]
        }

        .onChange(of: nutOnRight) {
            images = [:]
        }
    }

    // MARK: - Update Crop Dimensions

    private func updateCropSize(
        width: CGFloat,
        height: CGFloat
    ) {

        let center = CGPoint(
            x: cropRegion.midX,
            y: cropRegion.midY
        )

        let newWidth = min(max(width, 0.10), 1)
        let newHeight = min(max(height, 0.10), 1)

        let x = min(
            max(center.x - newWidth / 2, 0),
            1 - newWidth
        )

        let y = min(
            max(center.y - newHeight / 2, 0),
            1 - newHeight
        )

        cropRegion = CGRect(
            x: x,
            y: y,
            width: newWidth,
            height: newHeight
        )
    }

    // MARK: - Load Photograph

    private func loadSelectedPhoto() {

        guard let selectedPhoto else {
            return
        }

        Task {

            do {

                guard let data = try await
                    selectedPhoto.loadTransferable(
                        type: Data.self
                    ),
                    let image = UIImage(data: data)
                else {

                    errorMessage =
                        "Unable to load selected photograph."

                    return
                }

                selectedImage = image

                // Reset crop for the new photograph.
                cropRegion = CGRect(
                    x: 0.15,
                    y: 0.35,
                    width: 0.70,
                    height: 0.30
                )

                images = [:]
                errorMessage = nil

            } catch {

                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Run Core ML Detection

    private func runComparison() {

        guard !isLoading,
              let selectedImage else {
            return
        }

        isLoading = true
        errorMessage = nil
        images = [:]

        let region = cropRegion
        let nutRight = nutOnRight

        Task.detached(priority: .userInitiated) {

            do {

                let validator = try CoreMLModelValidator()

                var generated: [String: UIImage] = [:]

                let modes: [
                    CoreMLModelValidator.ImageMode
                ] = [
                    .fullImage,
                    .fretboardCrop
                ]

                let visualizations: [
                    CoreMLModelValidator.VisualizationMode
                ] = [
                    .boundingBoxes,
                    .segmentationMasks,
                    .geometricNumbers
                ]

                for (modeIndex, mode) in modes.enumerated() {

                    for (visualIndex, visualization)
                        in visualizations.enumerated() {

                        let result = try validator.annotatedImage(
                            image: selectedImage,
                            cropRegion: region,
                            nutOnRight: nutRight,
                            mode: mode,
                            visualization: visualization
                        )

                        let key = "\(modeIndex)-\(visualIndex)"

                        generated[key] = result
                    }
                }

                await MainActor.run {

                    images = generated
                    isLoading = false
                }

            } catch {

                await MainActor.run {

                    errorMessage = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
}
