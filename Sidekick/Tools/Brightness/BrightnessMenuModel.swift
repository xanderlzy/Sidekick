import CoreGraphics

/// One display's entry in the Brightness menu.
enum BrightnessMenuEntry: Equatable {
    /// A display Sidekick can set: its name and a slider.
    case slider(BrightnessRow)
    /// A greyed-out row that says why the display has no slider.
    case unavailable(id: CGDirectDisplayID, name: String, message: String)

    /// Whether `other` can be shown by the same view, so the open menu updates in place instead of rebuilding.
    func sameShape(as other: BrightnessMenuEntry) -> Bool {
        switch (self, other) {
        case let (.slider(a), .slider(b)): a.id == b.id && a.canBoost == b.canBoost
        case let (.unavailable(a, _, _), .unavailable(b, _, _)): a == b
        default: false
        }
    }
}

/// What the Brightness menu shows for the controller's rows, in order.
enum BrightnessMenuModel {
    static let cantChange = "Can't change this display's brightness"
    static let builtinOff = "Built-in display is off"

    static func entries(for rows: [BrightnessRow]) -> [BrightnessMenuEntry] {
        rows.map { row in
            if row.isOff { return .unavailable(id: row.id, name: row.name, message: builtinOff) }
            if row.control == nil { return .unavailable(id: row.id, name: row.name, message: cantChange) }
            return .slider(row)
        }
    }
}
