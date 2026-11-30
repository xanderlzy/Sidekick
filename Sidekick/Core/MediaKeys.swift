import AppKit
import ApplicationServices

/// The hardware media keys Sidekick can take over.
enum MediaKey: Hashable, Sendable {
    case brightnessUp, brightnessDown, volumeUp, volumeDown, mute
}

/// One media key event from the hook.
struct KeyPress: Equatable, Sendable {
    let key: MediaKey
    /// ⌥⇧ is held: smaller steps, like macOS.
    let fine: Bool
    /// Key-down; false for the matching key-up.
    let isDown: Bool
}

/// The system-wide key hook. Mocked in tests.
@MainActor
protocol KeyTap: AnyObject {
    var isRunning: Bool { get }
    /// Installs the hook; false when macOS refuses (no Accessibility permission yet).
    /// `handler` returns true to swallow that event so macOS never sees it.
    func start(_ handler: @escaping @MainActor (KeyPress) -> Bool) -> Bool
    func stop()
}

/// One shared hook for every tool's media keys. It runs only while at least one tool is listening
/// ("off means off"), and each key goes to the tool that registered it. A tool that takes a key-down also
/// gets its key-up swallowed, so macOS never sees half a key press.
@MainActor
final class MediaKeys {
    static let shared = MediaKeys(tap: SystemKeyTap())

    struct Token: Hashable { fileprivate let id: Int }
    /// Returns true to take the key press. `fine` is true while ⌥⇧ is held (smaller steps, like macOS).
    typealias Handler = @MainActor (_ key: MediaKey, _ fine: Bool) -> Bool

    private let tap: any KeyTap
    private var registrations: [Int: (keys: Set<MediaKey>, handler: Handler)] = [:]
    private var nextID = 0
    private var swallowed: Set<MediaKey> = []
    /// While someone is listening but macOS hasn't allowed the hook yet, tries again every 2 s, so granting
    /// Accessibility anywhere (System Settings, another tool's step) starts the keys.
    private var retryTimer: Timer?

    init(tap: any KeyTap) {
        self.tap = tap
    }

    func register(_ keys: Set<MediaKey>, handler: @escaping Handler) -> Token {
        nextID += 1
        registrations[nextID] = (keys, handler)
        retry()
        return Token(id: nextID)
    }

    func unregister(_ token: Token) {
        registrations[token.id] = nil
        guard registrations.isEmpty else { return }
        tap.stop()
        stopRetrying()
        swallowed.removeAll()
    }

    /// Starts the hook if someone is listening and it isn't running yet, such as after Accessibility is granted.
    func retry() {
        guard !registrations.isEmpty, !tap.isRunning else { return stopRetrying() }
        if tap.start({ [weak self] press in self?.handle(press) ?? false }) {
            stopRetrying()
        } else if retryTimer == nil {
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.retry() }
            }
            RunLoop.main.add(timer, forMode: .common)
            retryTimer = timer
        }
    }

    private func stopRetrying() {
        retryTimer?.invalidate()
        retryTimer = nil
    }

    private func handle(_ press: KeyPress) -> Bool {
        guard press.isDown else { return swallowed.remove(press.key) != nil }
        let taken = registrations.values.first { $0.keys.contains(press.key) }?.handler(press.key, press.fine) ?? false
        if taken { swallowed.insert(press.key) } else { swallowed.remove(press.key) }
        return taken
    }
}

/// The real hook: a session event tap on system-defined events (the brightness and volume keys).
/// Needs Accessibility. Re-enables itself if macOS turns it off for being slow.
@MainActor
final class SystemKeyTap: KeyTap {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var handler: ((KeyPress) -> Bool)?

    private static let systemDefined: UInt32 = 14 // NX_SYSDEFINED
    private static let auxControlButtons: Int16 = 8 // NX_SUBTYPE_AUX_CONTROL_BUTTONS
    private static let keys: [Int: MediaKey] = [
        0: .volumeUp, // NX_KEYTYPE_SOUND_UP
        1: .volumeDown, // NX_KEYTYPE_SOUND_DOWN
        2: .brightnessUp, // NX_KEYTYPE_BRIGHTNESS_UP
        3: .brightnessDown, // NX_KEYTYPE_BRIGHTNESS_DOWN
        7: .mute, // NX_KEYTYPE_MUTE
    ]

    var isRunning: Bool { tap != nil }

    func start(_ handler: @escaping @MainActor (KeyPress) -> Bool) -> Bool {
        guard tap == nil else { return true }
        guard AXIsProcessTrusted() else { return false }
        self.handler = handler
        let mask = CGEventMask(1) << CGEventMask(Self.systemDefined)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<SystemKeyTap>.fromOpaque(context).takeUnretainedValue()
                // The tap is on the main run loop, so this runs on the main thread.
                let swallow = MainActor.assumeIsolated { owner.process(type, event) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            self.handler = nil
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        source = nil
        handler = nil
    }

    private func process(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == Self.systemDefined, let ns = NSEvent(cgEvent: event),
              ns.subtype.rawValue == Self.auxControlButtons,
              let key = Self.keys[(ns.data1 & 0xFFFF_0000) >> 16] else { return false }
        let isDown = ((ns.data1 & 0xFF00) >> 8) == 0xA
        let fine = ns.modifierFlags.isSuperset(of: [.option, .shift])
        return handler?(KeyPress(key: key, fine: fine, isDown: isDown)) ?? false
    }
}
