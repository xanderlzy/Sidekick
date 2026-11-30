import CoreGraphics
import Foundation

/// One connected display, as Brightness sees it.
struct DisplayInfo: Equatable, Sendable {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltin: Bool
}

/// Everything Brightness needs from the displays. Mocked in tests.
@MainActor
protocol DisplaySystem: AnyObject {
    func displays() -> [DisplayInfo]
    /// 0…1, or nil when the display's brightness can't be read.
    func brightness(of display: CGDirectDisplayID) -> Double?
    func setBrightness(_ value: Double, of display: CGDirectDisplayID)
    /// EDR headroom: the most the panel could ever show, and what macOS has granted so far (it ramps up
    /// after the Boost starts). 1 means none.
    func headroom(of display: CGDirectDisplayID) -> (potential: Double, current: Double)
    /// Shows `factor` (above 1) of the Boost on `display`, keeping it on screen until `removeBoost()`.
    func applyBoost(_ factor: Double, on display: CGDirectDisplayID)
    /// Puts the system's own colours back. Harmless when there's no Boost.
    func removeBoost()
}
