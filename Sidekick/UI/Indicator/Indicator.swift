import AppKit
import SwiftUI

/// A speaker symbol for a volume level, like Apple's Sound menu and pop-up.
enum SpeakerGlyph {
    static func name(volume: Double?, muted: Bool) -> String {
        if muted { return "speaker.slash.fill" }
        guard let volume else { return "speaker.wave.2.fill" }
        switch volume {
        case ..<0.005: return "speaker.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

/// What the indicator shows: a symbol, a bar filled to `fill` (0…1) and a label such as "56%".
struct IndicatorContent: Equatable {
    let symbol: String
    let fill: Double
    let label: String

    static func volume(level: Double, muted: Bool) -> IndicatorContent {
        let shown = muted ? 0 : min(max(level, 0), 1)
        return IndicatorContent(symbol: SpeakerGlyph.name(volume: shown, muted: muted), fill: shown,
                                label: MenuFormat.percent(shown))
    }
}

/// Shows the indicator. Mocked in tests.
@MainActor
protocol IndicatorShowing: AnyObject {
    func show(_ content: IndicatorContent)
}

/// The on-screen level shown when Sidekick handles a brightness or volume key, in place of macOS's own
/// pop-up. Top right, just under the menu bar, on the screen the pointer is on; it hides itself after
/// about 1.4 s, never takes focus and lets clicks through. Sidekick ink and paper, no blur.
@MainActor
final class Indicator: IndicatorShowing {
    static let shared = Indicator()

    @MainActor @Observable
    final class State {
        var content = IndicatorContent(symbol: "speaker.wave.2.fill", fill: 0, label: "")
        var visible = false
    }

    private let state = State()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ content: IndicatorContent) {
        let panel = panel ?? makePanel()
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: screen.frame.maxX - size.width - 4,
                                         y: screen.visibleFrame.maxY - size.height + 8))
        }
        panel.orderFrontRegardless()
        withAnimation(Motion.snappy) {
            state.content = content
            state.visible = true
        }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            guard let self, !Task.isCancelled else { return }
            withAnimation(Motion.snappy) { self.state.visible = false }
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let host = NSHostingView(rootView: IndicatorView(state: state))
        host.frame.size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        self.panel = panel
        return panel
    }
}

struct IndicatorView: View {
    let state: Indicator.State
    private let barWidth: CGFloat = 150

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: state.content.symbol)
                .font(.system(size: 14, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fg(0.14))
                Capsule().fill(Theme.fg(1)).frame(width: max(6, state.content.fill * barWidth))
            }
            .frame(width: barWidth, height: 6)
            Text(state.content.label)
                .font(Theme.Font.caption).monospacedDigit()
                .contentTransition(.numericText())
                .frame(width: 40, alignment: .trailing)
        }
        .foregroundStyle(Theme.fg(1))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.bg(1), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.fg(0.12)))
        .padding(12)
        .scaleEffect(state.visible ? 1 : 0.94)
        .opacity(state.visible ? 1 : 0)
    }
}
