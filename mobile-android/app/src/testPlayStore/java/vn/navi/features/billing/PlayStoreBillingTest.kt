package vn.navi.features.billing

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import vn.navi.features.errors.ErrorCatalog

class PlayStoreBillingTest {

    private lateinit var catalog: ErrorCatalog

    @Before
    fun setUp() {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        catalog = stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun timesOutPlayPriceQueryAtExact8SecondsAndMapsToCatalogCode() = runTest {
        val gateway = object : PlayBillingGateway {
            override suspend fun isGmsAvailable(): Boolean = true
            override suspend fun queryPrices(): PlayPriceResult {
                delay(15_000L)
                return PlayPriceResult.Success(emptyList())
            }
        }
        val provider = PlayStoreBillingProvider(gateway = gateway, catalog = catalog)

        val startVirtMs = testScheduler.currentTime
        val state = provider.loadOfferings()
        val elapsedVirtMs = testScheduler.currentTime - startVirtMs

        assertEquals(8_000L, PlayStoreBillingProvider.PRICE_TIMEOUT_MS)
        assertEquals(8_000L, elapsedVirtMs)
        assertEquals("BILLING_PLAY_PRICE_TIMEOUT", state.error?.code)
        assertFalse(state.isNonGmsDevice)
        assertTrue(state.trialAvailable)
        assertFalse(state.playIntegrityRequired)
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun detectsNonGmsWithin1SecondAndKeepsNonIapTrialUnlocked() = runTest {
        val hangingGms = object : PlayBillingGateway {
            override suspend fun isGmsAvailable(): Boolean {
                delay(5_000L)
                return false
            }
            override suspend fun queryPrices(): PlayPriceResult = PlayPriceResult.Success(emptyList())
        }
        val provider = PlayStoreBillingProvider(gateway = hangingGms, catalog = catalog)

        val startVirtMs = testScheduler.currentTime
        val state = provider.loadOfferings()
        val elapsedVirtMs = testScheduler.currentTime - startVirtMs

        assertEquals(1_000L, PlayStoreBillingProvider.NON_GMS_DETECT_TIMEOUT_MS)
        assertTrue("Non-GMS detection must finish <= 1000ms, got ${elapsedVirtMs}ms", elapsedVirtMs <= 1_000L)
        assertEquals("BILLING_NON_GMS_DEVICE", state.error?.code)
        assertTrue(state.isNonGmsDevice)
        assertTrue(state.trialAvailable)
        assertFalse(state.playIntegrityRequired)
    }

    @Test
    fun separatesTransientNetworkErrorsTimeoutAndRestrictedFromNonGms() = runTest {
        val transient = PlayStoreBillingProvider(
            gateway = object : PlayBillingGateway {
                override suspend fun isGmsAvailable(): Boolean = true
                override suspend fun queryPrices(): PlayPriceResult = PlayPriceResult.TransientError
            },
            catalog = catalog,
        ).loadOfferings()
        assertEquals("NET_TLS_OR_HTTP_ERROR", transient.error?.code)
        assertFalse(transient.isNonGmsDevice)

        val timeout = PlayStoreBillingProvider(
            gateway = object : PlayBillingGateway {
                override suspend fun isGmsAvailable(): Boolean = true
                override suspend fun queryPrices(): PlayPriceResult = PlayPriceResult.Timeout
            },
            catalog = catalog,
        ).loadOfferings()
        assertEquals("BILLING_PLAY_PRICE_TIMEOUT", timeout.error?.code)
        assertFalse(timeout.isNonGmsDevice)

        val restricted = PlayStoreBillingProvider(
            gateway = object : PlayBillingGateway {
                override suspend fun isGmsAvailable(): Boolean = true
                override suspend fun queryPrices(): PlayPriceResult = PlayPriceResult.Restricted
            },
            catalog = catalog,
        ).loadOfferings()
        assertEquals("BILLING_IAP_RESTRICTED", restricted.error?.code)
        assertTrue(restricted.trialAvailable)
    }

    @Test
    fun propagatesCancellationExceptionAndForbidsExternalCheckoutChannels() = runTest {
        val cancelling = PlayStoreBillingProvider(
            gateway = object : PlayBillingGateway {
                override suspend fun isGmsAvailable(): Boolean = throw CancellationException("cancelled")
                override suspend fun queryPrices(): PlayPriceResult = PlayPriceResult.Success(emptyList())
            },
            catalog = catalog,
        )
        try {
            cancelling.loadOfferings()
            fail("CancellationException must propagate")
        } catch (_: CancellationException) {
            // Expected
        }

        assertEquals("playStore", cancelling.flavorName)
        assertFalse(cancelling.supportsExternalCheckout)
        assertEquals(setOf(BillingChannel.NON_IAP_TRIAL, BillingChannel.GOOGLE_PLAY_IAP), cancelling.allowedChannels)
    }
}
