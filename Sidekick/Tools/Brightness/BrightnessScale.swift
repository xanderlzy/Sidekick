import Foundation

/// The built-in display's one brightness scale: 0…1 is macOS brightness, 1…2 is the Boost up to `limit`.
struct BrightnessScale: Equatable {
    /// The level at full macOS brightness, where the Boost starts.
    static let full = 1.0
    /// The level at the top of the scale, where the Boost reaches `limit`.
    static let top = 2.0

    /// The Boost factor at the top of the scale (1.6 is 160%).
    let limit: Double

    /// The macOS brightness (0…1) for a level on the scale.
    func systemBrightness(at level: Double) -> Double { min(max(level, 0), 1) }

    /// The Boost factor for a level: 1 up to full brightness, then linearly up to `limit`.
    func boostFactor(at level: Double) -> Double {
        level > Self.full ? 1 + (min(level, Self.top) - Self.full) * (limit - 1) : 1
    }

    /// "70%", or "130%" in the Boost.
    func percent(at level: Double) -> String {
        guard level.isFinite else { return "0%" }
        return Self.percent(level > Self.full ? boostFactor(at: level) : systemBrightness(at: level))
    }

    /// "160%" for a factor of 1.6.
    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}
