# Sleep Controls — macOS Desktop Widget

A lightweight, native **SwiftUI + AppKit** macOS desktop widget for controlling battery sleep disable (`sudo pmset -b disablesleep 1/0`) and keeping your Mac awake (`caffeinate -dimu`) with quick presets or custom countdown timers — no Xcode or Apple Developer account required.

---

## What It Does

### 1. Disable Battery Sleep (`pmset -b disablesleep 1` / `0`)
- Toggles battery clamshell / sleep prevention by running `/usr/bin/pmset -b disablesleep 1` (ON) or `/usr/bin/pmset -b disablesleep 0` (OFF).
- Reads live system power state from `/usr/bin/pmset -g` every 5 seconds and whenever your Mac wakes, staying in sync even if you run `pmset` in Terminal.
- **Dual privilege mode:**
  - **Default (Admin Prompt):** Prompts via macOS's native administrator authorization dialog (Touch ID / password) on toggle.
  - **Optional Passwordless Mode:** One-click setup in the widget's Settings drawer (or via CLI script) installs a tightly-scoped `/etc/sudoers.d/sleep-controls` rule verified with `visudo -cf` before installation. On every toggle, the app tries `sudo -n` first and falls back smoothly to the admin prompt if no rule is present.

### 2. Keep Awake (`caffeinate -dimu`) + Countdown Timers
- **Indefinite toggle:** Runs `/usr/bin/caffeinate -dimu -w <app_pid>` so display, idle, disk, and user-activity sleep assertions stay active while on, and automatically clean up if the app quits or terminates.
- **Countdown timers:** One-click preset pills (**15m**, **30m**, **1h**, **2h**) plus an inline **Custom** hours/minutes picker running `/usr/bin/caffeinate -dimu -t <seconds>`.
- **Live timer UI:** Per-second countdown readout, progress bar, **+15m** quick extend button, and optional live countdown next to the menu bar icon.
- **Auto-reset option:** Toggle **"Also reset disablesleep 0 when timer ends"** to automatically restore normal sleep (`pmset -b disablesleep 0`) when the `caffeinate` countdown finishes (runs silently when passwordless mode is enabled).

### 3. Native Desktop Widget & Menu Bar Companion
- **Desktop widget card:** Frosted-glass (`NSVisualEffectView`) borderless panel (`LSUIElement = true`, no Dock icon) pinned at desktop level (above wallpaper and desktop icons, behind normal app windows) across all Spaces.
- **Reliable drag & lock-proof position persistence:**
  - Drag the **"Sleep Controls" header bar** or card padding to move the widget anywhere across single or multi-monitor setups.
  - Saves a screen-relative anchor (`displayID` + left/top visible-frame offsets) so your widget returns to the exact same pixel position after screen lock/unlock (`⌃⌘Q`), display sleep/wake, Space switches, or temporary monitor disconnects.
  - Toggle **Lock widget position** once placed so it won't budge accidentally.
- **Pin / Float mode:** Click the **pin icon** in the header (or **Float Above Windows** in the menu bar) to switch between desktop-pinned and always-on-top.
- **Menu bar companion:** Minimal status icon (`moon.zzz` when idle, `cup.and.saucer.fill` when caffeinated, `bolt.shield.fill` when `disablesleep 1` is active) with full controls, timer submenu, **Show Desktop Widget**, **Reset Widget Position**, and **Launch at Login**.

---

## Requirements

- **macOS 14.0+** (Apple Silicon or Intel)
- **macOS Command Line Tools** (`swift` 6.0+ — Xcode is *not* required)

---

## Build, Install & Run

From the project root (`/Users/judgement/projects/apple_widgets/sleep_controls`):

```bash
# Run the unit test suite (20 tests)
swift test

# Build ad-hoc signed release bundle at build/SleepControls.app
./scripts/build-app.sh

# Build, install permanently to /Applications/SleepControls.app, and launch
./scripts/build-app.sh --install --run
```

### Permanent Setup
1. Install to `/Applications` and launch:
   ```bash
   ./scripts/build-app.sh --install --run
   ```
2. Turn on **Launch at login** via the widget's **gear icon → Launch at login** (or the menu bar icon). This writes a user LaunchAgent at `~/Library/LaunchAgents/com.sleepcontrols.widget.plist` pointing to `/Applications/SleepControls.app`.
3. *(Optional)* Enable instant 1-click `pmset` toggling without password prompts via **gear icon → Enable Passwordless**, or from Terminal:
   ```bash
   ./scripts/install-sudoers.sh
   ```

### Uninstall
```bash
pkill -x SleepControls || true
rm -f ~/Library/LaunchAgents/com.sleepcontrols.widget.plist
rm -rf /Applications/SleepControls.app
./scripts/uninstall-sudoers.sh   # only needed if passwordless mode was enabled
```

---

## Security & Sudoers Scope

When passwordless mode is enabled, only the following locked-down rule is written to `/etc/sudoers.d/sleep-controls` (permissions `0440`, owned by `root:wheel`, validated with `/usr/sbin/visudo -cf` before moving into place):

```sudoers
# Managed by SleepControls desktop widget
# Grants passwordless access ONLY to toggling battery sleep disable via pmset.
<your-username> ALL=(root) NOPASSWD: /usr/bin/pmset -b disablesleep 0, /usr/bin/pmset -b disablesleep 1
```

No other `pmset` flags or root commands are granted passwordless access. You can remove the rule anytime from the widget's Settings drawer (**Remove Rule**) or by running `./scripts/uninstall-sudoers.sh`.

---

## Project Structure

```text
sleep_controls/
├── Package.swift                                  # SwiftPM manifest (SleepControlsCore, SleepControls, tests)
├── README.md                                      # Project documentation
├── Sources/
│   ├── SleepControlsCore/                         # Pure, unit-tested core logic
│   │   ├── PMSetParser.swift                      # Parses `pmset -g` & formats `pmset -b disablesleep` commands
│   │   ├── CaffeinateCommand.swift                # Timer presets, `caffeinate -dimu` arg builder & formatters
│   │   ├── CaffeinateTimerState.swift             # Deterministic countdown, progress & extend state
│   │   ├── SudoersRuleBuilder.swift               # Username validation, scoped sudoers & visudo install script
│   │   └── WidgetPositionAnchor.swift             # Display-ID-relative anchor & multi-monitor clamping
│   └── SleepControls/                             # Native macOS app & desktop widget
│       ├── SleepControlsApp.swift                 # AppDelegate, single-instance guard & clean signal shutdown
│       ├── Services/
│       │   ├── ShellRunner.swift                  # Async subprocess runner (concurrent stdout/stderr pipes)
│       │   ├── PMSetService.swift                 # Live pmset polling, sudo -n / admin fallback & sudoers setup
│       │   ├── CaffeinateService.swift            # Managed `caffeinate` process lifecycle & countdown ticker
│       │   ├── LoginItemManager.swift             # User LaunchAgent management for Launch at Login
│       │   └── SleepControlsViewModel.swift       # Reactive state, persisted preferences & timer auto-reset
│       └── UI/
│           ├── DesktopWidgetPanel.swift           # Borderless NSPanel, direct drag tracking & lock/wake restore
│           ├── VisualEffectBackground.swift       # Frosted-glass NSVisualEffectView & pointer drag handles
│           ├── SleepWidgetView.swift              # SwiftUI widget interface, timer presets, custom picker & settings
│           └── MenuBarController.swift            # NSStatusItem icon, live timer readout & dropdown menu
├── Tests/
│   └── SleepControlsTests/
│       └── SleepControlsCoreTests.swift           # Swift Testing suite (20 unit tests)
└── scripts/
    ├── build-app.sh                               # Release build, icon packaging, Info.plist & ad-hoc codesign
    ├── generate-icon.swift                        # Generates multi-resolution AppIcon.icns via AppKit/iconutil
    ├── install-sudoers.sh                         # CLI installer for scoped /etc/sudoers.d/sleep-controls
    └── uninstall-sudoers.sh                       # CLI remover for /etc/sudoers.d/sleep-controls
```

---

## Why a Standalone Native App Instead of WidgetKit?

Apple's WidgetKit interactive extensions (`Button(intent:)`) require Xcode's `appintentsmetadataprocessor`, App Sandbox containment, and a provisioned Apple Developer Team ID for App Groups—and even then still require a separate unsandboxed companion process to run `sudo pmset` or hold `caffeinate` assertions. Building a native SwiftUI/AppKit desktop-level panel compiles directly with Command Line Tools (`swift build`), runs unsandboxed with direct `pmset` and `caffeinate` control, updates countdowns smoothly every second, and requires zero Apple Developer signing setup.
