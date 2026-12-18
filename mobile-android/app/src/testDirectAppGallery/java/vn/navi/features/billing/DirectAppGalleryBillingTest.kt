package vn.navi.features.billing

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import vn.navi.features.errors.ErrorCatalog

class DirectAppGalleryBillingTest {

    private lateinit var catalog: ErrorCatalog

    @Before
    fun setUp() {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        catalog = stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
    }

    @Test
    fun exposesAppGalleryAndDirectQrChannelsAlongsideNonIapTrial() = runTest {
        val provider = DirectAppGalleryBillingProvider(catalog = catalog)
        assertEquals("directAppGallery", provider.flavorName)
        assertTrue(provider.supportsExternalCheckout)
        assertTrue(provider.allowedChannels.contains(BillingChannel.NON_IAP_TRIAL))
        assertTrue(provider.allowedChannels.contains(BillingChannel.APPGALLERY_IAP))
        assertTrue(provider.allowedChannels.contains(BillingChannel.DIRECT_BANK_QR))
        assertFalse(provider.allowedChannels.contains(BillingChannel.GOOGLE_PLAY_IAP))

        val state = provider.loadOfferings()
        assertTrue(state.trialAvailable)
        assertFalse(state.playIntegrityRequired)
        assertTrue(state.offerings.size >= 2)
        assertTrue(state.offerings.all { it.titleVi.isNotBlank() && it.priceLabelVi.isNotBlank() })
    }
}
