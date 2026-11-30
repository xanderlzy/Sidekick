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
        return Rig(controller: BrightnessController(system: system, frames: frames, watcher: watcher),
                   system: system, frames: frames, watcher: watcher)
    }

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
        rig.controller.start()
        rig.controller.setLevel(1.4)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 1)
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
}
