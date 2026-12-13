// Copyright (c) 2026 Dio465. MIT License.

import AppKit
import Combine
import SwiftUI

final class PanelModel: ObservableObject {
    @Published var hovering = false
    @Published var scrubbing = false
    var expanded: Bool { hovering || scrubbing }
}

final class NotchPanelController: NSObject {
    let model: PanelModel
    private let panel: NotchPanel
    private let host: TrackingHostingView<NotchRootView>
    private var width: CGFloat = 178
    private var height: CGFloat = 32
    private var widthVelocity: CGFloat = 0
    private var heightVelocity: CGFloat = 0
    private var targetWidth: CGFloat = 178
    private var targetHeight: CGFloat = 32
    private var pinnedTop: CGFloat = 0
    private var centerX: CGFloat = 0
    private var timer: Timer?
    private var hoverTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var expanded = false
    private var cancellables: Set<AnyCancellable> = []

    override init() {
        let model = PanelModel()
        panel = NotchPanel(
            contentRect: NSRect(x: 0, y: 0, width: 178, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.model = model
        host = TrackingHostingView(rootView: NotchRootView(panel: model))
        super.init()
        configurePanel()
        host.onHoverChange = { [weak self] inside in
            self?.model.hovering = inside
        }
        model.$hovering.combineLatest(model.$scrubbing)
            .receive(on: RunLoop.main)
            .sink { [weak self] hovering, scrubbing in
                self?.setExpanded(hovering || scrubbing)
            }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenChanged),
            name: .dynamicNotchDisplayMode,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func start() {
        snap()
        panel.orderFrontRegardless()
        reconcileHover()
        let hoverTimer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.reconcileHover()
        }
        RunLoop.main.add(hoverTimer, forMode: .common)
        self.hoverTimer = hoverTimer
    }

    private func reconcileHover() {
        guard panel.isVisible else { return }
        let inside = panel.frame.contains(NSEvent.mouseLocation)
        if model.hovering != inside {
            model.hovering = inside
        }
    }

    @objc private func screenChanged() {
        snap()
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isExcludedFromWindowsMenu = true
        panel.ignoresMouseEvents = false
        host.sizingOptions = []
        if #available(macOS 13.3, *) {
            host.safeAreaRegions = []
        }
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != self.expanded else { return }
        self.expanded = expanded
        guard let metrics = NotchMetrics.resolve(mode: Self.savedMode()) else {
            panel.orderOut(nil)
            return
        }
        apply(metrics)
        let size = expanded ? metrics.expanded : metrics.collapsed
        targetWidth = size.width
        targetHeight = size.height
        startSpring()
    }

    private func snap() {
        guard let metrics = NotchMetrics.resolve(mode: Self.savedMode()) else {
            panel.orderOut(nil)
            return
        }
        apply(metrics)
        let size = expanded ? metrics.expanded : metrics.collapsed
        width = size.width
        height = size.height
        targetWidth = size.width
        targetHeight = size.height
        widthVelocity = 0
        heightVelocity = 0
        timer?.invalidate()
        panel.setFrame(currentFrame(), display: true)
        panel.orderFrontRegardless()
        host.updateTrackingAreas()
    }

    private static func savedMode() -> DisplayMode {
        let raw = UserDefaults.standard.string(forKey: "displayMode") ?? ""
        if let mode = DisplayMode(rawValue: raw) { return mode }
        return NotchMetrics.hasHardwareNotch ? .notch : .floating
    }

    private func apply(_ metrics: NotchMetrics) {
        pinnedTop = metrics.pinnedTop
        centerX = metrics.centerX
    }

    private func currentFrame() -> CGRect {
        CGRect(x: centerX - width / 2, y: pinnedTop - height, width: width, height: height)
    }

    private func startSpring() {
        lastTick = CACurrentMediaTime()
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.032, max(0.001, now - lastTick))
        lastTick = now
        let widthDone = step(&width, velocity: &widthVelocity, target: targetWidth, dt: dt)
        let heightDone = step(&height, velocity: &heightVelocity, target: targetHeight, dt: dt)
        panel.setFrame(currentFrame(), display: true)
        if widthDone && heightDone {
            timer?.invalidate()
            timer = nil
            host.updateTrackingAreas()
        }
    }

    private func step(_ value: inout CGFloat, velocity: inout CGFloat, target: CGFloat, dt: CGFloat) -> Bool {
        let stiffness: CGFloat = 280
        let damping: CGFloat = 28
        let acceleration = (target - value) * stiffness - velocity * damping
        velocity += acceleration * dt
        value += velocity * dt
        if abs(target - value) < 0.5 && abs(velocity) < 12 {
            value = target
            velocity = 0
            return true
        }
        return false
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class TrackingHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChange: ((Bool) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        let point = NSEvent.mouseLocation
        if let frame = window?.frame.insetBy(dx: -2, dy: -2), frame.contains(point) {
            return
        }
        onHoverChange?(false)
    }
}
