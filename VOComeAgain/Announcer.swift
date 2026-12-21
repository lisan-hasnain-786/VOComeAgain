import AppKit

enum Announcer {
    static func say(_ text: String) {
        guard let app = NSApp else { return }
        NSAccessibility.post(element: app.mainWindow ?? app, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

func debugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    print("[VOComeAgain] \(message())")
    #endif
}
