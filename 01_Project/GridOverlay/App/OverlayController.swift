import AppKit

// Both guides and cycle feedback must pass input through to the foreground app.
final class GuidePanel: NSPanel {
    private var pickerExclusion = GuidePickerExclusion()
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    convenience init(frame: CGRect) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isMovable = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
    }

    @discardableResult
    func present() -> Bool {
        let excluded = pickerExclusion.apply(to: windowNumber)
        if isVisible { return excluded }
        orderFrontRegardless()
        // Ordering can materialize a previously unavailable window number.
        return pickerExclusion.apply(to: windowNumber)
    }

    // Probe at one point before expanding. A rejected or unavailable property
    // must never leave a full-screen window in front of the native picker.
    func presentCanvas(in screen: CGRect) -> Bool {
        if !isVisible {
            let probe = CGRect(origin: screen.origin, size: CGSize(width: 1, height: 1))
            if frame != probe { setFrame(probe, display: false) }
        }
        guard present() else { return false }
        guard frame != screen else { return true }
        setFrame(screen, display: false)
        return pickerExclusion.apply(to: windowNumber)
    }
}

private final class GridCanvasView: NSView {
    var geometry = GridGeometry()
    var color: CGColor = .clear

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        geometry.redraw(in: context, dirtyRect: dirtyRect, color: color)
    }
}

private final class LineView: NSView {
    var rectangles: [CGRect] = []
    var mask: CGImage?
    var color: CGColor = .clear

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        context.setShouldAntialias(false)
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(color)
        if let mask {
            context.interpolationQuality = .none
            context.clip(to: bounds, mask: mask)
            context.fill(bounds)
        } else {
            context.fill(rectangles)
        }
    }
}

@MainActor
final class OverlayController {
    private let store: GridStore
    private var panels: [CGRect: GuidePanel] = [:]
    private var canvasPanel: GuidePanel?
    private var surface: GuideSurface?
    private var signature: SurfaceSignature?
    private var appliedStyle = GridStyle.standard
    private var patch = CGRect.null
    private var pointerTimer: Timer?
    private var cycleIndicator: CycleIndicator?

    private struct SurfaceSignature: Equatable {
        let pattern: GridPattern
        let weight: CGFloat
        let scale: CGFloat
        let screen: CGRect
    }
    private var displayID: CGDirectDisplayID?
    var visibilityChanged: (() -> Void)?

    init(store: GridStore) { self.store = store }
    var isVisible: Bool { displayID != nil }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        guard !isVisible, let screen = screenUnderPointer, let id = screen.gridDisplayID else { return }
        dismissCycleIndicator()
        displayID = id
        if GuidePickerExclusion.systemSetter != nil {
            let panel = GuidePanel(frame: .zero)
            panel.contentView = GridCanvasView(frame: .zero)
            canvasPanel = panel
        }
        refresh()
        visibilityChanged?()
    }

    func hide() {
        dismissCycleIndicator()
        pointerTimer?.invalidate()
        pointerTimer = nil
        surface = nil
        signature = nil
        patch = .null
        panels.values.forEach { $0.orderOut(nil) }
        panels.removeAll()
        canvasPanel?.orderOut(nil)
        canvasPanel = nil
        displayID = nil
        visibilityChanged?()
    }

    private var screenUnderPointer: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    func showCycleIndicator(_ selection: GridCycleSelection) {
        let screen = displayID.flatMap { id in NSScreen.screens.first { $0.gridDisplayID == id } } ?? screenUnderPointer
        guard let screen else { return }
        let indicator = cycleIndicator ?? CycleIndicator()
        cycleIndicator = indicator
        indicator.show(selection, on: screen)
    }

    func dismissCycleIndicator() {
        cycleIndicator?.dismiss()
    }

    func refresh() {
        guard let displayID else { return }
        guard let screen = NSScreen.screens.first(where: { $0.gridDisplayID == displayID }) else {
            hide()
            return
        }
        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let style = store.style
        let next = SurfaceSignature(pattern: store.selectedPreset.pattern, weight: style.weight,
                                    scale: screen.backingScaleFactor, screen: screen.frame)
        let changed = next != signature
        guard changed || style != appliedStyle else { return }
        appliedStyle = style
        signature = next
        if let panel = canvasPanel, let view = panel.contentView as? GridCanvasView {
            if changed {
                view.geometry = GridRenderer.geometry(in: bounds, scale: next.scale, pattern: next.pattern, weight: next.weight)
            }
            if style.opacity == 0 {
                panel.orderOut(nil)
                return
            }
            if panel.presentCanvas(in: screen.frame) {
                view.color = CGColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: style.opacity)
                view.needsDisplay = true
                return
            }
            panel.orderOut(nil)
            canvasPanel = nil
        }
        if changed || surface == nil {
            let guide = GridRenderer.geometry(in: bounds, scale: next.scale, pattern: next.pattern, weight: next.weight)
            surface = GuideSurface(geometry: guide, screen: next.screen, scale: next.scale)
            patch = .null
        }
        let trackPointer = surface?.mask != nil && style.opacity > 0
        if trackPointer {
            updatePatch()
            if pointerTimer == nil {
                // Native pickers have their own event tracking. Reading the pointer
                // position needs no global event tap or input monitoring permission.
                let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.updatePatch() else { return }
                        self.display(style: self.appliedStyle, reload: false)
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                pointerTimer = timer
            }
        } else {
            pointerTimer?.invalidate()
            pointerTimer = nil
        }
        display(style: style, reload: true)
    }

    @discardableResult
    private func updatePatch() -> Bool {
        guard let surface, let mask = surface.mask else { return false }
        let global = NSEvent.mouseLocation
        let local = CGPoint(x: global.x - surface.screen.minX, y: global.y - surface.screen.minY)
        guard mask.bounds.contains(local) || patch.isNull else { return false }
        let next = mask.patch(near: mask.bounds.contains(local) ? local : CGPoint(x: mask.bounds.midX, y: mask.bounds.midY))
        guard next != patch else { return false }
        patch = next
        return true
    }

    private func display(style: GridStyle, reload: Bool) {
        guard let surface else { return }
        let strips = style.opacity > 0 ? surface.strips(around: patch) : []
        let color = CGColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: style.opacity)
        let desired = Set(strips.map { $0.frame })
        var spare: [GuidePanel] = []
        for frame in panels.keys where !desired.contains(frame) {
            if let panel = panels.removeValue(forKey: frame) { spare.append(panel) }
        }
        for strip in strips {
            if panels[strip.frame] != nil && !reload { continue }
            let panel = panels[strip.frame] ?? spare.popLast() ?? makePanel(frame: strip.frame)
            panels[strip.frame] = panel
            if panel.frame != strip.frame { panel.setFrame(strip.frame, display: false) }
            guard let view = panel.contentView as? LineView else { continue }
            let local = strip.frame.offsetBy(dx: -surface.screen.minX, dy: -surface.screen.minY)
            view.mask = surface.mask?.slice(in: local)
            view.rectangles = strip.segments
            view.color = color
            view.needsDisplay = true
            panel.present()
            panel.displayIfNeeded()
        }
        spare.forEach { $0.orderOut(nil) }
    }

    private func makePanel(frame: CGRect) -> GuidePanel {
        let panel = GuidePanel(frame: frame)
        panel.contentView = LineView(frame: CGRect(origin: .zero, size: frame.size))
        return panel
    }
}

private extension NSScreen {
    var gridDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
