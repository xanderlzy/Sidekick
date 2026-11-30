import Testing
@testable import Sidekick

/// A key hook the test drives by hand. `press` returns whether the key-down and key-up were swallowed.
@MainActor
final class FakeKeyTap: KeyTap {
    private var handler: ((KeyPress) -> Bool)?
    var allowed = true
    private(set) var starts = 0

    var isRunning: Bool { handler != nil }

    func start(_ handler: @escaping @MainActor (KeyPress) -> Bool) -> Bool {
        starts += 1
        guard allowed else { return false }
        self.handler = handler
        return true
    }

    func stop() { handler = nil }

    func press(_ key: MediaKey, fine: Bool = false) -> (down: Bool, up: Bool) {
        guard let handler else { return (false, false) }
        return (handler(KeyPress(key: key, fine: fine, isDown: true)),
                handler(KeyPress(key: key, fine: fine, isDown: false)))
    }
}

@MainActor
struct MediaKeysTests {
    @Test func theHookRunsOnlyWhileSomeoneListens() {
        let tap = FakeKeyTap()
        let keys = MediaKeys(tap: tap)
        #expect(!tap.isRunning)
        let token = keys.register([.volumeUp, .volumeDown, .mute]) { _, _ in true }
        #expect(tap.isRunning)
        keys.unregister(token)
        #expect(!tap.isRunning)
    }

    @Test func aTakenKeyIsSwallowedDownAndUp() {
        let tap = FakeKeyTap()
        let keys = MediaKeys(tap: tap)
        var got: [(MediaKey, Bool)] = []
        _ = keys.register([.volumeUp]) { key, fine in got.append((key, fine)); return true }
        let result = tap.press(.volumeUp, fine: true)
        #expect(result.down && result.up)
        #expect(got.count == 1)
        #expect(got.first?.0 == .volumeUp && got.first?.1 == true)
    }

    @Test func aKeyLeftAloneGoesThroughToMacOS() {
        let tap = FakeKeyTap()
        let keys = MediaKeys(tap: tap)
        _ = keys.register([.volumeUp]) { _, _ in false }
        let declined = tap.press(.volumeUp)
        #expect(!declined.down && !declined.up)
        let unclaimed = tap.press(.brightnessUp)
        #expect(!unclaimed.down && !unclaimed.up)
    }

    @Test func eachKeyGoesToTheToolThatRegisteredIt() {
        let tap = FakeKeyTap()
        let keys = MediaKeys(tap: tap)
        var volume = 0, brightness = 0
        _ = keys.register([.volumeUp]) { _, _ in volume += 1; return true }
        let b = keys.register([.brightnessUp]) { _, _ in brightness += 1; return true }
        _ = tap.press(.volumeUp)
        _ = tap.press(.brightnessUp)
        #expect(volume == 1 && brightness == 1)
        keys.unregister(b)
        #expect(tap.isRunning)
        #expect(!tap.press(.brightnessUp).down)
    }

    @Test func withoutPermissionTheHookStartsOnceItIsGranted() {
        let tap = FakeKeyTap()
        tap.allowed = false
        let keys = MediaKeys(tap: tap)
        _ = keys.register([.mute]) { _, _ in true }
        #expect(!tap.isRunning)
        tap.allowed = true
        keys.retry()
        #expect(tap.isRunning)
    }
}
