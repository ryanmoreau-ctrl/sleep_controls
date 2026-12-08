import AppKit
import SwiftUI

/// Subclass of `NSVisualEffectView` that tracks mouse drags directly via `DesktopWidgetPanel`
/// (`mouseDown` / `mouseDragged` / `mouseUp`), avoiding WindowServer `performDrag` restrictions
/// on borderless desktop-level panels.
final class DraggableVisualEffectView: NSVisualEffectView {
    var isDragEnabled: Bool = true

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? DesktopWidgetPanel else {
            super.mouseDown(with: event)
            return
        }
        panel.beginUserDrag(at: NSEvent.mouseLocation)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window as? DesktopWidgetPanel else {
            super.mouseDragged(with: event)
            return
        }
        panel.updateUserDrag(to: NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        guard let panel = window as? DesktopWidgetPanel else {
            super.mouseUp(with: event)
            return
        }
        panel.finishUserDrag()
    }
}

/// Native macOS vibrancy glass surface that stays frosted even when the desktop widget is unfocused.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat = 24
    var isDragEnabled: Bool = true

    func makeNSView(context: Context) -> DraggableVisualEffectView {
        let view = DraggableVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isDragEnabled = isDragEnabled
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: DraggableVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.isDragEnabled = isDragEnabled
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
    }
}

/// Dedicated transparent drag handle that tracks pointer movement directly in screen coordinates
/// so dragging works reliably on borderless desktop-level panels across all displays.
final class WindowDragHandleNSView: NSView {
    var isDragEnabled: Bool = true

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isDragEnabled {
            addCursorRect(bounds, cursor: .openHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? DesktopWidgetPanel else {
            super.mouseDown(with: event)
            return
        }
        panel.beginUserDrag(at: NSEvent.mouseLocation)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window as? DesktopWidgetPanel else {
            super.mouseDragged(with: event)
            return
        }
        panel.updateUserDrag(to: NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        guard let panel = window as? DesktopWidgetPanel else {
            super.mouseUp(with: event)
            return
        }
        panel.finishUserDrag()
    }
}

struct WindowDragArea: NSViewRepresentable {
    var isDragEnabled: Bool

    func makeNSView(context: Context) -> WindowDragHandleNSView {
        let view = WindowDragHandleNSView()
        view.isDragEnabled = isDragEnabled
        return view
    }

    func updateNSView(_ nsView: WindowDragHandleNSView, context: Context) {
        nsView.isDragEnabled = isDragEnabled
        nsView.window?.invalidateCursorRects(for: nsView)
    }
}
