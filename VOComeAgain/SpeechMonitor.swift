import AppKit
import Carbon

enum MonitorState: Equatable {
    case starting, recording, historyOpen, pausedByUser, secureInput, voiceOverOff
    case notPermitted
    case cannotRead(Int)

    /// Shown in the window when nothing is being recorded and the user should know.
    var problem: String? {
        switch self {
        case .starting, .recording, .historyOpen: return nil
        case .pausedByUser: return "Speech history is paused. Choose Resume from the History menu."
        case .secureInput: return "Speech history is paused because an app is protecting password entry."
        case .voiceOverOff: return "VoiceOver is off. Turn it on with Command F5 to start your speech history."
        case .notPermitted:
            return "VOComeAgain needs permission to read from VoiceOver. In Automation settings, turn on VoiceOver under VOComeAgain."
        case .cannotRead(let status):
            return "VoiceOver is not sharing its speech. In VoiceOver Utility, choose General, then turn on "
                + "Allow VoiceOver to be controlled with AppleScript. (Error \(status))"
        }
    }
}

/// VoiceOver does not say when it speaks, so this asks for its last phrase
/// many times a second, on its own queue so nothing waits on it.
final class SpeechMonitor {
    /// Both are called on the main queue. `isNew` is false for a phrase from a pause.
    var onPhrase: ((_ text: String, _ isNew: Bool) -> Void)?
    var onState: ((MonitorState) -> Void)?

    private let queue = DispatchQueue(label: "SpeechMonitor", qos: .userInitiated)
    private let interval = 0.06
    // Everything below is used only on `queue`.
    private var historyOpen = false
    private var pausedByUser = false
    private var afterPause = true
    private var scripting: VoiceOverScripting?
    private var deniedPID: pid_t?
    private var state = MonitorState.starting

    func start() { queue.async { self.tick() } }

    /// Stop while the history is in front, so reading it does not fill it.
    /// Reads once more first, to catch what was said just before.
    func setHistoryOpen(_ open: Bool, readFirst: Bool = false) {
        queue.async {
            guard self.historyOpen != open else { return }
            if open, readFirst { self.poll() }
            self.historyOpen = open
        }
    }

    func setPausedByUser(_ paused: Bool) {
        queue.async { self.pausedByUser = paused; self.poll() }
    }

    private func tick() {
        poll()
        let working = state == .recording || state == .historyOpen
        queue.asyncAfter(deadline: .now() + (working ? interval : 0.5)) { [weak self] in self?.tick() }
    }

    private func poll() {
        if pausedByUser { return pause(.pausedByUser) }
        if historyOpen, state == .recording || state == .historyOpen { return pause(.historyOpen) }
        if IsSecureEventInputEnabled() { return pause(.secureInput) }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: VoiceOverScripting.bundleID).first
        else {
            scripting = nil
            return pause(.voiceOverOff)
        }
        if scripting?.pid != app.processIdentifier {
            scripting = nil
            if deniedPID != app.processIdentifier,
               VoiceOverScripting.askPermission(pid: app.processIdentifier) == OSStatus(errAEEventNotPermitted) {
                deniedPID = app.processIdentifier
            }
            scripting = VoiceOverScripting(app: app)
        }
        guard let scripting else { return pause(.cannotRead(0)) }
        do {
            let text = try scripting.lastPhrase()
            // Password entry may have begun while waiting for the answer.
            if IsSecureEventInputEnabled() { return pause(.secureInput) }
            let isNew = !afterPause
            afterPause = historyOpen
            set(historyOpen ? .historyOpen : .recording)
            DispatchQueue.main.async { self.onPhrase?(text, isNew) }
        } catch let failure as VoiceOverScripting.Failure {
            pause(failure.status == Int(errAEEventNotPermitted) ? .notPermitted : .cannotRead(failure.status))
        } catch {
            pause(.cannotRead(0))
        }
    }

    private func pause(_ new: MonitorState) {
        afterPause = true
        set(new)
    }

    private func set(_ new: MonitorState) {
        guard new != state else { return }
        state = new
        DispatchQueue.main.async { self.onState?(new) }
    }
}
