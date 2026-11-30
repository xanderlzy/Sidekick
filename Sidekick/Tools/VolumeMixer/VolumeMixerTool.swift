import SwiftUI

/// The part of `SystemVolume` the tool drives, so tests can stand in for the real listeners.
@MainActor
protocol SystemVolumeControl: AnyObject {
    func start()
    func stop()
}

extension SystemVolume: SystemVolumeControl {}

/// Per-app volume from the menu bar, and optionally the volume keys. Off means off: no status item, no taps,
/// no listeners, no key handling.
@MainActor
final class VolumeMixerTool: Tool {
    let id = "volumeMixer"
    let name = "Volume Mixer"
    let symbol = "speaker.wave.2"
    let summary = "Set each app's volume from the menu bar. Sidekick remembers it for next time."
    let menuItems: [ToolMenuItem] = []
    static let volumeKeysKey = "volumeMixer.volumeKeys"

    /// Accessibility only while the volume keys are on: it's what lets Sidekick read F10–F12.
    var permissions: [Permission] { volumeKeys ? [.systemAudio, .accessibility] : [.systemAudio] }
    var setupSteps: [OnboardingStep] { volumeKeys ? [.systemAudio, .accessibility] : [.systemAudio] }

    /// F10/F11/F12 change the default output's volume and show Sidekick's indicator. Off by default.
    var volumeKeys: Bool { defaults.bool(forKey: Self.volumeKeysKey) }

    private(set) var isRunning = false
    let store: MixerSettingsStore
    let controller: TapController
    private let systemVolume: any SystemVolumeControl
    private let menuBar: any StatusMenuBar
    private let defaults: UserDefaults
    private let mediaKeys: MediaKeys
    private let keys: VolumeKeys
    private var keysToken: MediaKeys.Token?

    init(defaults: UserDefaults = .standard,
         system: (any AudioSystem)? = nil,
         permission: TapController.PermissionCheck? = nil,
         systemVolumeControl: (any SystemVolumeControl)? = nil,
         menuBar: ((TapController, SystemVolume) -> any StatusMenuBar)? = nil,
         mediaKeys: MediaKeys? = nil,
         keyTarget: (any VolumeKeyTarget)? = nil,
         indicator: (any IndicatorShowing)? = nil) {
        let store = MixerSettingsStore(defaults: defaults)
        let system = system ?? CoreAudioSystem()
        let controller = if let permission {
            TapController(system: system, store: store, permission: permission)
        } else {
            TapController(system: system, store: store)
        }
        let panelVolume = SystemVolume()
        self.store = store
        self.controller = controller
        self.defaults = defaults
        self.mediaKeys = mediaKeys ?? .shared
        self.keys = VolumeKeys(output: keyTarget ?? panelVolume, indicator: indicator ?? Indicator.shared)
        self.systemVolume = systemVolumeControl ?? panelVolume
        self.menuBar = menuBar?(controller, panelVolume) ?? MixerStatusItem(
            controller: controller, systemVolume: panelVolume,
            openSettings: { AppEnvironment.shared.window.show(.page(tool: "volumeMixer", page: "settings")) })
    }

    var pages: [ToolPage] {
        [ToolPage(id: "settings", title: "Settings") { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(VolumeMixerSettingsView(store: store, controller: controller, tool: self))
        }]
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        controller.start()
        systemVolume.start()
        menuBar.install()
        if volumeKeys { takeKeys() }
    }

    func setVolumeKeys(_ on: Bool) {
        defaults.set(on, forKey: Self.volumeKeysKey)
        guard isRunning else { return }
        if on { takeKeys() } else { releaseKeys() }
    }

    func accessibilityGranted() {
        guard isRunning, volumeKeys else { return }
        mediaKeys.retry()
    }

    private func takeKeys() {
        guard keysToken == nil else { return }
        keysToken = mediaKeys.register([.volumeUp, .volumeDown, .mute]) { [weak self] key, fine in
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
        systemVolume.stop()
        controller.stop()
    }
}
