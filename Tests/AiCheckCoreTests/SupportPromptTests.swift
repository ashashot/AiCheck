import Testing
@testable import AiCheckCore

struct SupportPromptTests {
    @Test func asksOnlyAfterEnoughCorrections() {
        #expect(!SupportPrompt.isDue(corrections: 0, wasShown: false, isFirstLaunch: false))
        #expect(!SupportPrompt.isDue(corrections: SupportPrompt.threshold - 1, wasShown: false, isFirstLaunch: false))
        #expect(SupportPrompt.isDue(corrections: SupportPrompt.threshold, wasShown: false, isFirstLaunch: false))
    }

    @Test func neverAsksTwiceOrOnFirstLaunch() {
        #expect(!SupportPrompt.isDue(corrections: 500, wasShown: true, isFirstLaunch: false))
        #expect(!SupportPrompt.isDue(corrections: 500, wasShown: false, isFirstLaunch: true))
    }
}
