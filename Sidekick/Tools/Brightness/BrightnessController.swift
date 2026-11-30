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
    let isBuiltin: Bool
    /// How the brightness is set, or nil when Sidekick can't change it.
    let control: BrightnessControl?
    /// The built-in display with the lid closed: still listed, but nothing can be set.
    var isOff = false

    /// A row with no slider: Can't change, or the built-in display while the lid is closed.
    static func unavailable(_ info: DisplayInfo, isOff: Bool = false) -> BrightnessRow {
        BrightnessRow(id: info.id, name: info.name, level: 0, canBoost: false, isBuiltin: info.isBuiltin,
                      control: nil, isOff: isOff)
    }

    var info: DisplayInfo { DisplayInfo(id: id, name: name, isBuiltin: isBuiltin) }
    var maxLevel: Double { canBoost ? BrightnessScale.top : BrightnessScale.full }
    /// Sidekick doesn't set this display's 0–100%: Can't change, or the built-in screen's Boost-only fallback.
    var isLeftToMacOS: Bool { !isOff && (control == nil || control == .boostOnly) }
    /// Below 100% belongs to macOS in the Boost-only fallback.
    var minLevel: Double { control == .boostOnly ? BrightnessScale.full : 0 }
    var isBoosted: Bool { level > BrightnessScale.full }
}

/// Owns Brightness's rules. Talks to the displays only through `DisplaySystem`.
@MainActor @Observable
final class BrightnessController {
    static let boostLimitKey = "brightness.boostLimit"
    static let boostLimitRange = 1.2...2.0
    static let defaultBoostLimit = 1.6
    static let boostEnabledKey = "brightness.boost"
    /// The Boost level to bring back at launch. Only ever above 1: normal brightness is never restored.
    static let boostLevelKey = "brightness.boostLevel"
    /// Easing time constant: a change is about 95% done after three of these.
    static let timeConstant = 0.08
    /// How long the frames keep running for the headroom to catch up with the Boost (it takes about 1.5 s).
    static let headroomWait = 3.0

    /// One row per display, the built-in display first.
    private(set) var rows: [BrightnessRow] = []

    func row(for display: CGDirectDisplayID) -> BrightnessRow? { rows.first { $0.id == display } }

    /// DisplayServices doesn't work on the built-in screen (ADR 0014): macOS keeps 0–100% there.
    var isFallback: Bool { rows.contains { $0.isBuiltin && $0.isLeftToMacOS } }

    /// The Boost switch makes sense: an XDR built-in screen is there, in the fallback or not.
    var canOfferBoost: Bool { panelCanBoost && rows.contains { $0.isBuiltin && !$0.isOff } }

    /// The built-in display, when Sidekick can set its brightness.
    var builtin: BrightnessRow? { rows.first { $0.isBuiltin && $0.control != nil } }

    /// The highest Boost the user allows (1.2…2.0), saved between launches.
    var boostLimit: Double {
        get { storedBoostLimit }
        set {
            storedBoostLimit = Self.clampLimit(newValue)
            defaults.set(storedBoostLimit, forKey: Self.boostLimitKey)
            if let builtin, builtin.isBoosted { glide(builtin.id) }
        }
    }
    private var storedBoostLimit: Double

    /// The user allows the Boost (on by default). Off, the built-in screen stops at 100% and any Boost is
    /// removed at once.
    var boostEnabled: Bool {
        get { storedBoostEnabled }
        set {
            storedBoostEnabled = newValue
            defaults.set(newValue, forKey: Self.boostEnabledKey)
            boostSettingChanged()
        }
    }
    private var storedBoostEnabled: Bool

    /// Why the Boost was last turned off for safety, until the user changes the built-in brightness.
    private(set) var safetyStop: SafetyStop?

    /// The built-in panel has XDR headroom, whether or not the user allows the Boost.
    var panelCanBoost: Bool { potentialHeadroom > 1.01 }

    /// The scale for the built-in display: the user's limit, capped by what the panel can show.
    var scale: BrightnessScale { BrightnessScale(limit: min(boostLimit, potentialHeadroom)) }

    /// The scale for `row`: the built-in one with the Boost, or plain 0…100%.
    func scale(for row: BrightnessRow) -> BrightnessScale { row.canBoost ? scale : BrightnessScale(limit: 1) }

    /// Where one display actually is mid-glide; its row's `level` is where it's going.
    private struct Glide {
        var current: Double
        /// The brightness last set, so a Boost-only change doesn't keep setting it again.
        var lastSet: Double?
        var isMoving = false
        /// Seconds spent waiting for the headroom after the glide itself finished.
        var headroomWaited = 0.0
    }

    @ObservationIgnored private let system: any DisplaySystem
    @ObservationIgnored private let frames: any FrameDriver
    /// Re-reads the brightness while someone is looking (the menu is open), so changes made elsewhere show up.
    @ObservationIgnored private let watcher: any FrameDriver
    /// Checks the Boost about once a second while it's on: the safety stop, and changes made elsewhere.
    @ObservationIgnored private let monitor: any FrameDriver
    @ObservationIgnored private let power: any PowerState
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var glides: [CGDirectDisplayID: Glide] = [:]
    @ObservationIgnored private var potentialHeadroom: Double = 1
    @ObservationIgnored private var boostShown = false
    /// The saved Boost is still waiting for the built-in display, which can be late at login.
    @ObservationIgnored private var restorePending = false
    /// The built-in display once seen, so a closed lid shows it as off instead of dropping its row.
    @ObservationIgnored private var lastBuiltin: DisplayInfo?
    /// Seconds left to keep asking DisplayServices about a built-in screen that started in the fallback:
    /// at login it can simply be late.
    @ObservationIgnored private var lateRetryLeft = 0.0
    static let lateRetry = 30.0
    /// Displays whose last set failed this frame, handled once the frame is done.
    @ObservationIgnored private var failedSets: Set<CGDirectDisplayID> = []

    init(system: any DisplaySystem, frames: any FrameDriver, watcher: any FrameDriver,
         monitor: any FrameDriver, power: any PowerState, defaults: UserDefaults = .standard) {
        self.system = system
        self.frames = frames
        self.watcher = watcher
        self.monitor = monitor
        self.power = power
        self.defaults = defaults
        storedBoostEnabled = defaults.object(forKey: Self.boostEnabledKey) as? Bool ?? true
        storedBoostLimit = Self.clampLimit(defaults.object(forKey: Self.boostLimitKey) as? Double
                                           ?? Self.defaultBoostLimit)
    }

    private static func clampLimit(_ value: Double) -> Double {
        min(max(value, boostLimitRange.lowerBound), boostLimitRange.upperBound)
    }

    func start() {
        reconcile()
        restorePending = true
        restoreBoost()
        if isFallback {
            lateRetryLeft = Self.lateRetry
            startMonitor()
        }
        system.startListening { [weak self] in self?.reconcile() }
    }

    /// Stops any glide, removes the Boost and forgets the displays. Nothing runs after this.
    func stop() {
        system.stopListening()
        monitor.stop()
        frames.stop()
        watcher.stop()
        dropBoost()
        glides = [:]
        rows = []
        lastBuiltin = nil
        safetyStop = nil
        restorePending = false
        lateRetryLeft = 0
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
    /// picks up a built-in display that couldn't be read at start (externals are set up once, on connect).
    /// A display mid-glide is skipped: it's about to be set anyway. While boosted, macOS reports 100%, so
    /// only a lower reading is a real change.
    func refresh() {
        for index in rows.indices {
            let row = rows[index]
            guard row.control != .ddc, !row.isOff, glides[row.id]?.isMoving != true else { continue }
            guard !row.isLeftToMacOS else {
                if row.isBuiltin { _ = leaveFallback(at: index) }
                continue
            }
            guard let level = system.brightness(of: row.id, via: .displayServices), level != row.level else { continue }
            if row.isBoosted {
                guard level < BrightnessScale.full - 0.001 else { continue }
                endBoost()
            }
            if row.isBuiltin { safetyStop = nil } // the user changed it elsewhere
            rows[index].level = level
            glides[row.id] = Glide(current: level, lastSet: level)
        }
    }

    /// Glides `display` to `level` (clamped to its range; above 1 is the Boost).
    func setLevel(_ level: Double, of display: CGDirectDisplayID) {
        guard let index = rows.firstIndex(where: { $0.id == display }), rows[index].control != nil,
              !rows[index].isOff else { return }
        var level = min(max(level, rows[index].minLevel), rows[index].maxLevel)
        if rows[index].isBuiltin {
            safetyStop = level > BrightnessScale.full ? power.safetyStop() : nil
            if safetyStop != nil { level = BrightnessScale.full }
            if level > BrightnessScale.full {
                defaults.set(level, forKey: Self.boostLevelKey)
            } else {
                forgetBoost()
            }
        }
        rows[index].level = level
        glide(display)
    }

    /// Brings back the Boost saved at the last launch, once the built-in display is there, if it's safe then.
    private func restoreBoost() {
        guard restorePending, let builtin else { return }
        restorePending = false
        let saved = defaults.double(forKey: Self.boostLevelKey)
        guard saved > BrightnessScale.full, builtin.canBoost, power.safetyStop() == nil else { return forgetBoost() }
        setLevel(saved, of: builtin.id)
    }

    private func forgetBoost() { defaults.removeObject(forKey: Self.boostLevelKey) }

    /// DisplayServices answers for the built-in screen after all (it was late at login): it leaves the
    /// fallback, gliding from macOS's level back up to any Boost it had.
    private func leaveFallback(at index: Int) -> Bool {
        let row = rows[index]
        guard let level = system.brightness(of: row.id, via: .displayServices) else { return false }
        rows[index] = setUp(row.info, control: .displayServices, level: level)
        if row.isBoosted { setLevel(row.level, of: row.id) }
        restoreBoost()
        return true
    }

    /// Setting a display failed (DisplayServices broke mid-session): the built-in screen falls back, and a
    /// monitor tries DDC, else it's Can't change.
    private func setFailed(_ display: CGDirectDisplayID) {
        guard let index = rows.firstIndex(where: { $0.id == display }) else { return }
        let row = rows[index]
        glides[display] = nil
        if row.isBuiltin {
            rows[index] = fallback(row.info)
            if row.isBoosted, rows[index].control == .boostOnly { setLevel(row.level, of: display) }
        } else if row.control == .displayServices, let level = system.brightness(of: display, via: .ddc) {
            rows[index] = setUp(row.info, control: .ddc, level: level)
        } else {
            rows[index] = .unavailable(row.info)
        }
    }

    private func startMonitor() {
        if !monitor.isRunning { monitor.start { [weak self] dt in self?.check(dt) } }
    }

    /// The once-a-second check: retries a built-in screen that was late at login, and while boosted, too hot
    /// or a low battery brings the screen down to 100% (and it stays there) and a brightness change made
    /// elsewhere drops the Boost.
    private func check(_ dt: Double) {
        let retrying = retryLateBuiltin(dt)
        guard let index = rows.firstIndex(where: { $0.isBuiltin && $0.control != nil }), rows[index].isBoosted else {
            if !retrying { monitor.stop() }
            return
        }
        guard let reason = power.safetyStop() else { return refresh() }
        safetyStop = reason
        forgetBoost()
        rows[index].level = BrightnessScale.full
        glide(rows[index].id)
    }

    private func glide(_ display: CGDirectDisplayID) {
        glides[display]?.isMoving = true
        glides[display]?.headroomWaited = 0
        if !frames.isRunning {
            frames.start { [weak self] dt in self?.tick(dt) }
        }
    }

    /// Matches the rows to the connected displays after one connects or disconnects: keeps the rows it
    /// already has, sets up new ones once, and shows the built-in display as off while the lid is closed.
    private func reconcile() {
        let displays = system.displays().sorted { $0.isBuiltin && !$1.isBuiltin }
        var next = displays.map { info in
            if let old = rows.first(where: { $0.id == info.id }), !old.isOff { return old }
            return resolve(info)
        }
        if let builtin = displays.first(where: \.isBuiltin) {
            lastBuiltin = builtin
        } else if lastBuiltin != nil || system.isLidClosed() {
            let builtin = lastBuiltin ?? DisplayInfo(id: 0, name: "Built-in Display", isBuiltin: true)
            next.insert(.unavailable(builtin, isOff: true), at: 0)
        }
        if next.first(where: \.isBuiltin)?.control == nil, rows.contains(where: { $0.isBuiltin && $0.isBoosted }) {
            forgetBoost() // the lid closed while boosted: like any other drop, it isn't brought back
        }
        if next.first(where: \.isBuiltin)?.control == nil { dropBoost() }
        let live = Set(next.filter { $0.control != nil && !$0.isOff }.map(\.id))
        glides = glides.filter { live.contains($0.key) }
        rows = next
    }

    /// Chooses how to control a newly connected display: DisplayServices, else DDC, else Can't change.
    private func resolve(_ info: DisplayInfo) -> BrightnessRow {
        if let level = system.brightness(of: info.id, via: .displayServices) {
            return setUp(info, control: .displayServices, level: level)
        }
        if !info.isBuiltin, let level = system.brightness(of: info.id, via: .ddc) {
            return setUp(info, control: .ddc, level: level)
        }
        if info.isBuiltin { return fallback(info) }
        return .unavailable(info)
    }

    /// The built-in screen without DisplayServices: the Boost alone, on top of macOS's own brightness, or
    /// left entirely to macOS when there's no Boost to give.
    private func fallback(_ info: DisplayInfo) -> BrightnessRow {
        potentialHeadroom = max(1, system.headroom(of: info.id).potential)
        guard panelCanBoost, boostEnabled else { return .unavailable(info) }
        return setUp(info, control: .boostOnly, level: BrightnessScale.full)
    }

    /// Starts tracking a display Sidekick can set (its glide, and the panel's headroom) and returns its row.
    private func setUp(_ info: DisplayInfo, control: BrightnessControl, level: Double) -> BrightnessRow {
        var canBoost = false
        if info.isBuiltin {
            potentialHeadroom = max(1, system.headroom(of: info.id).potential)
            canBoost = panelCanBoost && boostEnabled
        }
        glides[info.id] = Glide(current: level, lastSet: level)
        return BrightnessRow(id: info.id, name: info.name, level: level, canBoost: canBoost,
                             isBuiltin: info.isBuiltin, control: control)
    }

    /// Gives the built-in row the range the setting allows; turning the Boost off brings it down to 100%.
    private func boostSettingChanged() {
        guard let index = rows.firstIndex(where: { $0.isBuiltin && !$0.isOff }) else { return }
        let row = rows[index]
        if row.isLeftToMacOS {
            // In the fallback the Boost is all Sidekick does, so the row comes and goes with it.
            if row.isBoosted { endBoost() }
            rows[index] = fallback(row.info)
            return
        }
        let canBoost = panelCanBoost && boostEnabled
        guard canBoost != row.canBoost else { return }
        rows[index] = BrightnessRow(id: row.id, name: row.name, level: min(row.level, BrightnessScale.full),
                                    canBoost: canBoost, isBuiltin: true, control: row.control)
        if !canBoost {
            endBoost()
            if row.isBoosted { glide(row.id) }
        }
    }

    private func retryLateBuiltin(_ dt: Double) -> Bool {
        guard lateRetryLeft > 0, let index = rows.firstIndex(where: { $0.isBuiltin && $0.isLeftToMacOS }) else {
            lateRetryLeft = 0
            return false
        }
        lateRetryLeft -= dt
        if leaveFallback(at: index) { lateRetryLeft = 0 }
        return lateRetryLeft > 0
    }

    /// Exponential easing: frame-rate independent, and a new target mid-glide turns smoothly.
    private func tick(_ dt: Double) {
        for row in rows {
            guard var glide = glides[row.id], glide.isMoving, let control = row.control else { continue }
            glide.current += (row.level - glide.current) * (1 - exp(-dt / Self.timeConstant))
            if abs(row.level - glide.current) < 0.0005 { glide.current = row.level }
            let waitingForHeadroom = apply(row, control: control, glide: &glide)
            if glide.current == row.level {
                if waitingForHeadroom, glide.headroomWaited < Self.headroomWait {
                    glide.headroomWaited += dt
                } else {
                    glide.isMoving = false
                }
            }
            glides[row.id] = glide
        }
        let failed = failedSets
        failedSets = []
        failed.forEach(setFailed)
        if !glides.values.contains(where: \.isMoving) { frames.stop() }
    }

    /// Puts the glide's current level on screen. Returns whether the Boost is held back by headroom macOS
    /// hasn't granted yet.
    private func apply(_ row: BrightnessRow, control: BrightnessControl, glide: inout Glide) -> Bool {
        let scale = scale(for: row)
        let brightness = scale.systemBrightness(at: glide.current)
        if control != .boostOnly, glide.lastSet != brightness {
            guard system.setBrightness(brightness, of: row.id, via: control) else {
                failedSets.insert(row.id)
                glide.isMoving = false
                return false
            }
            glide.lastSet = brightness
        }
        guard row.canBoost else { return false }
        let factor = scale.boostFactor(at: glide.current)
        guard factor > 1.0005 else {
            dropBoost()
            return false
        }
        let allowed = min(factor, max(1, system.headroom(of: row.id).current))
        system.applyBoost(allowed, on: row.id)
        boostShown = true
        startMonitor()
        return allowed < factor - 0.001
    }

    /// Drops the Boost for good: off the screen, and not brought back at the next launch.
    private func endBoost() {
        dropBoost()
        forgetBoost()
    }

    private func dropBoost() {
        if lateRetryLeft <= 0 { monitor.stop() }
        if boostShown { system.removeBoost() }
        boostShown = false
    }
}
