import CoreGraphics
import Foundation
import Testing
@testable import Sidekick

@MainActor
struct BrightnessControllerTests {
    private struct Rig {
        let controller: BrightnessController
        let system: FakeDisplaySystem
        let frames: FakeFrameDriver
        let watcher: FakeFrameDriver
        let monitor: FakeFrameDriver
        let power: FakePowerState
    }

    private func makeRig(level: Double = 0.5) -> Rig {
        let system = FakeDisplaySystem()
        system.levels = [1: level]
        let frames = FakeFrameDriver()
        let watcher = FakeFrameDriver()
        let monitor = FakeFrameDriver()
        let power = FakePowerState()
        return Rig(controller: BrightnessController(system: system, frames: frames, watcher: watcher,
                                                    monitor: monitor, power: power, defaults: defaults),
                   system: system, frames: frames, watcher: watcher, monitor: monitor, power: power)
    }

    private let defaults = UserDefaults(suiteName: "BrightnessControllerTests-\(UUID())")!

    @Test func startShowsTheBuiltInDisplayAtItsCurrentBrightness() {
        let rig = makeRig(level: 0.7)
        rig.controller.start()
        #expect(rig.controller.builtin?.name == "Built-in Display")
        #expect(rig.controller.builtin?.level == 0.7)
        #expect(rig.system.setCalls.isEmpty)
    }

    @Test func settingALevelGlidesTheDisplayThereThenStops() throws {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.setLevel(0.9, of: 1)

        rig.frames.run(seconds: 1.0 / 120)
        let first = try #require(rig.system.levels[1])
        #expect(first > 0.5 && first < 0.9)

        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.9)
        #expect(rig.controller.builtin?.level == 0.9)
        #expect(!rig.frames.isRunning)
    }

    @Test func aGlideIsMostlyDoneInAQuarterSecond() throws {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(1, of: 1)
        rig.frames.run(seconds: 0.25)
        let level = try #require(rig.system.levels[1])
        #expect(level > 0.95 && level < 1)
    }

    @Test func levelsAreClampedToTheDisplaysRange() {
        let rig = makeRig(level: 0.5)
        rig.system.potentialHeadroom = 1 // no XDR
        rig.controller.start()
        rig.controller.setLevel(1.4, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 1)
        #expect(rig.system.boost == nil)
        rig.controller.setLevel(-0.3, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0)
    }

    @Test func stoppingMidGlideLeavesNothingRunning() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.setLevel(0.9, of: 1)
        rig.frames.run(seconds: 0.02)
        rig.controller.stop()
        #expect(!rig.frames.isRunning)
        #expect(rig.controller.builtin == nil)
        let calls = rig.system.setCalls.count
        rig.controller.setLevel(0.1, of: 1)
        #expect(!rig.frames.isRunning)
        #expect(rig.system.setCalls.count == calls)
    }

    @Test func noBuiltInDisplayMeansNoRow() {
        let rig = makeRig()
        rig.system.displayList = [DisplayInfo(id: 3, name: "W270 ULTRA", isBuiltin: false)]
        rig.controller.start()
        #expect(rig.controller.builtin == nil)
    }

    @Test func refreshPicksUpAChangeMadeElsewhere() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.system.levels[1] = 0.3 // Control Center, auto-brightness
        rig.controller.refresh()
        #expect(rig.controller.builtin?.level == 0.3)
        rig.controller.setLevel(0.3, of: 1)
        rig.frames.run(seconds: 0.1)
        #expect(rig.system.levels[1] == 0.3)
    }

    @Test func refreshDuringAGlideKeepsTheGlide() {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(0.8, of: 1)
        rig.frames.run(seconds: 0.02)
        rig.controller.refresh()
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.8)
    }

    @Test func theRowShowsTheChosenLevelStraightAway() {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(0.8, of: 1)
        rig.frames.run(seconds: 0.02)
        #expect(rig.controller.builtin?.level == 0.8)
        #expect(rig.system.levels[1]! < 0.8)
    }

    @Test func aNewLevelMidGlideTurnsAroundWithoutOvershooting() throws {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.setLevel(0.9, of: 1)
        rig.frames.run(seconds: 0.05)
        let turn = try #require(rig.system.levels[1])
        rig.controller.setLevel(0.4, of: 1)
        var seen: [Double] = []
        for _ in 0..<60 {
            rig.frames.run(seconds: 1.0 / 120)
            seen.append(rig.system.levels[1]!)
        }
        #expect(seen.allSatisfy { $0 <= turn && $0 >= 0.4 })
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.4)
    }

    @Test func aBuiltInDisplayUnreadableAtStartIsPickedUpLater() {
        let rig = makeRig(level: 0.6)
        rig.system.levels = [:] // the read failed at login
        rig.controller.start()
        #expect(rig.controller.builtin?.control == .boostOnly)
        rig.system.levels[1] = 0.6
        rig.controller.refresh()
        #expect(rig.controller.builtin?.control == .displayServices)
        #expect(rig.controller.builtin?.level == 0.6)
        #expect(!rig.controller.isFallback)
    }

    @Test func whileWatchedAChangeMadeElsewhereShowsUpAtOnce() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.watch(true) // the menu is open
        rig.system.levels[1] = 0.56 // F1/F2 or Control Center
        rig.watcher.run(seconds: 1.0 / 30)
        #expect(rig.controller.builtin?.level == 0.56)
        rig.system.levels[1] = 0.62
        rig.watcher.run(seconds: 1.0 / 30)
        #expect(rig.controller.builtin?.level == 0.62)
    }

    @Test func watchingStopsWhenTheMenuClosesOrTheToolStops() {
        let rig = makeRig()
        rig.controller.start()
        rig.controller.watch(true)
        #expect(rig.watcher.isRunning)
        rig.controller.watch(false)
        #expect(!rig.watcher.isRunning)
        rig.controller.watch(true)
        rig.controller.stop()
        #expect(!rig.watcher.isRunning)
    }

    @Test func watchingDoesntFightTheUsersOwnGlide() {
        let rig = makeRig(level: 0.2)
        rig.controller.start()
        rig.controller.watch(true)
        rig.controller.setLevel(0.8, of: 1)
        rig.frames.run(seconds: 0.02)
        rig.watcher.run(seconds: 1.0 / 30)
        #expect(rig.controller.builtin?.level == 0.8)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.8)
    }

    // MARK: External displays

    private static let w270 = DisplayInfo(id: 3, name: "W270 ULTRA", isBuiltin: false)
    private static let laptop = DisplayInfo(id: 1, name: "Built-in Display", isBuiltin: true)

    @Test func anExternalMonitorDisplayServicesCanControlGetsItsOwnRowAfterTheBuiltIn() {
        let rig = makeRig(level: 0.5)
        rig.system.displayList = [Self.w270, Self.laptop]
        rig.system.levels[3] = 0.8
        rig.controller.start()
        #expect(rig.controller.rows.map(\.name) == ["Built-in Display", "W270 ULTRA"])
        let external = rig.controller.rows[1]
        #expect(external.control == .displayServices)
        #expect(external.level == 0.8)
        #expect(!external.canBoost)
        #expect(external.maxLevel == 1)
    }

    @Test func ddcIsTriedOnlyWhenDisplayServicesCantControlTheDisplay() {
        let rig = makeRig()
        let dell = DisplayInfo(id: 4, name: "DELL U2723QE", isBuiltin: false)
        rig.system.displayList = [Self.laptop, Self.w270, dell]
        rig.system.levels[3] = 0.8
        rig.system.ddcLevels = [3: 0.2, 4: 0.6]
        rig.controller.start()
        #expect(rig.controller.rows.map(\.control) == [.displayServices, .displayServices, .ddc])
        #expect(rig.controller.rows[1].level == 0.8)
        #expect(rig.controller.rows[2].level == 0.6)
        #expect(rig.system.ddcReads == 1)
    }

    @Test func aDisplayNeitherCanControlIsListedAsCantChange() {
        let rig = makeRig()
        rig.system.displayList = [Self.laptop, Self.w270]
        rig.controller.start()
        let row = rig.controller.rows[1]
        #expect(row.name == "W270 ULTRA")
        #expect(row.control == nil)
        rig.controller.setLevel(0.3, of: 3)
        #expect(!rig.frames.isRunning)
        #expect(!rig.system.setCalls.contains { $0.0 == 3 })
    }

    @Test func externalsGlideThroughTheirOwnControlAndStopAtFullBrightness() {
        let rig = makeRig()
        rig.system.displayList = [Self.laptop, Self.w270]
        rig.system.ddcLevels[3] = 0.4
        rig.controller.start()
        rig.controller.setLevel(1.7, of: 3)
        rig.frames.run(seconds: 1)
        #expect(rig.system.ddcLevels[3] == 1)
        #expect(rig.system.setCalls.allSatisfy { $0.0 == 3 && $0.2 == .ddc })
        #expect(rig.system.boost == nil)
        #expect(rig.controller.rows[1].level == 1)
    }

    @Test func externalsAndTheBuiltInGlideAtTheSameTime() {
        let rig = makeRig(level: 0.2)
        rig.system.displayList = [Self.laptop, Self.w270]
        rig.system.levels[3] = 0.9
        rig.controller.start()
        rig.controller.setLevel(0.8, of: 1)
        rig.frames.run(seconds: 0.05)
        rig.controller.setLevel(0.1, of: 3)
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.8)
        #expect(rig.system.levels[3] == 0.1)
        #expect(!rig.frames.isRunning)
    }

    @Test func theWatcherFollowsDisplayServicesMonitorsButNeverReadsDDCAgain() {
        let rig = makeRig()
        let dell = DisplayInfo(id: 4, name: "DELL U2723QE", isBuiltin: false)
        rig.system.displayList = [Self.laptop, Self.w270, dell]
        rig.system.levels[3] = 0.8
        rig.system.ddcLevels[4] = 0.6
        rig.controller.start()
        rig.controller.watch(true)
        rig.system.levels[3] = 0.5
        rig.watcher.run(seconds: 0.5)
        #expect(rig.controller.rows[1].level == 0.5)
        #expect(rig.system.ddcReads == 1)
    }

    // MARK: Fallback (ADR 0014)

    @Test func withoutDisplayServicesTheBoostIsAPlainMultiplierOnMacOSsBrightness() {
        let rig = makeRig()
        rig.system.levels = [:] // DisplayServices missing, or broken by a macOS update
        rig.controller.start()
        let row = rig.controller.builtin
        #expect(row?.control == .boostOnly)
        #expect(row?.level == 1)
        #expect(row?.minLevel == 1)
        #expect(rig.controller.isFallback)

        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.3) < 0.0001)
        rig.controller.setLevel(0.3, of: 1) // below 100% is macOS's
        rig.frames.run(seconds: 1)
        #expect(rig.controller.builtin?.level == 1)
        #expect(rig.system.boost == nil)
        #expect(rig.system.setCalls.isEmpty) // never touches the normal brightness, so never goes dark
    }

    @Test func withoutDisplayServicesOrXDRTheBuiltInScreenIsLeftToMacOS() {
        let rig = makeRig()
        rig.system.levels = [:]
        rig.system.potentialHeadroom = 1
        rig.controller.start()
        #expect(rig.controller.rows.first?.control == nil)
        #expect(rig.controller.isFallback)
    }

    @Test func ifSettingTheBuiltInScreenStartsFailingItFallsBack() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.system.failingSets = [1] // DisplayServices broke mid-session
        rig.controller.setLevel(0.8, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.controller.builtin?.control == .boostOnly)
        #expect(rig.controller.isFallback)
    }

    @Test func ifSettingAMonitorStartsFailingItFallsBackToDDCOrCantChange() {
        let rig = makeRig()
        let dell = DisplayInfo(id: 4, name: "DELL U2723QE", isBuiltin: false)
        rig.system.displayList = [Self.laptop, Self.w270, dell]
        rig.system.levels[3] = 0.5
        rig.system.levels[4] = 0.5
        rig.controller.start()
        rig.system.failingSets = [3, 4]
        rig.system.ddcLevels[4] = 0.5
        rig.controller.setLevel(0.2, of: 3)
        rig.controller.setLevel(0.2, of: 4)
        rig.frames.run(seconds: 1)
        #expect(rig.controller.rows.map(\.control) == [.displayServices, nil, .ddc])
    }

    @Test func aBuiltInScreenThatsLateAtLoginLeavesTheFallbackWithTheMenuClosed() {
        let rig = makeRig()
        rig.system.levels = [:]
        rig.controller.start()
        #expect(rig.monitor.isRunning)
        rig.system.levels[1] = 0.6
        rig.monitor.run(seconds: 1)
        #expect(rig.controller.builtin?.control == .displayServices)
        #expect(!rig.controller.isFallback)
        #expect(!rig.monitor.isRunning)
    }

    @Test func aBrokenBuiltInScreenIsRetriedOnlyForAWhile() {
        let rig = makeRig()
        rig.system.levels = [:]
        rig.controller.start()
        rig.monitor.run(seconds: 31)
        #expect(!rig.monitor.isRunning)
        #expect(rig.controller.isFallback)
    }

    @Test func leavingTheFallbackWhileBoostedGlidesInsteadOfJumping() throws {
        let rig = makeRig()
        rig.system.levels = [:]
        rig.controller.start()
        rig.controller.setLevel(1.4, of: 1)
        rig.frames.run(seconds: 1)
        rig.system.levels[1] = 0.3 // macOS's own level under the Boost
        rig.controller.refresh()
        rig.frames.run(seconds: 1.0 / 120)
        let first = try #require(rig.system.setCalls.first)
        #expect(first.1 < 0.5)
        rig.frames.run(seconds: 2)
        #expect(rig.system.levels[1] == 1)
        #expect(rig.controller.builtin?.level == 1.4)
    }

    @Test func theBoostSwitchStaysAvailableInTheFallback() {
        let rig = makeRig()
        rig.system.levels = [:]
        rig.controller.start()
        rig.controller.boostEnabled = false
        #expect(rig.controller.canOfferBoost)
        rig.controller.boostEnabled = true
        #expect(rig.controller.builtin?.control == .boostOnly)
    }

    @Test func withDisplayServicesThereIsNoFallback() {
        let rig = makeRig()
        rig.controller.start()
        #expect(!rig.controller.isFallback)
    }

    @Test func withoutDisplayServicesExternalsFallBackToDDCOrCantChange() {
        let rig = makeRig()
        let dell = DisplayInfo(id: 4, name: "DELL U2723QE", isBuiltin: false)
        rig.system.displayList = [Self.laptop, Self.w270, dell]
        rig.system.levels = [:]
        rig.system.ddcLevels[4] = 0.6
        rig.controller.start()
        #expect(rig.controller.rows.map(\.control) == [.boostOnly, nil, .ddc])
    }

    // MARK: Connecting, disconnecting, the lid

    @Test func listensForDisplayChangesOnlyWhileStarted() {
        let rig = makeRig()
        #expect(!rig.system.isListening)
        rig.controller.start()
        #expect(rig.system.isListening)
        rig.controller.stop()
        #expect(!rig.system.isListening)
    }

    @Test func connectingAMonitorAddsItsRowAndDisconnectingRemovesIt() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.setLevel(0.7, of: 1)
        rig.frames.run(seconds: 0.02)

        rig.system.levels[3] = 0.4
        rig.system.reconfigure([Self.laptop, Self.w270])
        #expect(rig.controller.rows.map(\.name) == ["Built-in Display", "W270 ULTRA"])
        #expect(rig.controller.rows[0].level == 0.7) // the built-in row is kept, mid-glide
        #expect(rig.controller.rows[1].level == 0.4)

        rig.controller.setLevel(0.9, of: 3)
        rig.frames.run(seconds: 0.02)
        rig.system.reconfigure([Self.laptop])
        #expect(rig.controller.rows.map(\.name) == ["Built-in Display"])
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 0.7)
        #expect(!rig.frames.isRunning)
    }

    @Test func aMonitorIsSetUpOnlyOnceWhileItStaysConnected() {
        let rig = makeRig()
        let dell = DisplayInfo(id: 4, name: "DELL U2723QE", isBuiltin: false)
        rig.system.displayList = [Self.laptop, dell]
        rig.system.ddcLevels[4] = 0.6
        rig.controller.start()
        rig.system.reconfigure([Self.laptop, dell, Self.w270]) // another monitor connects
        #expect(rig.system.ddcReads == 2) // the DELL once, the W270 once
        #expect(rig.controller.rows.map(\.control) == [.displayServices, .ddc, nil])
    }

    @Test func closingTheLidShowsTheBuiltInDisplayAsOffAndRemovesTheBoost() {
        let rig = makeRig(level: 1)
        rig.system.displayList = [Self.laptop, Self.w270]
        rig.system.levels[3] = 0.8
        rig.controller.start()
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost != nil)

        rig.system.levels[1] = nil
        rig.system.reconfigure([Self.w270])
        #expect(rig.system.boost == nil)
        #expect(rig.controller.rows.map(\.name) == ["Built-in Display", "W270 ULTRA"])
        #expect(rig.controller.rows[0].isOff)
        #expect(rig.controller.builtin == nil)
        rig.controller.setLevel(0.5, of: 1)
        #expect(!rig.frames.isRunning)

        rig.system.levels[1] = 0.9
        rig.system.reconfigure([Self.laptop, Self.w270]) // the lid opens
        #expect(rig.controller.rows[0].isOff == false)
        #expect(rig.controller.builtin?.level == 0.9)
    }

    @Test func startingWithTheLidAlreadyClosedShowsTheBuiltInDisplayAsOff() {
        let rig = makeRig()
        rig.system.displayList = [Self.w270]
        rig.system.lidClosed = true
        rig.system.levels = [3: 0.5]
        rig.controller.start()
        #expect(rig.controller.rows.map(\.name) == ["Built-in Display", "W270 ULTRA"])
        #expect(rig.controller.rows[0].isOff)
    }

    @Test func aMonitorThatCantBeChangedIsntAskedAgainUntilItReconnects() {
        let rig = makeRig()
        rig.system.displayList = [Self.laptop, Self.w270]
        rig.controller.start()
        rig.controller.watch(true)
        rig.system.levels[3] = 0.4 // DisplayServices would answer now, but the display was set up once
        rig.watcher.run(seconds: 0.5)
        #expect(rig.controller.rows[1].control == nil)
    }

    @Test func aMacWithoutABuiltInDisplayHasNoOffRow() {
        let rig = makeRig()
        rig.system.displayList = [Self.w270]
        rig.system.levels = [3: 0.5]
        rig.controller.start()
        rig.system.reconfigure([Self.w270])
        #expect(rig.controller.rows.map(\.name) == ["W270 ULTRA"])
    }

    // MARK: Boost

    @Test func anXDRScreenCanBoostAndOthersCant() {
        let xdr = makeRig()
        xdr.controller.start()
        #expect(xdr.controller.builtin?.canBoost == true)
        #expect(xdr.controller.builtin?.maxLevel == 2)

        let plain = makeRig()
        plain.system.potentialHeadroom = 1
        plain.controller.start()
        #expect(plain.controller.builtin?.canBoost == false)
        #expect(plain.controller.builtin?.maxLevel == 1)
    }

    @Test func aboveFullBrightnessTheScreenIsBoostedOnTheWayToTheLimit() {
        let rig = makeRig(level: 0.8)
        rig.controller.start()
        rig.controller.setLevel(1.5, of: 1) // halfway into the Boost; the default limit is 160%
        rig.frames.run(seconds: 1)
        #expect(rig.system.levels[1] == 1)
        #expect(abs((rig.system.boost ?? 0) - 1.3) < 0.0001)

        rig.controller.setLevel(2, of: 1)
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.6) < 0.0001)
    }

    @Test func goingBackBelowFullBrightnessRemovesTheBoost() {
        let rig = makeRig(level: 0.8)
        rig.controller.start()
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        rig.controller.setLevel(0.6, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)
        #expect(rig.system.levels[1] == 0.6)
    }

    @Test func theBoostNeverExceedsTheHeadroomAndFollowsItAsItRamps() {
        let rig = makeRig(level: 1)
        rig.system.currentHeadroom = 1.07 // the moment the HDR pixel appears
        rig.controller.start()
        rig.controller.setLevel(2, of: 1)
        rig.frames.run(seconds: 0.1)
        #expect(rig.system.boostCalls.allSatisfy { $0 <= 1.07 + 1e-9 })
        #expect(rig.frames.isRunning)

        rig.system.currentHeadroom = 1.43
        rig.frames.run(seconds: 0.1)
        #expect(rig.system.boostCalls.allSatisfy { $0 <= 1.43 + 1e-9 })
        rig.system.currentHeadroom = 7.12
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.6) < 0.0001)
        #expect(!rig.frames.isRunning)
    }

    @Test func theLimitIsAlsoCappedByWhatThePanelCanShow() {
        let rig = makeRig(level: 1)
        rig.system.potentialHeadroom = 1.4
        rig.controller.start()
        rig.controller.setLevel(2, of: 1)
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 1.4) < 0.0001)
    }

    @Test func theBoostLimitIsSavedClampedAndMovesTheTopOfTheSlider() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        #expect(rig.controller.boostLimit == 1.6)
        rig.controller.setLevel(2, of: 1)
        rig.frames.run(seconds: 1)
        rig.controller.boostLimit = 2
        rig.frames.run(seconds: 1)
        #expect(abs((rig.system.boost ?? 0) - 2) < 0.0001)

        rig.controller.boostLimit = 5
        #expect(rig.controller.boostLimit == 2)
        rig.controller.boostLimit = 1
        #expect(rig.controller.boostLimit == 1.2)
        let reopened = BrightnessController(system: FakeDisplaySystem(), frames: FakeFrameDriver(),
                                            watcher: FakeFrameDriver(),
                                            monitor: FakeFrameDriver(), power: FakePowerState(), defaults: defaults)
        #expect(reopened.boostLimit == 1.2)
    }

    @Test func turningTheBoostOffStopsTheScreenAtFullBrightnessUntilItsTurnedBackOn() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        #expect(rig.controller.boostEnabled)
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost != nil)

        rig.controller.boostEnabled = false
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)
        #expect(rig.controller.builtin?.level == 1)
        #expect(rig.controller.builtin?.canBoost == false)
        #expect(rig.controller.panelCanBoost)
        rig.controller.setLevel(1.8, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)

        let reopened = BrightnessController(system: FakeDisplaySystem(), frames: FakeFrameDriver(),
                                            watcher: FakeFrameDriver(),
                                            monitor: FakeFrameDriver(), power: FakePowerState(), defaults: defaults)
        #expect(!reopened.boostEnabled)

        rig.controller.boostEnabled = true
        #expect(rig.controller.builtin?.canBoost == true)
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost != nil)
    }

    // MARK: The Boost looks after itself

    /// Boosts the built-in screen to `level` and lets the glide and the headroom finish.
    private func boosted(_ level: Double = 1.5) -> Rig {
        let rig = makeRig(level: 1)
        rig.controller.start()
        rig.controller.setLevel(level, of: 1)
        rig.frames.run(seconds: 1)
        return rig
    }

    @Test func aHotMacDropsTheBoostToFullBrightnessAndItStaysThere() {
        let rig = boosted()
        #expect(rig.monitor.isRunning)
        rig.power.reason = .tooHot
        rig.monitor.run(seconds: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)
        #expect(rig.controller.builtin?.level == 1)
        #expect(rig.controller.safetyStop == .tooHot)
        #expect(!rig.monitor.isRunning)

        rig.power.reason = nil // cooled down: still not boosted until the user raises it
        rig.monitor.run(seconds: 5)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)
        #expect(rig.controller.builtin?.level == 1)
    }

    @Test func aLowBatteryDropsTheBoostAndSaysWhy() {
        let rig = boosted()
        rig.power.reason = .lowBattery
        rig.monitor.run(seconds: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost == nil)
        #expect(rig.controller.safetyStop == .lowBattery)
        #expect(SafetyStop.lowBattery.message == "Turned off: battery is low")
        #expect(SafetyStop.tooHot.message == "Turned off: Mac is too hot")
    }

    @Test func raisingIntoTheBoostWhileItsUnsafeStopsAtFullBrightness() {
        let rig = makeRig(level: 0.8)
        rig.power.reason = .tooHot
        rig.controller.start()
        rig.controller.setLevel(1.6, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.controller.builtin?.level == 1)
        #expect(rig.system.boost == nil)
        #expect(rig.controller.safetyStop == .tooHot)

        rig.power.reason = nil
        rig.controller.setLevel(1.6, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost != nil)
        #expect(rig.controller.safetyStop == nil)
    }

    @Test func anOutsideChangeWhileBoostedDropsTheBoostEvenWithTheMenuClosed() {
        let rig = boosted()
        rig.system.levels[1] = 0.6 // Control Center or auto-brightness
        rig.monitor.run(seconds: 1)
        #expect(rig.controller.builtin?.level == 0.6)
        #expect(rig.system.boost == nil)
        #expect(!rig.monitor.isRunning)
    }

    @Test func theMonitorRunsOnlyWhileBoosted() {
        let rig = makeRig(level: 0.5)
        rig.controller.start()
        rig.controller.setLevel(0.9, of: 1)
        rig.frames.run(seconds: 1)
        #expect(!rig.monitor.isRunning)
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.monitor.isRunning)
        rig.controller.setLevel(0.9, of: 1)
        rig.frames.run(seconds: 1)
        #expect(!rig.monitor.isRunning)
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        rig.controller.stop()
        #expect(!rig.monitor.isRunning)
    }

    private func relaunch(_ rig: Rig, power: FakePowerState = FakePowerState()) -> Rig {
        rig.controller.stop()
        let system = FakeDisplaySystem()
        system.levels = [1: 1] // macOS reports 100% while it was boosted
        let frames = FakeFrameDriver(), monitor = FakeFrameDriver()
        let controller = BrightnessController(system: system, frames: frames, watcher: FakeFrameDriver(),
                                              monitor: monitor, power: power, defaults: defaults)
        controller.start()
        frames.run(seconds: 1)
        return Rig(controller: controller, system: system, frames: frames, watcher: FakeFrameDriver(),
                   monitor: monitor, power: power)
    }

    @Test func theBoostComesBackAfterARelaunchWhenItsSafe() {
        let again = relaunch(boosted(1.5))
        #expect(again.controller.builtin?.level == 1.5)
        #expect(abs((again.system.boost ?? 0) - 1.3) < 0.0001)
        #expect(again.monitor.isRunning)
    }

    @Test func theBoostDoesntComeBackAfterARelaunchWhenItsUnsafe() {
        let hot = FakePowerState()
        hot.reason = .tooHot
        let again = relaunch(boosted(1.5), power: hot)
        #expect(again.controller.builtin?.level == 1)
        #expect(again.system.boost == nil)
    }

    @Test func aBuiltInDisplayThatsLateAtLaunchStillGetsItsBoostBack() {
        let rig = boosted(1.5)
        rig.controller.stop()
        let system = FakeDisplaySystem()
        system.levels = [:] // not readable yet, as at login
        let frames = FakeFrameDriver(), watcher = FakeFrameDriver()
        let controller = BrightnessController(system: system, frames: frames, watcher: watcher,
                                              monitor: FakeFrameDriver(), power: FakePowerState(), defaults: defaults)
        controller.start()
        system.levels[1] = 1
        controller.refresh()
        frames.run(seconds: 1)
        #expect(controller.builtin?.level == 1.5)
        #expect(system.boost != nil)
    }

    @Test func theSafetyReasonClearsWhenTheToolStopsOrTheBrightnessChangesElsewhere() {
        let rig = boosted()
        rig.power.reason = .tooHot
        rig.monitor.run(seconds: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.controller.safetyStop == .tooHot)
        rig.system.levels[1] = 0.6
        rig.controller.refresh()
        #expect(rig.controller.safetyStop == nil)

        let again = boosted()
        again.power.reason = .lowBattery
        again.monitor.run(seconds: 1)
        again.controller.stop()
        #expect(again.controller.safetyStop == nil)
    }

    @Test func closingTheLidWhileBoostedDoesntBringTheBoostBackAtLaunch() {
        let rig = boosted(1.5)
        rig.system.levels[1] = nil
        rig.system.reconfigure([])
        #expect(relaunch(rig).system.boost == nil)
    }

    @Test func onlyTheBoostIsRestoredNeverNormalBrightness() {
        let rig = boosted(1.5)
        rig.controller.setLevel(0.4, of: 1)
        rig.frames.run(seconds: 1)
        let again = relaunch(rig)
        #expect(again.controller.builtin?.level == 1)
        #expect(again.system.setCalls.isEmpty)
    }

    @Test func aBoostDroppedForSafetyOrAnOutsideChangeIsntRestored() {
        let hot = boosted(1.5)
        hot.power.reason = .tooHot
        hot.monitor.run(seconds: 1)
        #expect(relaunch(hot).system.boost == nil)

        let changed = boosted(1.5)
        changed.system.levels[1] = 0.6
        changed.monitor.run(seconds: 1)
        #expect(relaunch(changed).system.boost == nil)
    }

    @Test func stoppingRemovesTheBoostAtOnce() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        rig.controller.setLevel(1.8, of: 1)
        rig.frames.run(seconds: 1)
        #expect(rig.system.boost != nil)
        rig.controller.stop()
        #expect(rig.system.boost == nil)
    }

    @Test func whileBoostedTheWatcherKeepsTheBoost() {
        let rig = makeRig(level: 1)
        rig.controller.start()
        rig.controller.watch(true)
        rig.controller.setLevel(1.5, of: 1)
        rig.frames.run(seconds: 1)
        rig.watcher.run(seconds: 1.0 / 30) // macOS still reports 100%
        #expect(rig.controller.builtin?.level == 1.5)
        #expect(rig.system.boost != nil)
    }
}
