import CoreGraphics
import Foundation
@testable import Sidekick

/// A `DisplaySystem` driven entirely by the test. Never touches real displays.
@MainActor
final class FakeDisplaySystem: DisplaySystem {
    var displayList: [DisplayInfo] = [DisplayInfo(id: 1, name: "Built-in Display", isBuiltin: true)]
    /// Each display's brightness through DisplayServices (0…1). Missing means DisplayServices can't control it.
    var levels: [CGDirectDisplayID: Double] = [1: 0.5]
    /// Each display's brightness through DDC (0…1). Missing means no valid DDC reply.
    var ddcLevels: [CGDirectDisplayID: Double] = [:]
    private(set) var setCalls: [(CGDirectDisplayID, Double, BrightnessControl)] = []
    private(set) var ddcReads = 0
    /// The most the panel could ever show (16 on an M4 Pro XDR screen); 1 means no XDR.
    var potentialHeadroom: Double = 16
    /// What macOS has granted so far. It ramps up after the Boost starts, so tests raise it by hand.
    var currentHeadroom: Double = 16
    /// The Boost factor on screen, or nil when the colours are the system's own.
    private(set) var boost: Double?
    private(set) var boostCalls: [Double] = []
    private var onChange: (@MainActor () -> Void)?
    var isListening: Bool { onChange != nil }

    var lidClosed = false

    func displays() -> [DisplayInfo] { displayList }
    func isLidClosed() -> Bool { lidClosed }

    func brightness(of display: CGDirectDisplayID, via control: BrightnessControl) -> Double? {
        switch control {
        case .displayServices: return levels[display]
        case .ddc:
            ddcReads += 1
            return ddcLevels[display]
        case .boostOnly: return nil
        }
    }

    /// Displays whose brightness can no longer be set, as after a macOS update.
    var failingSets: Set<CGDirectDisplayID> = []

    func setBrightness(_ value: Double, of display: CGDirectDisplayID, via control: BrightnessControl) -> Bool {
        guard !failingSets.contains(display) else { return false }
        defer { setCalls.append((display, value, control)) }
        switch control {
        case .displayServices: levels[display] = value
        case .ddc: ddcLevels[display] = value
        case .boostOnly: break
        }
        return true
    }

    func headroom(of display: CGDirectDisplayID) -> (potential: Double, current: Double) {
        (potentialHeadroom, currentHeadroom)
    }

    func applyBoost(_ factor: Double, on display: CGDirectDisplayID) {
        boost = factor
        boostCalls.append(factor)
    }

    func removeBoost() { boost = nil }

    func startListening(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }

    /// A display connected or disconnected, or the lid opened or closed: macOS tells the listener.
    func reconfigure(_ displays: [DisplayInfo]) {
        displayList = displays
        onChange?()
    }
}

/// The Mac's heat and battery, set by the test.
@MainActor
final class FakePowerState: PowerState {
    /// Why the Boost mustn't run now, or nil when it's safe.
    var reason: SafetyStop?
    func safetyStop() -> SafetyStop? { reason }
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
