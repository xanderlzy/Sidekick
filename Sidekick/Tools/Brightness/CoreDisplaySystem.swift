import AppKit
import CoreGraphics
import IOKit

/// Brightness through the private DisplayServices framework (ADR 0014). Nil when it can't be loaded.
struct DisplayServices: Sendable {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool

    private let getFn: GetFn
    private let setFn: SetFn
    private let canChangeFn: CanChangeFn

    /// In Debug builds, launching with `SIDEKICK_NO_DISPLAYSERVICES=1` acts as if a macOS update broke it, to check the fallback.
    static let shared: DisplayServices? = {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["SIDEKICK_NO_DISPLAYSERVICES"] != "1" else { return nil }
        #endif
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                                  RTLD_LAZY),
              let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness"),
              let canChange = dlsym(handle, "DisplayServicesCanChangeBrightness") else { return nil }
        return DisplayServices(getFn: unsafeBitCast(get, to: GetFn.self), setFn: unsafeBitCast(set, to: SetFn.self),
                               canChangeFn: unsafeBitCast(canChange, to: CanChangeFn.self))
    }()

    /// Nil unless DisplayServices says it can change this display's brightness.
    func brightness(of display: CGDirectDisplayID) -> Double? {
        guard canChangeFn(display) else { return nil }
        var value: Float = 0
        guard getFn(display, &value) == 0 else { return nil }
        return Double(value)
    }

    func setBrightness(_ value: Double, of display: CGDirectDisplayID) -> Bool {
        setFn(display, Float(min(max(value, 0), 1))) == 0
    }
}

/// The real displays.
@MainActor
final class CoreDisplaySystem: DisplaySystem {
    private let services = DisplayServices.shared
    private let boost = XDRBoost()
    /// DDC links by display, made when a display is set up and dropped when the displays change.
    private var ddc: [CGDirectDisplayID: DDCLink] = [:]
    private var screensObserver: NSObjectProtocol?
    private var onChange: (@MainActor () -> Void)?
    private var settle: Timer?

    func displays() -> [DisplayInfo] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            DisplayInfo(id: id, name: Self.name(of: id), isBuiltin: CGDisplayIsBuiltin(id) != 0)
        }
    }

    func brightness(of display: CGDirectDisplayID, via control: BrightnessControl) -> Double? {
        switch control {
        case .displayServices: return services?.brightness(of: display)
        case .ddc: return ddcLink(for: display)?.brightness()
        case .boostOnly: return nil
        }
    }

    func setBrightness(_ value: Double, of display: CGDirectDisplayID, via control: BrightnessControl) -> Bool {
        switch control {
        case .displayServices: return services?.setBrightness(value, of: display) ?? false
        case .ddc:
            guard let link = ddc[display] else { return false }
            link.setBrightness(value)
            return true
        case .boostOnly: return false
        }
    }

    func headroom(of display: CGDirectDisplayID) -> (potential: Double, current: Double) {
        guard let screen = NSScreen.screen(for: display) else { return (1, 1) }
        return (Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue),
                Double(screen.maximumExtendedDynamicRangeColorComponentValue))
    }

    func applyBoost(_ factor: Double, on display: CGDirectDisplayID) { boost.apply(factor, on: display) }

    func removeBoost() { boost.remove() }

    /// Connects, disconnects and the lid all change the screens. macOS posts several notifications per
    /// change and a new display needs a moment before it answers, so this waits for them to settle.
    func startListening(_ onChange: @escaping @MainActor () -> Void) {
        stopListening()
        self.onChange = onChange
        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    func stopListening() {
        if let screensObserver { NotificationCenter.default.removeObserver(screensObserver) }
        screensObserver = nil
        settle?.invalidate()
        settle = nil
        onChange = nil
        ddc = [:]
    }

    func isLidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool ?? false
    }

    private func screensChanged() {
        settle?.invalidate()
        // In `.common` modes, so it also fires while the Brightness menu is open (event tracking).
        let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let connected = Set(self.displays().map(\.id))
                self.ddc = self.ddc.filter { connected.contains($0.key) }
                self.onChange?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        settle = timer
    }

    /// DDC only when `display` is the one external display, so the one external DDC service must be it.
    private func ddcLink(for display: CGDirectDisplayID) -> DDCLink? {
        if let link = ddc[display] { return link }
        guard displays().filter({ !$0.isBuiltin }).map(\.id) == [display], let link = DDCLink.onlyExternal()
        else { return nil }
        ddc = [display: link]
        return link
    }

    private static func name(of id: CGDirectDisplayID) -> String {
        return NSScreen.screen(for: id)?.localizedName ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display")
    }
}
