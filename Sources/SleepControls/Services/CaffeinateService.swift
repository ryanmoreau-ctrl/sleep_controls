import Foundation
import SleepControlsCore

/// Manages the lifecycle of our child `/usr/bin/caffeinate -dimu` process and optional countdown timer.
@MainActor
final class CaffeinateService {
    private var process: Process?
    private var generation = UUID()
    private var tickTimer: Timer?

    private(set) var isActive: Bool = false
    private(set) var timerState: CaffeinateTimerState?

    var onTick: ((_ remainingSeconds: Int, _ progress: Double) -> Void)?
    var onStateChanged: ((_ isActive: Bool, _ timerState: CaffeinateTimerState?) -> Void)?
    var onTimerExpired: (() -> Void)?

    /// Starts indefinite `caffeinate -dimu -w <our_pid>`.
    func startIndefinite() throws {
        stopInternal(notify: false)

        let pid = ProcessInfo.processInfo.processIdentifier
        let args = CaffeinateCommandBuilder.arguments(durationSeconds: nil, watchedPID: pid)
        try launchProcess(arguments: args, timer: nil)
    }

    /// Starts timed `caffeinate -dimu -t <seconds>` with live countdown notifications.
    func startTimed(seconds: Int) throws {
        let clamped = max(1, seconds)
        stopInternal(notify: false)

        let timer = CaffeinateTimerState(totalSeconds: clamped, startedAt: Date())
        let args = CaffeinateCommandBuilder.arguments(durationSeconds: clamped, watchedPID: nil)
        try launchProcess(arguments: args, timer: timer)
        startCountdownTicker()
    }

    /// Extends an active timer by `extraSeconds` cleanly restarting `caffeinate -dimu -t <newRemaining>`.
    func extendTimer(by extraSeconds: Int) throws {
        guard let current = timerState else { return }
        let extended = current.extended(by: extraSeconds, at: Date())
        try startTimed(seconds: extended.totalSeconds)
    }

    /// Stops any active `caffeinate` process and countdown timer.
    func stop() {
        stopInternal(notify: true)
    }

    /// Synchronous shutdown hook called on app quit to guarantee no orphaned `caffeinate` process.
    func cleanupOnTermination() {
        tickTimer?.invalidate()
        tickTimer = nil
        generation = UUID()
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        isActive = false
        timerState = nil
    }

    private func launchProcess(arguments: [String], timer: CaffeinateTimerState?) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: CaffeinateCommandBuilder.executablePath)
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        let token = UUID()
        generation = token

        proc.terminationHandler = { [weak self] terminatedProcess in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                let wasTimed = self.timerState != nil
                self.tickTimer?.invalidate()
                self.tickTimer = nil
                self.process = nil
                self.isActive = false
                self.timerState = nil
                self.onStateChanged?(false, nil)

                // If a timed caffeinate finished cleanly on its own, fire expiry handler once.
                if wasTimed && terminatedProcess.terminationStatus == 0 {
                    self.onTimerExpired?()
                }
            }
        }

        try proc.run()
        self.process = proc
        self.isActive = true
        self.timerState = timer
        self.onStateChanged?(true, timer)
        if let timer {
            let now = Date()
            self.onTick?(timer.remainingSeconds(at: now), timer.progress(at: now))
        }
    }

    private func startCountdownTicker() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func handleTick() {
        guard let currentTimer = timerState else {
            tickTimer?.invalidate()
            tickTimer = nil
            return
        }

        let now = Date()
        let remaining = currentTimer.remainingSeconds(at: now)
        let progress = currentTimer.progress(at: now)
        onTick?(remaining, progress)

        if currentTimer.isExpired(at: now) {
            // Proactively finish if wall-clock deadline has passed even before OS reaps caffeinate.
            let wasActive = isActive
            stopInternal(notify: true)
            if wasActive {
                onTimerExpired?()
            }
        }
    }

    private func stopInternal(notify: Bool) {
        tickTimer?.invalidate()
        tickTimer = nil
        generation = UUID()

        if let proc = process {
            if proc.isRunning {
                proc.terminate()
            }
            process = nil
        }

        let changed = isActive || timerState != nil
        isActive = false
        timerState = nil

        if notify && changed {
            onStateChanged?(false, nil)
        }
    }
}
