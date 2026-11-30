import Foundation
import IOKit.ps

/// Why the Boost was turned off for safety.
enum SafetyStop: Equatable, Sendable {
    case tooHot
    case lowBattery

    var message: String {
        switch self {
        case .tooHot: "Turned off: Mac is too hot"
        case .lowBattery: "Turned off: battery is low"
        }
    }
}

/// The Mac's heat and battery, as the Boost's safety stop sees them. Mocked in tests.
@MainActor
protocol PowerState: AnyObject {
    /// Why the Boost mustn't run right now, or nil when it's safe.
    func safetyStop() -> SafetyStop?
}

/// The real heat and battery: thermal state `serious` or worse, or below 20% while on battery.
@MainActor
final class SystemPowerState: PowerState {
    static let lowBattery = 0.2

    func safetyStop() -> SafetyStop? {
        if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { return .tooHot }
        if let charge = Self.chargeOnBattery(), charge < Self.lowBattery { return .lowBattery }
        return nil
    }

    /// The internal battery's charge (0…1) while the Mac runs on it, or nil when plugged in or there's none.
    private static func chargeOnBattery() -> Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                  description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let current = description[kIOPSCurrentCapacityKey] as? Double,
                  let maximum = description[kIOPSMaxCapacityKey] as? Double, maximum > 0 else { continue }
            return current / maximum
        }
        return nil
    }
}
