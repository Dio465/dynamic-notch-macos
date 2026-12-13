// Copyright (c) 2026 Dio465. MIT License.

import AppKit
import CoreGraphics

enum DisplayMode: String {
    case notch
    case floating
}

/// Where the panel sits. Hardware geometry comes from NSScreen's notch insets;
/// screens without a notch get a floating pill.
struct NotchMetrics {
    var usesHardwareNotch: Bool
    var pinnedTop: CGFloat
    var centerX: CGFloat
    var collapsed: CGSize
    var expanded: CGSize
    var contentTop: CGFloat
    var ear: CGFloat
    var screen: NSScreen

    func frame(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: centerX - width / 2, y: pinnedTop - height, width: width, height: height)
    }

    var collapsedFrame: CGRect { frame(width: collapsed.width, height: collapsed.height) }
    var expandedFrame: CGRect { frame(width: expanded.width, height: expanded.height) }

    static var hasHardwareNotch: Bool {
        NSScreen.screens.contains { $0.hardwareNotchFrame != nil }
    }

    static func resolve(mode: DisplayMode) -> NotchMetrics? {
        let builtIn = NSScreen.screens.first { $0.isBuiltIn }
        let fallback = NSScreen.main ?? builtIn ?? NSScreen.screens.first
        let notchFrame = builtIn?.hardwareNotchFrame
        let useNotch = mode == .notch && notchFrame != nil
        guard let screen = useNotch ? builtIn : fallback else { return nil }

        if useNotch, let notch = notchFrame {
            let ear: CGFloat = 8
            let expandedWidth = min(430 + ear * 2, max(notch.width + ear * 2, screen.frame.width - 24))
            let expandedHeight = 112 + notch.height
            return NotchMetrics(
                usesHardwareNotch: true,
                pinnedTop: notch.maxY,
                centerX: notch.midX,
                collapsed: CGSize(width: notch.width + ear * 2, height: notch.height),
                expanded: CGSize(width: expandedWidth, height: expandedHeight),
                contentTop: notch.height,
                ear: ear,
                screen: screen
            )
        }

        let topGap: CGFloat = 6
        let width = min(430, screen.frame.width - 24)
        return NotchMetrics(
            usesHardwareNotch: false,
            pinnedTop: screen.frame.maxY - topGap,
            centerX: screen.frame.midX,
            collapsed: CGSize(width: 178, height: 32),
            expanded: CGSize(width: width, height: 126),
            contentTop: 14,
            ear: 0,
            screen: screen
        )
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(number.uint32Value)
    }

    var isBuiltIn: Bool {
        guard let displayID else { return false }
        return CGDisplayIsBuiltin(displayID) != 0
    }

    /// The camera housing, in global screen coordinates (origin at the bottom left).
    /// `auxiliaryTopLeftArea` and `auxiliaryTopRightArea` are optional on current SDKs.
    var hardwareNotchFrame: CGRect? {
        guard isBuiltIn else { return nil }
        guard let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return nil }
        if left.width <= 1 && right.width <= 1 { return nil }
        let notchWidth = right.minX - left.maxX
        guard notchWidth >= 40, notchWidth <= 800 else { return nil }
        let band = max(safeAreaInsets.top, max(left.height, right.height))
        guard band >= 8, band <= 140 else { return nil }
        let top = max(left.maxY, max(right.maxY, frame.maxY))
        return CGRect(x: left.maxX, y: top - band, width: notchWidth, height: band)
    }
}
