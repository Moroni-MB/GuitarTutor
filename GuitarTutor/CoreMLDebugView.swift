//
//  CoreMLDebugView.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/1/26.
//


import SwiftUI
import UIKit

struct CoreMLDebugView: View {

    @State private var annotatedImage: UIImage?
    @State private var errorMessage: String?
    @State private var isLoading = false

    var body: some View {

        ScrollView {

            VStack(spacing: 16) {

                Text("Core ML Fret Detection")
                    .font(.title2)
                    .bold()

                if isLoading {

                    ProgressView("Running Core ML...")

                } else if let image = annotatedImage {

                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: 12
                            )
                        )

                } else if let errorMessage {

                    Text(errorMessage)
                        .foregroundStyle(Color.red)

                } else {

                    Text("No prediction available.")
                        .foregroundStyle(.secondary)
                }

                Button("Run Detection") {
                    runDetection()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading)

            }
            .padding()
        }
        .task {
            runDetection()
        }
    }

    private func runDetection() {

        guard !isLoading else { return }

        isLoading = true
        errorMessage = nil

        Task.detached(priority: .userInitiated) {

            do {

                let validator =
                    try CoreMLModelValidator()

                let image = try validator.annotatedImage(
                    named: "GuitarTest"
                )

                await MainActor.run {
                    annotatedImage = image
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
