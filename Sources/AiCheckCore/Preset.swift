/// How the selected text should be rewritten.
public enum Preset: String, CaseIterable, Identifiable, Sendable {
    case fix
    case friendly
    case professional

    public var id: Self { self }

    public var title: String {
        switch self {
        case .fix: "Fix errors"
        case .friendly: "Friendly"
        case .professional: "Professional"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .fix: "checkmark.circle"
        case .friendly: "face.smiling"
        case .professional: "briefcase"
        }
    }

    public var summary: String {
        switch self {
        case .fix: "Corrects spelling, grammar and punctuation. Your wording stays."
        case .friendly: "Corrects errors and makes the tone warm and natural."
        case .professional: "Corrects errors and makes the tone clear and businesslike."
        }
    }

    /// Whether the wording itself should change, not only the errors.
    var rewrites: Bool { self != .fix }

    var task: String {
        switch self {
        case .fix:
            """
            Correct spelling, grammar, punctuation and typos, and start every sentence with a capital letter. \
            Change nothing else: keep the author's words, word order, tone and style wherever they are not wrong.
            """
        case .friendly:
            """
            Rewrite the text so it sounds like a warm, lively message to a friend or a colleague one likes. \
            Correct all errors, but don't stop there: rephrase the sentences with natural, conversational wording, \
            so the reader notices the friendlier tone at once, even when the original has no errors. \
            Keep every fact, the point of view and who is addressed. Invent no facts, and add no greeting or \
            sign-off that isn't there, and no emoji. Stay close to the original length.
            """
        case .professional:
            """
            Rewrite the text so it reads like polished business correspondence: clear, polite and confident. \
            Correct all errors, but don't stop there: replace colloquial wording and restructure the sentences, \
            so the reader notices the professional tone at once, even when the original has no errors. \
            Keep every fact, the point of view and who is addressed. Invent no facts, and add no greeting or \
            sign-off that isn't there. Avoid bureaucratic clichés. Stay close to the original length.
            """
        }
    }
}
