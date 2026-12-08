import SleepControlsCore
import SwiftUI

struct SleepWidgetView: View {
    @ObservedObject var viewModel: SleepControlsViewModel
    let onRequestResetPosition: () -> Void
    let onRequestQuit: () -> Void
    let onPreferredHeightChanged: (CGFloat) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private let widgetWidth: CGFloat = 320
    private let cardCornerRadius: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            sleepDisableTile
            caffeinateTile
            timerPresetStrip

            if viewModel.showCustomTimer {
                customTimerDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if viewModel.timerState != nil || viewModel.showCustomTimer {
                timerAutoResetRow
                    .transition(.opacity)
            }

            if viewModel.showSettings {
                settingsDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if let banner = viewModel.statusBanner {
                bannerView(banner)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .padding(16)
        .frame(width: widgetWidth)
        .background(widgetSurface)
        .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                .strokeBorder(borderGradient, lineWidth: 1)
        )
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        onPreferredHeightChanged(proxy.size.height)
                    }
                    .onChange(of: proxy.size.height) { _, newHeight in
                        onPreferredHeightChanged(newHeight)
                    }
            }
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: viewModel.showCustomTimer)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: viewModel.showSettings)
        .animation(.easeInOut(duration: 0.2), value: viewModel.statusBanner)
        .animation(.easeInOut(duration: 0.2), value: viewModel.timerState != nil)
    }

    // MARK: - Surface & Chrome

    private var widgetSurface: some View {
        ZStack {
            VisualEffectBackground(
                material: .hudWindow,
                blendingMode: .behindWindow,
                cornerRadius: cardCornerRadius,
                isDragEnabled: !viewModel.lockPosition
            )
            LinearGradient(
                colors: [
                    Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        }
    }

    private var borderGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.28 : 0.65),
                Color.white.opacity(colorScheme == .dark ? 0.07 : 0.22)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: statusDotColor.opacity(0.65), radius: 4)

                Text("Sleep Controls")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)

                Text(headerStatusLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.07), in: Capsule())

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .overlay(WindowDragArea(isDragEnabled: !viewModel.lockPosition))
            .help(viewModel.lockPosition ? "Position locked (unlock in Settings to move)" : "Drag to move widget")

            HeaderIconButton(
                systemName: viewModel.floatAboveWindows ? "pin.fill" : "pin",
                isActive: viewModel.floatAboveWindows,
                helpText: viewModel.floatAboveWindows ? "Floating above windows (click to pin to desktop)" : "Pinned to desktop (click to float above windows)"
            ) {
                viewModel.floatAboveWindows.toggle()
            }

            HeaderIconButton(
                systemName: viewModel.showSettings ? "gearshape.fill" : "gearshape",
                isActive: viewModel.showSettings,
                helpText: "Widget & privilege settings"
            ) {
                viewModel.showSettings.toggle()
            }
        }
    }

    private var statusDotColor: Color {
        if viewModel.isSleepDisabled && viewModel.isCaffeinateActive {
            return .orange
        } else if viewModel.isSleepDisabled {
            return .orange
        } else if viewModel.isCaffeinateActive {
            return .cyan
        } else {
            return Color.secondary.opacity(0.5)
        }
    }

    private var headerStatusLabel: String {
        switch (viewModel.isSleepDisabled, viewModel.isCaffeinateActive) {
        case (true, true): return "Full Awake"
        case (true, false): return "No Sleep"
        case (false, true): return viewModel.timerState != nil ? "Timed" : "Awake"
        case (false, false): return "Normal"
        }
    }

    // MARK: - Tile 1: pmset -b disablesleep

    private var sleepDisableTile: some View {
        Button {
            viewModel.toggleSleepDisabled()
        } label: {
            HStack(spacing: 12) {
                tileIcon(
                    systemName: viewModel.isSleepDisabled ? "bolt.shield.fill" : "moon.zzz.fill",
                    isActive: viewModel.isSleepDisabled,
                    activeColor: .orange
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Disable Battery Sleep")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(PMSetParser.displayCommand(disableSleep: viewModel.isSleepDisabled))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(viewModel.isSleepDisabled ? Color.orange : .secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if viewModel.isTogglingSleepDisable {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 40)
                } else {
                    TogglePill(isOn: viewModel.isSleepDisabled, activeColor: .orange)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(tileBackground(isActive: viewModel.isSleepDisabled, activeColor: .orange))
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isTogglingSleepDisable)
        .help("Run sudo pmset -b disablesleep \(viewModel.isSleepDisabled ? 0 : 1)")
    }

    // MARK: - Tile 2: caffeinate -dimu

    private var caffeinateTile: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    viewModel.toggleCaffeinate()
                } label: {
                    HStack(spacing: 12) {
                        tileIcon(
                            systemName: viewModel.isCaffeinateActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                            isActive: viewModel.isCaffeinateActive,
                            activeColor: .cyan
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("Caffeinate")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)

                                if viewModel.isCaffeinateActive, viewModel.timerState != nil {
                                    Text(viewModel.formattedCountdown)
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(.cyan)
                                }
                            }

                            Text(caffeinateSubtitle)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(viewModel.isCaffeinateActive ? Color.cyan.opacity(0.95) : .secondary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                if viewModel.isCaffeinateActive, viewModel.timerState != nil {
                    Button {
                        viewModel.extendActiveTimer(byMinutes: 15)
                    } label: {
                        Text("+15m")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.cyan)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color.cyan.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Add 15 minutes to active timer")
                }

                Button {
                    viewModel.toggleCaffeinate()
                } label: {
                    TogglePill(isOn: viewModel.isCaffeinateActive, activeColor: .cyan)
                }
                .buttonStyle(.plain)
                .help(viewModel.isCaffeinateActive ? "Stop caffeinate -dimu" : "Start indefinite caffeinate -dimu")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if viewModel.isCaffeinateActive, viewModel.timerState != nil {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.cyan, .blue],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(0, proxy.size.width * (1.0 - viewModel.timerProgress)))
                            .animation(.linear(duration: 0.45), value: viewModel.timerProgress)
                    }
                }
                .frame(height: 3)
            }
        }
        .background(tileBackground(isActive: viewModel.isCaffeinateActive, activeColor: .cyan))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var caffeinateSubtitle: String {
        if !viewModel.isCaffeinateActive {
            return "caffeinate -dimu · Off"
        }
        if viewModel.timerState != nil {
            return "caffeinate -dimu · Timer active"
        }
        return "caffeinate -dimu · Indefinite"
    }

    // MARK: - Quick Timer Strip

    private var timerPresetStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Caffeinate Timer", systemImage: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Spacer()

                if viewModel.isCaffeinateActive, viewModel.timerState != nil {
                    Button("Stop") {
                        viewModel.stopCaffeinate()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                ForEach(TimerPreset.defaults) { preset in
                    let isSelected = viewModel.isCaffeinateActive && viewModel.activePresetID == preset.id
                    Button {
                        viewModel.showCustomTimer = false
                        viewModel.startCaffeinateTimer(seconds: preset.seconds, label: preset.label)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? Color.cyan : Color.primary.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Run caffeinate -dimu for \(preset.label)")
                }

                Button {
                    viewModel.showCustomTimer.toggle()
                } label: {
                    Text("Custom")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(viewModel.showCustomTimer ? Color.white : Color.primary)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(viewModel.showCustomTimer ? Color.accentColor : Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .help("Set a custom countdown duration")
            }
        }
    }

    // MARK: - Custom Duration Drawer

    private var customTimerDrawer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                DurationStepper(label: "Hours", value: $viewModel.customHours, range: 0...24)
                DurationStepper(label: "Mins", value: $viewModel.customMinutes, range: 0...59)

                Button {
                    let seconds = CaffeinateCommandBuilder.customDurationSeconds(
                        hours: viewModel.customHours,
                        minutes: viewModel.customMinutes
                    )
                    let label = CaffeinateCommandBuilder.formatCountdown(remainingSeconds: seconds)
                    viewModel.startCaffeinateTimer(seconds: seconds, label: label)
                    viewModel.showCustomTimer = false
                } label: {
                    Text("Start")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.cyan, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.customHours == 0 && viewModel.customMinutes == 0)
                .opacity((viewModel.customHours == 0 && viewModel.customMinutes == 0) ? 0.45 : 1.0)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    // MARK: - Timer Auto-Reset Link

    private var timerAutoResetRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $viewModel.resetSleepDisableOnTimerEnd) {
                Text("Also reset disablesleep 0 when timer ends")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .toggleStyle(.checkbox)

            if viewModel.resetSleepDisableOnTimerEnd && !viewModel.isPasswordlessConfigured {
                Text("Tip: enable Passwordless mode in Settings for silent auto-reset.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Settings Drawer

    private var settingsDrawer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().opacity(0.4)

            // Privilege section
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("pmset Privileges")
                        .font(.system(size: 11.5, weight: .semibold))

                    Spacer()

                    Label(
                        viewModel.isPasswordlessConfigured ? "Passwordless" : "Admin Prompt",
                        systemImage: viewModel.isPasswordlessConfigured ? "checkmark.seal.fill" : "lock.fill"
                    )
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(viewModel.isPasswordlessConfigured ? .green : .secondary)
                }

                Text("Scoped to /etc/sudoers.d/sleep-controls (only pmset -b disablesleep 0/1).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if viewModel.isUpdatingSudoers {
                        ProgressView()
                            .controlSize(.small)
                        Text("Waiting for authorization…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else if viewModel.isPasswordlessConfigured {
                        Button("Reinstall Rule") {
                            viewModel.installPasswordlessRule()
                        }
                        .buttonStyle(CompactSecondaryButtonStyle())

                        Button("Remove Rule") {
                            viewModel.uninstallPasswordlessRule()
                        }
                        .buttonStyle(CompactDestructiveButtonStyle())
                    } else {
                        Button("Enable Passwordless") {
                            viewModel.installPasswordlessRule()
                        }
                        .buttonStyle(CompactPrimaryButtonStyle())
                    }
                }
            }

            Divider().opacity(0.35)

            // Preferences
            VStack(alignment: .leading, spacing: 7) {
                Toggle("Reset disablesleep 0 on timer end", isOn: $viewModel.resetSleepDisableOnTimerEnd)
                Toggle("Float above windows", isOn: $viewModel.floatAboveWindows)
                Toggle("Lock widget position", isOn: $viewModel.lockPosition)
                Toggle("Show timer in menu bar", isOn: $viewModel.showCountdownInMenuBar)
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { viewModel.launchAtLogin },
                        set: { viewModel.setLaunchAtLogin($0) }
                    )
                )
            }
            .font(.system(size: 11.5))
            .toggleStyle(.switch)
            .controlSize(.mini)

            Divider().opacity(0.35)

            HStack(spacing: 8) {
                Button("Sync pmset") {
                    Task { await viewModel.refreshPMSetStatus(showFeedback: true) }
                }
                .buttonStyle(CompactSecondaryButtonStyle())

                Button("Reset Pos") {
                    onRequestResetPosition()
                }
                .buttonStyle(CompactSecondaryButtonStyle())

                Spacer()

                Button("Quit") {
                    onRequestQuit()
                }
                .buttonStyle(CompactDestructiveButtonStyle())
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Banner

    private func bannerView(_ banner: StatusBanner) -> some View {
        HStack(spacing: 7) {
            Image(systemName: bannerIcon(banner.kind))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(bannerColor(banner.kind))

            Text(banner.message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(bannerColor(banner.kind).opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(bannerColor(banner.kind).opacity(0.25), lineWidth: 0.75)
        )
    }

    private func bannerIcon(_ kind: StatusBanner.Kind) -> String {
        switch kind {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func bannerColor(_ kind: StatusBanner.Kind) -> Color {
        switch kind {
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    // MARK: - Shared Tile Building Blocks

    private func tileIcon(systemName: String, isActive: Bool, activeColor: Color) -> some View {
        ZStack {
            Circle()
                .fill(isActive ? activeColor : Color.primary.opacity(0.10))
                .frame(width: 34, height: 34)
                .shadow(color: isActive ? activeColor.opacity(0.45) : .clear, radius: 6)

            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.8))
        }
    }

    private func tileBackground(isActive: Bool, activeColor: Color) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(isActive ? activeColor.opacity(colorScheme == .dark ? 0.16 : 0.12) : Color.primary.opacity(0.06))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        isActive ? activeColor.opacity(0.38) : Color.primary.opacity(0.06),
                        lineWidth: 1
                    )
            )
    }
}

// MARK: - Supporting Subviews

private struct TogglePill: View {
    let isOn: Bool
    let activeColor: Color

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? activeColor : Color.primary.opacity(0.18))
                .frame(width: 38, height: 22)

            Circle()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
                .frame(width: 18, height: 18)
                .padding(2)
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: isOn)
    }
}

private struct HeaderIconButton: View {
    let systemName: String
    let isActive: Bool
    let helpText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(HeaderIconButtonStyle(isActive: isActive))
        .help(helpText)
    }
}

private struct HeaderIconButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle()
                    .fill(
                        configuration.isPressed
                            ? Color.primary.opacity(0.18)
                            : (isActive ? Color.primary.opacity(0.11) : Color.primary.opacity(0.05))
                    )
            )
    }
}

private struct DurationStepper: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 4) {
            Button {
                if value > range.lowerBound { value -= 1 }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 22)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)

            VStack(spacing: 0) {
                Text("\(value)")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                Text(label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 32)

            Button {
                if value < range.upperBound { value += 1 }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 22)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct CompactPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.75 : 1.0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct CompactSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct CompactDestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.red)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.red.opacity(configuration.isPressed ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
