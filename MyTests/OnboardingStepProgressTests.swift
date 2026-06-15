import Testing
@testable import My

struct OnboardingStepProgressTests {
    @Test func questionnaireStepsAreNumberedOneThroughEight() {
        #expect(OnboardingStep.totalProgressSteps == 8)
        #expect(OnboardingStep.name.progressIndex == 1)
        #expect(OnboardingStep.relationship.progressIndex == 2)
        #expect(OnboardingStep.personality.progressIndex == 3)
        #expect(OnboardingStep.interests.progressIndex == 4)
        #expect(OnboardingStep.notes.progressIndex == 5)
        #expect(OnboardingStep.style.progressIndex == 6)
        #expect(OnboardingStep.appearance.progressIndex == 7)
        #expect(OnboardingStep.review.progressIndex == 8)
    }

    @Test func nonQuestionnaireStepsHaveNoProgress() {
        #expect(OnboardingStep.ageGate.progressIndex == 0)
        #expect(OnboardingStep.palette.progressIndex == 0)
        #expect(OnboardingStep.generating.progressIndex == 0)
        #expect(OnboardingStep.done.progressIndex == 0)
        #expect(OnboardingStep.notify.progressIndex == 0)
    }
}
