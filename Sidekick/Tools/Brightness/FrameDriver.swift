import Foundation
import QuartzCore

/// Calls a tick with the seconds since the last frame, about 120 times a second, until stopped.
@MainActor
protocol FrameDriver: AnyObject {
    var isRunning: Bool { get }
    func start(_ tick: @escaping @MainActor (Double) -> Void)
    func stop()
}

/// A 120 Hz timer in `.common` modes, so frames keep coming while a menu or slider tracks the mouse.
@MainActor
final class TimerFrameDriver: FrameDriver {
    private var timer: Timer?
    private var last: CFTimeInterval = 0

    var isRunning: Bool { timer != nil }

    func start(_ tick: @escaping @MainActor (Double) -> Void) {
        stop()
        last = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = CACurrentMediaTime()
                // Capped, so a stall (sleep, a busy main thread) doesn't jump the glide.
                let dt = min(now - self.last, 0.05)
                self.last = now
                tick(dt)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
