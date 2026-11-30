import CoreGraphics
import Foundation
import Observation

/// A display's row in the Brightness menu.
struct BrightnessRow: Equatable {
    let id: CGDirectDisplayID
    let name: String
    /// 0…`maxLevel`: the level the user chose, where above 1 is the Boost. The display may still be gliding there.
    var level: Double
    /// The panel has XDR headroom, so the slider continues past 100%.
    let canBoost: Bool

    var maxLevel: Double { canBoost ? BrightnessScale.top : BrightnessScale.full }
    var isBoosted: Bool { level > BrightnessScale.full }
}

/// Owns Brightness's rules. Talks to the displays only through `DisplaySystem`.
@MainActor @Observable
final class BrightnessController {
    static let boostLimitKey = "brightness.boostLimit"
    static let boostLimitRange = 1.2...2.0
    static let defaultBoostLimit = 1.6
    /// Easing time constant: a change is about 95% done after three of these.
    static let timeConstant = 0.08
    /// How long the frames keep running for the headroom to catch up with the Boost (it takes about 1.5 s).
    static let headroomWait = 3.0

    private(set) var builtin: BrightnessRow?

    /// The highest Boost the user allows (1.2…2.0), saved between launches.
    var boostLimit: Double {
        get { storedBoostLimit }
        set {
            storedBoostLimit = Self.clampLimit(newValue)
            defaults.set(storedBoostLimit, forKey: Self.boostLimitKey)
            if builtin?.isBoosted == true { glide() }
        }
    }
    private var storedBoostLimit: Double

    /// The scale for the built-in display: the user's limit, capped by what the panel can show.
    var scale: BrightnessScale { BrightnessScale(limit: min(boostLimit, potentialHeadroom)) }

    @ObservationIgnored private let system: any DisplaySystem
    @ObservationIgnored private let frames: any FrameDriver
    /// Re-reads the brightness while someone is looking (the menu is open), so changes made elsewhere show up.
    @ObservationIgnored private let watcher: any FrameDriver
    @ObservationIgnored private let defaults: UserDefaults
    /// Where the built-in display actually is mid-glide; `builtin.level` is where it's going.
    @ObservationIgnored private var current: Double = 0
    @ObservationIgnored private var potentialHeadroom: Double = 1
    /// The macOS brightness last set, so a Boost-only change doesn't keep setting it again.
    @ObservationIgnored private var lastSystemBrightness: Double?
    @ObservationIgnored private var boostShown = false
    /// Seconds spent waiting for the headroom after the glide itself finished.
    @ObservationIgnored private var headroomWaited = 0.0

    init(system: any DisplaySystem, frames: any FrameDriver, watcher: any FrameDriver,
         defaults: UserDefaults = .standard) {
        self.system = system
        self.frames = frames
        self.watcher = watcher
        self.defaults = defaults
        storedBoostLimit = Self.clampLimit(defaults.object(forKey: Self.boostLimitKey) as? Double
                                           ?? Self.defaultBoostLimit)
    }

    private static func clampLimit(_ value: Double) -> Double {
        min(max(value, boostLimitRange.lowerBound), boostLimitRange.upperBound)
    }

    func start() {
        resolveBuiltin()
    }

    /// Stops any glide, removes the Boost and forgets the displays. Nothing runs after this.
    func stop() {
        frames.stop()
        watcher.stop()
        dropBoost()
        lastSystemBrightness = nil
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
    /// the display anyway. While boosted, macOS reports 100%, so only a lower reading is a real change.
    func refresh() {
        guard !frames.isRunning else { return }
        guard let row = builtin else { return resolveBuiltin() }
        guard let level = system.brightness(of: row.id), level != row.level else { return }
        if row.isBoosted {
            guard level < BrightnessScale.full - 0.001 else { return }
            dropBoost()
        }
        builtin?.level = level
        current = level
        lastSystemBrightness = level
    }

    /// Glides the built-in display to `level` (clamped to its range; above 1 is the Boost).
    func setLevel(_ level: Double) {
        guard let row = builtin else { return }
        builtin?.level = min(max(level, 0), row.maxLevel)
        glide()
    }

    private func glide() {
        headroomWaited = 0
        if !frames.isRunning {
            frames.start { [weak self] dt in self?.tick(dt) }
        }
    }

    private func resolveBuiltin() {
        guard let display = system.displays().first(where: \.isBuiltin),
              let level = system.brightness(of: display.id) else { return }
        potentialHeadroom = max(1, system.headroom(of: display.id).potential)
        builtin = BrightnessRow(id: display.id, name: display.name, level: level, canBoost: potentialHeadroom > 1.01)
        current = level
        lastSystemBrightness = level
    }

    /// Exponential easing: frame-rate independent, and a new target mid-glide turns smoothly.
    private func tick(_ dt: Double) {
        guard let row = builtin else { return frames.stop() }
        current += (row.level - current) * (1 - exp(-dt / Self.timeConstant))
        if abs(row.level - current) < 0.0005 { current = row.level }
        let waitingForHeadroom = apply(current, on: row.id)
        guard current == row.level else { return }
        if waitingForHeadroom, headroomWaited < Self.headroomWait {
            headroomWaited += dt
        } else {
            frames.stop()
        }
    }

    /// Puts `level` on screen. Returns whether the Boost is held back by headroom macOS hasn't granted yet.
    private func apply(_ level: Double, on display: CGDirectDisplayID) -> Bool {
        let brightness = scale.systemBrightness(at: level)
        if lastSystemBrightness != brightness {
            system.setBrightness(brightness, of: display)
            lastSystemBrightness = brightness
        }
        let factor = scale.boostFactor(at: level)
        guard factor > 1.0005 else {
            dropBoost()
            return false
        }
        let allowed = min(factor, max(1, system.headroom(of: display).current))
        system.applyBoost(allowed, on: display)
        boostShown = true
        return allowed < factor - 0.001
    }

    private func dropBoost() {
        if boostShown { system.removeBoost() }
        boostShown = false
    }
}
