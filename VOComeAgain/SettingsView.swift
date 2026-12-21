import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var hotKeys = HotKeyManager.shared
    @StateObject private var recorder = ShortcutRecorder()
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Keyboard shortcut") {
                LabeledContent("Open speech history") {
                    Button(recorder.isRecording ? "Press new shortcut…" : settings.shortcut.symbolString) {
                        recorder.toggle()
                    }
                    .focusable()
                    .accessibilityLabel(recorder.isRecording
                        ? "Press the new shortcut, or Escape to cancel"
                        : "Open speech history shortcut, \(settings.shortcut.spokenString)")
                    .accessibilityHint(recorder.isRecording ? "" : "Press to record a new shortcut")
                }
                Text(Shortcut.usageNote).font(.callout).foregroundStyle(.secondary)
                if let problem = hotKeys.problemMessage {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.callout)
                }
                if let message = recorder.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                Button("Reset to \(Shortcut.defaultShortcut.symbolString)") {
                    recorder.stop(cancelled: false)
                    settings.shortcut = .defaultShortcut
                    if hotKeys.failedShortcut == nil {
                        Announcer.say("Shortcut reset to \(Shortcut.defaultShortcut.spokenString)")
                    }
                }
                .focusable()
                .accessibilityLabel("Reset shortcut to \(Shortcut.defaultShortcut.spokenString)")
                .disabled(settings.shortcut == .defaultShortcut)
            }
            Section("General") {
                Toggle("Open VOComeAgain at login", isOn: $openAtLogin)
                    .focusable()
                    .onChange(of: openAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            Announcer.say("Couldn't change the login setting. \(error.localizedDescription)")
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 330)
        .onDisappear { recorder.stop(cancelled: false) }
    }
}
