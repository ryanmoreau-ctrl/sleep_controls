import CoreGraphics
import Foundation

/// Snapshot of a display's visible bounds used for deterministic widget positioning.
public struct ScreenBounds: Equatable, Sendable {
    public let displayID: UInt32
    public let visibleFrame: CGRect
    public let isMain: Bool

    public init(displayID: UInt32, visibleFrame: CGRect, isMain: Bool) {
        self.displayID = displayID
        self.visibleFrame = visibleFrame
        self.isMain = isMain
    }
}

/// Screen-relative anchor for the desktop widget so its position survives macOS screen locks,
/// display sleep/wake cycles, resolution transitions, and temporary monitor disconnects.
public struct WidgetPositionAnchor: Codable, Equatable, Sendable {
    public let displayID: UInt32?
    public let offsetFromLeft: Double
    public let offsetFromTop: Double
    public let globalOriginX: Double
    public let globalTopY: Double

    public init(
        displayID: UInt32?,
        offsetFromLeft: Double,
        offsetFromTop: Double,
        globalOriginX: Double,
        globalTopY: Double
    ) {
        self.displayID = displayID
        self.offsetFromLeft = offsetFromLeft
        self.offsetFromTop = offsetFromTop
        self.globalOriginX = globalOriginX
        self.globalTopY = globalTopY
    }

    /// Captures a screen-relative anchor from a widget frame and the current screen layout.
    public static func capture(frame: CGRect, screens: [ScreenBounds]) -> WidgetPositionAnchor {
        let targetScreen = bestScreen(for: frame, in: screens)
        if let screen = targetScreen {
            return WidgetPositionAnchor(
                displayID: screen.displayID,
                offsetFromLeft: Double(frame.minX - screen.visibleFrame.minX),
                offsetFromTop: Double(screen.visibleFrame.maxY - frame.maxY),
                globalOriginX: Double(frame.minX),
                globalTopY: Double(frame.maxY)
            )
        }
        return WidgetPositionAnchor(
            displayID: nil,
            offsetFromLeft: 0,
            offsetFromTop: 0,
            globalOriginX: Double(frame.minX),
            globalTopY: Double(frame.maxY)
        )
    }

    /// Resolves the exact clamped window frame for the given widget size across the current screens.
    /// Does not mutate the anchor when a display is temporarily unavailable.
    public func resolvedFrame(
        size: CGSize,
        screens: [ScreenBounds],
        margin: CGFloat = 12
    ) -> CGRect {
        guard !screens.isEmpty else {
            return CGRect(
                x: CGFloat(globalOriginX),
                y: CGFloat(globalTopY) - size.height,
                width: size.width,
                height: size.height
            )
        }

        if let displayID, let matched = screens.first(where: { $0.displayID == displayID }) {
            let proposedX = matched.visibleFrame.minX + CGFloat(offsetFromLeft)
            let proposedTopY = matched.visibleFrame.maxY - CGFloat(offsetFromTop)
            let proposed = CGRect(
                x: proposedX,
                y: proposedTopY - size.height,
                width: size.width,
                height: size.height
            )
            return Self.clamp(proposed, to: matched.visibleFrame, margin: margin)
        }

        // Fallback if the original display is temporarily disconnected or its ID changed.
        let globalProposed = CGRect(
            x: CGFloat(globalOriginX),
            y: CGFloat(globalTopY) - size.height,
            width: size.width,
            height: size.height
        )
        let fallbackScreen = Self.bestScreen(for: globalProposed, in: screens) ?? screens[0]
        return Self.clamp(globalProposed, to: fallbackScreen.visibleFrame, margin: margin)
    }

    /// Clamps a proposed frame cleanly inside a screen's visible frame.
    public static func clamp(_ proposed: CGRect, to visible: CGRect, margin: CGFloat = 12) -> CGRect {
        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - proposed.width - margin)
        let minY = visible.minY + margin
        let maxY = max(minY, visible.maxY - proposed.height - margin)

        let clampedX = min(max(proposed.origin.x, minX), maxX)
        let clampedY = min(max(proposed.origin.y, minY), maxY)
        return CGRect(x: clampedX, y: clampedY, width: proposed.width, height: proposed.height)
    }

    private static func bestScreen(for frame: CGRect, in screens: [ScreenBounds]) -> ScreenBounds? {
        guard !screens.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let containingCenter = screens.first(where: { $0.visibleFrame.contains(center) }) {
            return containingCenter
        }
        // Choose the screen with the largest intersection area if the widget straddles displays.
        let bestByArea = screens.max { lhs, rhs in
            let lArea = area(lhs.visibleFrame.intersection(frame))
            let rArea = area(rhs.visibleFrame.intersection(frame))
            return lArea < rArea
        }
        if let bestByArea, area(bestByArea.visibleFrame.intersection(frame)) > 0 {
            return bestByArea
        }
        return screens.first(where: { $0.isMain }) ?? screens.first
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull || rect.isEmpty ? 0 : rect.width * rect.height
    }
}
