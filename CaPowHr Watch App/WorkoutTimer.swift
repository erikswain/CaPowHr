import Foundation

final class WorkoutTimer {
    private var timer: DispatchSourceTimer?
    private(set) var startTime: Date?
    private var pausedAccumulated: TimeInterval = 0
    private var pauseStartedAt: Date?

    var onTick: ((TimeInterval) -> Void)?

    var isPaused: Bool { pauseStartedAt != nil }

    deinit {
        stopTimer()
    }

    func start() {
        startTime = Date()
        pausedAccumulated = 0
        pauseStartedAt = nil
        startTicking()
    }

    func pause() {
        guard pauseStartedAt == nil else { return }
        pauseStartedAt = Date()
        stopTimer()
    }

    func resume() {
        guard let pauseStart = pauseStartedAt else { return }
        pausedAccumulated += Date().timeIntervalSince(pauseStart)
        pauseStartedAt = nil
        startTicking()
    }

    func stop(reset: Bool = true) {
        stopTimer()
        if reset {
            startTime = nil
            pausedAccumulated = 0
            pauseStartedAt = nil
        }
    }

    func elapsedSeconds(now: Date = Date()) -> TimeInterval {
        guard let start = startTime else { return 0 }
        var elapsed = now.timeIntervalSince(start) - pausedAccumulated
        if let pauseStart = pauseStartedAt {
            elapsed -= now.timeIntervalSince(pauseStart)
        }
        return max(0, elapsed)
    }

    private func startTicking() {
        stopTimer()
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 1.0, repeating: 1.0, leeway: .milliseconds(100))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.onTick?(self.elapsedSeconds())
        }
        timer = source
        source.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }
}
