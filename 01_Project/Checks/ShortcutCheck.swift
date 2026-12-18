import Carbon.HIToolbox
import Foundation

// Exercised through the same GridShortcut setter and delivery path as the Settings shortcut rows.
// The driver never installs a Carbon handler. Layout names and user defaults are isolated too.
@MainActor
private final class SimulatedDriver: ShortcutDriver {
    var receive: ((UInt32, Bool) -> Void)?
    var bindings: [UInt32: ShortcutBinding] = [:]
    var unavailable: ShortcutBinding?
    var releaseFailures = Set<UInt32>()

    func acquire(_ binding: ShortcutBinding, id: UInt32) throws {
        if binding == unavailable || bindings.values.contains(binding) {
            throw ShortcutProblem("Shortcut in use. Choose another combination.")
        }
        bindings[id] = binding
    }

    func release(id: UInt32) throws {
        if releaseFailures.remove(id) != nil { throw ShortcutProblem("Release failed.") }
        precondition(bindings.removeValue(forKey: id) != nil)
    }

    func press(_ id: UInt32) {
        receive?(id, true)
        receive?(id, false)
    }
}

@main
struct ShortcutCheck {
    @MainActor
    static func main() throws {
        let suite = "GridOverlay.Check.Shortcut.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let driver = SimulatedDriver()
        var toggles = 0
        var captures = 0
        var advances = 0
        let shortcut = GridShortcut(defaults: defaults, driver: driver, keyName: { _ in nil },
                                    onToggle: { toggles += 1 }, onCapture: { captures += 1 },
                                    onNext: { advances += 1 })
        let toggle = ShortcutAction.toggle.defaultBinding
        let capture = ShortcutAction.capture.defaultBinding
        let next = ShortcutAction.next.defaultBinding
        let nextID = driver.bindings.first { $0.value == next }!.key
        let currentID = driver.bindings.first { $0.value == toggle }!.key
        let captureID = driver.bindings.first { $0.value == capture }!.key
        precondition(shortcut.displayString(for: .toggle) == "Control-Option-Command-G")
        precondition(shortcut.displayString(for: .capture) == "Control-Option-Command-4")
        precondition(shortcut.displayString(for: .next) == "Control-Option-Command-N")

        driver.receive?(nextID, true)
        driver.receive?(nextID, true)
        driver.receive?(nextID, false)
        driver.press(nextID)
        precondition(advances == 2 && captures == 0 && toggles == 0)

        driver.receive?(currentID, true)
        driver.receive?(currentID, true)
        driver.receive?(currentID, false)
        driver.press(currentID)
        driver.press(captureID)
        precondition(toggles == 2 && captures == 1)

        var recorded: ShortcutAction?
        shortcut.onRecordingHotKey = { recorded = $0 }
        driver.press(captureID)
        precondition(recorded == .capture && captures == 1)
        driver.press(nextID)
        precondition(recorded == .next && advances == 2)
        shortcut.onRecordingHotKey = nil
        precondition(!shortcut.set(next, for: .capture))
        precondition(shortcut.lastError(for: .capture)?.contains("Next Grid") == true)
        precondition(!shortcut.set(toggle, for: .next))
        precondition(shortcut.lastError(for: .next)?.contains("Show or hide grid") == true)
        precondition(shortcut.menuSubtitle(for: .next) == "Control-Option-Command-N")
        precondition(driver.bindings[nextID] == next && driver.bindings[captureID] == capture)
        precondition(!shortcut.set(capture, for: .toggle))
        precondition(shortcut.lastError(for: .toggle)?.contains("Capture with Grid") == true)
        precondition(driver.bindings[currentID] == toggle)

        let custom = ShortcutBinding(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(controlKey | optionKey))
        precondition(custom.displayName(keyName: { _ in "?" }) == "Control-Option-Left Arrow")
        precondition(toggle.displayName(keyName: { _ in "ö" }) == "Control-Option-Command-Ö")
        let comma = ShortcutBinding(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(optionKey | controlKey))
        precondition(comma.displayName(keyName: { _ in "," }) == "Control-Option-Comma")

        driver.unavailable = custom
        precondition(!shortcut.set(custom, for: .toggle))
        precondition(driver.bindings[currentID] == toggle && shortcut.lastError(for: .toggle) != nil)
        driver.press(currentID)
        precondition(toggles == 3)
        driver.unavailable = nil
        driver.releaseFailures.insert(currentID)
        precondition(!shortcut.set(custom, for: .toggle))
        precondition(driver.bindings.count == 3 && driver.bindings[currentID] == toggle)
        precondition(shortcut.set(custom, for: .toggle) && shortcut.lastError(for: .toggle) == nil)
        driver.press(currentID) // Late event from replaced registration.
        precondition(toggles == 3)
        let newID = driver.bindings.first { $0.value == custom }!.key
        driver.press(newID)
        precondition(toggles == 4)

        for code in [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6] {
            for mask in [cmdKey | shiftKey, cmdKey | shiftKey | controlKey] {
                let system = ShortcutBinding(keyCode: UInt32(code), modifiers: UInt32(mask))
                precondition(!shortcut.set(system, for: .capture))
                precondition(shortcut.lastError(for: .capture)?.contains("screenshots") == true)
            }
        }
        let settings = ShortcutBinding(keyCode: UInt32(kVK_ANSI_Comma), modifiers: UInt32(cmdKey))
        precondition(!shortcut.set(settings, for: .toggle))
        precondition(driver.bindings[captureID] == capture && driver.bindings[newID] == custom)
        precondition(shortcut.set(nil, for: .capture))
        driver.press(captureID)
        precondition(captures == 1 && driver.bindings.count == 2)

        precondition(shortcut.set(capture, for: .next))
        driver.press(nextID)
        precondition(advances == 2)
        driver.press(driver.bindings.first { $0.value == capture }!.key)
        precondition(advances == 3 && toggles == 4 && captures == 1)

        let relaunchedDriver = SimulatedDriver()
        let restored = GridShortcut(defaults: defaults, driver: relaunchedDriver, keyName: { _ in nil },
                                    onToggle: {}, onCapture: {}, onNext: {})
        precondition(restored.bindings[.toggle] == custom && restored.bindings[.capture] == nil)
        precondition(relaunchedDriver.bindings.count == 2 && restored.bindings[.next] == capture)
        precondition(restored.set(next, for: .next))
        precondition(restored.set(capture, for: .capture) && restored.set(toggle, for: .toggle))
        precondition(relaunchedDriver.bindings.count == 3)
        precondition(restored.set(nil, for: .next))

        defaults.set(Data("broken".utf8), forKey: ShortcutAction.toggle.defaultsKey)
        let conflicting = SimulatedDriver()
        conflicting.unavailable = toggle
        let retry = GridShortcut(defaults: defaults, driver: conflicting, keyName: { _ in nil },
                                 onToggle: {}, onCapture: {}, onNext: {})
        precondition(retry.bindings[.toggle] == toggle && retry.lastError(for: .toggle) != nil)
        precondition(conflicting.bindings.count == 1 && retry.lastError(for: .capture) == nil)
        precondition(retry.bindings[.next] == nil && retry.lastError(for: .next) == nil)
        conflicting.unavailable = nil
        precondition(retry.set(toggle, for: .toggle) && conflicting.bindings.count == 2)

        // An older installation can already use the new default for either existing action.
        for existing in [ShortcutAction.toggle, .capture] {
            let other: ShortcutAction = existing == .toggle ? .capture : .toggle
            defaults.removeObject(forKey: ShortcutAction.next.defaultsKey)
            defaults.set(try JSONEncoder().encode(next), forKey: existing.defaultsKey)
            defaults.set(Data("null".utf8), forKey: other.defaultsKey)
            let upgradedDriver = SimulatedDriver()
            var fired: [ShortcutAction] = []
            let upgraded = GridShortcut(defaults: defaults, driver: upgradedDriver, keyName: { _ in nil },
                                        onToggle: { fired.append(.toggle) }, onCapture: { fired.append(.capture) },
                                        onNext: { fired.append(.next) })
            precondition(upgraded.bindings[existing] == next && upgraded.bindings[other] == nil)
            precondition(upgraded.bindings[.next] == nil && upgradedDriver.bindings.count == 1)
            precondition(upgraded.lastError(for: .next)?.contains(existing.title) == true)
            precondition(upgraded.menuSubtitle(for: .next) == "Shortcut unavailable")
            precondition(upgraded.menuSubtitle(for: other) == "No shortcut")
            precondition(!upgraded.set(next, for: .next))
            upgradedDriver.press(upgradedDriver.bindings.first { $0.value == next }!.key)
            precondition(fired == [existing])
            precondition(upgraded.set(existing.defaultBinding, for: existing))
            precondition(upgraded.set(next, for: .next))
            upgradedDriver.press(upgradedDriver.bindings.first { $0.value == next }!.key)
            precondition(fired == [existing, .next])
        }
        print("Shortcut checks passed for all three actions, upgrades, conflicts, rollback, persistence, dispatch and layout labels.")
    }
}
