import CoreGraphics
import Foundation

extension IndicatorContent {
    /// A display's brightness on the same indicator as the volume keys. On an XDR screen the bar runs on
    /// into the Boost, with a mark where it starts.
    static func brightness(_ row: BrightnessRow, scale: BrightnessScale) -> IndicatorContent {
        // The small sun for the lower half of the range, like macOS.
        IndicatorContent(symbol: row.level < 0.5 ? "sun.min.fill" : "sun.max.fill",
                         fill: min(max(row.level / row.maxLevel, 0), 1),
                         label: scale.percent(at: row.level),
                         mark: row.canBoost ? BrightnessScale.full / row.maxLevel : nil)
    }

    static let cantChangeBrightness = IndicatorContent(symbol: "sun.max", fill: 0, label: "",
                                                       message: BrightnessMenuModel.cantChange)
}

/// F1/F2 for the target display (the one under the pointer), in macOS's steps, with Sidekick's indicator.
/// On the built-in XDR screen they carry on past 100% into the Boost.
@MainActor
final class BrightnessKeys {
    /// macOS's 16 steps up to 100%, then 8 more through the Boost; four times finer with ⌥⇧.
    static let steps = 16.0
    static let boostSteps = 8.0
    static let fineFactor = 4.0
    /// Slack for levels a hair off the step grid, so a level already on a step moves a whole step.
    private static let gridSlack = 0.001

    private let controller: BrightnessController
    private let indicator: any IndicatorShowing
    private let target: @MainActor () -> CGDirectDisplayID?

    init(controller: BrightnessController, indicator: any IndicatorShowing,
         target: @escaping @MainActor () -> CGDirectDisplayID?) {
        self.controller = controller
        self.indicator = indicator
        self.target = target
    }

    /// Returns true when the key was handled (so macOS shouldn't see it).
    func handle(_ key: MediaKey, fine: Bool) -> Bool {
        let up: Bool
        switch key {
        case .brightnessUp: up = true
        case .brightnessDown: up = false
        case .volumeUp, .volumeDown, .mute: return false
        }
        guard let display = target() else { return false }
        let row = controller.row(for: display)
        // If DisplayServices stops working on the built-in screen, macOS keeps its keys (ADR 0014).
        if let row, row.isBuiltin, row.control == nil || row.control == .boostOnly, !row.isOff { return false }
        guard let row, row.control != nil, !row.isOff else {
            indicator.show(.cantChangeBrightness, on: display)
            return true
        }
        controller.setLevel(Self.step(row.level, up: up, fine: fine, canBoost: row.canBoost), of: display)
        if let moved = controller.row(for: display) {
            indicator.show(.brightness(moved, scale: controller.scale(for: moved)), on: display)
        }
        return true
    }

    /// The next step from `level`. Steps are counted 0…16 up to full brightness, then 16…24 through the Boost.
    static func step(_ level: Double, up: Bool, fine: Bool, canBoost: Bool) -> Double {
        let below = steps * (fine ? fineFactor : 1)
        let above = boostSteps * (fine ? fineFactor : 1)
        let position = level <= BrightnessScale.full ? level * below : below + (level - BrightnessScale.full) * above
        let next = up ? floor(position + gridSlack) + 1 : ceil(position - gridSlack) - 1
        let clamped = min(max(next, 0), canBoost ? below + above : below)
        return clamped <= below ? clamped / below : BrightnessScale.full + (clamped - below) / above
    }
}
