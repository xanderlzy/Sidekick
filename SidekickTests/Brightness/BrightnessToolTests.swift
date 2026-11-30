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
    }

    private func makeRig() -> Rig {
        let system = FakeDisplaySystem()
        let frames = FakeFrameDriver()
        let bar = FakeStatusMenuBar()
        let tool = BrightnessTool(system: system, frames: frames, watcher: FakeFrameDriver(), menuBar: { _ in bar })
        return Rig(tool: tool, system: system, frames: frames, bar: bar)
    }

    @Test func identity() {
        let tool = makeRig().tool
        #expect(tool.id == "brightness")
        #expect(tool.name == "Brightness")
        #expect(tool.symbol == "sun.max")
        #expect(tool.summary == "Set each display's brightness from the menu bar.")
        #expect(tool.permissions.isEmpty)
        #expect(tool.setupSteps.isEmpty)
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
