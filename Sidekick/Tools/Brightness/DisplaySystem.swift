import CoreGraphics
import Foundation

/// One connected display, as Brightness sees it.
struct DisplayInfo: Equatable, Sendable {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltin: Bool
}

/// How Sidekick sets a display's brightness, chosen once when the display connects.
enum BrightnessControl: Equatable, Sendable {
    /// The private DisplayServices framework (ADR 0014). Tried first on every display.
    case displayServices
    /// DDC/CI over the display cable, used only when DisplayServices can't and the monitor's reply is valid.
    case ddc
    /// The built-in screen's fallback when DisplayServices fails (ADR 0014): macOS keeps 0–100%, and Sidekick
    /// only adds the Boost on top. Never read or set through `DisplaySystem`.
    case boostOnly
}

/// Everything Brightness needs from the displays. Mocked in tests.
@MainActor
protocol DisplaySystem: AnyObject {
    func displays() -> [DisplayInfo]
    /// A laptop's lid is closed. The built-in display then isn't among `displays()`.
    func isLidClosed() -> Bool
    /// 0…1, or nil when `control` can't read (and so can't set) the display's brightness.
    func brightness(of display: CGDirectDisplayID, via control: BrightnessControl) -> Double?
    /// Returns false when the display refused, as when a macOS update broke DisplayServices.
    @discardableResult
    func setBrightness(_ value: Double, of display: CGDirectDisplayID, via control: BrightnessControl) -> Bool
    /// EDR headroom: the most the panel could ever show, and what macOS has granted so far (it ramps up
    /// after the Boost starts). 1 means none.
    func headroom(of display: CGDirectDisplayID) -> (potential: Double, current: Double)
    /// Shows `factor` (above 1) of the Boost on `display`, keeping it on screen until `removeBoost()`.
    func applyBoost(_ factor: Double, on display: CGDirectDisplayID)
    /// Puts the system's own colours back. Harmless when there's no Boost.
    func removeBoost()
    /// Calls `onChange` after a display connects or disconnects, or the lid opens or closes.
    func startListening(_ onChange: @escaping @MainActor () -> Void)
    func stopListening()
}
