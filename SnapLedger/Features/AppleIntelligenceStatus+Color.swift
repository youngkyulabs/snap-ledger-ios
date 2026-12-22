import SwiftUI

extension AppleIntelligenceStatus {
    /// Tint of the status icon.
    var iconColor: Color {
        switch self {
        case .available: .green
        case .modelNotReady: .blue
        case .appleIntelligenceOff, .deviceNotEligible: .orange
        }
    }
}
