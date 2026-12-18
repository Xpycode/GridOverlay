import AppKit

@MainActor
final class GridSettingsController: NSObject, NSTabViewDelegate, NSWindowDelegate {
    private let store: GridStore
    private let shortcut: GridShortcut
    private var window: NSWindow?
    private let tabs = NSTabView()
    private var gridPane: GridSettingsPane?
    private var appearancePane: AppearanceSettingsPane?
    private var shortcutPane: ShortcutPane?
    var isVisible: Bool { window?.isVisible == true }

    init(store: GridStore, shortcut: GridShortcut) {
        self.store = store
        self.shortcut = shortcut
    }

    func show() {
        if window == nil { makeWindow() }
        refresh()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func showColorPicker() {
        show()
        guard window?.attachedSheet == nil else { return }
        tabs.selectTabViewItem(withIdentifier: "Appearance")
        appearancePane?.showColorPicker()
    }

    func refresh() {
        gridPane?.refresh()
        appearancePane?.refresh()
    }

    private func makeWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 420),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "GridOverlay Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self

        let grid = GridSettingsPane(store: store)
        let appearance = AppearanceSettingsPane(store: store)
        let shortcuts = ShortcutPane(shortcut: shortcut)
        gridPane = grid
        appearancePane = appearance
        shortcutPane = shortcuts

        tabs.translatesAutoresizingMaskIntoConstraints = false
        for (title, pane) in [("Grid", grid as NSView), ("Appearance", appearance), ("Shortcut", shortcuts)] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = pane
            tabs.addTabViewItem(item)
        }
        tabs.delegate = self
        let content = NSView()
        content.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            tabs.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            tabs.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])
        window.contentView = content
        window.center()
        self.window = window
    }

    func tabView(_ tabView: NSTabView, willSelect tabViewItem: NSTabViewItem?) {
        if tabViewItem?.view !== shortcutPane { shortcutPane?.cancelRecording() }
        if tabViewItem?.view !== appearancePane { appearancePane?.dismissColorPanel() }
    }

    func windowWillClose(_ notification: Notification) {
        shortcutPane?.cancelRecording()
        appearancePane?.dismissColorPanel()
    }
}

@MainActor
func settingsColumn(in view: NSView, views: [NSView]) -> NSStackView {
    let column = NSStackView(views: views)
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 14
    column.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(column)
    NSLayoutConstraint.activate([
        column.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
        column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
        column.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
        column.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -16)
    ])
    return column
}

@MainActor
final class GridPreview: NSView {
    private var pattern = GridPattern.thirds
    private var style = GridStyle.standard

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Grid preview")
    }

    required init?(coder: NSCoder) { nil }

    func update(pattern: GridPattern, style: GridStyle, description: String) {
        self.pattern = pattern
        self.style = style
        setAccessibilityValue(description)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        shape.addClip()
        let dark = NSColor(srgbRed: 0.21, green: 0.22, blue: 0.23, alpha: 1)
        let light = NSColor(srgbRed: 0.92, green: 0.93, blue: 0.94, alpha: 1)
        NSGradient(starting: dark, ending: light)?.draw(in: bounds, angle: 0)
        // A point-based margin or top offset can exceed the preview's own dimensions.
        // Show the full display extent along the axis that these controls measure.
        let zoom: CGFloat
        let screen = window?.screen?.frame.size ?? bounds.size
        switch pattern {
        case .columns: zoom = bounds.width / max(1, screen.width)
        case .baseline: zoom = bounds.height / max(1, screen.height)
        default: zoom = 1
        }
        guard zoom > 0 else { return }
        context.scaleBy(x: zoom, y: zoom)
        let canvas = bounds.applying(CGAffineTransform(scaleX: 1 / zoom, y: 1 / zoom))
        GridRenderer.draw(in: context, bounds: canvas, scale: (window?.backingScaleFactor ?? 1) * zoom,
                          pattern: pattern, style: style)
    }
}
