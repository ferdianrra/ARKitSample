//
//  ARGameState.swift
//  trialAR
//

import Foundation

enum ARGameState: String, Equatable {
    case scanning = "Memindai Ruangan"
    case searchingDot = "Mencari Portal"
    case portalActive = "Portal Terbuka"
    case animalActive = "Interaksi Hewan"
    
    var instruction: String {
        switch self {
        case .scanning:
            return "Gerakkan HP Anda perlahan untuk memindai lantai atau meja."
        case .searchingDot:
            return "Dekati dan ketuk portal energi di depan Anda!"
        case .portalActive:
            return "Portal sangat dekat! Ketuk portal untuk membukanya!"
        case .animalActive:
            return "Selamat bermain! Beri makan atau elus hewan Anda."
        }
    }
}
