import Foundation
import IOKit
import Synchronization

/// DDC/CI packets for the brightness VCP code (0x10). Pure, so the reply checks are tested.
enum DDCPacket {
    static let brightnessCode: UInt8 = 0x10
    /// The monitor's I²C address (0x6E) and the host's (0x51) seed a request's checksum.
    private static let requestSeed: UInt8 = 0x6E ^ 0x51
    /// The host's virtual address (0x50) seeds a reply's checksum.
    private static let replySeed: UInt8 = 0x50

    /// "Get VCP feature: brightness".
    static let readBrightness = checksummed([0x82, 0x01, brightnessCode])

    /// "Set VCP feature: brightness" to `value` (0…maximum).
    static func writeBrightness(_ value: UInt16) -> [UInt8] {
        checksummed([0x84, 0x03, brightnessCode, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    /// The current and maximum brightness, or nil unless the reply is a well-formed, successful answer to the
    /// brightness read. A success return code alone means nothing: over HDMI the bytes can be noise.
    static func parseBrightnessReply(_ bytes: [UInt8]) -> (current: Int, maximum: Int)? {
        guard bytes.count >= 11, bytes[2] == 0x02, bytes[3] == 0x00, bytes[4] == brightnessCode,
              bytes[0..<10].reduce(replySeed, ^) == bytes[10] else { return nil }
        let maximum = Int(bytes[6]) << 8 | Int(bytes[7])
        let current = Int(bytes[8]) << 8 | Int(bytes[9])
        guard maximum > 0, current <= maximum else { return nil }
        return (current, maximum)
    }

    private static func checksummed(_ bytes: [UInt8]) -> [UInt8] { bytes + [bytes.reduce(requestSeed, ^)] }
}

/// The private IOAVService calls (ADR 0014). Nil when they can't be found.
private struct IOAVService: Sendable {
    typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias I2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    let create: CreateFn
    let read: I2CFn
    let write: I2CFn

    static let shared: IOAVService? = {
        guard let handle = dlopen(nil, RTLD_LAZY),
              let create = dlsym(handle, "IOAVServiceCreateWithService"),
              let read = dlsym(handle, "IOAVServiceReadI2C"),
              let write = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return IOAVService(create: unsafeBitCast(create, to: CreateFn.self), read: unsafeBitCast(read, to: I2CFn.self),
                           write: unsafeBitCast(write, to: I2CFn.self))
    }()
}

/// DDC/CI to one external monitor. Every I²C transfer runs on one serial queue; writes are coalesced so a
/// glide sends only the latest level, and spaced out because monitors drop commands that come too fast.
final class DDCLink: @unchecked Sendable {
    // @unchecked: `service` and `maximum` are touched only on `queue`; `pending` is a Mutex.
    private static let chipAddress: UInt32 = 0x37
    private static let dataAddress: UInt32 = 0x51
    /// Time the monitor needs between a request and its reply, and between two commands.
    private static let replyDelay: useconds_t = 50_000
    private static let attempts = 3

    private let api: IOAVService
    private let service: CFTypeRef
    private let queue = DispatchQueue(label: "com.sidekick.brightness.ddc")
    private let pending = Mutex<Double?>(nil)
    private var maximum = 100

    private init(api: IOAVService, service: CFTypeRef) {
        self.api = api
        self.service = service
    }

    /// The link to the one external monitor, or nil when there isn't exactly one (with several, there's no
    /// public way to tell which service drives which display).
    static func onlyExternal() -> DDCLink? {
        guard let api = IOAVService.shared else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var services: [CFTypeRef] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let service = api.create(kCFAllocatorDefault, entry)?.takeRetainedValue()
            else { continue }
            services.append(service)
        }
        guard services.count == 1 else { return nil }
        return DDCLink(api: api, service: services[0])
    }

    /// 0…1, or nil when the monitor doesn't give a valid answer. Blocks for up to a few hundred ms.
    func brightness() -> Double? {
        queue.sync {
            for _ in 0..<Self.attempts {
                var request = DDCPacket.readBrightness
                guard transfer(api.write, &request) else { continue }
                usleep(Self.replyDelay)
                var reply = [UInt8](repeating: 0, count: 12)
                guard transfer(api.read, &reply), let value = DDCPacket.parseBrightnessReply(reply) else { continue }
                maximum = value.maximum
                return Double(value.current) / Double(value.maximum)
            }
            return nil
        }
    }

    /// Sends `value` (0…1) soon, replacing any level still waiting to be sent.
    func setBrightness(_ value: Double) {
        let idle = pending.withLock { pending in
            defer { pending = value }
            return pending == nil
        }
        if idle { queue.async { self.drain() } }
    }

    private func drain() {
        while let value = pending.withLock({ pending in defer { pending = nil }; return pending }) {
            var packet = DDCPacket.writeBrightness(UInt16((min(max(value, 0), 1) * Double(maximum)).rounded()))
            _ = transfer(api.write, &packet)
            usleep(Self.replyDelay)
        }
    }

    private func transfer(_ fn: IOAVService.I2CFn, _ bytes: inout [UInt8]) -> Bool {
        let count = UInt32(bytes.count)
        return bytes.withUnsafeMutableBytes { buffer in
            fn(service, Self.chipAddress, Self.dataAddress, buffer.baseAddress!, count) == kIOReturnSuccess
        }
    }
}
