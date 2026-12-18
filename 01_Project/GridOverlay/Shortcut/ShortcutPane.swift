import AppKit
import Carbon.HIToolbox

@MainActor
final class ShortcutPane: NSView {
    private let shortcut: GridShortcut
    private var fields: [ShortcutAction: ShortcutRecorderField] = [:]
    private var active: ShortcutAction?
    private let message = NSTextField(wrappingLabelWithString: "")
    nonisolated(unsafe) private var monitor: Any?

    init(shortcut: GridShortcut) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        for action in ShortcutAction.allCases {
            let field = ShortcutRecorderField()
            fields[action] = field
            field.setAccessibilityLabel(action.title)
            field.activate = { [weak self] in self?.beginRecording(action) }
            field.lostFocus = { [weak self] in
                if self?.active == action { self?.cancelRecording() }
            }
            let reset = NSButton(title: "Reset to Default", target: self, action: #selector(reset(_:)))
            let clear = NSButton(title: "Clear", target: self, action: #selector(clear(_:)))
            reset.tag = action.rawValue
            clear.tag = reset.tag
            reset.setAccessibilityLabel("Reset \(action.title) shortcut to default")
            clear.setAccessibilityLabel("Clear \(action.title) shortcut")
            let row = NSStackView(views: [field, reset, clear])
            row.spacing = 8
            stack.addArrangedSubview(NSTextField(labelWithString: action.title))
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            stack.setCustomSpacing(20, after: row)
        }

        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        message.maximumNumberOfLines = 0
        stack.addArrangedSubview(message)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -16),
            message.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowInactive(_:)), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(layoutChanged),
            name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        NotificationCenter.default.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { cancelRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func windowInactive(_ notification: Notification) {
        if let source = notification.object as? NSWindow, source === window { cancelRecording() }
    }

    func cancelRecording() {
        guard active != nil else { return }
        active = nil
        shortcut.onRecordingHotKey = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        refresh()
    }

    private func beginRecording(_ action: ShortcutAction) {
        guard let field = fields[action], let window, window.makeFirstResponder(field) else { return }
        cancelRecording()
        active = action
        shortcut.onRecordingHotKey = { [weak self] pressedAction in
            guard let self, let binding = self.shortcut.bindings[pressedAction] else { return }
            self.apply(binding, for: action)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handle(event) == true }
            return handled ? nil : event
        }
        refresh()
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let action = active else { return false }
        guard event.type == .keyDown, let window, event.window === window, window.isKeyWindow,
              window.firstResponder === fields[action], !isHiddenOrHasHiddenAncestor else {
            cancelRecording()
            return false
        }
        guard !event.isARepeat else { return true }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift, .function])
        if modifiers.isEmpty, event.keyCode == UInt16(kVK_Escape) {
            cancelRecording()
        } else if modifiers.subtracting(.shift).isEmpty, event.keyCode == UInt16(kVK_Tab) {
            cancelRecording()
            return false // AppKit continues keyboard navigation.
        } else if modifiers.contains(.function), event.specialKey == nil {
            showMessage("Choose a combination without the Function modifier.", isError: true)
        } else {
            apply(ShortcutBinding(event: event), for: action)
        }
        return true
    }

    private func apply(_ value: ShortcutBinding?, for action: ShortcutAction) {
        _ = shortcut.set(value, for: action)
        cancelRecording()
        refresh()
    }

    @objc private func reset(_ sender: NSButton) {
        guard let action = ShortcutAction(rawValue: sender.tag) else { return }
        apply(action.defaultBinding, for: action)
    }

    @objc private func clear(_ sender: NSButton) {
        guard let action = ShortcutAction(rawValue: sender.tag) else { return }
        apply(nil, for: action)
    }

    @objc private func layoutChanged() { refresh() }

    private func refresh() {
        for (action, field) in fields {
            field.update(shortcut: shortcut.displayString(for: action), recording: active == action)
        }
        if active != nil {
            showMessage("Press a combination with Control or Command. Escape cancels. If another app takes the shortcut, try a different combination.", isError: false)
        } else {
            let errors = ShortcutAction.allCases.compactMap { action in
                shortcut.lastError(for: action).map { "\(action.title) — \($0)" }
            }
            showMessage(errors.isEmpty ? "Click a shortcut to change it." : errors.joined(separator: "\n"), isError: !errors.isEmpty)
        }
    }

    private func showMessage(_ text: String, isError: Bool) {
        message.stringValue = text
        message.textColor = isError ? .systemRed : .secondaryLabelColor
    }
}

/// A whole-field recorder following the LLM-UsageStatus Settings control.
@MainActor
private final class ShortcutRecorderField: NSView {
    var activate: (() -> Void)?
    var lostFocus: (() -> Void)?
    private let label = NSTextField(labelWithString: "")
    private var recording = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        focusRingType = .exterior
        label.alignment = .center
        label.font = .systemFont(ofSize: 13)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6),
            heightAnchor.constraint(equalToConstant: 26)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("Press to record a shortcut. Escape cancels.")
    }

    required init?(coder: NSCoder) { nil }

    func update(shortcut: String, recording: Bool) {
        self.recording = recording
        label.stringValue = recording ? "Type shortcut…" : shortcut
        label.textColor = recording ? .secondaryLabelColor : .labelColor
        setAccessibilityValue(label.stringValue)
        needsDisplay = true
    }

    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = (recording ? NSColor.controlAccentColor : .separatorColor).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) { activate?() }
    override func accessibilityPerformPress() -> Bool { activate?(); return true }

    override func keyDown(with event: NSEvent) {
        let bare = event.modifierFlags.intersection([.command, .control, .option, .shift, .function]).isEmpty
        if bare, !event.isARepeat, event.keyCode == UInt16(kVK_Space) || event.keyCode == UInt16(kVK_Return) {
            activate?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        lostFocus?()
        return super.resignFirstResponder()
    }
}
