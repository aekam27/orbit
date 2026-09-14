import SwiftUI

/// Orbit's shared Mac, iPhone, and iPad palette.
enum Studio {
    static let paper = Color(red: 0.925, green: 0.931, blue: 0.944)
    static let panel = Color(red: 0.982, green: 0.983, blue: 0.989)
    static let ink = Color(red: 0.10, green: 0.12, blue: 0.16)
    static let mute = Color(red: 0.40, green: 0.43, blue: 0.48)
    static let blue = Color(red: 0.16, green: 0.30, blue: 0.95)
    static let orange = Color(red: 0.92, green: 0.28, blue: 0.13)
    static let line = ink.opacity(0.12)
}

enum OrbitTheme {
    static let background = Studio.paper
    static let surface = Studio.panel
    static let accent = Studio.blue
    static let muted = Studio.mute
    static let line = Studio.line
}
