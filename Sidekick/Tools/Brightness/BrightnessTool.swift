import SwiftUI

/// Each display's brightness from the menu bar and F1/F2. Off means off: no status item, no timers, no keys.
@MainActor
final class BrightnessTool: Tool {
    let id = "brightness"
    let name = "Brightness"
    let symbol = "sun.max"
    let summary = "Set each display's brightness from the menu bar."
    let menuItems: [ToolMenuItem] = []

    static let brightnessKeysKey = "brightness.keys"
    /// Shown on the Settings page only when DisplayServices doesn't work (ADR 0014).
    static let fallbackNote = "macOS changed; brightness below 100% is handled by macOS."

    /// Accessibility only while F1/F2 are Sidekick's: it's what lets Sidekick read them.
    var permissions: [Permission] { brightnessKeys ? [.accessibility] : [] }
    var setupSteps: [OnboardingStep] { brightnessKeys ? [.accessibility] : [] }

    /// F1/F2 change the target display's brightness with Sidekick's indicator. On by default.
    var brightnessKeys: Bool { defaults.object(forKey: Self.brightnessKeysKey) as? Bool ?? true }

    private(set) var isRunning = false
    let controller: BrightnessController
    private let menuBar: any StatusMenuBar
    private let mediaKeys: MediaKeys
    private let keys: BrightnessKeys
    private let defaults: UserDefaults
    private var keysToken: MediaKeys.Token?

    init(system: (any DisplaySystem)? = nil,
         frames: (any FrameDriver)? = nil,
         watcher: (any FrameDriver)? = nil,
         monitor: (any FrameDriver)? = nil,
         power: (any PowerState)? = nil,
         menuBar: ((BrightnessController) -> any StatusMenuBar)? = nil,
         mediaKeys: MediaKeys? = nil,
         indicator: (any IndicatorShowing)? = nil,
         targetDisplay: (@MainActor () -> CGDirectDisplayID?)? = nil,
         defaults: UserDefaults = .standard) {
        let controller = BrightnessController(system: system ?? CoreDisplaySystem(), frames: frames ?? TimerFrameDriver(),
                                              watcher: watcher ?? TimerFrameDriver(interval: 1.0 / 30),
                                              monitor: monitor ?? TimerFrameDriver(interval: 1),
                                              power: power ?? SystemPowerState(), defaults: defaults)
        self.controller = controller
        self.defaults = defaults
        self.mediaKeys = mediaKeys ?? .shared
        self.keys = BrightnessKeys(controller: controller, indicator: indicator ?? Indicator.shared,
                                   target: targetDisplay ?? { NSScreen.displayUnderPointer() })
        self.menuBar = menuBar?(controller) ?? BrightnessStatusItem(
            controller: controller,
            openSettings: { AppEnvironment.shared.window.show(.page(tool: "brightness", page: "settings")) })
    }

    var pages: [ToolPage] {
        [ToolPage(id: "settings", title: "Settings") { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(BrightnessSettingsView(tool: self))
        }]
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        controller.start()
        menuBar.install()
        if brightnessKeys { takeKeys() }
    }

    func setBrightnessKeys(_ on: Bool) {
        defaults.set(on, forKey: Self.brightnessKeysKey)
        guard isRunning else { return }
        if on { takeKeys() } else { releaseKeys() }
    }

    func accessibilityGranted() {
        guard isRunning, brightnessKeys else { return }
        mediaKeys.retry()
    }

    private func takeKeys() {
        guard keysToken == nil else { return }
        keysToken = mediaKeys.register([.brightnessUp, .brightnessDown]) { [weak self] key, fine in
            self?.keys.handle(key, fine: fine) ?? false
        }
    }

    private func releaseKeys() {
        guard let keysToken else { return }
        mediaKeys.unregister(keysToken)
        self.keysToken = nil
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        releaseKeys()
        menuBar.remove()
        controller.stop()
    }
}

struct BrightnessSettingsView: View {
    let tool: BrightnessTool
    @Bindable private var controller: BrightnessController

    @State private var brightnessKeys: Bool
    @State private var axGranted = Permissions.accessibility
    private let permissionPoll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(tool: BrightnessTool) {
        self.tool = tool
        controller = tool.controller
        _brightnessKeys = State(initialValue: tool.brightnessKeys)
    }

    /// Flipping the switch on is the one moment Sidekick asks for Accessibility.
    private var brightnessKeysBinding: Binding<Bool> {
        Binding(get: { brightnessKeys }, set: { on in
            brightnessKeys = on
            tool.setBrightnessKeys(on)
            if on, !Permissions.accessibility { Permissions.promptAccessibility() }
        })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                PageHeader("Brightness")
                Text("Set each display's brightness from the sun icon in the menu bar.")
                    .font(Theme.Font.body).foregroundStyle(Theme.fg(0.7))
                if controller.isFallback {
                    Text(BrightnessTool.fallbackNote)
                        .font(Theme.Font.caption).foregroundStyle(Theme.fg(0.5))
                }
                SettingsSection("Keys") {
                    SettingsRow(title: "Use F1/F2 for brightness",
                                detail: "They change the display under the pointer, with Sidekick's indicator.") {
                        Toggle("", isOn: brightnessKeysBinding).toggleStyle(MonoToggleStyle()).labelsHidden().fixedSize()
                    }
                    if brightnessKeys {
                        SettingsRow(title: "Accessibility", detail: "To notice F1 and F2.") {
                            PermissionControl(granted: axGranted) {
                                Permissions.promptAccessibility()
                                Permissions.openSettings(.accessibility)
                            }
                        }
                    }
                }
                if controller.builtin != nil, controller.panelCanBoost {
                    SettingsSection("Boost") {
                        SettingsRow(title: "Boost",
                                    detail: "Lets the built-in XDR screen go past 100% from the slider and F2.") {
                            Toggle("", isOn: $controller.boostEnabled).toggleStyle(MonoToggleStyle()).labelsHidden()
                                .fixedSize()
                        }
                        if controller.boostEnabled {
                            SettingsRow(title: "Boost limit",
                                        detail: "Higher is brighter, but uses more power and runs warmer.") {
                                HStack(spacing: 10) {
                                    Slider(value: $controller.boostLimit, in: BrightnessController.boostLimitRange,
                                           step: 0.05)
                                        .controlSize(.small)
                                        .tint(Theme.fg(1))
                                        .frame(width: 160)
                                    Text(BrightnessScale.percent(controller.boostLimit))
                                        .font(Theme.Font.caption).monospacedDigit()
                                        .foregroundStyle(Theme.fg(0.6))
                                        .frame(width: 40, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
        }
        .scrollIndicators(.never)
        .onReceive(permissionPoll) { _ in
            let granted = Permissions.accessibility
            if granted, !axGranted { tool.accessibilityGranted() }
            axGranted = granted
        }
    }
}
