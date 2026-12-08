import Foundation

/// Generates strictly scoped sudoers rules and safe installation scripts for `pmset -b disablesleep`.
public enum SudoersRuleBuilder {
    public static let sudoersFilePath = "/etc/sudoers.d/sleep-controls"
    public static let pmsetPath = "/usr/bin/pmset"

    public enum ValidationError: Error, LocalizedError, Equatable {
        case invalidUsername(String)

        public var errorDescription: String? {
            switch self {
            case .invalidUsername(let user):
                return "Invalid macOS username for sudoers rule: '\(user)'"
            }
        }
    }

    /// Validates that a username contains only safe POSIX account characters (`[a-zA-Z0-9._-]`).
    public static func validateUsername(_ username: String) throws {
        guard !username.isEmpty, username.count <= 64 else {
            throw ValidationError.invalidUsername(username)
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard username.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !username.hasPrefix("-") else {
            throw ValidationError.invalidUsername(username)
        }
    }

    /// Generates a tightly-scoped `/etc/sudoers.d/sleep-controls` file that allows ONLY
    /// `/usr/bin/pmset -b disablesleep 0` and `/usr/bin/pmset -b disablesleep 1` without a password.
    public static func ruleContent(forUsername username: String) throws -> String {
        try validateUsername(username)
        return """
        # Managed by SleepControls desktop widget
        # Grants passwordless access ONLY to toggling battery sleep disable via pmset.
        \(username) ALL=(root) NOPASSWD: \(pmsetPath) -b disablesleep 0, \(pmsetPath) -b disablesleep 1
        """ + "\n"
    }

    /// Builds a shell script intended to run as root (via macOS admin prompt) that validates
    /// the generated sudoers file with `visudo -cf` before atomically installing it.
    public static func installShellScript(forUsername username: String) throws -> String {
        let content = try ruleContent(forUsername: username)
        let encoded = Data(content.utf8).base64EncodedString()
        return """
        set -eu
        TMPFILE=$(/usr/bin/mktemp /tmp/sleep-controls-sudoers.XXXXXX)
        trap '/bin/rm -f "$TMPFILE"' EXIT
        /bin/echo '\(encoded)' | /usr/bin/base64 --decode > "$TMPFILE"
        /bin/chmod 0440 "$TMPFILE"
        /usr/sbin/chown root:wheel "$TMPFILE"
        /usr/sbin/visudo -cf "$TMPFILE"
        /bin/mkdir -p /etc/sudoers.d
        /bin/mv "$TMPFILE" '\(sudoersFilePath)'
        /bin/chmod 0440 '\(sudoersFilePath)'
        /usr/sbin/chown root:wheel '\(sudoersFilePath)'
        """
    }

    /// Builds a shell script intended to run as root to cleanly remove the scoped sudoers rule.
    public static func uninstallShellScript() -> String {
        """
        set -eu
        /bin/rm -f '\(sudoersFilePath)'
        """
    }

    /// Escapes a shell script string for embedding inside AppleScript double-quoted string literals.
    public static func escapeForAppleScript(_ script: String) -> String {
        script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
