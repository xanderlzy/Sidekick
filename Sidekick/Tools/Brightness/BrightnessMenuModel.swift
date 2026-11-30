import CoreGraphics

/// One display's entry in the Brightness menu.
enum BrightnessMenuEntry: Equatable {
    /// A display Sidekick can set: its name and a slider.
    case slider(BrightnessRow)
    /// A greyed-out row that says why the display has no slider.
    case unavailable(id: CGDirectDisplayID, name: String, message: String)
    /// A grey line under a display, such as why the Boost was turned off.
    case notice(String)

    /// Whether `other` can be shown by the same view, so the open menu updates in place instead of rebuilding.
    func sameShape(as other: BrightnessMenuEntry) -> Bool {
        switch (self, other) {
        case let (.slider(a), .slider(b)): a.id == b.id && a.canBoost == b.canBoost && a.control == b.control
        case (.unavailable, .unavailable), (.notice, .notice): self == other
        default: false
        }
    }
}

/// What the Brightness menu shows for the controller's rows, in order.
enum BrightnessMenuModel {
    static let cantChange = "Can't change this display's brightness"
    static let builtinOff = "Built-in display is off"

    static func entries(for rows: [BrightnessRow], safetyStop: SafetyStop? = nil) -> [BrightnessMenuEntry] {
        rows.flatMap { row -> [BrightnessMenuEntry] in
            if row.isOff { return [.unavailable(id: row.id, name: row.name, message: builtinOff)] }
            if row.control == nil { return [.unavailable(id: row.id, name: row.name, message: cantChange)] }
            if row.isBuiltin, let safetyStop { return [.slider(row), .notice(safetyStop.message)] }
            return [.slider(row)]
        }
    }
}
