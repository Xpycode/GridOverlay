import AppKit
import Carbon.HIToolbox

/// Persist physical keys so a layout change cannot move the registered shortcut.
struct ShortcutBinding: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32

    static let defaultToggle = ShortcutBinding(keyCode: UInt32(kVK_ANSI_G),
                                               modifiers: UInt32(controlKey | optionKey | cmdKey))

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(event: NSEvent) {
        keyCode = UInt32(event.keyCode)
        var flags: UInt32 = 0
        if event.modifierFlags.contains(.control) { flags |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { flags |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { flags |= UInt32(shiftKey) }
        if event.modifierFlags.contains(.command) { flags |= UInt32(cmdKey) }
        modifiers = flags
    }

    func displayName(keyName: (UInt32) -> String?) -> String {
        var names: [String] = []
        if modifiers & UInt32(controlKey) != 0 { names.append("Control") }
        if modifiers & UInt32(optionKey) != 0 { names.append("Option") }
        if modifiers & UInt32(shiftKey) != 0 { names.append("Shift") }
        if modifiers & UInt32(cmdKey) != 0 { names.append("Command") }
        let fallback = Self.keyNames[keyCode] ?? "Key \(keyCode)"
        var name = fallback
        if fallback.count == 1, let translated = keyName(keyCode), translated.count == 1,
           translated.rangeOfCharacter(from: .controlCharacters.union(.whitespacesAndNewlines)) == nil {
            name = translated.uppercased()
        }
        names.append(Self.punctuation[name] ?? name)
        return names.joined(separator: "-")
    }

    @MainActor static func currentKeyName(_ keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        defer { withExtendedLifetime((source, data)) {} }
        guard let bytes = CFDataGetBytePtr(data), let code = UInt16(exactly: keyCode) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKey: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKey, chars.count, &length, &chars)
        return status == noErr && length > 0 ? String(utf16CodeUnits: chars, count: length) : nil
    }

    func validate(keyName: (UInt32) -> String?) throws {
        guard let usName = Self.keyNames[keyCode] else {
            throw ShortcutProblem("Choose a letter, number, function key or navigation key.")
        }
        guard modifiers & UInt32(cmdKey | controlKey) != 0,
              modifiers & ~UInt32(controlKey | optionKey | shiftKey | cmdKey) == 0 else {
            throw ShortcutProblem("Include Control or Command in the shortcut.")
        }
        let key = (usName.count == 1 ? keyName(keyCode) ?? usName : usName).uppercased()
        let base = modifiers & ~UInt32(shiftKey)
        let screenshotKeys: Set<String> = ["3", "4", "5", "6"]
        let screenshotModifiers = [UInt32(shiftKey | cmdKey), UInt32(controlKey | shiftKey | cmdKey)]
        if screenshotModifiers.contains(modifiers), screenshotKeys.contains(usName) || screenshotKeys.contains(key) {
            throw ShortcutProblem("macOS uses that shortcut for screenshots. Choose another combination.")
        }
        // Keep ordinary editing, window, help and terminal commands available in the foreground app.
        if base == UInt32(cmdKey) || base == UInt32(controlKey) ||
            (base == UInt32(optionKey | cmdKey) && ["ESCAPE", "SPACE", "H", "D", "F", "I", "L", "M", "P", "Q", "T", "V", "W"].contains(key)) ||
            (base == UInt32(controlKey | cmdKey) && ["SPACE", "F", "Q"].contains(key)) {
            throw ShortcutProblem("That shortcut is reserved. Try Control-Option-Command with a letter.")
        }
    }

    private static let punctuation = [
        ",": "Comma", ".": "Period", "/": "Slash", "-": "Minus", "=": "Equals", ";": "Semicolon",
        "'": "Apostrophe", "[": "Left Bracket", "]": "Right Bracket", "\\": "Backslash", "`": "Grave Accent"
    ]

    private static let keyNames: [UInt32: String] = {
        let table: [(Int, String)] = [
            (kVK_ANSI_A, "A"), (kVK_ANSI_B, "B"), (kVK_ANSI_C, "C"), (kVK_ANSI_D, "D"),
            (kVK_ANSI_E, "E"), (kVK_ANSI_F, "F"), (kVK_ANSI_G, "G"), (kVK_ANSI_H, "H"),
            (kVK_ANSI_I, "I"), (kVK_ANSI_J, "J"), (kVK_ANSI_K, "K"), (kVK_ANSI_L, "L"),
            (kVK_ANSI_M, "M"), (kVK_ANSI_N, "N"), (kVK_ANSI_O, "O"), (kVK_ANSI_P, "P"),
            (kVK_ANSI_Q, "Q"), (kVK_ANSI_R, "R"), (kVK_ANSI_S, "S"), (kVK_ANSI_T, "T"),
            (kVK_ANSI_U, "U"), (kVK_ANSI_V, "V"), (kVK_ANSI_W, "W"), (kVK_ANSI_X, "X"),
            (kVK_ANSI_Y, "Y"), (kVK_ANSI_Z, "Z"),
            (kVK_ANSI_0, "0"), (kVK_ANSI_1, "1"), (kVK_ANSI_2, "2"), (kVK_ANSI_3, "3"),
            (kVK_ANSI_4, "4"), (kVK_ANSI_5, "5"), (kVK_ANSI_6, "6"), (kVK_ANSI_7, "7"),
            (kVK_ANSI_8, "8"), (kVK_ANSI_9, "9"),
            (kVK_ANSI_Keypad0, "Keypad 0"), (kVK_ANSI_Keypad1, "Keypad 1"),
            (kVK_ANSI_Keypad2, "Keypad 2"), (kVK_ANSI_Keypad3, "Keypad 3"),
            (kVK_ANSI_Keypad4, "Keypad 4"), (kVK_ANSI_Keypad5, "Keypad 5"),
            (kVK_ANSI_Keypad6, "Keypad 6"), (kVK_ANSI_Keypad7, "Keypad 7"),
            (kVK_ANSI_Keypad8, "Keypad 8"), (kVK_ANSI_Keypad9, "Keypad 9"),
            (kVK_ANSI_KeypadDecimal, "Keypad Decimal"), (kVK_ANSI_KeypadMultiply, "Keypad Multiply"),
            (kVK_ANSI_KeypadPlus, "Keypad Plus"), (kVK_ANSI_KeypadClear, "Keypad Clear"),
            (kVK_ANSI_KeypadDivide, "Keypad Divide"), (kVK_ANSI_KeypadEnter, "Keypad Enter"),
            (kVK_ANSI_KeypadMinus, "Keypad Minus"), (kVK_ANSI_KeypadEquals, "Keypad Equals"),
            (kVK_F1, "F1"), (kVK_F2, "F2"), (kVK_F3, "F3"), (kVK_F4, "F4"), (kVK_F5, "F5"),
            (kVK_F6, "F6"), (kVK_F7, "F7"), (kVK_F8, "F8"), (kVK_F9, "F9"), (kVK_F10, "F10"),
            (kVK_F11, "F11"), (kVK_F12, "F12"), (kVK_F13, "F13"), (kVK_F14, "F14"),
            (kVK_F15, "F15"), (kVK_F16, "F16"), (kVK_F17, "F17"), (kVK_F18, "F18"),
            (kVK_F19, "F19"), (kVK_F20, "F20"),
            (kVK_LeftArrow, "Left Arrow"), (kVK_RightArrow, "Right Arrow"),
            (kVK_UpArrow, "Up Arrow"), (kVK_DownArrow, "Down Arrow"),
            (kVK_Space, "Space"), (kVK_Return, "Return"), (kVK_Tab, "Tab"),
            (kVK_Delete, "Delete"), (kVK_ForwardDelete, "Forward Delete"), (kVK_Escape, "Escape"),
            (kVK_Home, "Home"), (kVK_End, "End"), (kVK_PageUp, "Page Up"),
            (kVK_PageDown, "Page Down"), (kVK_Help, "Help"),
            (kVK_ANSI_Minus, "-"), (kVK_ANSI_Equal, "="), (kVK_ANSI_LeftBracket, "["),
            (kVK_ANSI_RightBracket, "]"), (kVK_ANSI_Backslash, "\\"), (kVK_ANSI_Semicolon, ";"),
            (kVK_ANSI_Quote, "'"), (kVK_ANSI_Comma, ","), (kVK_ANSI_Period, "."),
            (kVK_ANSI_Slash, "/"), (kVK_ANSI_Grave, "`"), (kVK_ISO_Section, "<"),
        ]
        return Dictionary(uniqueKeysWithValues: table.map { (UInt32($0.0), $0.1) })
    }()
}

struct ShortcutProblem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
