import CoreGraphics
import Foundation
import Observation

/// A display's row in the Brightness menu.
struct BrightnessRow: Equatable {
    let id: CGDirectDisplayID
    let name: String
    /// 0…1.
    var level: Double
}

/// Owns Brightness's rules. Talks to the displays only through `DisplaySystem`.
@MainActor @Observable
final class BrightnessController {
    private(set) var builtin: BrightnessRow?

    @ObservationIgnored private let system: any DisplaySystem
    @ObservationIgnored private let frames: any FrameDriver
    /// Where the built-in display is gliding to.
    @ObservationIgnored private var target: Double = 0

    /// Easing time constant: a change is about 95% done after three of these.
    static let timeConstant = 0.08

    init(system: any DisplaySystem, frames: any FrameDriver) {
        self.system = system
        self.frames = frames
    }

    func start() {
        guard let display = system.displays().first(where: \.isBuiltin),
              let level = system.brightness(of: display.id) else { return }
        builtin = BrightnessRow(id: display.id, name: display.name, level: level)
        target = level
    }

    /// Stops any glide and forgets the displays. Nothing runs after this.
    func stop() {
        frames.stop()
        builtin = nil
    }

    /// Re-reads the brightness, which may have changed elsewhere (Control Center, auto-brightness).
    /// A glide in progress wins: it's about to set the display anyway.
    func refresh() {
        guard !frames.isRunning, let row = builtin, let level = system.brightness(of: row.id) else { return }
        builtin?.level = level
        target = level
    }

    /// Glides the built-in display to `level` (clamped to 0…1).
    func setLevel(_ level: Double) {
        guard builtin != nil else { return }
        target = min(max(level, 0), 1)
        if !frames.isRunning {
            frames.start { [weak self] dt in self?.tick(dt) }
        }
    }

    /// Exponential easing: frame-rate independent, and a new target mid-glide turns smoothly.
    private func tick(_ dt: Double) {
        guard var row = builtin else { return frames.stop() }
        row.level += (target - row.level) * (1 - exp(-dt / Self.timeConstant))
        if abs(target - row.level) < 0.0005 { row.level = target }
        builtin = row
        system.setBrightness(row.level, of: row.id)
        if row.level == target { frames.stop() }
    }
}
