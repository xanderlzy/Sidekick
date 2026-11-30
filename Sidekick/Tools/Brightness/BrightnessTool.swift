import SwiftUI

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
    private let menuBar: any StatusMenuBar

    init(system: (any DisplaySystem)? = nil,
         frames: (any FrameDriver)? = nil,
         watcher: (any FrameDriver)? = nil,
         menuBar: ((BrightnessController) -> any StatusMenuBar)? = nil) {
        let controller = BrightnessController(system: system ?? CoreDisplaySystem(), frames: frames ?? TimerFrameDriver(),
                                              watcher: watcher ?? TimerFrameDriver(interval: 1.0 / 30))
        self.controller = controller
        self.menuBar = menuBar?(controller) ?? BrightnessStatusItem(
            controller: controller,
            openSettings: { AppEnvironment.shared.window.show(.page(tool: "brightness", page: "settings")) })
    }

    var pages: [ToolPage] {
        [ToolPage(id: "settings", title: "Settings") { [controller] in AnyView(BrightnessSettingsView(controller: controller)) }]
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
    @Bindable var controller: BrightnessController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                PageHeader("Brightness")
                Text("Set each display's brightness from the sun icon in the menu bar.")
                    .font(Theme.Font.body).foregroundStyle(Theme.fg(0.7))
                if controller.builtin?.canBoost == true {
                    SettingsSection("Boost") {
                        SettingsRow(title: "Boost limit",
                                    detail: "Higher is brighter, but uses more power and runs warmer.") {
                            HStack(spacing: 10) {
                                Slider(value: $controller.boostLimit, in: BrightnessController.boostLimitRange,
                                       step: 0.05)
                                    .controlSize(.small)
                                    .tint(Theme.fg(1))
                                    .frame(width: 160)
                                Text("\(Int((controller.boostLimit * 100).rounded()))%")
                                    .font(Theme.Font.caption).monospacedDigit()
                                    .foregroundStyle(Theme.fg(0.6))
                                    .frame(width: 40, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
        }
        .scrollIndicators(.never)
    }
}
