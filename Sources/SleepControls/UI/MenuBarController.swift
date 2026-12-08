import AppKit
import SleepControlsCore

/// Minimal macOS menu bar companion providing quick access even when windows cover the desktop widget.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let viewModel: SleepControlsViewModel
    private let windowController: DesktopWidgetWindowController

    init(viewModel: SleepControlsViewModel, windowController: DesktopWidgetWindowController) {
        self.viewModel = viewModel
        self.windowController = windowController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        super.init()

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        viewModel.onMenuBarNeedsUpdate = { [weak self] in
            self?.updateStatusButton()
        }

        updateStatusButton()
    }

    func updateStatusButton() {
        guard let button = statusItem.button else { return }

        let symbolName: String
        if viewModel.isSleepDisabled && viewModel.isCaffeinateActive {
            symbolName = "bolt.shield.fill"
        } else if viewModel.isSleepDisabled {
            symbolName = "bolt.shield.fill"
        } else if viewModel.isCaffeinateActive {
            symbolName = "cup.and.saucer.fill"
        } else {
            symbolName = "moon.zzz"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Sleep Controls")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading

        if let countdown = viewModel.menuBarCountdown {
            button.title = " \(countdown)"
        } else {
            button.title = ""
        }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Status Header
        let header = NSMenuItem(title: "Sleep Controls", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        menu.addItem(.separator())

        // pmset toggle
        let pmsetItem = NSMenuItem(
            title: viewModel.isSleepDisabled
                ? "Disable Battery Sleep: ON (pmset -b disablesleep 1)"
                : "Disable Battery Sleep: OFF (pmset -b disablesleep 0)",
            action: #selector(toggleSleepDisabled),
            keyEquivalent: ""
        )
        pmsetItem.target = self
        pmsetItem.state = viewModel.isSleepDisabled ? .on : .off
        menu.addItem(pmsetItem)

        // caffeinate toggle
        let caffTitle: String
        if viewModel.isCaffeinateActive {
            if viewModel.timerState != nil {
                caffTitle = "Caffeinate (-dimu): \(viewModel.formattedCountdown) left"
            } else {
                caffTitle = "Caffeinate (-dimu): ON (Indefinite)"
            }
        } else {
            caffTitle = "Caffeinate (-dimu): OFF"
        }
        let caffItem = NSMenuItem(title: caffTitle, action: #selector(toggleCaffeinate), keyEquivalent: "")
        caffItem.target = self
        caffItem.state = viewModel.isCaffeinateActive ? .on : .off
        menu.addItem(caffItem)

        // Timer Submenu
        let timerRoot = NSMenuItem(title: "Caffeinate Timer", action: nil, keyEquivalent: "")
        let timerSubmenu = NSMenu()
        for preset in TimerPreset.defaults {
            let item = NSMenuItem(
                title: "Start for \(preset.label)",
                action: #selector(startPresetTimer(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = preset.seconds
            item.representedObject = preset.label
            timerSubmenu.addItem(item)
        }
        if viewModel.isCaffeinateActive && viewModel.timerState != nil {
            timerSubmenu.addItem(.separator())
            let extendItem = NSMenuItem(title: "Extend +15m", action: #selector(extendTimer), keyEquivalent: "")
            extendItem.target = self
            timerSubmenu.addItem(extendItem)

            let stopItem = NSMenuItem(title: "Stop Caffeinate", action: #selector(stopCaffeinate), keyEquivalent: "")
            stopItem.target = self
            timerSubmenu.addItem(stopItem)
        }
        timerRoot.submenu = timerSubmenu
        menu.addItem(timerRoot)

        let autoResetItem = NSMenuItem(
            title: "Reset disablesleep 0 when timer ends",
            action: #selector(toggleAutoReset),
            keyEquivalent: ""
        )
        autoResetItem.target = self
        autoResetItem.state = viewModel.resetSleepDisableOnTimerEnd ? .on : .off
        menu.addItem(autoResetItem)

        menu.addItem(.separator())

        let showWidgetItem = NSMenuItem(title: "Show Desktop Widget", action: #selector(showWidget), keyEquivalent: "")
        showWidgetItem.target = self
        menu.addItem(showWidgetItem)

        let floatItem = NSMenuItem(title: "Float Above Windows", action: #selector(toggleFloat), keyEquivalent: "")
        floatItem.target = self
        floatItem.state = viewModel.floatAboveWindows ? .on : .off
        menu.addItem(floatItem)

        let lockItem = NSMenuItem(title: "Lock Widget Position", action: #selector(toggleLockPosition), keyEquivalent: "")
        lockItem.target = self
        lockItem.state = viewModel.lockPosition ? .on : .off
        menu.addItem(lockItem)

        let resetPosItem = NSMenuItem(title: "Reset Widget Position", action: #selector(resetPosition), keyEquivalent: "")
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = viewModel.launchAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "Sync pmset Status", action: #selector(refreshPMSet), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let quitItem = NSMenuItem(title: "Quit Sleep Controls", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func toggleSleepDisabled() {
        viewModel.toggleSleepDisabled()
    }

    @objc private func toggleCaffeinate() {
        viewModel.toggleCaffeinate()
    }

    @objc private func startPresetTimer(_ sender: NSMenuItem) {
        let label = sender.representedObject as? String
        viewModel.startCaffeinateTimer(seconds: sender.tag, label: label)
    }

    @objc private func extendTimer() {
        viewModel.extendActiveTimer(byMinutes: 15)
    }

    @objc private func stopCaffeinate() {
        viewModel.stopCaffeinate()
    }

    @objc private func toggleAutoReset() {
        viewModel.resetSleepDisableOnTimerEnd.toggle()
    }

    @objc private func showWidget() {
        windowController.showAndBrieflyRaise()
    }

    @objc private func toggleFloat() {
        viewModel.floatAboveWindows.toggle()
    }

    @objc private func toggleLockPosition() {
        viewModel.lockPosition.toggle()
    }

    @objc private func resetPosition() {
        windowController.resetPositionToDefault()
    }

    @objc private func toggleLaunchAtLogin() {
        viewModel.setLaunchAtLogin(!viewModel.launchAtLogin)
    }

    @objc private func refreshPMSet() {
        Task { await viewModel.refreshPMSetStatus(showFeedback: true) }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
