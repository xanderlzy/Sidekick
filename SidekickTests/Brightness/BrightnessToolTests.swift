import Foundation
import Testing
@testable import Sidekick

@MainActor
private final class FakeStatusMenuBar: StatusMenuBar {
    private(set) var installs = 0, removes = 0
    private(set) var isInstalled = false
    func install() { installs += 1; isInstalled = true }
    func remove() { removes += 1; isInstalled = false }
}

@MainActor
struct BrightnessToolTests {
    private let defaults = UserDefaults(suiteName: "BrightnessToolTests-\(UUID())")!

    private struct Rig {
        let tool: BrightnessTool
        let system: FakeDisplaySystem
        let frames: FakeFrameDriver
        let bar: FakeStatusMenuBar
        let tap: FakeKeyTap
        let indicator: FakeIndicator
    }

    private func makeRig() -> Rig {
        let system = FakeDisplaySystem()
        let frames = FakeFrameDriver()
        let bar = FakeStatusMenuBar()
        let tap = FakeKeyTap()
        let indicator = FakeIndicator()
        let tool = BrightnessTool(system: system, frames: frames, watcher: FakeFrameDriver(),
                                  monitor: FakeFrameDriver(), power: FakePowerState(), menuBar: { _ in bar },
                                  mediaKeys: MediaKeys(tap: tap), indicator: indicator, targetDisplay: { 1 },
                                  defaults: defaults)
        return Rig(tool: tool, system: system, frames: frames, bar: bar, tap: tap, indicator: indicator)
    }

    @Test func identity() {
        let tool = makeRig().tool
        #expect(tool.id == "brightness")
        #expect(tool.name == "Brightness")
        #expect(tool.symbol == "sun.max")
        #expect(tool.summary == "Set each display's brightness from the menu bar.")
        #expect(tool.permissions == [.accessibility])
        #expect(tool.setupSteps == [.accessibility])
        #expect(tool.menuItems.isEmpty)
        #expect(tool.pages.map(\.id) == ["settings"])
        #expect(tool.pages.map(\.title) == ["Settings"])
    }

    @Test func startInstallsTheMenuAndShowsTheBuiltInDisplay() {
        let rig = makeRig()
        defer { rig.tool.stop() }
        rig.tool.start()
        #expect(rig.tool.isRunning)
        #expect(rig.bar.isInstalled)
        #expect(rig.tool.controller.builtin?.level == 0.5)
    }

    @Test func stopLeavesNothingBehind() {
        let rig = makeRig()
        rig.tool.start()
        rig.tool.controller.setLevel(0.9, of: 1)
        rig.tool.stop()
        #expect(!rig.tool.isRunning)
        #expect(!rig.bar.isInstalled)
        #expect(!rig.frames.isRunning)
        #expect(rig.tool.controller.builtin == nil)
        #expect(!rig.tap.isRunning)
    }

    @Test func brightnessKeysAreOnByDefaultAndShowSidekicksIndicator() {
        let rig = makeRig()
        defer { rig.tool.stop() }
        #expect(rig.tool.brightnessKeys)
        #expect(!rig.tap.isRunning) // off means off
        rig.tool.start()
        #expect(rig.tap.press(.brightnessUp) == (true, true))
        #expect(rig.tool.controller.builtin?.level == 0.5625)
        #expect(rig.indicator.shown.count == 1)
        #expect(rig.tap.press(.volumeUp) == (false, false))
    }

    @Test func withTheSwitchOffMacOSKeepsTheKeysAndNoAccessibilityIsNeeded() {
        let rig = makeRig()
        defer { rig.tool.stop() }
        rig.tool.start()
        rig.tool.setBrightnessKeys(false)
        #expect(!rig.tap.isRunning)
        #expect(rig.tool.permissions.isEmpty)
        #expect(rig.tool.setupSteps.isEmpty)
        #expect(defaults.object(forKey: BrightnessTool.brightnessKeysKey) as? Bool == false)
        rig.tool.setBrightnessKeys(true)
        #expect(rig.tap.isRunning)
        #expect(rig.tool.permissions == [.accessibility])
    }

    @Test func grantingAccessibilityStartsTheKeysWithoutARestart() {
        let rig = makeRig()
        defer { rig.tool.stop() }
        rig.tap.allowed = false
        rig.tool.start()
        #expect(!rig.tap.isRunning)
        rig.tap.allowed = true
        rig.tool.accessibilityGranted()
        #expect(rig.tap.isRunning)
    }

    @Test func startStopIdempotent() {
        let rig = makeRig()
        rig.tool.start(); rig.tool.start()
        #expect(rig.bar.installs == 1)
        rig.tool.stop(); rig.tool.stop()
        #expect(rig.bar.removes == 1)
    }

    @Test func stopBeforeStartIsHarmless() {
        let rig = makeRig()
        rig.tool.stop()
        #expect(rig.bar.removes == 0)
    }

    @Test func offByDefaultAlongsideDictation() {
        let registry = ToolRegistry(tools: [FakeTool(id: "dictation"), makeRig().tool], defaults: defaults)
        #expect(!registry.isEnabled("brightness"))
        #expect(registry.enabled.map(\.id) == ["dictation"])
    }
}
