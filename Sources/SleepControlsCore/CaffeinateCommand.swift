import Foundation

/// Presets and formatting helpers for the `caffeinate -dimu` duration timer.
public struct TimerPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let seconds: Int

    public init(id: String, label: String, seconds: Int) {
        self.id = id
        self.label = label
        self.seconds = seconds
    }

    public static let defaults: [TimerPreset] = [
        TimerPreset(id: "15m", label: "15m", seconds: 15 * 60),
        TimerPreset(id: "30m", label: "30m", seconds: 30 * 60),
        TimerPreset(id: "1h", label: "1h", seconds: 60 * 60),
        TimerPreset(id: "2h", label: "2h", seconds: 2 * 60 * 60)
    ]
}

/// Command builder and countdown formatter for `caffeinate -dimu`.
public enum CaffeinateCommandBuilder {
    public static let executablePath = "/usr/bin/caffeinate"

    /// Builds exact arguments for `caffeinate -dimu`.
    /// - Parameters:
    ///   - durationSeconds: If provided and positive, adds `-t <seconds>` so caffeinate auto-exits when the timer ends.
    ///   - watchedPID: Optional PID to watch with `-w` in indefinite mode so the child process exits if the widget dies unexpectedly.
    public static func arguments(durationSeconds: Int? = nil, watchedPID: Int32? = nil) -> [String] {
        var args = ["-dimu"]
        if let duration = durationSeconds, duration > 0 {
            args.append(contentsOf: ["-t", String(duration)])
        } else if let pid = watchedPID, pid > 0 {
            args.append(contentsOf: ["-w", String(pid)])
        }
        return args
    }

    /// Formats remaining seconds as `MM:SS` (under 1 hour) or `H:MM:SS` (1 hour or more).
    public static func formatCountdown(remainingSeconds: Int) -> String {
        let clamped = max(0, remainingSeconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let seconds = clamped % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    /// Compact label suitable for the macOS menu bar (e.g., `29m`, `1h 15m`, `0:45`).
    public static func formatMenuBarCountdown(remainingSeconds: Int) -> String {
        let clamped = max(0, remainingSeconds)
        if clamped < 60 {
            return String(format: "0:%02d", clamped)
        }
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h\(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }

    /// Computes total seconds from hours + minutes inputs, clamped to at least 60 seconds and at most 24 hours.
    public static func customDurationSeconds(hours: Int, minutes: Int) -> Int {
        let total = max(0, hours) * 3600 + max(0, minutes) * 60
        let minSeconds = 60
        let maxSeconds = 24 * 3600
        return min(max(total, minSeconds), maxSeconds)
    }
}
