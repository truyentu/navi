package vn.navi.features.billing

import vn.navi.features.errors.LocalizedError

enum class BillingChannel {
    NON_IAP_TRIAL,
    GOOGLE_PLAY_IAP,
    APPGALLERY_IAP,
    DIRECT_BANK_QR,
}

data class BillingOffering(
    val id: String,
    val channel: BillingChannel,
    val titleVi: String,
    val subtitleVi: String,
    val priceLabelVi: String,
)

data class BillingUiState(
    val flavorName: String,
    val offerings: List<BillingOffering> = emptyList(),
    val trialAvailable: Boolean = true,
    val trialActive: Boolean = false,
    val trialExpiresAt: String? = null,
    val playIntegrityRequired: Boolean = false,
    val isNonGmsDevice: Boolean = false,
    val supportsExternalCheckout: Boolean = false,
    val error: LocalizedError? = null,
)

interface BillingProvider {
    val flavorName: String
    val supportsExternalCheckout: Boolean
    val allowedChannels: Set<BillingChannel>
    suspend fun loadOfferings(): BillingUiState
}
