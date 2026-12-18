package vn.navi.features.billing

import android.content.Context
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

class DirectAppGalleryBillingProvider(
    private val catalog: ErrorCatalog,
) : BillingProvider {

    override val flavorName: String = "directAppGallery"
    override val supportsExternalCheckout: Boolean = true
    override val allowedChannels: Set<BillingChannel> = setOf(
        BillingChannel.NON_IAP_TRIAL,
        BillingChannel.APPGALLERY_IAP,
        BillingChannel.DIRECT_BANK_QR,
    )

    override suspend fun loadOfferings(): BillingUiState = BillingUiState(
        flavorName = flavorName,
        offerings = listOf(
            BillingOffering(
                id = "navi_pro_appgallery",
                channel = BillingChannel.APPGALLERY_IAP,
                titleVi = "Navi Pro qua Huawei AppGallery",
                subtitleVi = "Thanh toán trong ứng dụng trên kho AppGallery",
                priceLabelVi = "AppGallery IAP",
            ),
            BillingOffering(
                id = "navi_pro_direct_vietqr",
                channel = BillingChannel.DIRECT_BANK_QR,
                titleVi = "Navi Pro qua VietQR",
                subtitleVi = "Thanh toán chuyển khoản nhanh 24/7 cho bản cài trực tiếp",
                priceLabelVi = "VietQR 24/7",
            ),
        ),
        trialAvailable = true,
        playIntegrityRequired = false,
        isNonGmsDevice = false,
        supportsExternalCheckout = true,
        error = null,
    )

    fun localizeBillingError(code: String): LocalizedError = catalog.resolveOrFallback(code)
}

object FlavorBillingFactory {
    fun create(context: Context, catalog: ErrorCatalog): BillingProvider =
        DirectAppGalleryBillingProvider(catalog)
}
