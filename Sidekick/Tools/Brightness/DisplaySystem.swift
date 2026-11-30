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
}

/// Calls a tick with the seconds since the last frame, about 120 times a second, until stopped.
@MainActor
protocol FrameDriver: AnyObject {
    var isRunning: Bool { get }
    func start(_ tick: @escaping @MainActor (Double) -> Void)
    func stop()
}
