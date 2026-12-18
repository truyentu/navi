package vn.navi.features.errors

import java.net.SocketTimeoutException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.core.mock.NaviError
import vn.navi.data.ApiException

class ErrorCatalogTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json")) {
            "error_catalog.json must be wired from contracts/errors/"
        }
        return stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
    }

    @Test
    fun loadsAll31EntriesFromFrozenContract() {
        val catalog = loadCatalog()
        assertEquals("1.0.0", catalog.schemaVersion)
        assertEquals("vi-VN", catalog.locale)
        assertEquals(31, catalog.size)

        val expectedCodes = setOf(
            "ROUTE_NO_PATH", "ROUTE_OFFLINE_FALLBACK",
            "NET_SERVER_ERROR", "NET_RATE_LIMITED", "NET_TIMEOUT", "NET_TLS_OR_HTTP_ERROR",
            "SEARCH_RATE_LIMITED", "SEARCH_OFFLINE_FALLBACK",
            "BLE_INSTALL_PREPARE_TIMEOUT", "BLE_AUTH_KEY_REJECTED", "BLE_AUTH_KEY_MASKED",
            "BLE_SESSION_HELD_BY_COMPANION", "BLE_QUEUE_FULL", "BLE_LINK_LOST", "INVALID_BLE_INPUT",
            "INVALID_UWP_FRAME", "INVALID_DEVICE_PROFILE", "WATCH_APP_OUTDATED",
            "WATCH_STORAGE_LOW", "WATCH_BATTERY_LOW", "WATCH_MAP_RENDER_ERROR",
            "WATCH_UNINSTALL_FAILED", "HUAWEI_WE_ERROR", "HUAWEI_UPDATING_STUCK",
            "OEM_ASSOCIATED_LAUNCH_DENIED",
            "BILLING_IAP_RESTRICTED", "BILLING_PLAY_PRICE_TIMEOUT", "BILLING_NON_GMS_DEVICE",
            "AUTH_SESSION_EXPIRED", "OFFLINE_PACK_CORRUPT", "GNSS_SIGNAL_WEAK",
        )
        assertEquals(expectedCodes, catalog.codes)
        for (code in expectedCodes) {
            val entry = catalog.byCode(code)
            assertNotNull("Missing entry for $code", entry)
            assertTrue("Blank titleVi for $code", entry!!.titleVi.isNotBlank())
            assertTrue("Blank messageVi for $code", entry.messageVi.isNotBlank())
            assertTrue("Blank actionVi for $code", entry.actionVi.isNotBlank())
            assertTrue("Blank ctaVi for $code", entry.ctaVi.isNotBlank())
        }
    }

    @Test
    fun mapsAll17UniFfiNaviErrorsToExactCatalogEntries() {
        val catalog = loadCatalog()
        val mapping = listOf(
            NaviError.RouteNoPath() to "ROUTE_NO_PATH",
            NaviError.NetServerError() to "NET_SERVER_ERROR",
            NaviError.NetRateLimited() to "NET_RATE_LIMITED",
            NaviError.NetTimeout() to "NET_TIMEOUT",
            NaviError.NetTlsOrHttpError() to "NET_TLS_OR_HTTP_ERROR",
            NaviError.BleAuthKeyRejected() to "BLE_AUTH_KEY_REJECTED",
            NaviError.BleAuthKeyMasked() to "BLE_AUTH_KEY_MASKED",
            NaviError.BleSessionHeldByCompanion() to "BLE_SESSION_HELD_BY_COMPANION",
            NaviError.BleQueueFull() to "BLE_QUEUE_FULL",
            NaviError.BleInstallPrepareTimeout() to "BLE_INSTALL_PREPARE_TIMEOUT",
            NaviError.WatchAppOutdated() to "WATCH_APP_OUTDATED",
            NaviError.WatchMapRenderError() to "WATCH_MAP_RENDER_ERROR",
            NaviError.InvalidUwpFrame() to "INVALID_UWP_FRAME",
            NaviError.InvalidDeviceProfile() to "INVALID_DEVICE_PROFILE",
            NaviError.InvalidBleInput() to "INVALID_BLE_INPUT",
            NaviError.OfflinePackCorrupt() to "OFFLINE_PACK_CORRUPT",
            NaviError.AuthSessionExpired() to "AUTH_SESSION_EXPIRED",
        )
        assertEquals(17, mapping.size)
        for ((err, expectedCode) in mapping) {
            val resolved = catalog.fromNaviError(err)
            assertEquals(expectedCode, resolved.code)
            assertTrue(resolved.titleVi.isNotBlank())
        }
    }

    @Test
    fun mapsSocketTimeoutAndApiExceptionAndNeverExposesRawThrowable() {
        val catalog = loadCatalog()
        assertEquals("NET_TIMEOUT", catalog.fromThrowable(SocketTimeoutException("read timed out")).code)
        val apiEx = ApiException(429, "NET_RATE_LIMITED", retryable = true, fallbackOffline = true)
        assertEquals("NET_RATE_LIMITED", catalog.fromThrowable(apiEx).code)

        val rawEx = IllegalStateException("InternalSocketStackFrame: 0xDEADBEEF raw failure")
        val resolved = catalog.fromThrowable(rawEx)
        assertEquals("NET_TLS_OR_HTTP_ERROR", resolved.code)
        assertFalse(resolved.titleVi.contains("InternalSocketStackFrame"))
        assertFalse(resolved.messageVi.contains("0xDEADBEEF"))
        assertFalse(resolved.actionVi.contains("IllegalStateException"))
    }
}
