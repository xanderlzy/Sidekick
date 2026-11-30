import Foundation

/// The default output device, as the volume keys see it.
@MainActor
protocol VolumeKeyTarget: AnyObject {
    /// 0…1, or nil when the device has no software volume.
    var volume: Double? { get }
    var muted: Bool { get }
    var canMute: Bool { get }
    func setVolume(_ value: Double)
    func toggleMute()
}

extension SystemVolume: VolumeKeyTarget {}

/// F10/F11/F12 for the default output's system volume, in macOS's steps, with Sidekick's indicator.
/// Per-app volumes are never touched. A device that can't set its own volume is left to macOS.
@MainActor
final class VolumeKeys {
    /// macOS's volume steps: 16 per full range, or 64 with ⌥⇧.
    static let steps = 16.0
    static let fineSteps = 64.0
    /// Slack for levels a hair off the step grid, so a level already on a step moves a whole step.
    private static let gridSlack = 0.001

    private let output: any VolumeKeyTarget
    private let indicator: any IndicatorShowing

    init(output: any VolumeKeyTarget, indicator: any IndicatorShowing) {
        self.output = output
        self.indicator = indicator
    }

    /// Returns true when the key was handled (so macOS shouldn't see it).
    func handle(_ key: MediaKey, fine: Bool) -> Bool {
        guard let volume = output.volume else { return false }
        let steps = fine ? Self.fineSteps : Self.steps
        switch key {
        case .volumeUp:
            output.setVolume(min(1, (floor(volume * steps + Self.gridSlack) + 1) / steps))
            if output.muted { output.toggleMute() }
        case .volumeDown:
            let level = max(0, (ceil(volume * steps - Self.gridSlack) - 1) / steps)
            output.setVolume(level)
            // Like macOS: reaching 0 mutes, and any other change (down included) unmutes.
            if (level == 0) != output.muted, output.canMute { output.toggleMute() }
        case .mute:
            guard output.canMute else { return false }
            output.toggleMute()
        case .brightnessUp, .brightnessDown:
            return false
        }
        indicator.show(.volume(level: output.volume ?? 0, muted: output.muted))
        return true
    }
}
