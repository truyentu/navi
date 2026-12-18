package vn.navi.features.billing

import android.content.Context
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.QueryProductDetailsParams
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import vn.navi.features.errors.ErrorCatalog

sealed class PlayPriceResult {
    data class Success(val offerings: List<BillingOffering>) : PlayPriceResult()
    data object Restricted : PlayPriceResult()
    data object NonGmsUnavailable : PlayPriceResult()
    data object Timeout : PlayPriceResult()
    data object TransientError : PlayPriceResult()
}

interface PlayBillingGateway {
    suspend fun isGmsAvailable(): Boolean
    suspend fun queryPrices(): PlayPriceResult
}

class AndroidPlayBillingGateway(
    private val context: Context,
) : PlayBillingGateway {
    override suspend fun isGmsAvailable(): Boolean = withContext(Dispatchers.IO) {
        try {
            val pm = context.packageManager
            val vending = pm.getPackageInfo("com.android.vending", 0)
            val gms = pm.getPackageInfo("com.google.android.gms", 0)
            vending.applicationInfo?.enabled == true && gms.applicationInfo?.enabled == true
        } catch (_: Exception) {
            false
        }
    }

    override suspend fun queryPrices(): PlayPriceResult = suspendCancellableCoroutine { cont ->
        val settled = AtomicBoolean(false)
        val client = BillingClient.newBuilder(context)
            .setListener { _, _ -> }
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .build()

        fun finish(result: PlayPriceResult) {
            if (settled.compareAndSet(false, true)) {
                runCatching { client.endConnection() }
                if (cont.isActive) cont.resume(result)
            }
        }

        cont.invokeOnCancellation {
            settled.set(true)
            runCatching { client.endConnection() }
        }

        client.startConnection(object : BillingClientStateListener {
            @Suppress("DEPRECATION")
            override fun onBillingSetupFinished(result: BillingResult) {
                when (result.responseCode) {
                    BillingClient.BillingResponseCode.OK -> queryProductCatalog(client, ::finish)
                    BillingClient.BillingResponseCode.FEATURE_NOT_SUPPORTED -> finish(PlayPriceResult.Restricted)
                    BillingClient.BillingResponseCode.BILLING_UNAVAILABLE -> finish(PlayPriceResult.NonGmsUnavailable)
                    BillingClient.BillingResponseCode.SERVICE_TIMEOUT -> finish(PlayPriceResult.Timeout)
                    else -> finish(PlayPriceResult.TransientError)
                }
            }

            override fun onBillingServiceDisconnected() {
                finish(PlayPriceResult.TransientError)
            }
        })
    }

    @Suppress("DEPRECATION")
    private fun queryProductCatalog(client: BillingClient, finish: (PlayPriceResult) -> Unit) {
        val product = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(PLAY_SKU_MONTHLY)
            .setProductType(BillingClient.ProductType.SUBS)
            .build()
        val params = QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(product))
            .build()
        client.queryProductDetailsAsync(params) { res, detailsList ->
            when (res.responseCode) {
                BillingClient.BillingResponseCode.OK -> {
                    val mapped = detailsList.map { d ->
                        val price = d.subscriptionOfferDetails
                            ?.firstOrNull()?.pricingPhases?.pricingPhaseList?.firstOrNull()?.formattedPrice
                            ?: "Qua Google Play"
                        BillingOffering(
                            id = d.productId,
                            channel = BillingChannel.GOOGLE_PLAY_IAP,
                            titleVi = d.name.ifBlank { "Navi Pro Hàng Tháng" },
                            subtitleVi = d.description.ifBlank { "Dẫn đường đồng hồ & cảnh báo tốc độ qua Google Play" },
                            priceLabelVi = price,
                        )
                    }
                    finish(PlayPriceResult.Success(mapped.ifEmpty { DEFAULT_PLAY_OFFERINGS }))
                }
                BillingClient.BillingResponseCode.FEATURE_NOT_SUPPORTED -> finish(PlayPriceResult.Restricted)
                BillingClient.BillingResponseCode.BILLING_UNAVAILABLE -> finish(PlayPriceResult.NonGmsUnavailable)
                BillingClient.BillingResponseCode.SERVICE_TIMEOUT -> finish(PlayPriceResult.Timeout)
                else -> finish(PlayPriceResult.TransientError)
            }
        }
    }

    companion object {
        private const val PLAY_SKU_MONTHLY = "navi_pro_monthly_play"
        private val DEFAULT_PLAY_OFFERINGS = listOf(
            BillingOffering(
                id = PLAY_SKU_MONTHLY,
                channel = BillingChannel.GOOGLE_PLAY_IAP,
                titleVi = "Navi Pro Hàng Tháng",
                subtitleVi = "Dẫn đường đồng hồ & cảnh báo tốc độ qua Google Play",
                priceLabelVi = "Qua Google Play",
            ),
        )
    }
}

class PlayStoreBillingProvider(
    private val gateway: PlayBillingGateway,
    private val catalog: ErrorCatalog,
) : BillingProvider {

    override val flavorName: String = "playStore"
    override val supportsExternalCheckout: Boolean = false
    override val allowedChannels: Set<BillingChannel> = setOf(
        BillingChannel.NON_IAP_TRIAL,
        BillingChannel.GOOGLE_PLAY_IAP,
    )

    override suspend fun loadOfferings(): BillingUiState {
        val hasGms = withTimeoutOrNull(NON_GMS_DETECT_TIMEOUT_MS) {
            try {
                gateway.isGmsAvailable()
            } catch (ce: CancellationException) {
                throw ce
            } catch (_: Exception) {
                false
            }
        } ?: false
        if (!hasGms) {
            return errorState("BILLING_NON_GMS_DEVICE", isNonGms = true)
        }

        val priceResult = withTimeoutOrNull(PRICE_TIMEOUT_MS) {
            try {
                gateway.queryPrices()
            } catch (ce: CancellationException) {
                throw ce
            } catch (_: Exception) {
                PlayPriceResult.TransientError
            }
        } ?: return errorState("BILLING_PLAY_PRICE_TIMEOUT", isNonGms = false)

        return when (priceResult) {
            is PlayPriceResult.Success -> BillingUiState(
                flavorName = flavorName,
                offerings = priceResult.offerings.filter { it.channel == BillingChannel.GOOGLE_PLAY_IAP },
                trialAvailable = true,
                playIntegrityRequired = false,
                isNonGmsDevice = false,
                supportsExternalCheckout = false,
                error = null,
            )
            PlayPriceResult.Restricted -> errorState("BILLING_IAP_RESTRICTED", isNonGms = false)
            PlayPriceResult.NonGmsUnavailable -> errorState("BILLING_NON_GMS_DEVICE", isNonGms = true)
            PlayPriceResult.Timeout -> errorState("BILLING_PLAY_PRICE_TIMEOUT", isNonGms = false)
            PlayPriceResult.TransientError -> errorState("NET_TLS_OR_HTTP_ERROR", isNonGms = false)
        }
    }

    private fun errorState(code: String, isNonGms: Boolean): BillingUiState = BillingUiState(
        flavorName = flavorName,
        offerings = emptyList(),
        trialAvailable = true,
        playIntegrityRequired = false,
        isNonGmsDevice = isNonGms,
        supportsExternalCheckout = false,
        error = catalog.resolveOrFallback(code),
    )

    companion object {
        const val PRICE_TIMEOUT_MS = 8_000L
        const val NON_GMS_DETECT_TIMEOUT_MS = 1_000L
    }
}

object FlavorBillingFactory {
    fun create(context: Context, catalog: ErrorCatalog): BillingProvider =
        PlayStoreBillingProvider(AndroidPlayBillingGateway(context), catalog)
}
