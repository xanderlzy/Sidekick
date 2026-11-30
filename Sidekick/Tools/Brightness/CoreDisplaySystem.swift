import AppKit
import CoreGraphics
import QuartzCore

/// Brightness through the private DisplayServices framework (ADR 0014). Nil when it can't be loaded.
struct DisplayServices: Sendable {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let getFn: GetFn
    private let setFn: SetFn

    static let shared: DisplayServices? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                                  RTLD_LAZY),
              let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return DisplayServices(getFn: unsafeBitCast(get, to: GetFn.self), setFn: unsafeBitCast(set, to: SetFn.self))
    }()

    func brightness(of display: CGDirectDisplayID) -> Double? {
        var value: Float = 0
        guard getFn(display, &value) == 0 else { return nil }
        return Double(value)
    }

    func setBrightness(_ value: Double, of display: CGDirectDisplayID) {
        _ = setFn(display, Float(min(max(value, 0), 1)))
    }
}

/// The real displays.
@MainActor
final class CoreDisplaySystem: DisplaySystem {
    private let services = DisplayServices.shared

    func displays() -> [DisplayInfo] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            DisplayInfo(id: id, name: Self.name(of: id), isBuiltin: CGDisplayIsBuiltin(id) != 0)
        }
    }

    func brightness(of display: CGDirectDisplayID) -> Double? { services?.brightness(of: display) }

    func setBrightness(_ value: Double, of display: CGDirectDisplayID) {
        services?.setBrightness(value, of: display)
    }

    private static func name(of id: CGDirectDisplayID) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let screen = NSScreen.screens.first { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id }
        return screen?.localizedName ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display")
    }
}

/// A 120 Hz timer in `.common` modes, so frames keep coming while a menu or slider tracks the mouse.
@MainActor
final class TimerFrameDriver: FrameDriver {
    private var timer: Timer?
    private var last: CFTimeInterval = 0

    var isRunning: Bool { timer != nil }

    func start(_ tick: @escaping @MainActor (Double) -> Void) {
        stop()
        last = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = CACurrentMediaTime()
                // Capped, so a stall (sleep, a busy main thread) doesn't jump the glide.
                let dt = min(now - self.last, 0.05)
                self.last = now
                tick(dt)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
