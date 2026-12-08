import AppKit
import Combine
import Foundation
import SleepControlsCore

struct StatusBanner: Equatable, Identifiable {
    enum Kind: Equatable {
        case info
        case success
        case warning
        case error
    }

    let id = UUID()
    let kind: Kind
    let message: String
}

@MainActor
final class SleepControlsViewModel: ObservableObject {
    // MARK: - Live State

    @Published private(set) var isSleepDisabled: Bool = false
    @Published private(set) var isTogglingSleepDisable: Bool = false
    @Published private(set) var isCaffeinateActive: Bool = false
    @Published private(set) var timerState: CaffeinateTimerState?
    @Published private(set) var remainingSeconds: Int = 0
    @Published private(set) var timerProgress: Double = 0.0
    @Published private(set) var isUpdatingSudoers: Bool = false
    @Published var statusBanner: StatusBanner?

    // MARK: - Widget UI Drawer State

    @Published var showCustomTimer: Bool = false
    @Published var showSettings: Bool = false
    @Published var customHours: Int = 0
    @Published var customMinutes: Int = 45

    // MARK: - Persisted Preferences

    @Published var resetSleepDisableOnTimerEnd: Bool {
        didSet { defaults.set(resetSleepDisableOnTimerEnd, forKey: Keys.resetSleepOnTimerEnd) }
    }

    @Published var isPasswordlessConfigured: Bool {
        didSet { defaults.set(isPasswordlessConfigured, forKey: Keys.passwordlessConfigured) }
    }

    @Published var floatAboveWindows: Bool {
        didSet {
            defaults.set(floatAboveWindows, forKey: Keys.floatAboveWindows)
            onWindowBehaviorChanged?()
        }
    }

    @Published var lockPosition: Bool {
        didSet {
            defaults.set(lockPosition, forKey: Keys.lockPosition)
            onWindowBehaviorChanged?()
        }
    }

    @Published var showCountdownInMenuBar: Bool {
        didSet {
            defaults.set(showCountdownInMenuBar, forKey: Keys.showCountdownInMenuBar)
            onMenuBarNeedsUpdate?()
        }
    }

    @Published var launchAtLogin: Bool

    // MARK: - Callbacks to AppKit Chrome

    var onWindowBehaviorChanged: (() -> Void)?
    var onMenuBarNeedsUpdate: (() -> Void)?

    // MARK: - Internals

    private enum Keys {
        static let resetSleepOnTimerEnd = "resetSleepDisableOnTimerEnd"
        static let passwordlessConfigured = "passwordlessRuleConfigured"
        static let floatAboveWindows = "floatAboveWindows"
        static let lockPosition = "lockWidgetPosition"
        static let showCountdownInMenuBar = "showCountdownInMenuBar"
    }

    private let defaults: UserDefaults
    private let caffeinateService = CaffeinateService()
    private var pollTimer: Timer?
    private var bannerDismissTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.resetSleepDisableOnTimerEnd = defaults.bool(forKey: Keys.resetSleepOnTimerEnd)
        self.isPasswordlessConfigured = defaults.bool(forKey: Keys.passwordlessConfigured)
        self.floatAboveWindows = defaults.bool(forKey: Keys.floatAboveWindows)
        self.lockPosition = defaults.bool(forKey: Keys.lockPosition)
        if defaults.object(forKey: Keys.showCountdownInMenuBar) == nil {
            self.showCountdownInMenuBar = true
        } else {
            self.showCountdownInMenuBar = defaults.bool(forKey: Keys.showCountdownInMenuBar)
        }
        self.launchAtLogin = LoginItemManager.isEnabled

        wireCaffeinateCallbacks()
        startPollingPMSet()
        observeSystemWake()

        Task {
            await refreshPMSetStatus()
        }
    }

    // MARK: - Computed Helpers

    var formattedCountdown: String {
        CaffeinateCommandBuilder.formatCountdown(remainingSeconds: remainingSeconds)
    }

    var menuBarCountdown: String? {
        guard showCountdownInMenuBar, isCaffeinateActive, timerState != nil else { return nil }
        return CaffeinateCommandBuilder.formatMenuBarCountdown(remainingSeconds: remainingSeconds)
    }

    var activePresetID: String? {
        guard let total = timerState?.totalSeconds else { return nil }
        return TimerPreset.defaults.first(where: { $0.seconds == total })?.id
    }

    // MARK: - Actions: pmset -b disablesleep

    func refreshPMSetStatus(showFeedback: Bool = false) async {
        do {
            let disabled = try await PMSetService.readSleepDisabled()
            if isSleepDisabled != disabled {
                isSleepDisabled = disabled
                onMenuBarNeedsUpdate?()
            }
            if showFeedback {
                showBanner(.info, "Synced: \(PMSetParser.displayCommand(disableSleep: disabled))")
            }
        } catch {
            if showFeedback {
                showBanner(.error, "Could not read pmset: \(error.localizedDescription)")
            }
        }
    }

    func toggleSleepDisabled() {
        setSleepDisabled(!isSleepDisabled)
    }

    func setSleepDisabled(_ targetDisabled: Bool) {
        guard !isTogglingSleepDisable else { return }
        isTogglingSleepDisable = true

        Task {
            let result = await PMSetService.setSleepDisabled(targetDisabled)
            isTogglingSleepDisable = false

            switch result {
            case .success(let usedPasswordless):
                isPasswordlessConfigured = usedPasswordless
                isSleepDisabled = targetDisabled
                onMenuBarNeedsUpdate?()
                await refreshPMSetStatus()
                let cmd = PMSetParser.displayCommand(disableSleep: isSleepDisabled)
                showBanner(.success, isSleepDisabled ? "Battery sleep disabled (\(cmd))" : "Normal sleep restored (\(cmd))")

            case .cancelled:
                showBanner(.info, "Administrator authorization cancelled")

            case .failure(let message):
                showBanner(.error, message)
            }
        }
    }

    // MARK: - Actions: caffeinate -dimu + Timer

    func toggleCaffeinate() {
        if isCaffeinateActive {
            stopCaffeinate()
        } else {
            startCaffeinateIndefinite()
        }
    }

    func startCaffeinateIndefinite() {
        do {
            try caffeinateService.startIndefinite()
            showBanner(.success, "caffeinate -dimu active")
        } catch {
            showBanner(.error, "Failed to start caffeinate: \(error.localizedDescription)")
        }
    }

    func startCaffeinateTimer(seconds: Int, label: String? = nil) {
        do {
            try caffeinateService.startTimed(seconds: seconds)
            let display = label ?? CaffeinateCommandBuilder.formatCountdown(remainingSeconds: seconds)
            showBanner(.success, "caffeinate -dimu timer set for \(display)")
        } catch {
            showBanner(.error, "Failed to start timed caffeinate: \(error.localizedDescription)")
        }
    }

    func extendActiveTimer(byMinutes minutes: Int = 15) {
        guard isCaffeinateActive, timerState != nil else { return }
        do {
            try caffeinateService.extendTimer(by: minutes * 60)
            showBanner(.info, "Extended timer by +\(minutes)m")
        } catch {
            showBanner(.error, "Could not extend timer: \(error.localizedDescription)")
        }
    }

    func stopCaffeinate() {
        caffeinateService.stop()
        showBanner(.info, "caffeinate stopped")
    }

    // MARK: - Actions: Sudoers Privilege Setup

    func installPasswordlessRule() {
        guard !isUpdatingSudoers else { return }
        isUpdatingSudoers = true

        Task {
            let result = await PMSetService.installPasswordlessRule()
            isUpdatingSudoers = false

            switch result {
            case .success:
                isPasswordlessConfigured = true
                showBanner(.success, "Passwordless pmset rule installed")
            case .cancelled:
                showBanner(.info, "Sudoers setup cancelled")
            case .failure(let message):
                showBanner(.error, "Sudoers setup failed: \(message)")
            }
        }
    }

    func uninstallPasswordlessRule() {
        guard !isUpdatingSudoers else { return }
        isUpdatingSudoers = true

        Task {
            let result = await PMSetService.uninstallPasswordlessRule()
            isUpdatingSudoers = false

            switch result {
            case .success:
                isPasswordlessConfigured = false
                showBanner(.info, "Passwordless rule removed (using admin prompt)")
            case .cancelled:
                showBanner(.info, "Removal cancelled")
            case .failure(let message):
                showBanner(.error, "Could not remove rule: \(message)")
            }
        }
    }

    // MARK: - Actions: Login Item

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemManager.setEnabled(enabled)
            launchAtLogin = LoginItemManager.isEnabled
            showBanner(.info, enabled ? "Widget will launch at login" : "Launch at login disabled")
        } catch {
            launchAtLogin = LoginItemManager.isEnabled
            showBanner(.error, "Login item error: \(error.localizedDescription)")
        }
    }

    // MARK: - Cleanup

    func cleanupBeforeQuit() {
        pollTimer?.invalidate()
        pollTimer = nil
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        caffeinateService.cleanupOnTermination()
    }

    // MARK: - Private

    private func wireCaffeinateCallbacks() {
        caffeinateService.onStateChanged = { [weak self] active, timer in
            guard let self else { return }
            self.isCaffeinateActive = active
            self.timerState = timer
            if let timer {
                let now = Date()
                self.remainingSeconds = timer.remainingSeconds(at: now)
                self.timerProgress = timer.progress(at: now)
            } else {
                self.remainingSeconds = 0
                self.timerProgress = 0
            }
            self.onMenuBarNeedsUpdate?()
        }

        caffeinateService.onTick = { [weak self] remaining, progress in
            guard let self else { return }
            let previousMinute = self.remainingSeconds / 60
            self.remainingSeconds = remaining
            self.timerProgress = progress
            // Update menu bar on minute transitions or final minute seconds
            if remaining < 60 || (remaining / 60) != previousMinute {
                self.onMenuBarNeedsUpdate?()
            }
        }

        caffeinateService.onTimerExpired = { [weak self] in
            guard let self else { return }
            self.handleTimerExpiration()
        }
    }

    private func handleTimerExpiration() {
        NSSound(named: NSSound.Name("Glass"))?.play()

        guard resetSleepDisableOnTimerEnd else {
            showBanner(.info, "Caffeinate timer finished")
            return
        }

        Task {
            await refreshPMSetStatus()
            guard isSleepDisabled else {
                showBanner(.info, "Caffeinate timer finished")
                return
            }

            let result = await PMSetService.setSleepDisabled(false)
            switch result {
            case .success(let usedPasswordless):
                isPasswordlessConfigured = usedPasswordless
                isSleepDisabled = false
                onMenuBarNeedsUpdate?()
                showBanner(.success, "Timer finished · disablesleep reset to 0")
            case .cancelled:
                showBanner(.warning, "Timer ended, but disablesleep is still 1 (auth cancelled)")
            case .failure(let message):
                showBanner(.error, "Timer ended, failed to reset disablesleep: \(message)")
            }
        }
    }

    private func startPollingPMSet() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshPMSetStatus()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func observeSystemWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshPMSetStatus()
            }
        }
    }

    func showBanner(_ kind: StatusBanner.Kind, _ message: String) {
        bannerDismissTask?.cancel()
        statusBanner = StatusBanner(kind: kind, message: message)
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.statusBanner = nil
        }
    }
}
