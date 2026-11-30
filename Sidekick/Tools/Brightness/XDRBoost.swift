import AppKit
import CoreGraphics
import Metal
import QuartzCore

/// The Boost on an XDR panel, with public APIs only (see `docs/notes/brightness-spike.md`):
/// a 1×1 pt window shows one HDR pixel, so macOS puts the panel in EDR and raises the backlight; the
/// display's colour table is then scaled above 1, so ordinary content uses that headroom.
/// Once a second the pixel is redrawn and the table re-applied, since Night Shift or True Tone may rewrite it.
@MainActor
final class XDRBoost {
    private var display: CGDirectDisplayID = 0
    private var factor = 1.0
    private var baseTable: GammaTable?
    private var window: NSWindow?
    private var layer: CAMetalLayer?
    private var queue: MTLCommandQueue?
    private var keepAlive: Timer?
    private var quitObserver: (any NSObjectProtocol)?

    var isActive: Bool { window != nil }

    /// Shows the Boost at `factor` (above 1) on `display`. Starts the HDR pixel on first use.
    func apply(_ factor: Double, on display: CGDirectDisplayID) {
        if isActive, display != self.display { remove() }
        self.display = display
        self.factor = factor
        if !isActive { activate() }
        applyTable()
    }

    /// Puts the system's own colours back and removes the pixel. Idempotent.
    func remove() {
        keepAlive?.invalidate()
        keepAlive = nil
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        guard isActive else { return }
        window?.orderOut(nil)
        window = nil
        layer = nil
        queue = nil
        baseTable = nil
        CGDisplayRestoreColorSyncSettings()
    }

    private func activate() {
        guard let screen = NSScreen.screen(for: display), let device = MTLCreateSystemDefaultDevice() else { return }
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.wantsExtendedDynamicRangeContent = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        layer.isOpaque = true
        layer.contentsScale = screen.backingScaleFactor
        layer.drawableSize = CGSize(width: screen.backingScaleFactor, height: screen.backingScaleFactor)

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        view.layer = layer
        view.wantsLayer = true

        let window = NSWindow(contentRect: NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 1, height: 1),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.level = .screenSaver
        window.sharingType = .none
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.orderFrontRegardless()

        self.window = window
        self.layer = layer
        queue = device.makeCommandQueue()
        baseTable = GammaTable.read(display)
        drawPixel()

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.drawPixel()
                self?.applyTable()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        keepAlive = timer
        // macOS also restores the tables when Sidekick exits; this makes it immediate.
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.remove() } }
    }

    private func drawPixel() {
        guard let layer, let queue, let drawable = layer.nextDrawable(),
              let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let value = max(2.0, factor)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: value, green: value, blue: value, alpha: 1)
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    /// Scales the saved table by the factor, never past the headroom macOS grants right now (it can drop).
    /// `CGSetDisplayTransferByFormula` rejects values above 1 on macOS 26; the table accepts them.
    private func applyTable() {
        guard isActive, let base = baseTable else { return }
        let headroom = NSScreen.screen(for: display).map { Double($0.maximumExtendedDynamicRangeColorComponentValue) }
        let scaled = base.scaled(by: min(factor, max(1, headroom ?? 1)))
        var red = scaled.red, green = scaled.green, blue = scaled.blue
        _ = CGSetDisplayTransferByTable(display, UInt32(red.count), &red, &green, &blue)
    }
}

/// A display's colour table, one curve per channel.
struct GammaTable {
    var red: [CGGammaValue]
    var green: [CGGammaValue]
    var blue: [CGGammaValue]

    func scaled(by factor: Double) -> GammaTable {
        let multiplier = CGGammaValue(factor)
        return GammaTable(red: red.map { $0 * multiplier }, green: green.map { $0 * multiplier },
                          blue: blue.map { $0 * multiplier })
    }

    /// The display's current table, or identity when it can't be read.
    static func read(_ display: CGDirectDisplayID) -> GammaTable {
        let capacity = Int(CGDisplayGammaTableCapacity(display))
        var red = [CGGammaValue](repeating: 0, count: capacity), green = red, blue = red
        var count: UInt32 = 0
        if CGGetDisplayTransferByTable(display, UInt32(capacity), &red, &green, &blue, &count) == .success, count > 1 {
            let entries = Int(count)
            return GammaTable(red: Array(red.prefix(entries)), green: Array(green.prefix(entries)),
                              blue: Array(blue.prefix(entries)))
        }
        let identity = (0..<256).map { CGGammaValue($0) / 255 }
        return GammaTable(red: identity, green: identity, blue: identity)
    }
}
