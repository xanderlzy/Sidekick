import AppKit

/// A tool's own status item with a native menu. Installed only while the tool is on.
@MainActor
protocol StatusMenuBar: AnyObject {
    func install()
    func remove()
    var isInstalled: Bool { get }
}

enum MenuFormat {
    /// "70%". Clamped to 0–100%.
    static func percent(_ value: Double) -> String {
        guard value.isFinite else { return "0%" }
        return "\(Int((min(1, max(0, value)) * 100).rounded()))%"
    }
}

/// Metrics shared by Sidekick's native menus' custom rows (Volume Mixer, Brightness), so they line up with each other and with the
/// menu's own text items. System fonts and colours only; the menu draws its own background.
enum MenuMetrics {
    /// The menu's fixed width. Every custom row is this wide, so the menu never changes width as rows come and go.
    static let width: CGFloat = 300
    /// Leading and trailing inset of a row's content (lines up with standard item titles).
    static let inset: CGFloat = 14
    /// The icon column (app icon, speaker glyph).
    static let icon: CGFloat = 16
    static let iconGap: CGFloat = 6
    /// Where names and sliders start: past the icon column.
    static var textX: CGFloat { inset + icon + iconGap }
    static let percentWidth: CGFloat = 40
    static let percentGap: CGFloat = 6

    static var menuFont: NSFont { NSFont.menuFont(ofSize: 0) }
    static var captionFont: NSFont { NSFont.systemFont(ofSize: 11) }
    static var percentFont: NSFont { NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular) }
}

/// A slider that reports when the user lets go, so a row can hold still (and ignore outside updates) mid-drag.
final class MenuSlider: NSSlider {
    private(set) var isTracking = false
    var onEnded: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        isTracking = true
        super.mouseDown(with: event) // runs the tracking loop until mouse up
        isTracking = false
        onEnded?()
    }

    static func make() -> MenuSlider {
        let slider = MenuSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
        slider.controlSize = .small
        slider.isContinuous = true
        return slider
    }
}

@MainActor func makeMenuLabel(_ font: NSFont, _ color: NSColor) -> NSTextField {
    let label = NSTextField(labelWithString: "")
    label.font = font
    label.textColor = color
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 1
    return label
}

@MainActor func makeMenuIconButton() -> NSButton {
    let button = NSButton(frame: .zero)
    button.isBordered = false
    button.bezelStyle = .shadowlessSquare
    button.imagePosition = .imageOnly
    button.imageScaling = .scaleProportionallyUpOrDown
    button.setButtonType(.momentaryPushIn)
    button.title = ""
    return button
}

// MARK: - Text rows

/// A bold menu title, like the title of Apple's Sound menu ("Sound", "Brightness").
final class MenuHeaderView: NSView {
    private let label = makeMenuLabel(NSFont.boldSystemFont(ofSize: MenuMetrics.menuFont.pointSize), .labelColor)

    init(title: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: MenuMetrics.width, height: 24))
        label.stringValue = title
        label.setAccessibilityRole(.staticText)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: MenuMetrics.inset, y: bounds.height - height - 3,
                             width: bounds.width - 2 * MenuMetrics.inset, height: height)
    }
}

/// Grey text that wraps inside the menu's width: captions, empty and permission states, notices.
final class MenuCaptionView: NSView {
    private let label: NSTextField
    private let leading: CGFloat

    /// `leading` is where the text starts; `font` is the caption or the menu font.
    init(text: String, font: NSFont, leading: CGFloat, top: CGFloat = 2, bottom: CGFloat = 4) {
        label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        self.leading = leading
        let width = MenuMetrics.width - leading - MenuMetrics.inset
        let height = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 1000)).height
            ?? font.pointSize + 4
        super.init(frame: NSRect(x: 0, y: 0, width: MenuMetrics.width, height: ceil(height) + top + bottom))
        label.frame = NSRect(x: leading, y: top, width: width, height: ceil(height))
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
}
