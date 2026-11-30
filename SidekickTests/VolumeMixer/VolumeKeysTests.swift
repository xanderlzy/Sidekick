import CoreGraphics
import Testing
@testable import Sidekick

@MainActor
final class FakeOutput: VolumeKeyTarget {
    var volume: Double? = 0.5
    var muted = false
    var canMute = true
    func setVolume(_ value: Double) { volume = value }
    func toggleMute() { muted.toggle() }
}

@MainActor
final class FakeIndicator: IndicatorShowing {
    private(set) var shown: [IndicatorContent] = []
    /// The display each one was shown on; nil means the screen under the pointer.
    private(set) var displays: [CGDirectDisplayID?] = []
    func show(_ content: IndicatorContent, on display: CGDirectDisplayID?) {
        shown.append(content)
        displays.append(display)
    }
}

@MainActor
struct VolumeKeysTests {
    private func make(volume: Double? = 0.5, muted: Bool = false) -> (VolumeKeys, FakeOutput, FakeIndicator) {
        let output = FakeOutput()
        output.volume = volume
        output.muted = muted
        let indicator = FakeIndicator()
        return (VolumeKeys(output: output, indicator: indicator), output, indicator)
    }

    @Test func upAndDownMoveInSixteenthsLikeMacOS() {
        let (keys, output, _) = make(volume: 0.5)
        #expect(keys.handle(.volumeUp, fine: false))
        #expect(output.volume == 0.5625)
        #expect(keys.handle(.volumeDown, fine: false))
        #expect(keys.handle(.volumeDown, fine: false))
        #expect(output.volume == 0.4375)
    }

    @Test func optionShiftMovesInSixtyFourths() {
        let (keys, output, _) = make(volume: 0.5)
        _ = keys.handle(.volumeUp, fine: true)
        #expect(output.volume == 0.515625)
    }

    @Test func stepsSnapToTheGridFromAnOddLevel() {
        let (keys, output, _) = make(volume: 0.53)
        _ = keys.handle(.volumeUp, fine: false)
        #expect(output.volume == 0.5625)
        let (down, downOutput, _) = make(volume: 0.53)
        _ = down.handle(.volumeDown, fine: false)
        #expect(downOutput.volume == 0.5)
    }

    @Test func volumeStaysBetweenSilentAndFull() {
        let (keys, output, _) = make(volume: 1)
        _ = keys.handle(.volumeUp, fine: false)
        #expect(output.volume == 1)
        output.volume = 0.0625
        _ = keys.handle(.volumeDown, fine: false)
        #expect(output.volume == 0)
    }

    @Test func raisingUnmutesAndReachingZeroMutes() {
        let (keys, output, _) = make(volume: 0.5, muted: true)
        _ = keys.handle(.volumeUp, fine: false)
        #expect(!output.muted)
        output.volume = 0.0625
        _ = keys.handle(.volumeDown, fine: false)
        #expect(output.muted)
    }

    @Test func muteTogglesAndShowsTheIndicator() {
        let (keys, output, indicator) = make(volume: 0.5)
        #expect(keys.handle(.mute, fine: false))
        #expect(output.muted)
        #expect(indicator.shown.last == IndicatorContent.volume(level: 0.5, muted: true))
        _ = keys.handle(.mute, fine: false)
        #expect(!output.muted)
    }

    @Test func aDeviceThatCantSetItsVolumeIsLeftToMacOS() {
        let (keys, output, indicator) = make(volume: nil)
        output.canMute = false
        #expect(!keys.handle(.volumeUp, fine: false))
        #expect(!keys.handle(.volumeDown, fine: false))
        #expect(!keys.handle(.mute, fine: false))
        #expect(indicator.shown.isEmpty)
    }

    @Test func brightnessKeysAreNotVolumes() {
        let (keys, _, _) = make()
        #expect(!keys.handle(.brightnessUp, fine: false))
    }

    @Test func eachPressShowsTheNewLevel() {
        let (keys, _, indicator) = make(volume: 0.5)
        _ = keys.handle(.volumeUp, fine: false)
        #expect(indicator.shown.last == IndicatorContent.volume(level: 0.5625, muted: false))
    }

    @Test func loweringWhileMutedUnmutesLikeMacOS() {
        let (keys, output, _) = make(volume: 0.5, muted: true)
        _ = keys.handle(.volumeDown, fine: false)
        #expect(!output.muted)
        #expect(output.volume == 0.4375)
    }
}
