//
//  FretboardPhotoCropView.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/2/26.
//


import SwiftUI
import UIKit

struct FretboardPhotoCropView: View {

    let image: UIImage

    @Binding var cropRegion: CGRect

    var body: some View {

        GeometryReader { geometry in

            let size = geometry.size

            ZStack(alignment: .topLeading) {

                Image(uiImage: image)
                    .resizable()
                    .frame(
                        width: size.width,
                        height: size.height
                    )

                Rectangle()
                    .fill(Color.green.opacity(0.12))
                    .overlay {
                        Rectangle()
                            .stroke(
                                Color.green,
                                style: StrokeStyle(
                                    lineWidth: 2,
                                    dash: [6, 4]
                                )
                            )
                    }
                    .frame(
                        width: cropRegion.width * size.width,
                        height: cropRegion.height * size.height
                    )
                    .position(
                        x: cropRegion.midX * size.width,
                        y: cropRegion.midY * size.height
                    )
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("photoCrop"))
                            .onChanged { value in

                                let newX =
                                    value.location.x / size.width

                                let newY =
                                    value.location.y / size.height

                                let width = cropRegion.width
                                let height = cropRegion.height

                                let centerX = min(
                                    max(newX, width / 2),
                                    1 - width / 2
                                )

                                let centerY = min(
                                    max(newY, height / 2),
                                    1 - height / 2
                                )

                                cropRegion = CGRect(
                                    x: centerX - width / 2,
                                    y: centerY - height / 2,
                                    width: width,
                                    height: height
                                )
                            }
                    )
            }
            .frame(
                width: size.width,
                height: size.height
            )
            .clipped()
            .coordinateSpace(name: "photoCrop")
        }
        .aspectRatio(
            image.size.width / max(image.size.height, 1),
            contentMode: .fit
        )
    }
}
