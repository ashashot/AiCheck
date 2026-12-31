/// When to ask for a donation: once, and only after AiCheck has proved useful.
public enum SupportPrompt {
    /// Corrections that stayed in the user's text before AiCheck asks.
    public static let threshold = 10

    public static func isDue(corrections: Int, wasShown: Bool, isFirstLaunch: Bool) -> Bool {
        corrections >= threshold && !wasShown && !isFirstLaunch
    }
}
