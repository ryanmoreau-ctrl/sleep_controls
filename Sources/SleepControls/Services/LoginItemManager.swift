import Foundation

/// Manages a user-level LaunchAgent (`~/Library/LaunchAgents/com.sleepcontrols.widget.plist`)
/// so the desktop widget can optionally start automatically at login, even when ad-hoc signed.
enum LoginItemManager {
    static let label = "com.sleepcontrols.widget"

    static var launchAgentsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    static var plistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        let fm = FileManager.default
        if enabled {
            try fm.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
            let executablePath = resolvedExecutablePath()
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executablePath],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
        } else {
            if fm.fileExists(atPath: plistURL.path) {
                try fm.removeItem(at: plistURL)
            }
        }
    }

    /// Prefers `/Applications/SleepControls.app` if installed there; otherwise uses the running executable path.
    private static func resolvedExecutablePath() -> String {
        let installedBinary = "/Applications/SleepControls.app/Contents/MacOS/SleepControls"
        if FileManager.default.isExecutableFile(atPath: installedBinary) {
            return installedBinary
        }
        return Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
    }
}
