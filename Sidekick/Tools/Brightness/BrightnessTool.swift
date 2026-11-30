import SwiftUI

/// The tool's own menu bar presence. Installed only while the tool is on.
@MainActor
protocol BrightnessMenuBar: AnyObject {
    func install()
    func remove()
    var isInstalled: Bool { get }
}

/// Each display's brightness from the menu bar. Off means off: no status item, no timers.
@MainActor
final class BrightnessTool: Tool {
    let id = "brightness"
    let name = "Brightness"
    let symbol = "sun.max"
    let summary = "Set each display's brightness from the menu bar."
    let permissions: [Permission] = []
    let setupSteps: [OnboardingStep] = []
    let menuItems: [ToolMenuItem] = []

    private(set) var isRunning = false
    let controller: BrightnessController
    private let menuBar: any BrightnessMenuBar

    init(system: (any DisplaySystem)? = nil,
         frames: (any FrameDriver)? = nil,
         menuBar: ((BrightnessController) -> any BrightnessMenuBar)? = nil) {
        let controller = BrightnessController(system: system ?? CoreDisplaySystem(), frames: frames ?? TimerFrameDriver())
        self.controller = controller
        self.menuBar = menuBar?(controller) ?? BrightnessStatusItem(
            controller: controller,
            openSettings: { AppEnvironment.shared.window.show(.page(tool: "brightness", page: "settings")) })
    }

    var pages: [ToolPage] {
        [ToolPage(id: "settings", title: "Settings") { AnyView(BrightnessSettingsView()) }]
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        controller.start()
        menuBar.install()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        menuBar.remove()
        controller.stop()
    }
}

struct BrightnessSettingsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                PageHeader("Brightness")
                Text("Set each display's brightness from the sun icon in the menu bar.")
                    .font(Theme.Font.body).foregroundStyle(Theme.fg(0.7))
            }
            .frame(maxWidth: 560, alignment: .leading)
        }
        .scrollIndicators(.never)
    }
}
