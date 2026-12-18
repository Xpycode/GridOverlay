import AppKit
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = GridStore()
    private let capture = NativeCapture()
    private lazy var overlay = OverlayController(store: store)
    private lazy var shortcut = GridShortcut(
        onToggle: { [weak self] in self?.toggleGrid() },
        onCapture: { [weak self] in self?.captureWithGrid() },
        onNext: { [weak self] in self?.nextGrid() }
    )
    private lazy var settings = GridSettingsController(store: store, shortcut: shortcut)
    private var statusItem: NSStatusItem?
    private var capturePending = false
    private var refreshAfterCapture = false
    private var quitAfterCapture = false
    private var didOpenSettings = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = shortcut // Register shortcuts even when Settings has never been opened.
        installMainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu(title: "GridOverlay")
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item
        overlay.visibilityChanged = { [weak self] in self?.updateStatusIcon() }
        store.onChange = { [weak self] in
            guard let self else { return }
            overlay.dismissCycleIndicator()
            if capturePending { refreshAfterCapture = true } else { overlay.refresh() }
            if didOpenSettings, settings.isVisible { settings.refresh() }
        }
        updateStatusIcon()
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard capturePending else { return .terminateNow }
        quitAfterCapture = true
        capture.cancel()
        return .terminateLater
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = addItem(overlay.isVisible ? "Hide Grid" : "Show Grid", action: #selector(toggleGrid), to: menu)
        toggle.subtitle = shortcut.menuSubtitle(for: .toggle)
        toggle.isEnabled = !capturePending
        let grab = addItem("Capture with Grid…", action: #selector(captureWithGrid), to: menu)
        grab.toolTip = "Drag an area, or press Space and click a window to copy it with the visible guides to the clipboard."
        grab.subtitle = shortcut.menuSubtitle(for: .capture)
        grab.isEnabled = !capturePending
        let next = addItem("Next Grid", action: #selector(nextGrid), to: menu)
        let hasFavorites = !store.favoritePresets.isEmpty
        next.subtitle = hasFavorites ? shortcut.menuSubtitle(for: .next) : "Choose favorites in Grid Settings"
        next.isEnabled = !capturePending && hasFavorites
        menu.addItem(.separator())
        let composition = NSMenu(title: "Composition and Framing")
        let saved = NSMenu(title: "Saved Layouts")
        let selectedID = store.selectedPreset.id
        for preset in store.presets {
            let destination: NSMenu
            if preset.isCustom { destination = saved }
            else if preset.isCompositionGuide { destination = composition }
            else { destination = menu }
            let choice = addItem(preset.name, action: #selector(chooseLayout(_:)), to: destination)
            choice.isEnabled = !capturePending
            choice.representedObject = preset.id
            choice.state = selectedID == preset.id ? .on : .off
        }
        for submenu in [composition, saved] where !submenu.items.isEmpty {
            let parent = menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "")
            parent.submenu = submenu
            parent.isEnabled = !capturePending
            if let selected = submenu.items.first(where: { $0.state == .on }) { parent.subtitle = selected.title }
        }
        menu.addItem(.separator())
        addColors(to: menu)
        let preferences = addItem("Settings…", action: #selector(showSettings), key: ",", to: menu)
        preferences.isEnabled = !capturePending
        preferences.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        _ = addItem("Quit GridOverlay", action: #selector(quit), key: "q", to: menu)
    }

    private func addColors(to menu: NSMenu) {
        let colors = NSMenu(title: "Line Color")
        let parent = menu.addItem(withTitle: colors.title, action: nil, keyEquivalent: "")
        parent.submenu = colors
        parent.isEnabled = !capturePending
        let style = store.style
        parent.image = swatch(for: style)
        for color in GridLineColor.allCases {
            let choice = addItem(color.rawValue, action: #selector(chooseColor(_:)), to: colors)
            choice.representedObject = color.rawValue
            let candidate = color.applying(to: style)
            choice.image = swatch(for: candidate)
            choice.state = candidate == style ? .on : .off
        }
        let isCustom = !colors.items.contains { $0.state == .on }
        colors.addItem(.separator())
        let custom = addItem("Custom Color…", action: #selector(showColorPicker), to: colors)
        custom.state = isCustom ? .on : .off
    }

    private func swatch(for style: GridStyle) -> NSImage {
        let fill = NSColor(srgbRed: style.red, green: style.green, blue: style.blue, alpha: 1)
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { bounds in
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 3, yRadius: 3)
            fill.setFill()
            shape.fill()
            NSColor.secondaryLabelColor.setStroke()
            shape.lineWidth = 0.75
            shape.stroke()
            return true
        }
    }

    private func installMainMenu() {
        let bar = NSMenu()
        let appMenu = NSMenu()
        let appItem = NSMenuItem()
        bar.addItem(appItem)
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About GridOverlay", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        _ = addItem("Settings…", action: #selector(showSettings), key: ",", to: appMenu)
        appMenu.addItem(.separator())
        _ = addItem("Quit GridOverlay", action: #selector(quit), key: "q", to: appMenu)

        let edit = NSMenu(title: "Edit")
        bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let window = NSMenu(title: "Window")
        bar.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = window
        window.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    @discardableResult
    private func addItem(_ title: String, action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let label = overlay.isVisible ? "GridOverlay, grid visible" : "GridOverlay, grid hidden"
        let symbol = overlay.isVisible ? "square.grid.3x3.fill" : "square.grid.3x3"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "GridOverlay")
        if button.image == nil { button.title = "#" }
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    @objc private func displaysChanged() {
        overlay.dismissCycleIndicator()
        overlay.refresh()
    }
    @objc private func toggleGrid() {
        guard !capturePending else { return }
        overlay.toggle()
    }
    @objc private func chooseLayout(_ sender: NSMenuItem) {
        guard !capturePending, let id = sender.representedObject as? String else { return }
        do { try store.select(id: id) }
        catch { presentError(error.localizedDescription) }
    }
    @objc private func nextGrid() {
        guard !capturePending else { return }
        do {
            if let selection = try store.selectNextFavorite() {
                overlay.showCycleIndicator(selection)
            }
        } catch { presentError(error.localizedDescription) }
    }
    @objc private func chooseColor(_ sender: NSMenuItem) {
        guard !capturePending, let title = sender.representedObject as? String,
              let color = GridLineColor(rawValue: title) else { return }
        do { try store.setStyle(color.applying(to: store.style)) }
        catch { presentError(error.localizedDescription) }
    }
    @objc private func showColorPicker() {
        guard !capturePending else { return }
        didOpenSettings = true
        settings.showColorPicker()
    }
    @objc private func showSettings() {
        guard !capturePending else { return }
        didOpenSettings = true
        settings.show()
    }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func captureWithGrid() {
        guard !capturePending else { return }
        statusItem?.menu?.cancelTrackingWithoutAnimation()
        overlay.dismissCycleIndicator()
        let showForCapture = !overlay.isVisible
        overlay.show()
        guard overlay.isVisible else {
            presentError("GridOverlay could not find a display for this capture.")
            return
        }
        capturePending = true
        Task { @MainActor in
            // Return from the status-menu action and allow its dismissal and the
            // new guide windows to reach the compositor before opening the picker.
            CATransaction.flush()
            try? await Task.sleep(for: .milliseconds(200))
            let outcome: NativeCapture.Outcome = quitAfterCapture ? .cancelled : await capture.capture()
            if showForCapture { overlay.hide() }
            capturePending = false
            if refreshAfterCapture {
                refreshAfterCapture = false
                overlay.refresh()
            }
            if quitAfterCapture {
                NSApp.reply(toApplicationShouldTerminate: true)
            } else if case let .failed(message) = outcome {
                presentError(message)
            }
        }
    }

    private func presentError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "GridOverlay"
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }
}
