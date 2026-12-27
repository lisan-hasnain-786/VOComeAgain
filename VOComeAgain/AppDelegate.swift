import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let monitor = SpeechMonitor()
    private var history: HistoryWindowController!
    private var settingsWindow: NSWindow?
    private var paused = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The unit tests run inside the app and must not record or take the shortcut.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        history = HistoryWindowController()
        history.onHide = { NSApp.hide(nil) }
        NSApp.mainMenu = makeMenu()

        monitor.onPhrase = { [weak self] text, isNew in self?.history.add(text, isNew: isNew) }
        monitor.onState = { [weak self] state in
            debugLog("state: \(state)")
            self?.history.show(state: state)
        }
        HotKeyManager.shared.onPress = { [weak self] in self?.toggle() }
        HotKeyManager.shared.apply(AppSettings.shared.shortcut)

        // Closing the last window goes back to the app you were in, as Escape does.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            // The closing window still counts as visible, so look on the next turn.
            DispatchQueue.main.async {
                guard let self, NSApp.isActive,
                      ![self.history.window, self.settingsWindow].contains(where: { $0?.isVisible == true }) else { return }
                NSApp.hide(nil)
            }
        }

        history.openAtNewest()
        NSApp.activate(ignoringOtherApps: true)
        monitor.start()
    }

    private func toggle() {
        if NSApp.isActive, history.window?.isKeyWindow == true {
            NSApp.hide(nil)
            return
        }
        monitor.setHistoryOpen(true, readFirst: true)
        // Let that last read arrive before choosing the newest phrase.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            NSApp.activate(ignoringOtherApps: true)
            self.history.openAtNewest()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let history else { return }
        monitor.setHistoryOpen(true)
        // Command Tab after closing the window should still show it.
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeKey }) { history.openAtNewest() }
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard history != nil else { return }
        monitor.setHistoryOpen(false)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { history?.openAtNewest() }
        return false
    }

    // MARK: Menu actions

    @objc private func showHistory(_ sender: Any?) { history.openAtNewest() }

    @objc private func togglePause(_ sender: Any?) {
        paused.toggle()
        monitor.setPausedByUser(paused)
        Announcer.say(paused ? "Speech history paused" : "Speech history resumed")
    }

    @objc private func showSettings(_ sender: Any?) {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "VOComeAgain Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(togglePause(_:)) {
            item.title = paused ? "Resume" : "Pause"
        }
        return true
    }

    // MARK: Menu bar

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
            return menu
        }
        func item(_ title: String, _ action: Selector, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        _ = menu("VOComeAgain", [
            item("About VOComeAgain", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(showSettings(_:)), ",", target: self),
            .separator(),
            item("Hide VOComeAgain", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            .separator(),
            item("Quit VOComeAgain", #selector(NSApplication.terminate(_:)), "q"),
        ])
        func find(_ title: String, _ key: String, _ action: NSTextFinder.Action,
                  _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let entry = item(title, #selector(NSResponder.performTextFinderAction(_:)), key, modifiers)
            entry.tag = action.rawValue
            return entry
        }
        _ = menu("Edit", [
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            find("Find…", "f", .showFindInterface),
            find("Find Next", "g", .nextMatch),
            find("Find Previous", "g", .previousMatch, [.command, .shift]),
        ])
        _ = menu("History", [
            item("Go to Newest Line", #selector(showHistory(_:)), "1", target: self),
            item("Pause", #selector(togglePause(_:)), "p", target: self),
            .separator(),
            item("Clear History", #selector(HistoryWindowController.clearHistory(_:)), "\u{8}", target: history),
        ])
        NSApp.windowsMenu = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        return bar
    }
}
