import Foundation
import SleepControlsCore

enum PMSetActionResult: Sendable {
    case success(usedPasswordless: Bool)
    case cancelled
    case failure(String)
}

enum SudoersActionResult: Sendable {
    case success
    case cancelled
    case failure(String)
}

/// Manages reading and toggling `pmset -b disablesleep` and installing/removing the scoped sudoers rule.
enum PMSetService {
    /// Reads the live system state of `SleepDisabled` via `/usr/bin/pmset -g` (no privileges needed).
    static func readSleepDisabled() async throws -> Bool {
        let result = try await ShellRunner.run(executable: "/usr/bin/pmset", arguments: ["-g"])
        guard result.succeeded else {
            throw NSError(
                domain: "PMSetService",
                code: Int(result.exitCode),
                userInfo: [NSLocalizedDescriptionKey: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)]
            )
        }
        if let parsed = PMSetParser.parseSleepDisabled(from: result.stdout) {
            return parsed
        }
        return false
    }

    /// Toggles `pmset -b disablesleep 1/0`.
    /// Tries non-interactive `sudo -n` first (instant when `/etc/sudoers.d/sleep-controls` is installed),
    /// and seamlessly falls back to native macOS administrator authorization if needed.
    static func setSleepDisabled(_ disable: Bool) async -> PMSetActionResult {
        let pmsetArgs = PMSetParser.arguments(disableSleep: disable)

        // 1. Try instant passwordless sudo first.
        if let sudoResult = try? await ShellRunner.run(
            executable: "/usr/bin/sudo",
            arguments: ["-n", SudoersRuleBuilder.pmsetPath] + pmsetArgs
        ), sudoResult.succeeded {
            return .success(usedPasswordless: true)
        }

        // 2. Fall back to native macOS administrator prompt (Touch ID / password sheet).
        let command = "\(SudoersRuleBuilder.pmsetPath) \(pmsetArgs.joined(separator: " "))"
        let escaped = SudoersRuleBuilder.escapeForAppleScript(command)
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"

        do {
            let result = try await ShellRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
            if result.succeeded {
                return .success(usedPasswordless: false)
            }
            let errText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if errText.contains("-128") || errText.localizedCaseInsensitiveContains("User canceled") {
                return .cancelled
            }
            return .failure(errText.isEmpty ? "pmset exited with status \(result.exitCode)" : errText)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// Installs the tightly-scoped `/etc/sudoers.d/sleep-controls` rule via one-time admin authorization.
    static func installPasswordlessRule(forUsername username: String = NSUserName()) async -> SudoersActionResult {
        do {
            let shellScript = try SudoersRuleBuilder.installShellScript(forUsername: username)
            return await runPrivilegedShellScript(shellScript)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// Removes `/etc/sudoers.d/sleep-controls` via admin authorization.
    static func uninstallPasswordlessRule() async -> SudoersActionResult {
        let shellScript = SudoersRuleBuilder.uninstallShellScript()
        return await runPrivilegedShellScript(shellScript)
    }

    private static func runPrivilegedShellScript(_ shellScript: String) async -> SudoersActionResult {
        let escaped = SudoersRuleBuilder.escapeForAppleScript(shellScript)
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        do {
            let result = try await ShellRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
            if result.succeeded {
                return .success
            }
            let errText = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if errText.contains("-128") || errText.localizedCaseInsensitiveContains("User canceled") {
                return .cancelled
            }
            return .failure(errText.isEmpty ? "Operation failed (status \(result.exitCode))" : errText)
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}
