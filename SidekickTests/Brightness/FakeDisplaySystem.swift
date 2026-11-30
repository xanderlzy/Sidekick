import CoreGraphics
import Foundation
@testable import Sidekick

/// A `DisplaySystem` driven entirely by the test. Never touches real displays.
@MainActor
final class FakeDisplaySystem: DisplaySystem {
    var displayList: [DisplayInfo] = [DisplayInfo(id: 1, name: "Built-in Display", isBuiltin: true)]
    /// What each display's brightness is (0…1). Missing means it can't be read.
    var levels: [CGDirectDisplayID: Double] = [1: 0.5]
    private(set) var setCalls: [(CGDirectDisplayID, Double)] = []

    func displays() -> [DisplayInfo] { displayList }
    func brightness(of display: CGDirectDisplayID) -> Double? { levels[display] }
    func setBrightness(_ value: Double, of display: CGDirectDisplayID) {
        setCalls.append((display, value))
        levels[display] = value
    }
}

/// Frames delivered by hand, so easing is tested without real time.
@MainActor
final class FakeFrameDriver: FrameDriver {
    private var tick: (@MainActor (Double) -> Void)?
    var isRunning: Bool { tick != nil }

    func start(_ tick: @escaping @MainActor (Double) -> Void) { self.tick = tick }
    func stop() { tick = nil }

    /// Runs `seconds` worth of 120 Hz frames, or fewer if the driver stops.
    func run(seconds: Double) {
        var left = seconds
        while left > 1e-9, let tick {
            tick(1.0 / 120)
            left -= 1.0 / 120
        }
    }
}
