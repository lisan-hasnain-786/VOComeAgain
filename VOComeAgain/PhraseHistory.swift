import Foundation

struct Phrase: Identifiable, Equatable {
    let id: Int
    let text: String
}

/// What VoiceOver has said, oldest first, one line each. Kept in memory only.
struct PhraseHistory {
    private(set) var phrases: [Phrase] = []
    let limit: Int
    private var lastSeen: String?
    private var nextID = 0

    init(limit: Int = 500) { self.limit = limit }

    /// VoiceOver only reports its latest phrase, so the same text again means
    /// nothing new was said. Returns true if the phrase was added.
    @discardableResult
    mutating func note(_ raw: String) -> Bool {
        guard raw != lastSeen else { return false }
        lastSeen = raw
        let text = raw.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !Self.isTypedLetter(text) else { return false }
        phrases.append(Phrase(id: nextID, text: text))
        nextID += 1
        if phrases.count > limit { phrases.removeFirst(phrases.count - limit) }
        return true
    }

    /// Hearing each letter as you type would push everything else out.
    /// Single digits stay, since they can be an answer.
    private static func isTypedLetter(_ text: String) -> Bool {
        text.count == 1 && text.first!.isLetter
    }

    /// Remember a phrase without adding it. Used after a pause, so speech
    /// from the pause is not added.
    mutating func skip(_ raw: String) { lastSeen = raw }

    mutating func clear() { phrases = [] }

    var document: String { phrases.map(\.text).joined(separator: "\n") }
}
