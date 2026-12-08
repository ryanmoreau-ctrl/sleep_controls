import Foundation
import Testing
@testable import SleepControlsCore

@Suite("SleepControlsCore Tests")
struct SleepControlsCoreTests {

    // MARK: - PMSetParser

    @Test("Parses SleepDisabled 0 from pmset -g")
    func parseSleepDisabledZero() {
        let sample = """
        System-wide power settings:
         SleepDisabled\t\t0
        Currently in use:
         standby              1
         Sleep On Power Button 1
        """
        #expect(PMSetParser.parseSleepDisabled(from: sample) == false)
    }

    @Test("Parses SleepDisabled 1 from pmset -g")
    func parseSleepDisabledOne() {
        let sample = """
        System-wide power settings:
         SleepDisabled\t\t1
        """
        #expect(PMSetParser.parseSleepDisabled(from: sample) == true)
    }

    @Test("Parses disablesleep fallback key")
    func parseDisableSleepFallbackKey() {
        let sample = """
        Battery Power:
         disablesleep         1
        """
        #expect(PMSetParser.parseSleepDisabled(from: sample) == true)
    }

    @Test("Returns nil when pmset output lacks sleep key")
    func parseSleepDisabledUnrecognizedOutput() {
        let sample = """
        Battery Power:
         tcpkeepalive         1
        """
        #expect(PMSetParser.parseSleepDisabled(from: sample) == nil)
    }

    @Test("Builds exact pmset -b disablesleep arguments and display commands")
    func pmsetArguments() {
        #expect(PMSetParser.arguments(disableSleep: true) == ["-b", "disablesleep", "1"])
        #expect(PMSetParser.arguments(disableSleep: false) == ["-b", "disablesleep", "0"])
        #expect(PMSetParser.displayCommand(disableSleep: true) == "pmset -b disablesleep 1")
        #expect(PMSetParser.displayCommand(disableSleep: false) == "pmset -b disablesleep 0")
    }

    // MARK: - CaffeinateCommandBuilder

    @Test("Builds indefinite caffeinate -dimu arguments with watched PID")
    func caffeinateArgumentsIndefiniteWithWatchedPID() {
        let args = CaffeinateCommandBuilder.arguments(durationSeconds: nil, watchedPID: 4321)
        #expect(args == ["-dimu", "-w", "4321"])
    }

    @Test("Builds indefinite caffeinate -dimu arguments without PID")
    func caffeinateArgumentsIndefiniteWithoutPID() {
        let args = CaffeinateCommandBuilder.arguments(durationSeconds: nil, watchedPID: nil)
        #expect(args == ["-dimu"])
    }

    @Test("Builds timed caffeinate -dimu -t arguments")
    func caffeinateArgumentsTimed() {
        let args = CaffeinateCommandBuilder.arguments(durationSeconds: 1800, watchedPID: 4321)
        #expect(args == ["-dimu", "-t", "1800"])
    }

    @Test("Formats countdown clocks accurately")
    func countdownFormatting() {
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: 0) == "00:00")
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: 5) == "00:05")
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: 65) == "01:05")
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: 3599) == "59:59")
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: 3600) == "1:00:00")
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: 7325) == "2:02:05")
        #expect(CaffeinateCommandBuilder.formatCountdown(remainingSeconds: -10) == "00:00")
    }

    @Test("Formats compact menu bar countdown labels")
    func menuBarCountdownFormatting() {
        #expect(CaffeinateCommandBuilder.formatMenuBarCountdown(remainingSeconds: 45) == "0:45")
        #expect(CaffeinateCommandBuilder.formatMenuBarCountdown(remainingSeconds: 60) == "1m")
        #expect(CaffeinateCommandBuilder.formatMenuBarCountdown(remainingSeconds: 1799) == "29m")
        #expect(CaffeinateCommandBuilder.formatMenuBarCountdown(remainingSeconds: 3600) == "1h")
        #expect(CaffeinateCommandBuilder.formatMenuBarCountdown(remainingSeconds: 4500) == "1h15m")
    }

    @Test("Clamps custom duration between 1 minute and 24 hours")
    func customDurationClamping() {
        #expect(CaffeinateCommandBuilder.customDurationSeconds(hours: 0, minutes: 0) == 60)
        #expect(CaffeinateCommandBuilder.customDurationSeconds(hours: 0, minutes: 45) == 2700)
        #expect(CaffeinateCommandBuilder.customDurationSeconds(hours: 1, minutes: 30) == 5400)
        #expect(CaffeinateCommandBuilder.customDurationSeconds(hours: 48, minutes: 0) == 24 * 3600)
    }

    // MARK: - CaffeinateTimerState

    @Test("Tracks remaining seconds, progress, and expiration")
    func timerStateRemainingAndProgress() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let timer = CaffeinateTimerState(totalSeconds: 600, startedAt: start)

        #expect(timer.remainingSeconds(at: start) == 600)
        #expect(abs(timer.progress(at: start) - 0.0) < 0.0001)
        #expect(!timer.isExpired(at: start))

        let mid = start.addingTimeInterval(300)
        #expect(timer.remainingSeconds(at: mid) == 300)
        #expect(abs(timer.progress(at: mid) - 0.5) < 0.0001)
        #expect(!timer.isExpired(at: mid))

        let end = start.addingTimeInterval(600)
        #expect(timer.remainingSeconds(at: end) == 0)
        #expect(abs(timer.progress(at: end) - 1.0) < 0.0001)
        #expect(timer.isExpired(at: end))
    }

    @Test("Extends remaining time from current timestamp")
    func timerStateExtend() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let timer = CaffeinateTimerState(totalSeconds: 600, startedAt: start)
        let after200 = start.addingTimeInterval(200)
        let extended = timer.extended(by: 900, at: after200)

        #expect(extended.totalSeconds == 1300)
        #expect(extended.remainingSeconds(at: after200) == 1300)
    }

    // MARK: - SudoersRuleBuilder

    @Test("Generates tightly-scoped NOPASSWD sudoers rule for valid username")
    func sudoersRuleValidUsername() throws {
        let content = try SudoersRuleBuilder.ruleContent(forUsername: "alice_dev-1")
        #expect(content.contains("alice_dev-1 ALL=(root) NOPASSWD: /usr/bin/pmset -b disablesleep 0, /usr/bin/pmset -b disablesleep 1"))
        #expect(content.hasSuffix("\n"))
    }

    @Test("Rejects unsafe usernames in sudoers rule builder")
    func sudoersRuleRejectsUnsafeUsernames() {
        let badNames = ["", "alice bob", "alice;rm -rf /", "-root", "user\nALL", "user/name"]
        for name in badNames {
            #expect(throws: SudoersRuleBuilder.ValidationError.invalidUsername(name)) {
                _ = try SudoersRuleBuilder.ruleContent(forUsername: name)
            }
        }
    }

    @Test("Generates POSIX /bin/sh install script with visudo validation")
    func installScriptUsesVisudoValidationAndPOSIXShell() throws {
        let script = try SudoersRuleBuilder.installShellScript(forUsername: "judgement")
        #expect(script.contains("set -eu\n"))
        #expect(!script.contains("pipefail"))
        #expect(script.contains("/usr/sbin/visudo -cf"))
        #expect(script.contains("/etc/sudoers.d/sleep-controls"))
    }

    @Test("Escapes quotes, backslashes, and newlines for AppleScript")
    func appleScriptEscaping() {
        let raw = "echo \"hello\\world\"\nexit 0"
        let escaped = SudoersRuleBuilder.escapeForAppleScript(raw)
        #expect(escaped == "echo \\\"hello\\\\world\\\"\\nexit 0")
    }

    // MARK: - WidgetPositionAnchor

    @Test("Restores exact screen-relative position after screen coordinates shift")
    func widgetAnchorRestoresExactSpotOnSameDisplay() {
        let primaryBefore = ScreenBounds(displayID: 1, visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875), isMain: true)
        let externalBefore = ScreenBounds(displayID: 2, visibleFrame: CGRect(x: 1440, y: 0, width: 2560, height: 1415), isMain: false)
        let placedFrame = CGRect(x: 1640, y: 1000, width: 320, height: 290) // 200pt from left, 125pt from top of external

        let anchor = WidgetPositionAnchor.capture(frame: placedFrame, screens: [primaryBefore, externalBefore])
        #expect(anchor.displayID == 2)
        #expect(anchor.offsetFromLeft == 200)
        #expect(anchor.offsetFromTop == 125)

        // Simulate display re-enumeration shifting external monitor origin after screen unlock
        let externalAfter = ScreenBounds(displayID: 2, visibleFrame: CGRect(x: -2560, y: 100, width: 2560, height: 1415), isMain: false)
        let restored = anchor.resolvedFrame(size: CGSize(width: 320, height: 290), screens: [primaryBefore, externalAfter])
        #expect(restored.origin.x == -2360)
        #expect(restored.maxY == 1390) // 1515 - 125
    }

    @Test("Clamps to fallback screen when display disconnects and returns when reconnected")
    func widgetAnchorSurvivesTemporaryDisplayDisconnect() {
        let primary = ScreenBounds(displayID: 1, visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875), isMain: true)
        let external = ScreenBounds(displayID: 2, visibleFrame: CGRect(x: 1440, y: 0, width: 2560, height: 1415), isMain: false)
        let placed = CGRect(x: 3500, y: 1000, width: 320, height: 290)

        let anchor = WidgetPositionAnchor.capture(frame: placed, screens: [primary, external])

        // While external is asleep/disconnected, widget clamps safely onto primary display
        let whileDisconnected = anchor.resolvedFrame(size: CGSize(width: 320, height: 290), screens: [primary])
        #expect(primary.visibleFrame.contains(whileDisconnected))

        // When external wakes back up, anchor resolves back to exact saved spot on external
        let afterReconnect = anchor.resolvedFrame(size: CGSize(width: 320, height: 290), screens: [primary, external])
        #expect(afterReconnect == placed)
    }

    @Test("Keeps top edge anchored when widget height expands and collapses")
    func widgetAnchorKeepsTopEdgeOnHeightChange() {
        let screen = ScreenBounds(displayID: 1, visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875), isMain: true)
        let initial = CGRect(x: 1096, y: 561, width: 320, height: 290) // topY = 851 (24pt below top)
        let anchor = WidgetPositionAnchor.capture(frame: initial, screens: [screen])

        let expanded = anchor.resolvedFrame(size: CGSize(width: 320, height: 480), screens: [screen])
        #expect(expanded.origin.x == 1096)
        #expect(expanded.maxY == 851)
        #expect(expanded.height == 480)
    }
}
