import AppKit

extension NSScreen {
    /// The screen showing `display`, if it's on.
    static func screen(for display: CGDirectDisplayID) -> NSScreen? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return screens.first { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == display }
    }
}
