import CoreGraphics
import Foundation
import Testing
@testable import Sidekick

@MainActor
struct BrightnessControllerTests {
    private struct Rig {
        let controller: BrightnessController
        let system: FakeDisplaySystem
        let frames: FakeFrameDriver
        let watcher: FakeFrameDriver
    }

    private func makeRig(level: Double = 0.5) -> Rig {
        let system = FakeDisplaySystem()
        system.levels = [1: level]
        let frames = FakeFrameDriver()
        let watcher = FakeFrameDriver()
        return Rig(controller: BrightnessController(system: system, frames: frames, watcher: watcher,
                                                    defaults: defaults),
                   system: system, frames: frames, watcher: watcher)
    }

    private let defaults = UserDefaults(suiteName: "BrightnessControllerTests-\(UUID())")!

    @Test func startShowsTheBuiltInDisplayAtItsCurrentBrightness() {
        let rig = makeRig(level: 0.7)
        rig.controller.start()
        #expect(rig.controller.builtin?.name == "Built-in Display")
        #expect(rig.controller.builtin?.level == 0.7)
        #expect(rig.system.setCalls.isEmpty)
    }

    @Test func settingALevelGlidesTheDisplayThereThenStops() throws {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.setLevel(0.9)

        rig.frames.run(seconds: 1.0 / 120)
        let first = try #require(rig.system.levels[1])
        #expect(first > 0.5 && first < 0.9)

        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.9)
        #expect(rig.controller.builtin?.level == 0.9)
        #expect(!rig.frames.isRunning)
    }

    @Test func aGlideIsMostlyDoneInAQuarterSecond() throws {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(1)
        rig.frames.run(seconds: 0.25)
        let level = try #require(rig.system.levels[1])
        #expect(level > 0.95 && level < 1)
    }

    @Test func levelsAreClampedToTheDisplaysRange() {
        let rig = makeRig(level: 0.5)
        rig.system.potentialHeadroom = 1 // no XDR
        rig.controller.start()
        rig.controller.setLevel(1.4)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 1)
        #expect(rig.system.boost == nil)
        rig.controller.setLevel(-0.3)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0)
    }

    @Test func stoppingMidGlideLeavesNothingRunning() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.setLevel(0.9)
        rig.frames.run(seconds: 0.02)
        rig.controller.stop()
        #expect(!rig.frames.isRunning)
        #expect(rig.controller.builtin == nil)
        let calls = rig.system.setCalls.count
        rig.controller.setLevel(0.1)
        #expect(!rig.frames.isRunning)
        #expect(rig.system.setCalls.count == calls)
    }

    @Test func noBuiltInDisplayMeansNoRow() {
        let rig = makeRig()
        rig.system.displayList = [DisplayInfo(id: 3, name: "W270 ULTRA", isBuiltin: false)]
        rig.controller.start()
        #expect(rig.controller.builtin == nil)
    }

    @Test func refreshPicksUpAChangeMadeElsewhere() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.system.levels[1] = 0.3 // Control Center, auto-brightness
        rig.controller.refresh()
        #expect(rig.controller.builtin?.level == 0.3)
        rig.controller.setLevel(0.3)
        rig.frames.run(seconds: 0.1)
        #expect(rig.system.levels[1] == 0.3)
    }

    @Test func refreshDuringAGlideKeepsTheGlide() {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(0.8)
        rig.frames.run(seconds: 0.02)
        rig.controller.refresh()
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.8)
    }

    @Test func theRowShowsTheChosenLevelStraightAway() {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(0.8)
        rig.frames.run(seconds: 0.02)
        #expect(rig.controller.builtin?.level == 0.8)
        #expect(rig.system.levels[1]! < 0.8)
    }

    @Test func aNewLevelMidGlideTurnsAroundWithoutOvershooting() throws {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(0.9)
        rig.frames.run(seconds: 0.05)
        let turn = try #require(rig.system.levels[1])
        rig.controller.setLevel(0.4)
        var seen: [Double] = []
        for _ in 0..<60 {
            rig.frames.run(seconds: 1.0 / 120)
            seen.append(rig.system.levels[1]!)
        }
        #expect(seen.allSatisfy { $0 <= turn && $0 >= 0.4 })
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.4)
    }

    @Test func aBuiltInDisplayUnreadableAtStartIsPickedUpLater() {
        let rig = makeRig(level: 0.6)
        rig.system.levels = [:] // lid closed, or the read failed at login
        rig.controller.start()
        #expect(rig.controller.builtin == nil)
        rig.system.levels[1] = 0.6
        rig.controller.refresh()
        #expect(rig.controller.builtin?.level == 0.6)
    }

    @Test func whileWatchedAChangeMadeElsewhereShowsUpAtOnce() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.watch(true) // the menu is open
        rig.system.levels[1] = 0.56 // F1/F2 or Control Center
        rig.watcher.run(seconds: 1.0 / 30)
        #expect(rig.controller.builtin?.level == 0.56)
        rig.system.levels[1] = 0.62
        rig.watcher.run(seconds: 1.0 / 30)
        #expect(rig.controller.builtin?.level == 0.62)
    }

    @Test func watchingStopsWhenTheMenuClosesOrTheToolStops() {
        let rig = makeRig()
        rig.controller.start()
        rig.controller.watch(true)
        #expect(rig.watcher.isRunning)
        rig.controller.watch(false)
        #expect(!rig.watcher.isRunning)
        rig.controller.watch(true)
        rig.controller.stop()
        #expect(!rig.watcher.isRunning)
    }

    @Test func watchingDoesntFightTheUsersOwnGlide() {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.watch(true)
        rig.controller.setLevel(0.8)
        rig.frames.run(seconds: 0.02)
        rig.watcher.run(seconds: 1.0 / 30)
        #expect(rig.controller.builtin?.level == 0.8)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.8)
    }

    // MARK: Boost

    @Test func anXDRScreenCanBoostAndOthersCant() {
        let xdr = makeRig()
        xdr.controller.start()
        #expect(xdr.controller.builtin?.canBoost == true)
        #expect(xdr.controller.builtin?.maxLevel == 2)

        let plain = makeRig()
        plain.system.potentialHeadroom = 1
        plain.controller.start()
        #expect(plain.controller.builtin?.canBoost == false)
        #expect(plain.controller.builtin?.maxLevel == 1)
    }

    @Test func aboveFullBrightnessTheScreenIsBoostedOnTheWayToTheLimit() {
        let rig = makeRig(level: 0.8)
        rig.controller.start()
        rig.controller.setLevel(1.5) // halfway into the Boost; the default limit is 160%
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 1)
        #expect(abs((rig.system.boost ?? 0) - 1.3) < 0.0001)

        rig.controller.setLevel(2)
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.6) < 0.0001)
    }

    @Test func goingBackBelowFullBrightnessRemovesTheBoost() {
        let rig = makeRig(level: 0.8)
        rig.controller.start()
        rig.controller.setLevel(1.5)
        rig.frames.run(seconds: 1)
        rig.controller.setLevel(0.6)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)
        #expect(rig.system.levels[1] == 0.6)
    }

    @Test func theBoostNeverExceedsTheHeadroomAndFollowsItAsItRamps() {
        let rig = makeRig(level: 1)
        rig.system.currentHeadroom = 1.07 // the moment the HDR pixel appears
        rig.controller.start()
        rig.controller.setLevel(2)
        rig.frames.run(seconds: 0.1)
        #expect(rig.system.boostCalls.allSatisfy { $0 <= 1.07 + 1e-9 })
        #expect(rig.frames.isRunning)

        rig.system.currentHeadroom = 1.43
        rig.frames.run(seconds: 0.1)
        #expect(rig.system.boostCalls.allSatisfy { $0 <= 1.43 + 1e-9 })
        rig.system.currentHeadroom = 7.12
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.6) < 0.0001)
        #expect(!rig.frames.isRunning)
    }

    @Test func theLimitIsAlsoCappedByWhatThePanelCanShow() {
        let rig = makeRig(level: 1)
        rig.system.potentialHeadroom = 1.4
        rig.controller.start()
        rig.controller.setLevel(2)
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.4) < 0.0001)
    }

    @Test func theBoostLimitIsSavedClampedAndMovesTheTopOfTheSlider() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        #expect(rig.controller.boostLimit == 1.6)
        rig.controller.setLevel(2)
        rig.frames.run(seconds: 1)
        rig.controller.boostLimit = 2
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 2) < 0.0001)

        rig.controller.boostLimit = 5
        #expect(rig.controller.boostLimit == 2)
        rig.controller.boostLimit = 1
        #expect(rig.controller.boostLimit == 1.2)
        let reopened = BrightnessController(system: FakeDisplaySystem(), frames: FakeFrameDriver(),
                                            watcher: FakeFrameDriver(), defaults: defaults)
        #expect(reopened.boostLimit == 1.2)
    }

    @Test func stoppingRemovesTheBoostAtOnce() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        rig.controller.setLevel(1.8)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost != nil)
        rig.controller.stop()
        #expect(rig.system.boost == nil)
    }

    @Test func whileBoostedTheWatcherKeepsTheBoost() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        rig.controller.watch(true)
        rig.controller.setLevel(1.5)
        rig.frames.run(seconds: 1)
        rig.watcher.run(seconds: 1.0 / 30) // macOS still reports 100%
        #expect(rig.controller.builtin?.level == 1.5)
        #expect(rig.system.boost != nil)
    }
}
