import CoreGraphics
import Foundation
import Testing
@testable import Sidekick

@MainActor
struct BrightnessKeysTests {
    private static let laptop = DisplayInfo(id: 1, name: "Built-in Display", isBuiltin: true)
    private static let w270 = DisplayInfo(id: 3, name: "W270 ULTRA", isBuiltin: false)
    private static let tv = DisplayInfo(id: 5, name: "LG TV", isBuiltin: false)

    @MainActor private final class Rig {
        let system = FakeDisplaySystem()
        let frames = FakeFrameDriver()
        let indicator = FakeIndicator()
        var target: CGDirectDisplayID? = 1
        let controller: BrightnessController
        private(set) var keys: BrightnessKeys!

        init(builtin: Double, external: Double? = nil) {
            system.displayList = [BrightnessKeysTests.laptop, BrightnessKeysTests.w270, BrightnessKeysTests.tv]
            system.levels = [1: builtin]
            if let external { system.levels[3] = external }
            controller = BrightnessController(system: system, frames: frames, watcher: FakeFrameDriver(),
                                              monitor: FakeFrameDriver(), power: FakePowerState(), defaults: UserDefaults(suiteName: "BrightnessKeysTests-\(UUID())")!)
            controller.start()
            keys = BrightnessKeys(controller: controller, indicator: indicator, target: { [unowned self] in self.target })
        }

        func level(_ id: CGDirectDisplayID) -> Double? { controller.rows.first { $0.id == id }?.level }
    }

    @Test func onTheBuiltInScreenF1AndF2MoveInSixteenthsLikeMacOS() {
        let rig = Rig(builtin: 0.5)
        #expect(rig.keys.handle(.brightnessUp, fine: false))
        #expect(rig.level(1) == 0.5625)
        #expect(rig.indicator.shown.last?.label == "56%")
        #expect(rig.keys.handle(.brightnessDown, fine: false))
        #expect(rig.keys.handle(.brightnessDown, fine: false))
        #expect(rig.level(1) == 0.4375)
    }

    @Test func aLevelBetweenStepsMovesToTheNextStep() {
        let rig = Rig(builtin: 0.56)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        #expect(rig.level(1) == 0.5625)
    }

    @Test func optionShiftStepsAreFourTimesFiner() {
        let rig = Rig(builtin: 0.5)
        _ = rig.keys.handle(.brightnessUp, fine: true)
        #expect(rig.level(1) == 0.515625)
    }

    @Test func pastFullBrightnessF2GoesIntoTheBoostInEighthsUpToTheLimit() {
        let rig = Rig(builtin: 0.9375)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        #expect(rig.level(1) == 1)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        #expect(rig.level(1) == 1.25)
        let shown = rig.indicator.shown.last
        #expect(shown?.label == "115%") // a quarter of the way to the default 160% limit
        #expect(shown?.fill == 0.625)
        #expect(shown?.mark == 0.5)
        for _ in 0..<10 { _ = rig.keys.handle(.brightnessUp, fine: false) }
        #expect(rig.level(1) == 2)
        _ = rig.keys.handle(.brightnessDown, fine: false)
        #expect(rig.level(1) == 1.875)
    }

    @Test func comingDownOutOfTheBoostStopsAtFullBrightnessFirst() {
        let rig = Rig(builtin: 1)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        _ = rig.keys.handle(.brightnessDown, fine: false)
        #expect(rig.level(1) == 1)
        _ = rig.keys.handle(.brightnessDown, fine: false)
        #expect(rig.level(1) == 0.9375)
    }

    @Test func theKeysActOnTheDisplayUnderThePointer() {
        let rig = Rig(builtin: 0.5, external: 0.5)
        rig.target = 3
        _ = rig.keys.handle(.brightnessDown, fine: false)
        #expect(rig.level(3) == 0.4375)
        #expect(rig.level(1) == 0.5)
        #expect(rig.indicator.displays.last == 3) // shown on the screen that changed
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[3] == 0.4375)
        #expect(rig.system.levels[1] == 0.5)
    }

    @Test func externalMonitorsStopAtFullBrightnessWithoutABoostSection() {
        let rig = Rig(builtin: 0.5, external: 0.95)
        rig.target = 3
        _ = rig.keys.handle(.brightnessUp, fine: false)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        #expect(rig.level(3) == 1)
        let shown = rig.indicator.shown.last
        #expect(shown?.label == "100%")
        #expect(shown?.fill == 1)
        #expect(shown?.mark == nil)
    }

    @Test func aDisplaySidekickCantChangeTakesTheKeyAndSaysSo() {
        let rig = Rig(builtin: 0.5)
        rig.target = 5
        #expect(rig.keys.handle(.brightnessUp, fine: false))
        #expect(rig.indicator.shown.last == .cantChangeBrightness)
        #expect(!rig.frames.isRunning)
        #expect(rig.system.setCalls.isEmpty)
    }

    @Test func ifTheBuiltInScreenCantBeChangedMacOSKeepsItsKeys() {
        let fresh = Rig(builtin: 0.5)
        fresh.system.levels = [:] // DisplayServices broke after an update (ADR 0014)
        let controller = BrightnessController(system: fresh.system, frames: fresh.frames, watcher: FakeFrameDriver(),
                                              monitor: FakeFrameDriver(), power: FakePowerState(), defaults: UserDefaults(suiteName: "BrightnessKeysTests-\(UUID())")!)
        controller.start()
        let keys = BrightnessKeys(controller: controller, indicator: fresh.indicator, target: { 1 })
        #expect(!keys.handle(.brightnessUp, fine: false))
        #expect(fresh.indicator.shown.isEmpty)
    }

    @Test func pressesInQuickSuccessionAddUpBeforeTheGlideFinishes() {
        let rig = Rig(builtin: 0.5)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        _ = rig.keys.handle(.brightnessUp, fine: false)
        #expect(rig.level(1) == 0.625)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.625)
    }

    @Test func volumeKeysAreLeftAlone() {
        let rig = Rig(builtin: 0.5)
        #expect(!rig.keys.handle(.volumeUp, fine: false))
        #expect(rig.indicator.shown.isEmpty)
    }
}
