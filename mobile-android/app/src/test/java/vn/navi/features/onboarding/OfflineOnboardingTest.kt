package vn.navi.features.onboarding

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OfflineOnboardingTest {

    @Test
    fun embedsOfflinePolicySummaryAndRequiresOfflineConsentBeforeCompletion() {
        val controller = OnboardingController(isOffline = true)
        assertTrue(OnboardingController.OFFLINE_POLICY_SUMMARY_VI.isNotBlank())
        assertFalse(OnboardingController.OFFLINE_POLICY_SUMMARY_VI.contains("http://"))
        assertFalse(OnboardingController.OFFLINE_POLICY_SUMMARY_VI.contains("https://"))

        assertFalse(controller.state.policyAccepted)
        controller.advance()
        assertEquals(OnboardingStep.WELCOME, controller.state.step)
        assertFalse(controller.state.completed)

        controller.togglePolicySummary()
        assertTrue(controller.state.policySummaryExpanded)

        controller.setPolicyAccepted(true)
        assertTrue(controller.state.policyAccepted)
        controller.advance()
        assertEquals(OnboardingStep.WATCH_SELECTION, controller.state.step)
    }

    @Test
    fun completesOnboardingInAirplaneModeWithoutNetworkOrPlayIntegrity() {
        val controller = OnboardingController(isOffline = true)
        assertTrue(controller.state.isOfflineBannerVisible)
        assertFalse(controller.state.playIntegrityRequired)
        assertEquals(0, controller.state.networkCallsAttempted)

        controller.setPolicyAccepted(true)
        controller.advance()
        assertEquals(OnboardingStep.WATCH_SELECTION, controller.state.step)
        controller.selectWatchMode(WatchChoice.SKIP_FOR_NOW)
        controller.advance()
        assertEquals(OnboardingStep.PERMISSIONS_PREVIEW, controller.state.step)
        controller.completeOfflineReady()

        val done = controller.state
        assertEquals(OnboardingStep.COMPLETED, done.step)
        assertTrue(done.completed)
        assertTrue(done.trialUnlockedOffline)
        assertEquals(0, done.networkCallsAttempted)
        assertFalse(done.playIntegrityRequired)
    }

    @Test
    fun allowsOneTapSkipToMapAfterOfflinePolicyConsent() {
        val controller = OnboardingController(isOffline = true)
        controller.skipToMap()
        assertFalse(controller.state.completed)

        controller.setPolicyAccepted(true)
        controller.skipToMap()
        assertTrue(controller.state.completed)
        assertEquals(OnboardingStep.COMPLETED, controller.state.step)
        assertTrue(controller.state.trialUnlockedOffline)
        assertEquals(0, controller.state.networkCallsAttempted)
    }

    @Test
    fun enforcesMinimum48DpTouchTargetsAndSeparatedPolicyControlsAt100And200Percent() {
        val spec100 = OnboardingLayoutSpec.forFontScale(1.0f)
        val spec200 = OnboardingLayoutSpec.forFontScale(2.0f)

        assertTrue(spec100.minTouchTargetDp >= 48)
        assertTrue(spec100.policyCheckboxMinSizeDp >= 48)
        assertTrue(spec100.policyLinkSeparatedFromCheckbox)
        assertTrue(spec100.primaryActionMinHeightDp >= 48)
        assertTrue(spec100.secondaryActionMinHeightDp >= 48)
        assertTrue(spec100.skipActionMinHeightDp >= 48)

        assertTrue(spec200.minTouchTargetDp >= 48)
        assertTrue(spec200.policyCheckboxMinSizeDp >= 48)
        assertTrue(spec200.policyLinkSeparatedFromCheckbox)
        assertTrue(spec200.primaryActionMinHeightDp >= 56)
        assertTrue(spec200.secondaryActionMinHeightDp >= 48)
        assertTrue(spec200.skipActionMinHeightDp >= 48)
        assertTrue(spec200.isScrollable)
        assertTrue(spec200.stackActionButtonsVertically)
        assertTrue(spec200.allowMultiLineLabels)
        assertEquals(Int.MAX_VALUE, spec200.maxLabelLines)
        assertTrue(spec200.contentPaddingDp >= 16)
    }

    @Test
    fun keepsCompactRowActionsAtStandardFontScaleWhileStillScrollable() {
        val spec100 = OnboardingLayoutSpec.forFontScale(1.0f)
        assertTrue(spec100.isScrollable)
        assertFalse(spec100.stackActionButtonsVertically)
        assertEquals(48, spec100.minTouchTargetDp)
    }
}
