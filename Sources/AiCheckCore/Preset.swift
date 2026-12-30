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

    var task: String {
        switch self {
        case .fix:
            """
            Correct spelling, grammar, punctuation, capitalization and typos. \
            Change nothing else: keep the author's words, word order, tone and style wherever they are not wrong.
            """
        case .friendly:
            """
            Correct all errors and rewrite the text in a warm, friendly, natural tone, the way one would write \
            to a colleague one likes. Keep the meaning and roughly the same length. Add no new facts, greetings or emoji.
            """
        case .professional:
            """
            Correct all errors and rewrite the text in a clear, polite, professional tone suitable for business \
            correspondence. Keep the meaning and roughly the same length. Add no new facts, greetings or signatures.
            """
        }
    }
}
