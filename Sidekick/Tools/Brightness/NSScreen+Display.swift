import AppKit

extension NSScreen {
    /// The screen showing `display`, if it's on.
    static func screen(for display: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == display }
    }

    /// The display under the mouse pointer: the target display for F1/F2.
    static func displayUnderPointer() -> CGDirectDisplayID? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) }?.displayID
    }

    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
