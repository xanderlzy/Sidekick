import AppKit
import Observation

/// A `sun.max` status item with a native `NSMenu`, built from the same rows as Volume Mixer's menu
/// (ADR 0009). While the menu is open (and only then) it follows the controller and updates in place.
@MainActor
final class BrightnessStatusItem: NSObject, StatusMenuBar, NSMenuDelegate {
    static let settingsTitle = "Brightness Settings…"

    private let controller: BrightnessController
    private let openSettings: @MainActor () -> Void

    private var item: NSStatusItem?
    private var menu: NSMenu?
    /// The entries the open menu shows, and the view for each.
    private var shown: [(entry: BrightnessMenuEntry, view: NSView)] = []
    private(set) var isOpen = false
    /// Bumped on close and remove, so a queued observation hop from an earlier opening does nothing.
    private var generation = 0
    /// Bumped on remove, so the icon stops following the controller.
    private var iconGeneration = 0
    private var showsBoost = false

    var isInstalled: Bool { item != nil }

    init(controller: BrightnessController, openSettings: @escaping @MainActor () -> Void) {
        self.controller = controller
        self.openSettings = openSettings
    }

    func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.setAccessibilityLabel("Brightness")
        let menu = NSMenu(title: "Brightness")
        menu.autoenablesItems = false
        menu.minimumWidth = MenuMetrics.width
        menu.delegate = self
        item.menu = menu
        self.item = item
        self.menu = menu
        setIcon(boosted: false)
        followIcon(iconGeneration)
    }

    /// Closes the menu at once, stops every update and drops the item. Idempotent.
    func remove() {
        generation += 1
        iconGeneration += 1
        if isOpen { menu?.cancelTrackingWithoutAnimation() }
        isOpen = false
        controller.watch(false)
        menu?.delegate = nil
        menu?.removeAllItems()
        shown = []
        if let item {
            item.menu = nil
            NSStatusBar.system.removeStatusItem(item)
        }
        item = nil
        menu = nil
    }

    // MARK: NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu, isInstalled else { return }
        isOpen = true
        generation += 1
        controller.refresh()
        controller.watch(true)
        rebuild()
        observe(generation)
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === self.menu, isOpen else { return }
        isOpen = false
        generation += 1
        controller.watch(false)
    }

    // MARK: Updates

    /// `sun.max.fill` while the Boost is on. Follows the controller for as long as the item is installed.
    private func followIcon(_ generation: Int) {
        guard isInstalled, generation == iconGeneration else { return }
        setIcon(boosted: controller.builtin?.isBoosted == true)
        withObservationTracking {
            _ = controller.builtin
        } onChange: { [weak self] in
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated { self?.followIcon(generation) }
            }
        }
    }

    private func setIcon(boosted: Bool) {
        guard let button = item?.button, button.image == nil || boosted != showsBoost else { return }
        showsBoost = boosted
        let image = NSImage(systemSymbolName: boosted ? "sun.max.fill" : "sun.max", accessibilityDescription: "Brightness")
        image?.isTemplate = true
        button.image = image
    }

    private func observe(_ generation: Int) {
        withObservationTracking {
            _ = controller.rows
            _ = controller.scale
            _ = controller.safetyStop
        } onChange: { [weak self] in
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated { self?.changed(generation) }
            }
        }
    }

    private func changed(_ generation: Int) {
        guard isOpen, generation == self.generation else { return }
        let entries = BrightnessMenuModel.entries(for: controller.rows, safetyStop: controller.safetyStop)
        if entries.count == shown.count, zip(entries, shown).allSatisfy({ $0.sameShape(as: $1.entry) }) {
            for (entry, view) in zip(entries, shown.map(\.view)) {
                if case let .slider(row) = entry { (view as? BrightnessRowView)?.configure(row, scale: controller.scale(for: row)) }
            }
            shown = zip(entries, shown.map(\.view)).map { ($0, $1) }
        } else {
            rebuild()
        }
        observe(generation)
    }

    private func rebuild() {
        guard let menu else { return }
        menu.removeAllItems()
        shown = []
        menu.addItem(viewItem(MenuHeaderView(title: "Brightness")))
        for entry in BrightnessMenuModel.entries(for: controller.rows, safetyStop: controller.safetyStop) {
            let view: NSView
            switch entry {
            case let .slider(row):
                let slider = BrightnessRowView(canBoost: row.canBoost, boostOnly: row.control == .boostOnly)
                slider.onChange = { [weak self] value in self?.controller.setLevel(value, of: row.id) }
                slider.configure(row, scale: controller.scale(for: row))
                view = slider
            case let .unavailable(_, name, message):
                view = BrightnessUnavailableView(name: name, message: message)
            case let .notice(text):
                view = MenuCaptionView(text: text, font: MenuMetrics.captionFont, leading: MenuMetrics.textX)
            }
            shown.append((entry, view))
            menu.addItem(viewItem(view))
        }
        if shown.isEmpty {
            menu.addItem(viewItem(MenuCaptionView(text: "No display's brightness can be changed.",
                                                  font: MenuMetrics.menuFont, leading: MenuMetrics.inset,
                                                  top: 3, bottom: 3)))
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: Self.settingsTitle, action: #selector(showSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
    }

    private func viewItem(_ view: NSView) -> NSMenuItem {
        let item = NSMenuItem()
        item.view = view
        return item
    }

    @objc private func showSettings() { openSettings() }
}

/// One display: its name, then a sun glyph, slider and percentage. On an XDR screen the slider runs on past
/// 100% into the Boost, with a tick mark at 100%.
final class BrightnessRowView: NSView {
    var onChange: ((Double) -> Void)?

    private let name = makeMenuLabel(MenuMetrics.menuFont, .labelColor)
    private let glyph = NSImageView()
    private let slider = MenuSlider.make()
    private let percent = makeMenuLabel(MenuMetrics.percentFont, .secondaryLabelColor)

    private let canBoost: Bool

    /// `boostOnly`: the fallback, where the slider covers only the Boost (100% is whatever macOS is at).
    init(canBoost: Bool, boostOnly: Bool = false) {
        self.canBoost = canBoost
        super.init(frame: NSRect(x: 0, y: 0, width: MenuMetrics.width, height: canBoost ? 52 : 46))
        if boostOnly {
            slider.minValue = BrightnessScale.full
            slider.maxValue = BrightnessScale.top
        } else if canBoost {
            slider.maxValue = BrightnessScale.top
            // Ticks at 0, 100% and the limit; the middle one marks where the Boost starts.
            slider.numberOfTickMarks = 3
            slider.tickMarkPosition = .below
        }
        let image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
        image?.isTemplate = true
        glyph.image = image
        glyph.contentTintColor = .secondaryLabelColor
        glyph.imageScaling = .scaleNone
        slider.target = self
        slider.action = #selector(slide)
        percent.alignment = .right
        for view in [name, glyph, slider, percent] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    private var scale = BrightnessScale(limit: 1)

    func configure(_ row: BrightnessRow, scale: BrightnessScale) {
        self.scale = scale
        name.stringValue = row.name
        slider.setAccessibilityLabel("\(row.name) brightness")
        if !slider.isTracking { slider.doubleValue = row.level }
        percent.stringValue = scale.percent(at: slider.doubleValue)
        layoutContent()
    }

    override func layout() {
        super.layout()
        layoutContent()
    }

    private func layoutContent() {
        let m = MenuMetrics.self
        let line1: CGFloat = 5
        let nameHeight = name.intrinsicContentSize.height
        name.frame = NSRect(x: m.inset, y: line1 + (18 - nameHeight) / 2,
                            width: bounds.width - 2 * m.inset, height: nameHeight)
        let line2 = line1 + 20
        glyph.frame = NSRect(x: m.inset, y: line2 + 1, width: m.icon, height: m.icon)
        let percentX = bounds.width - m.inset - m.percentWidth
        slider.frame = NSRect(x: m.textX, y: line2, width: percentX - m.percentGap - m.textX,
                              height: canBoost ? 24 : 18)
        let height = percent.intrinsicContentSize.height
        percent.frame = NSRect(x: percentX, y: line2 + (18 - height) / 2, width: m.percentWidth, height: height)
    }

    @objc private func slide() {
        percent.stringValue = scale.percent(at: slider.doubleValue)
        onChange?(slider.doubleValue)
    }
}

/// A display without a slider, greyed out: its name, then why (Can't change, or the lid is closed).
final class BrightnessUnavailableView: NSView {
    private let name = makeMenuLabel(MenuMetrics.menuFont, .disabledControlTextColor)
    private let glyph = NSImageView()
    private let message = makeMenuLabel(MenuMetrics.captionFont, .tertiaryLabelColor)

    init(name: String, message: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: MenuMetrics.width, height: 46))
        self.name.stringValue = name
        self.message.stringValue = message
        let image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
        image?.isTemplate = true
        glyph.image = image
        glyph.contentTintColor = .tertiaryLabelColor
        glyph.imageScaling = .scaleNone
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("\(name): \(message)")
        for view in [self.name, glyph, self.message] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let m = MenuMetrics.self
        let nameHeight = name.intrinsicContentSize.height
        name.frame = NSRect(x: m.inset, y: 5 + (18 - nameHeight) / 2, width: bounds.width - 2 * m.inset, height: nameHeight)
        glyph.frame = NSRect(x: m.inset, y: 26, width: m.icon, height: m.icon)
        let height = message.intrinsicContentSize.height
        message.frame = NSRect(x: m.textX, y: 25 + (18 - height) / 2, width: bounds.width - m.textX - m.inset,
                               height: height)
    }
}
