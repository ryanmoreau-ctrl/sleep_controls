import Foundation

/// Parses `pmset -g` and `pmset -g custom` output for sleep-disable state.
public enum PMSetParser {
    /// Extracts whether `SleepDisabled` (or `disablesleep`) is currently enabled (`1`) or disabled (`0`).
    /// Returns `nil` if the output cannot be parsed.
    public static func parseSleepDisabled(from output: String) -> Bool? {
        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            let tokens = trimmed.split(whereSeparator: { $0.isWhitespace })
            guard tokens.count >= 2 else { continue }

            let key = tokens[0].lowercased()
            if key == "sleepdisabled" || key == "disablesleep" {
                let value = tokens[1]
                if value == "1" { return true }
                if value == "0" { return false }
            }
        }
        return nil
    }

    /// Returns the exact arguments passed to `/usr/bin/pmset` for toggling battery disablesleep.
    public static func arguments(disableSleep: Bool) -> [String] {
        ["-b", "disablesleep", disableSleep ? "1" : "0"]
    }

    /// Human-readable command preview matching what is executed.
    public static func displayCommand(disableSleep: Bool) -> String {
        "pmset -b disablesleep \(disableSleep ? 1 : 0)"
    }
}
