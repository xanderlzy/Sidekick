import Testing
@testable import Sidekick

struct IndicatorContentTests {
    @Test func volumeShowsTheLevelAndAMatchingSpeaker() {
        let content = IndicatorContent.volume(level: 0.5625, muted: false)
        #expect(content.fill == 0.5625)
        #expect(content.label == "56%")
        #expect(content.symbol == "speaker.wave.2.fill")
    }

    @Test func mutedShowsAnEmptyBarAndASlashedSpeaker() {
        let content = IndicatorContent.volume(level: 0.5, muted: true)
        #expect(content.fill == 0)
        #expect(content.label == "0%")
        #expect(content.symbol == "speaker.slash.fill")
    }

    @Test func loudAndQuietSpeakers() {
        #expect(IndicatorContent.volume(level: 1, muted: false).symbol == "speaker.wave.3.fill")
        #expect(IndicatorContent.volume(level: 0.2, muted: false).symbol == "speaker.wave.1.fill")
        #expect(IndicatorContent.volume(level: 0, muted: false).symbol == "speaker.fill")
    }

    @Test func brightnessOnAnExternalMonitorIsAPlainBar() {
        let row = BrightnessRow(id: 3, name: "W270", level: 0.5625, canBoost: false, isBuiltin: false,
                                control: .displayServices)
        let content = IndicatorContent.brightness(row, scale: BrightnessScale(limit: 1))
        #expect(content.fill == 0.5625)
        #expect(content.label == "56%")
        #expect(content.mark == nil)
        #expect(content.message == nil)
    }

    @Test func brightnessOnAnXDRScreenMarksWhereTheBoostStarts() {
        let row = BrightnessRow(id: 1, name: "Built-in", level: 1.5, canBoost: true, isBuiltin: true,
                                control: .displayServices)
        let content = IndicatorContent.brightness(row, scale: BrightnessScale(limit: 1.6))
        #expect(content.fill == 0.75)
        #expect(content.mark == 0.5)
        #expect(content.label == "130%")
    }

    @Test func aDisplaySidekickCantChangeShowsTheMessageInsteadOfABar() {
        let content = IndicatorContent.cantChangeBrightness
        #expect(content.message == "Can't change this display's brightness")
        #expect(content.fill == 0)
    }
}
