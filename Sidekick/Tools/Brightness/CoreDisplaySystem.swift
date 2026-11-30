import AppKit
import CoreGraphics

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
    private let boost = XDRBoost()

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

    func headroom(of display: CGDirectDisplayID) -> (potential: Double, current: Double) {
        guard let screen = NSScreen.screen(for: display) else { return (1, 1) }
        return (Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue),
                Double(screen.maximumExtendedDynamicRangeColorComponentValue))
    }

    func applyBoost(_ factor: Double, on display: CGDirectDisplayID) { boost.apply(factor, on: display) }

    func removeBoost() { boost.remove() }

    private static func name(of id: CGDirectDisplayID) -> String {
        return NSScreen.screen(for: id)?.localizedName ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display")
    }
}
