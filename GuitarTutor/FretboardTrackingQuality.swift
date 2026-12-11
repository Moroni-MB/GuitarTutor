//
//  FretboardTrackingQuality.swift
//  GuitarTutor
//
//  Created by Moroni Montoya Bernal on 12/10/26.
//

import Foundation

enum FretboardTrackingQuality: Equatable {
    case reliable
    case uncertain
    case lost

    var message: String {
        switch self {
        case .reliable:
            return "Fretboard tracking reliable."
        case .uncertain:
            return "Hold your guitar steady."
        case .lost:
            return "Fretboard tracking lost. Please rescan."
        }
    }
}
