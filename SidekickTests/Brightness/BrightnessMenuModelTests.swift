import Testing
@testable import Sidekick

struct BrightnessMenuModelTests {
    private let builtin = BrightnessRow(id: 1, name: "Built-in Display", level: 0.7, canBoost: true, isBuiltin: true,
                                        control: .displayServices)
    private let w270 = BrightnessRow(id: 3, name: "W270 ULTRA", level: 0.4, canBoost: false, isBuiltin: false,
                                     control: .ddc)

    @Test func eachDisplayItCanChangeGetsASlider() {
        #expect(BrightnessMenuModel.entries(for: [builtin, w270]) == [.slider(builtin), .slider(w270)])
    }

    @Test func aDisplayItCantChangeIsGreyedOutWithTheReason() {
        let tv = BrightnessRow(id: 5, name: "LG TV", level: 0, canBoost: false, isBuiltin: false, control: nil)
        #expect(BrightnessMenuModel.entries(for: [builtin, tv]) == [
            .slider(builtin),
            .unavailable(id: 5, name: "LG TV", message: "Can't change this display's brightness"),
        ])
    }

    @Test func withTheLidClosedTheBuiltInDisplayIsShownAsOff() {
        let off = BrightnessRow(id: 1, name: "Built-in Display", level: 0, canBoost: false, isBuiltin: true,
                                control: nil, isOff: true)
        #expect(BrightnessMenuModel.entries(for: [off, w270]) == [
            .unavailable(id: 1, name: "Built-in Display", message: "Built-in display is off"),
            .slider(w270),
        ])
    }

    @Test func aGreyedRowWhoseReasonChangesNeedsANewView() {
        let off = BrightnessMenuEntry.unavailable(id: 1, name: "Built-in Display", message: BrightnessMenuModel.builtinOff)
        let cant = BrightnessMenuEntry.unavailable(id: 1, name: "Built-in Display", message: BrightnessMenuModel.cantChange)
        #expect(!off.sameShape(as: cant))
        #expect(off.sameShape(as: off))
        var dimmer = builtin; dimmer.level = 0.2
        #expect(BrightnessMenuEntry.slider(builtin).sameShape(as: .slider(dimmer)))
    }

    @Test func aSafetyStopIsExplainedUnderTheBuiltInDisplay() {
        #expect(BrightnessMenuModel.entries(for: [builtin, w270], safetyStop: .tooHot) == [
            .slider(builtin), .notice("Turned off: Mac is too hot"), .slider(w270),
        ])
    }

    @Test func aBoostOnlySliderNeedsADifferentViewFromAFullOne() {
        let boostOnly = BrightnessRow(id: 1, name: "Built-in Display", level: 1, canBoost: true, isBuiltin: true,
                                      control: .boostOnly)
        #expect(BrightnessMenuModel.entries(for: [boostOnly]) == [.slider(boostOnly)])
        #expect(!BrightnessMenuEntry.slider(boostOnly).sameShape(as: .slider(builtin)))
    }

    @Test func noDisplaysMeansNoEntries() {
        #expect(BrightnessMenuModel.entries(for: []).isEmpty)
    }
}
