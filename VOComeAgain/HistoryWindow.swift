import AppKit
import Carbon.HIToolbox

/// The history as a document. macOS only gives an editable text view a caret,
/// and the caret is what makes the arrow keys read lines, words and
/// characters, so it is editable but refuses every change.
final class HistoryTextView: NSTextView {
    /// With nothing selected, Command C copies the current line.
    override func copy(_ sender: Any?) {
        let text = string as NSString
        let selection = selectedRange()
        let copied: String
        if selection.length > 0 {
            copied = text.substring(with: selection)
        } else {
            copied = text.substring(with: text.lineRange(for: selection)).trimmingCharacters(in: .newlines)
        }
        guard !copied.isEmpty else { Announcer.say("Nothing to copy"); return }
        NSPasteboard.general.clearContents()
        let done = NSPasteboard.general.setString(copied, forType: .string)
        Announcer.say(!done ? "Could not copy" : selection.length > 0 ? "Copied" : "Line copied")
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return !string.isEmpty }
        return super.validateUserInterfaceItem(item)
    }

    override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool { false }
}

/// A button Tab always reaches, whatever the system keyboard setting, and
/// that works with Return as well as Space.
final class KeyboardButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Return) { performClick(nil) } else { super.keyDown(with: event) }
    }
}

final class HistoryWindowController: NSWindowController, NSTextViewDelegate, NSMenuItemValidation {
    var onHide: (() -> Void)?
    private(set) var history = PhraseHistory()
    private var shown: [Phrase] = []
    private var state = MonitorState.starting

    let textView = HistoryTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 500))
    private let status = NSTextField(wrappingLabelWithString: "")
    private let fix = KeyboardButton()
    private let notice = NSStackView()

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Speech History"
        window.minSize = NSSize(width: 380, height: 280)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        build(in: window)
        window.center()
        window.setFrameAutosaveName("SpeechHistoryDocument")
        show(state: .starting)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Updates

    func add(_ text: String, isNew: Bool) {
        guard isNew else { history.skip(text); return }
        if history.note(text) { refresh() }
    }

    func show(state: MonitorState) {
        self.state = state
        status.stringValue = state.problem ?? ""
        notice.isHidden = state.problem == nil
        switch state {
        case .notPermitted: fix.title = "Open Automation Settings"; fix.isHidden = false
        case .cannotRead: fix.title = "Open VoiceOver Utility"; fix.isHidden = false
        default: fix.isHidden = true
        }
    }

    /// Shows new phrases without moving the caret or losing the selection.
    private func refresh() {
        let selection = textView.selectedRange()
        // Lines dropped from the top move everything else up.
        let firstKept = history.phrases.first?.id
        let dropped = shown.prefix { $0.id != firstKept }.reduce(0) { $0 + $1.text.utf16.count + 1 }
        shown = history.phrases
        textView.string = history.document
        let length = textView.string.utf16.count
        let start = min(max(selection.location - dropped, 0), length)
        let end = min(max(NSMaxRange(selection) - dropped, start), length)
        textView.setSelectedRange(NSRange(location: start, length: end - start))
    }

    // MARK: Actions

    /// Opened with the shortcut: start on the newest line, at the bottom.
    func openAtNewest() {
        let text = textView.string as NSString
        let lastLine = text.range(of: "\n", options: .backwards)
        let start = lastLine.location == NSNotFound ? 0 : NSMaxRange(lastLine)
        textView.setSelectedRange(NSRange(location: start, length: 0))
        textView.scrollRangeToVisible(NSRange(location: start, length: 0))
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(textView)
        let message = state.problem ?? (textView.string.isEmpty ? "Nothing spoken yet" : nil)
        if let message {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Announcer.say(message) }
        }
    }

    @objc func clearHistory(_ sender: Any?) {
        history.clear()
        refresh()
        Announcer.say("History cleared")
    }

    /// Command Delete also deletes typed text. In the Find field it must do that, not clear the history.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard item.action == #selector(clearHistory(_:)) else { return true }
        let typing = window?.firstResponder is NSText && window?.firstResponder !== textView
        return !typing && !textView.string.isEmpty
    }

    @objc private func fixProblem(_ sender: Any?) {
        if state == .notPermitted {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        } else if let utility = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.VoiceOverUtility") {
            NSWorkspace.shared.openApplication(at: utility, configuration: .init())
        }
    }

    /// Escape hides the window. Tab moves on instead of trying to type a tab.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)): onHide?()
        case #selector(NSResponder.insertTab(_:)): window?.selectNextKeyView(nil)
        case #selector(NSResponder.insertBacktab(_:)): window?.selectPreviousKeyView(nil)
        default: return false
        }
        return true
    }

    override func cancelOperation(_ sender: Any?) { onHide?() }

    // MARK: Layout

    private func build(in window: NSWindow) {
        textView.delegate = self
        textView.isRichText = false
        textView.allowsUndo = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.font = .systemFont(ofSize: 16)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.setAccessibilityLabel("Speech history")
        // Long phrases don't wrap, so one press of an arrow key is one phrase.
        let unlimited = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.maxSize = unlimited
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = unlimited

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .noBorder
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)

        fix.bezelStyle = .rounded
        fix.target = self
        fix.action = #selector(fixProblem(_:))
        notice.setViews([status, fix], in: .leading)
        notice.orientation = .vertical
        notice.alignment = .leading
        notice.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        notice.detachesHiddenViews = true

        let stack = NSStackView(views: [notice, scroll])
        stack.orientation = .vertical
        stack.spacing = 0
        window.contentView = stack
        NSLayoutConstraint.activate([
            notice.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        window.initialFirstResponder = textView
    }
}
