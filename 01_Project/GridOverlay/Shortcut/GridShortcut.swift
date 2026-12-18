import AppKit
import Carbon.HIToolbox

@MainActor
protocol ShortcutDriver: AnyObject {
    var receive: ((UInt32, Bool) -> Void)? { get set }
    func acquire(_ binding: ShortcutBinding, id: UInt32) throws
    func release(id: UInt32) throws
}

enum ShortcutAction: Int, CaseIterable {
    case toggle, capture, next

    var title: String {
        switch self {
        case .toggle: "Show or hide grid"
        case .capture: "Capture with Grid"
        case .next: "Next Grid"
        }
    }

    var defaultsKey: String {
        switch self {
        case .toggle: "toggleShortcut"
        case .capture: "captureShortcut"
        case .next: "nextGridShortcut"
        }
    }

    var defaultBinding: ShortcutBinding {
        switch self {
        case .toggle: .defaultToggle
        case .capture: ShortcutBinding(keyCode: UInt32(kVK_ANSI_4), modifiers: UInt32(controlKey | optionKey | cmdKey))
        case .next: ShortcutBinding(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey | cmdKey))
        }
    }
}

@MainActor
final class GridShortcut {
    private let defaults: UserDefaults
    private let driver: any ShortcutDriver
    private let onToggle: () -> Void
    private let onCapture: () -> Void
    private let onNext: () -> Void
    private let keyName: (UInt32) -> String?
    private var nextID: UInt32 = 1
    private var activeIDs: [ShortcutAction: UInt32] = [:]
    private var unusedID: UInt32?
    private var pressed: Set<UInt32> = []
    private(set) var bindings: [ShortcutAction: ShortcutBinding] = [:]
    private var errors: [ShortcutAction: String] = [:]

    // Carbon delivers our own registered chords here instead of to a local key monitor.
    var onRecordingHotKey: ((ShortcutAction) -> Void)?

    convenience init(onToggle: @escaping () -> Void, onCapture: @escaping () -> Void, onNext: @escaping () -> Void) {
        self.init(defaults: .standard, driver: CarbonShortcutDriver(),
                  keyName: ShortcutBinding.currentKeyName, onToggle: onToggle, onCapture: onCapture, onNext: onNext)
    }

    init(defaults: UserDefaults, driver: any ShortcutDriver,
         keyName: @escaping (UInt32) -> String?, onToggle: @escaping () -> Void,
         onCapture: @escaping () -> Void, onNext: @escaping () -> Void) {
        self.defaults = defaults
        self.driver = driver
        self.keyName = keyName
        self.onToggle = onToggle
        self.onCapture = onCapture
        self.onNext = onNext
        driver.receive = { [weak self] id, down in self?.receive(id: id, down: down) }
        for action in ShortcutAction.allCases {
            var binding: ShortcutBinding? = action.defaultBinding
            if let data = defaults.data(forKey: action.defaultsKey) {
                do {
                    let saved = try JSONDecoder().decode(ShortcutBinding?.self, from: data)
                    try saved?.validate(keyName: keyName)
                    binding = saved
                } catch {
                    binding = action.defaultBinding
                }
            }
            do {
                // Earlier actions keep their shortcut when a new default collides on upgrade.
                try checkAssignment(binding, for: action)
                bindings[action] = binding
                try updateRegistration(for: action, to: binding)
            } catch {
                errors[action] = error.localizedDescription
            }
        }
    }

    func displayString(for action: ShortcutAction) -> String {
        bindings[action]?.displayName(keyName: keyName) ?? "No shortcut"
    }

    func lastError(for action: ShortcutAction) -> String? { errors[action] }

    func menuSubtitle(for action: ShortcutAction) -> String {
        activeIDs[action] == nil && errors[action] != nil ? "Shortcut unavailable" : displayString(for: action)
    }

    @discardableResult
    func set(_ candidate: ShortcutBinding?, for action: ShortcutAction) -> Bool {
        do {
            try candidate?.validate(keyName: keyName)
            try checkAssignment(candidate, for: action)
            let data = try JSONEncoder().encode(candidate)
            try updateRegistration(for: action, to: candidate)
            bindings[action] = candidate
            defaults.set(data, forKey: action.defaultsKey)
            errors[action] = nil
            return true
        } catch {
            errors[action] = error.localizedDescription
            return false
        }
    }

    private func checkAssignment(_ candidate: ShortcutBinding?, for action: ShortcutAction) throws {
        guard let candidate, let other = bindings.first(where: { $0.key != action && $0.value == candidate })?.key
        else { return }
        let name = candidate.displayName(keyName: keyName)
        throw ShortcutProblem("\(name) is assigned to “\(other.title)”. Choose another combination.")
    }

    private func updateRegistration(for action: ShortcutAction, to candidate: ShortcutBinding?) throws {
        if let unusedID {
            try driver.release(id: unusedID)
            self.unusedID = nil
        }
        let currentID = activeIDs[action]
        if candidate == bindings[action], currentID != nil { return }
        var replacement: UInt32?
        if let candidate {
            let id = nextID
            nextID &+= 1
            try driver.acquire(candidate, id: id)
            replacement = id
        }
        // Acquire first. A conflict leaves the previous working shortcut in our ownership.
        if let currentID {
            do { try driver.release(id: currentID) }
            catch {
                if let replacement {
                    do { try driver.release(id: replacement) }
                    catch { unusedID = replacement }
                }
                throw error
            }
            pressed.remove(currentID)
        }
        activeIDs[action] = replacement
    }

    private func receive(id: UInt32, down: Bool) {
        guard let action = activeIDs.first(where: { $0.value == id })?.key else { return }
        guard down else { pressed.remove(id); return }
        guard pressed.insert(id).inserted else { return }
        if let onRecordingHotKey {
            onRecordingHotKey(action)
        } else {
            switch action {
            case .toggle: onToggle()
            case .capture: onCapture()
            case .next: onNext()
            }
        }
    }
}

/// Carbon delivers registered chords to the application event target on the main event loop.
private final class CarbonShortcutDriver: ShortcutDriver {
    nonisolated static let signature: OSType = 0x47724F76 // GrOv
    var receive: ((UInt32, Bool) -> Void)?
    nonisolated(unsafe) private var handler: EventHandlerRef?
    nonisolated(unsafe) private var registrations: [UInt32: EventHotKeyRef] = [:]

    private func installHandler() throws {
        guard handler == nil else { return }
        var types = [UInt32(kEventHotKeyPressed), UInt32(kEventHotKeyReleased)].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: $0)
        }
        let count = types.count
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == CarbonShortcutDriver.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let driver = Unmanaged<CarbonShortcutDriver>.fromOpaque(context).takeUnretainedValue()
            let id = key.id
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { driver.receive?(id, down) }
            return noErr
        }, count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else {
            throw ShortcutProblem("macOS could not start the shortcut handler (\(status)). Quit GridOverlay and reopen it.")
        }
    }

    func acquire(_ binding: ShortcutBinding, id: UInt32) throws {
        try installHandler()
        var symbolicKeys: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&symbolicKeys) == noErr,
           let entries = symbolicKeys?.takeRetainedValue() as? [[String: Any]],
           entries.contains(where: {
               ($0[kHISymbolicHotKeyEnabled as String] as? NSNumber)?.boolValue == true &&
               ($0[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == binding.keyCode &&
               ($0[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value == binding.modifiers
           }) {
            throw ShortcutProblem("macOS uses that shortcut. Choose another or change it in System Settings under Keyboard Shortcuts.")
        }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(binding.keyCode, binding.modifiers,
                                         EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        if status == eventHotKeyExistsErr {
            throw ShortcutProblem("Another app uses that shortcut. Choose another combination or free it in the other app.")
        }
        guard status == noErr, let reference else {
            throw ShortcutProblem("macOS could not register that shortcut (\(status)). Choose another combination or free it in the app that uses it.")
        }
        registrations[id] = reference
    }

    func release(id: UInt32) throws {
        guard let reference = registrations[id] else { return }
        let status = UnregisterEventHotKey(reference)
        guard status == noErr else {
            throw ShortcutProblem("macOS could not release the shortcut (\(status)). Quit GridOverlay and reopen it.")
        }
        registrations[id] = nil
    }

    deinit {
        if let handler { RemoveEventHandler(handler) }
        for reference in registrations.values { UnregisterEventHotKey(reference) }
    }
}
