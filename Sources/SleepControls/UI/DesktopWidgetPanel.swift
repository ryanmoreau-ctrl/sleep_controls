import AppKit
import SleepControlsCore
import SwiftUI

/// Borderless non-activating panel that behaves like a first-party macOS desktop widget
/// while preventing AppKit's automatic frame constraining from silently drifting the position
/// during lock-screen or display transitions.
final class DesktopWidgetPanel: NSPanel {
    var onBeginUserDrag: ((NSPoint) -> Void)?
    var onUpdateUserDrag: ((NSPoint) -> Void)?
    var onFinishUserDrag: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // DesktopWidgetWindowController handles explicit screen-relative clamping;
        // returning frameRect prevents macOS from silently shoving the panel on lock/wake.
        frameRect
    }

    func beginUserDrag(at screenPoint: NSPoint) {
        onBeginUserDrag?(screenPoint)
    }

    func updateUserDrag(to screenPoint: NSPoint) {
        onUpdateUserDrag?(screenPoint)
    }

    func finishUserDrag() {
        onFinishUserDrag?()
    }
}

/// Manages the lifecycle, window level, explicit user dragging, screen-relative position anchor,
/// and lock/unlock/wake restoration of the desktop widget panel.
@MainActor
final class DesktopWidgetWindowController: NSObject, NSWindowDelegate {
    private let panel: DesktopWidgetPanel
    private let viewModel: SleepControlsViewModel
    private let defaults: UserDefaults

    private let widgetWidth: CGFloat = 320
    private var lastAppliedHeight: CGFloat = 290

    private var savedAnchor: WidgetPositionAnchor?
    private var isUserDragging = false
    private var lockedDragStartMouse: NSPoint?
    private var didShowLockedNotice = false
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var didDragMove = false
    private var pushedDragCursor = false
    private var isProgrammaticMove = false
    private var isScreenLocked = false

    private var restoreTask: Task<Void, Never>?
    private var notificationObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    private enum Keys {
        static let anchorData = "desktopWidgetPositionAnchorV2"
        // Legacy keys from v1 for seamless migration
        static let legacyOriginX = "desktopWidgetOriginX"
        static let legacyTopY = "desktopWidgetTopY"
    }

    init(viewModel: SleepControlsViewModel, defaults: UserDefaults = .standard) {
        self.viewModel = viewModel
        self.defaults = defaults

        let initialRect = NSRect(x: 0, y: 0, width: widgetWidth, height: lastAppliedHeight)
        let panel = DesktopWidgetPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        self.panel = panel

        super.init()
        panel.delegate = self
        panel.onBeginUserDrag = { [weak self] point in
            self?.handleBeginUserDrag(at: point)
        }
        panel.onUpdateUserDrag = { [weak self] point in
            self?.handleUpdateUserDrag(to: point)
        }
        panel.onFinishUserDrag = { [weak self] in
            self?.handleFinishUserDrag()
        }

        let rootView = SleepWidgetView(
            viewModel: viewModel,
            onRequestResetPosition: { [weak self] in
                self?.resetPositionToDefault()
            },
            onRequestQuit: {
                NSApp.terminate(nil)
            },
            onPreferredHeightChanged: { [weak self] newHeight in
                self?.updateHeight(newHeight)
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: initialRect.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        applyWindowBehavior()
        loadOrCreateInitialAnchor()
        applySavedPosition(animated: false)

        viewModel.onWindowBehaviorChanged = { [weak self] in
            self?.applyWindowBehavior()
        }

        registerEnvironmentObservers()
    }

    func cleanup() {
        restoreTask?.cancel()
        restoreTask = nil
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        notificationObservers.removeAll()

        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        for observer in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        distributedObservers.removeAll()
    }

    func show() {
        applyWindowBehavior()
        applySavedPosition(animated: false)
        panel.orderFrontRegardless()
    }

    func showAndBrieflyRaise() {
        applySavedPosition(animated: false)
        if !viewModel.floatAboveWindows {
            // Temporarily float above open windows so the user can immediately spot and interact with it,
            // then return to desktop level after a short moment.
            panel.level = .floating
            panel.orderFrontRegardless()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(8))
                self?.applyWindowBehavior()
            }
        } else {
            panel.orderFrontRegardless()
        }
    }

    func applyWindowBehavior() {
        if viewModel.floatAboveWindows {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            // Sits directly on the desktop above wallpaper/icons and behind normal app windows.
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            panel.level = NSWindow.Level(rawValue: desktopLevel)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
        // Keep system background dragging disabled; all user drags route through handleUserDrag(with:)
        // so OS-initiated moves during lock/wake can never overwrite the saved anchor.
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
    }

    func resetPositionToDefault() {
        defaults.removeObject(forKey: Keys.anchorData)
        defaults.removeObject(forKey: Keys.legacyOriginX)
        defaults.removeObject(forKey: Keys.legacyTopY)

        let frame = defaultFrame(height: lastAppliedHeight)
        let anchor = WidgetPositionAnchor.capture(frame: frame, screens: currentScreenBounds())
        persistAnchor(anchor)
        applyFrameProgrammatically(frame, animated: true)
    }

    // MARK: - Explicit User Dragging

    private func handleBeginUserDrag(at screenPoint: NSPoint) {
        if viewModel.lockPosition {
            lockedDragStartMouse = screenPoint
            didShowLockedNotice = false
            return
        }

        lockedDragStartMouse = nil
        didShowLockedNotice = false
        isScreenLocked = false
        restoreTask?.cancel()
        isUserDragging = true
        dragStartMouse = screenPoint
        dragStartOrigin = panel.frame.origin
        didDragMove = false

        if !pushedDragCursor {
            NSCursor.closedHand.push()
            pushedDragCursor = true
        }
    }

    private func handleUpdateUserDrag(to screenPoint: NSPoint) {
        if viewModel.lockPosition {
            if let start = lockedDragStartMouse, !didShowLockedNotice {
                let movedDistance = hypot(screenPoint.x - start.x, screenPoint.y - start.y)
                if movedDistance > 4 {
                    didShowLockedNotice = true
                    viewModel.showBanner(.info, "Position is locked — unlock in Settings or Menu Bar to move")
                }
            }
            return
        }

        guard isUserDragging,
              let startMouse = dragStartMouse,
              let startOrigin = dragStartOrigin else { return }

        let dx = screenPoint.x - startMouse.x
        let dy = screenPoint.y - startMouse.y
        if abs(dx) > 0.5 || abs(dy) > 0.5 {
            didDragMove = true
            let nextOrigin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
            isProgrammaticMove = true
            panel.setFrameOrigin(nextOrigin)
            isProgrammaticMove = false
        }
    }

    private func handleFinishUserDrag() {
        lockedDragStartMouse = nil
        didShowLockedNotice = false

        if pushedDragCursor {
            NSCursor.pop()
            pushedDragCursor = false
        }

        guard isUserDragging else { return }
        let moved = didDragMove
        isUserDragging = false
        dragStartMouse = nil
        dragStartOrigin = nil
        didDragMove = false

        if moved {
            let screens = currentScreenBounds()
            let rawAnchor = WidgetPositionAnchor.capture(frame: panel.frame, screens: screens)
            let clamped = rawAnchor.resolvedFrame(size: panel.frame.size, screens: screens, margin: 12)
            let finalAnchor = WidgetPositionAnchor.capture(frame: clamped, screens: screens)
            persistAnchor(finalAnchor)
            applyFrameProgrammatically(clamped, animated: false)
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        // NEVER save position here — only handleUserDrag and resetPositionToDefault may update the anchor.
        // If macOS unexpectedly nudged the window while unlocked/idle (not during a user drag), snap back.
        guard !isUserDragging, !isProgrammaticMove, !isScreenLocked else { return }
        schedulePositionRestore(includeSettlingRetries: false)
    }

    // MARK: - Lock / Wake / Screen Observers

    private func registerEnvironmentObservers() {
        let screenParamObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isScreenLocked else { return }
                self.schedulePositionRestore(includeSettlingRetries: true)
            }
        }
        notificationObservers.append(screenParamObserver)

        let wsCenter = NSWorkspace.shared.notificationCenter
        let wakeNames: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in wakeNames {
            let obs = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if name == NSWorkspace.sessionDidBecomeActiveNotification {
                        self.isScreenLocked = false
                    }
                    guard !self.isScreenLocked else { return }
                    self.schedulePositionRestore(includeSettlingRetries: true)
                }
            }
            workspaceObservers.append(obs)
        }

        let distCenter = DistributedNotificationCenter.default()
        let lockObs = distCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isScreenLocked = true
                self?.restoreTask?.cancel()
            }
        }
        let unlockObs = distCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isScreenLocked = false
                self.schedulePositionRestore(includeSettlingRetries: true)
            }
        }
        distributedObservers.append(contentsOf: [lockObs, unlockObs])
    }

    /// Restores the saved widget position and window level. When displays wake or the screen unlocks,
    /// macOS often finishes re-applying display bounds and Dock/menu-bar insets asynchronously, so we
    /// re-verify cleanly after short settling intervals without disturbing active user drags.
    private func schedulePositionRestore(includeSettlingRetries: Bool) {
        restoreTask?.cancel()
        restoreTask = Task { @MainActor [weak self] in
            guard let self, !self.isScreenLocked, !self.isUserDragging else { return }
            self.applyWindowBehavior()
            self.applySavedPosition(animated: false)

            guard includeSettlingRetries else { return }
            let delays: [Duration] = [.milliseconds(250), .milliseconds(750), .seconds(1.5)]
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, !self.isScreenLocked, !self.isUserDragging else { return }
                self.applyWindowBehavior()
                self.applySavedPosition(animated: false)
            }
        }
    }

    // MARK: - Sizing & Positioning

    private func updateHeight(_ newHeight: CGFloat) {
        let targetHeight = max(200, ceil(newHeight))
        guard abs(targetHeight - lastAppliedHeight) > 0.5 else { return }
        lastAppliedHeight = targetHeight
        applySavedPosition(animated: false)
    }

    private func loadOrCreateInitialAnchor() {
        if let data = defaults.data(forKey: Keys.anchorData),
           let decoded = try? JSONDecoder().decode(WidgetPositionAnchor.self, from: data) {
            savedAnchor = decoded
            return
        }

        // Migrate legacy v1 coordinates if present
        if defaults.object(forKey: Keys.legacyOriginX) != nil,
           defaults.object(forKey: Keys.legacyTopY) != nil {
            let x = defaults.double(forKey: Keys.legacyOriginX)
            let topY = defaults.double(forKey: Keys.legacyTopY)
            let legacyFrame = NSRect(x: x, y: topY - lastAppliedHeight, width: widgetWidth, height: lastAppliedHeight)
            let migrated = WidgetPositionAnchor.capture(frame: legacyFrame, screens: currentScreenBounds())
            persistAnchor(migrated)
            return
        }

        let initial = defaultFrame(height: lastAppliedHeight)
        let anchor = WidgetPositionAnchor.capture(frame: initial, screens: currentScreenBounds())
        persistAnchor(anchor)
    }

    private func applySavedPosition(animated: Bool) {
        guard !isUserDragging else { return }
        let screens = currentScreenBounds()
        let size = CGSize(width: widgetWidth, height: lastAppliedHeight)

        let targetFrame: NSRect
        if let savedAnchor {
            targetFrame = savedAnchor.resolvedFrame(size: size, screens: screens, margin: 12)
        } else {
            targetFrame = defaultFrame(height: lastAppliedHeight)
        }

        if frameDiffersSignificantly(panel.frame, targetFrame) {
            applyFrameProgrammatically(targetFrame, animated: animated)
        }
    }

    private func applyFrameProgrammatically(_ frame: NSRect, animated: Bool) {
        isProgrammaticMove = true
        panel.setFrame(frame, display: true, animate: animated)
        isProgrammaticMove = false
    }

    private func frameDiffersSignificantly(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.origin.x - b.origin.x) > 0.5
            || abs(a.origin.y - b.origin.y) > 0.5
            || abs(a.size.width - b.size.width) > 0.5
            || abs(a.size.height - b.size.height) > 0.5
    }

    private func defaultFrame(height: CGFloat) -> NSRect {
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 24
        let x = screenFrame.maxX - widgetWidth - margin
        let y = screenFrame.maxY - height - margin
        return NSRect(x: x, y: y, width: widgetWidth, height: height)
    }

    private func currentScreenBounds() -> [ScreenBounds] {
        let mainScreen = NSScreen.main
        return NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return ScreenBounds(
                displayID: number.uint32Value,
                visibleFrame: screen.visibleFrame,
                isMain: screen == mainScreen
            )
        }
    }

    private func persistAnchor(_ anchor: WidgetPositionAnchor) {
        savedAnchor = anchor
        if let data = try? JSONEncoder().encode(anchor) {
            defaults.set(data, forKey: Keys.anchorData)
        }
    }
}
