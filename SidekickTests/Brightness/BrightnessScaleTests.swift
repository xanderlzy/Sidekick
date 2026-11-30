import Testing
@testable import Sidekick

struct BrightnessScaleTests {
    private let scale = BrightnessScale(limit: 1.6)

    @Test func upToFullBrightnessTheLevelIsTheSystemBrightness() {
        #expect(scale.systemBrightness(at: 0.42) == 0.42)
        #expect(scale.systemBrightness(at: 1.7) == 1)
        #expect(scale.boostFactor(at: 0.42) == 1)
        #expect(scale.boostFactor(at: 1) == 1)
    }

    @Test func aboveFullBrightnessTheLevelMapsOntoTheBoostRange() {
        #expect(abs(scale.boostFactor(at: 1.5) - 1.3) < 1e-9)
        #expect(abs(scale.boostFactor(at: 2) - 1.6) < 1e-9)
    }

    @Test func percentShowsBrightnessThenTheBoost() {
        #expect(scale.percent(at: 0.5) == "50%")
        #expect(scale.percent(at: 1) == "100%")
        #expect(scale.percent(at: 1.5) == "130%")
        #expect(scale.percent(at: 2) == "160%")
    }
}
