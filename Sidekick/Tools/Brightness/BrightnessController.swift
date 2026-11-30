import CoreGraphics
import Foundation
import Observation

/// A display's row in the Brightness menu.
struct BrightnessRow: Equatable {
    let id: CGDirectDisplayID
    let name: String
    /// 0…1: the level the user chose. The display may still be gliding there.
    var level: Double
}

/// Owns Brightness's rules. Talks to the displays only through `DisplaySystem`.
@MainActor @Observable
final class BrightnessController {
    private(set) var builtin: BrightnessRow?

    @ObservationIgnored private let system: any DisplaySystem
    @ObservationIgnored private let frames: any FrameDriver
    /// Re-reads the brightness while someone is looking (the menu is open), so changes made elsewhere show up.
    @ObservationIgnored private let watcher: any FrameDriver
    /// Where the built-in display actually is mid-glide; `builtin.level` is where it's going.
    @ObservationIgnored private var current: Double = 0

    /// Easing time constant: a change is about 95% done after three of these.
    static let timeConstant = 0.08

    init(system: any DisplaySystem, frames: any FrameDriver, watcher: any FrameDriver) {
        self.system = system
        self.frames = frames
        self.watcher = watcher
    }

    func start() {
        resolveBuiltin()
    }

    /// Stops any glide and forgets the displays. Nothing runs after this.
    func stop() {
        frames.stop()
        watcher.stop()
        builtin = nil
    }

    /// While on, follows brightness changes made elsewhere (F1/F2, Control Center) as they happen.
    func watch(_ on: Bool) {
        if on, !watcher.isRunning {
            watcher.start { [weak self] _ in self?.refresh() }
        } else if !on {
            watcher.stop()
        }
    }

    /// Re-reads the brightness, which may have changed elsewhere (Control Center, auto-brightness), and
    /// picks up a built-in display that couldn't be read before. A glide in progress wins: it's about to set
    /// the display anyway.
    func refresh() {
        guard !frames.isRunning else { return }
        guard let row = builtin else { return resolveBuiltin() }
        guard let level = system.brightness(of: row.id), level != row.level else { return }
        builtin?.level = level
        current = level
    }

    /// Glides the built-in display to `level` (clamped to 0…1).
    func setLevel(_ level: Double) {
        guard builtin != nil else { return }
        builtin?.level = min(max(level, 0), 1)
        if !frames.isRunning {
            frames.start { [weak self] dt in self?.tick(dt) }
        }
    }

    private func resolveBuiltin() {
        guard let display = system.displays().first(where: \.isBuiltin),
              let level = system.brightness(of: display.id) else { return }
        builtin = BrightnessRow(id: display.id, name: display.name, level: level)
        current = level
    }

    /// Exponential easing: frame-rate independent, and a new target mid-glide turns smoothly.
    private func tick(_ dt: Double) {
        guard let row = builtin else { return frames.stop() }
        current += (row.level - current) * (1 - exp(-dt / Self.timeConstant))
        if abs(row.level - current) < 0.0005 { current = row.level }
        system.setBrightness(current, of: row.id)
        if current == row.level { frames.stop() }
    }
}
