package vn.navi.features.diagnostics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import vn.navi.features.errors.ErrorCatalog

class OemDiagnosticsWizardTest {

    private lateinit var catalog: ErrorCatalog

    @Before
    fun setUp() {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        catalog = stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
    }

    @Test
    fun classifiesAllFiveTargetOemsAndResolvesDeepIntentTargets() {
        assertEquals(OemProfile.HYPER_OS, OemDiagnosticsWizard.detectProfile("Xiaomi", "Redmi"))
        assertEquals(OemProfile.HYPER_OS, OemDiagnosticsWizard.detectProfile("Xiaomi", "POCO"))
        assertEquals(OemProfile.ONE_UI, OemDiagnosticsWizard.detectProfile("samsung", "samsung"))
        assertEquals(OemProfile.COLOR_OS, OemDiagnosticsWizard.detectProfile("OPPO", "OPPO"))
        assertEquals(OemProfile.COLOR_OS, OemDiagnosticsWizard.detectProfile("OnePlus", "OnePlus"))
        assertEquals(OemProfile.ORIGIN_OS, OemDiagnosticsWizard.detectProfile("vivo", "iQOO"))
        assertEquals(OemProfile.EMUI, OemDiagnosticsWizard.detectProfile("HUAWEI", "HUAWEI"))
        assertEquals(OemProfile.STOCK_ANDROID, OemDiagnosticsWizard.detectProfile("Google", "google"))

        listOf(OemProfile.HYPER_OS, OemProfile.ONE_UI, OemProfile.COLOR_OS, OemProfile.ORIGIN_OS, OemProfile.EMUI)
            .forEach { profile ->
                assertTrue("Expected deep intent targets for $profile", OemDeepIntentResolver.candidateTargets(profile).isNotEmpty())
            }
    }

    @Test
    fun surfacesOemAssociatedLaunchErrorAndLocalizedVietnameseSteps() {
        val wizard = OemDiagnosticsWizard(OemProfile.COLOR_OS, catalog)
        assertTrue(wizard.state.requiresAssociatedLaunch)
        assertEquals("OEM_ASSOCIATED_LAUNCH_DENIED", wizard.state.blockingError?.code)
        assertFalse(wizard.state.isReady)
        assertTrue(wizard.state.stepsVi.size >= 2)
        val upperSnakeRe = Regex("\\b[A-Z]{2,}_[A-Z0-9_]+\\b")
        wizard.state.stepsVi.forEach { step ->
            assertFalse("No UPPER_SNAKE_CASE in UI: $step", upperSnakeRe.containsMatchIn(step.titleVi))
            assertFalse("No UPPER_SNAKE_CASE in UI: $step", upperSnakeRe.containsMatchIn(step.detailVi))
        }

        wizard.updateChecklist(
            locationGranted = true,
            notificationAccessGranted = true,
            batteryUnrestricted = true,
            associatedLaunchAllowed = true,
        )
        assertTrue(wizard.state.isReady)
        assertNull(wizard.state.blockingError)
    }

    @Test
    fun emuiProfileProvidesHuaweiHealthBridgeGuidance() {
        val wizard = OemDiagnosticsWizard(OemProfile.EMUI, catalog)
        assertTrue(wizard.state.stepsVi.any { it.detailVi.contains("Huawei Health") })
    }
}
