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
}
