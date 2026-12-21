import AppKit
import Carbon.HIToolbox

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults: UserDefaults

    @Published var shortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: "shortcut")
            }
            HotKeyManager.shared.apply(shortcut)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.data(forKey: "shortcut")
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .defaultShortcut
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var keyName: String

    /// Control Command Grave Accent. Avoids Control Option, which are VoiceOver's
    /// keys: with Command and Grave Accent they move an object.
    static let defaultShortcut = Shortcut(
        keyCode: UInt16(kVK_ANSI_Grave),
        modifiers: NSEvent.ModifierFlags([.control, .command]).rawValue,
        keyName: "`"
    )

    static let usageNote = "Press the shortcut again while the history is in front to hide it. "
        + "If another app uses the same keys, VOComeAgain may not be able to tell."

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    var symbolString: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + keyName
    }

    /// Spelled out so VoiceOver reads it clearly.
    var spokenString: String {
        var parts: [String] = []
        if flags.contains(.control) { parts.append("Control") }
        if flags.contains(.option) { parts.append("Option") }
        if flags.contains(.shift) { parts.append("Shift") }
        if flags.contains(.command) { parts.append("Command") }
        parts.append(keyName == "`" ? "Grave Accent" : keyName)
        return parts.joined(separator: " ")
    }

    static func keyName(for event: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab",
            kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete",
            kVK_LeftArrow: "Left Arrow", kVK_RightArrow: "Right Arrow",
            kVK_UpArrow: "Up Arrow", kVK_DownArrow: "Down Arrow",
            kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let name = special[Int(event.keyCode)] { return name }
        let chars = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "?"
        return chars.uppercased()
    }
}

/// System-wide shortcut via Carbon's RegisterEventHotKey. Needs no
/// Accessibility or Input Monitoring permission.
final class HotKeyManager: ObservableObject {
    static let shared = HotKeyManager()

    var onPress: (@MainActor () -> Void)?
    private let registerSystem: ((Shortcut) -> OSStatus)?

    /// Tests pass a stand-in so no real global shortcut is registered.
    init(registerSystem: ((Shortcut) -> OSStatus)? = nil) {
        self.registerSystem = registerSystem
    }

    /// The chosen shortcut, while it is not working.
    @Published private(set) var failedShortcut: Shortcut?

    var problemMessage: String? {
        failedShortcut.map {
            "macOS refused the shortcut \($0.spokenString), so it will not open history. "
                + "Choose a different one in VOComeAgain Settings."
        }
    }

    /// Registers the user's chosen shortcut and says so if that fails. Use
    /// register(_:) to only try a combination out.
    @discardableResult
    func apply(_ shortcut: Shortcut, announce: Bool = true) -> Bool {
        if register(shortcut) { return true }
        failedShortcut = shortcut
        if announce, let problemMessage { Announcer.say(problemMessage) }
        return false
    }
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
            Task { @MainActor in
                debugLog("hotkey pressed")
                HotKeyManager.shared.onPress?()
            }
            return OSStatus(noErr)
        }, 1, &spec, nil, &handlerRef)
    }

    @discardableResult
    func register(_ shortcut: Shortcut) -> Bool {
        unregister()
        let ok = registerWithSystem(shortcut) == OSStatus(noErr)
        if ok { failedShortcut = nil }
        return ok
    }

    private func registerWithSystem(_ shortcut: Shortcut) -> OSStatus {
        if let registerSystem { return registerSystem(shortcut) }
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x5359_4147), id: 1) // "SYAG"
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers,
                                         id, GetEventDispatcherTarget(), 0, &hotKeyRef)
        debugLog("register hotkey \(shortcut.spokenString): status \(status)")
        return status
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}

/// Captures the next key press in the Settings window as the new shortcut.
final class ShortcutRecorder: ObservableObject {
    @Published var isRecording = false
    @Published var message: String?
    private var monitor: Any?
    private let hotKeys: HotKeyManager
    private let settings: () -> AppSettings

    private let keyWindow: () -> AnyObject?

    private var resignObserver: NSObjectProtocol?

    /// Why a combination people need elsewhere can't be the shortcut.
    static func reservedReason(key: String, modifiers: NSEvent.ModifierFlags) -> String? {
        let key = key.lowercased()
        let uses = ["c": "copying", "v": "pasting", "x": "cutting", "a": "selecting all",
                    "z": "undo", "q": "quitting apps", "w": "closing windows"]
        let name: String, use: String
        if modifiers == .command, let found = uses[key] {
            (name, use) = ("Command \(key.uppercased())", found)
        } else if modifiers == [.command, .shift], key == "v" {
            (name, use) = ("Command Shift V", "pasting without formatting")
        } else {
            return nil
        }
        return "\(name) is used for \(use) in many apps. Try a different combination, or press Escape to cancel."
    }

    /// Tests pass their own hot key manager, settings and window.
    init(hotKeys: HotKeyManager = .shared,
         settings: @escaping () -> AppSettings = { AppSettings.shared },
         keyWindow: @escaping () -> AnyObject? = { NSApp?.keyWindow }) {
        self.keyWindow = keyWindow
        self.hotKeys = hotKeys
        self.settings = settings
    }

    func toggle() {
        isRecording ? stop(cancelled: true) : start()
    }

    func start() {
        isRecording = true
        message = nil
        hotKeys.unregister()
        Announcer.say("Press the new shortcut, or Escape to cancel.")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil
        }
        // The history shortcut is off while recording, so don't stay recording unseen.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: keyWindow(), queue: nil
        ) { [weak self] _ in
            self?.stop(cancelled: true)
        }
    }

    func handle(_ event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == UInt16(kVK_Escape) && mods.isEmpty {
            stop(cancelled: true)
            return
        }
        if mods.intersection([.command, .option, .control]).isEmpty {
            fail("The shortcut needs Command, Control or Option. Try again, or press Escape to cancel.")
            return
        }
        if mods.contains(.control) && mods.contains(.option) {
            fail("Control Option is used by VoiceOver. Try a different combination.")
            return
        }
        // The character the key types with Command held, which follows the keyboard layout.
        if let reason = Self.reservedReason(key: event.characters(byApplyingModifiers: .command) ?? "",
                                            modifiers: mods) {
            fail(reason)
            return
        }
        let candidate = Shortcut(keyCode: event.keyCode, modifiers: mods.rawValue,
                                 keyName: Shortcut.keyName(for: event))
        guard hotKeys.register(candidate) else {
            fail("macOS refused \(candidate.spokenString). Try a different combination.")
            return
        }
        removeMonitor()
        isRecording = false
        settings().shortcut = candidate
        guard hotKeys.failedShortcut == nil else {
            message = nil
            return
        }
        message = "Shortcut set to \(candidate.spokenString)."
        Announcer.say(message!)
    }

    private func fail(_ text: String) {
        message = text
        Announcer.say(text)
    }

    func stop(cancelled: Bool) {
        removeMonitor()
        guard isRecording else { return }
        isRecording = false
        let restored = hotKeys.apply(settings().shortcut)
        if cancelled {
            message = nil
            guard restored else { return }
            Announcer.say("Cancelled. Shortcut is still \(settings().shortcut.spokenString).")
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
    }
}
