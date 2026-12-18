package vn.navi.features.onboarding

enum class OnboardingStep {
    WELCOME,
    WATCH_SELECTION,
    PERMISSIONS_PREVIEW,
    COMPLETED,
}

enum class WatchChoice {
    XIAOMI_BAND,
    HUAWEI_FIT,
    SKIP_FOR_NOW,
}

data class OnboardingUiState(
    val step: OnboardingStep = OnboardingStep.WELCOME,
    val isOffline: Boolean = false,
    val isOfflineBannerVisible: Boolean = isOffline,
    val policyAccepted: Boolean = false,
    val policySummaryExpanded: Boolean = false,
    val selectedWatch: WatchChoice = WatchChoice.SKIP_FOR_NOW,
    val completed: Boolean = false,
    val trialUnlockedOffline: Boolean = false,
    val playIntegrityRequired: Boolean = false,
    val networkCallsAttempted: Int = 0,
)

data class OnboardingLayoutSpec(
    val fontScale: Float,
    val minTouchTargetDp: Int,
    val policyCheckboxMinSizeDp: Int,
    val policyLinkSeparatedFromCheckbox: Boolean,
    val primaryActionMinHeightDp: Int,
    val secondaryActionMinHeightDp: Int,
    val skipActionMinHeightDp: Int,
    val isScrollable: Boolean,
    val stackActionButtonsVertically: Boolean,
    val allowMultiLineLabels: Boolean,
    val maxLabelLines: Int,
    val contentPaddingDp: Int,
) {
    companion object {
        const val MIN_TOUCH_TARGET_DP = 48
        private const val LARGE_FONT_STACK_THRESHOLD = 1.5f

        fun forFontScale(fontScale: Float): OnboardingLayoutSpec {
            val safeScale = fontScale.coerceAtLeast(1.0f)
            val largeText = safeScale >= LARGE_FONT_STACK_THRESHOLD
            return OnboardingLayoutSpec(
                fontScale = safeScale,
                minTouchTargetDp = MIN_TOUCH_TARGET_DP,
                policyCheckboxMinSizeDp = MIN_TOUCH_TARGET_DP,
                policyLinkSeparatedFromCheckbox = true,
                primaryActionMinHeightDp = if (largeText) 56 else MIN_TOUCH_TARGET_DP,
                secondaryActionMinHeightDp = MIN_TOUCH_TARGET_DP,
                skipActionMinHeightDp = MIN_TOUCH_TARGET_DP,
                isScrollable = true,
                stackActionButtonsVertically = largeText,
                allowMultiLineLabels = true,
                maxLabelLines = Int.MAX_VALUE,
                contentPaddingDp = 16,
            )
        }
    }
}

class OnboardingController(isOffline: Boolean = false) {
    var state: OnboardingUiState = OnboardingUiState(
        step = OnboardingStep.WELCOME,
        isOffline = isOffline,
        isOfflineBannerVisible = isOffline,
    )
        private set

    fun setOffline(offline: Boolean) {
        state = state.copy(isOffline = offline, isOfflineBannerVisible = offline)
    }

    fun setPolicyAccepted(accepted: Boolean) {
        state = state.copy(policyAccepted = accepted)
    }

    fun togglePolicySummary() {
        state = state.copy(policySummaryExpanded = !state.policySummaryExpanded)
    }

    fun selectWatchMode(choice: WatchChoice) {
        state = state.copy(selectedWatch = choice)
    }

    fun advance() {
        if (!state.policyAccepted) return
        val next = when (state.step) {
            OnboardingStep.WELCOME -> OnboardingStep.WATCH_SELECTION
            OnboardingStep.WATCH_SELECTION -> OnboardingStep.PERMISSIONS_PREVIEW
            OnboardingStep.PERMISSIONS_PREVIEW -> OnboardingStep.COMPLETED
            OnboardingStep.COMPLETED -> OnboardingStep.COMPLETED
        }
        state = if (next == OnboardingStep.COMPLETED) {
            state.copy(step = next, completed = true, trialUnlockedOffline = true)
        } else {
            state.copy(step = next)
        }
    }

    fun back() {
        val prev = when (state.step) {
            OnboardingStep.WELCOME -> OnboardingStep.WELCOME
            OnboardingStep.WATCH_SELECTION -> OnboardingStep.WELCOME
            OnboardingStep.PERMISSIONS_PREVIEW -> OnboardingStep.WATCH_SELECTION
            OnboardingStep.COMPLETED -> OnboardingStep.PERMISSIONS_PREVIEW
        }
        state = state.copy(step = prev, completed = false)
    }

    fun completeOfflineReady() {
        if (!state.policyAccepted) return
        state = state.copy(
            step = OnboardingStep.COMPLETED,
            completed = true,
            trialUnlockedOffline = true,
        )
    }

    fun skipToMap() {
        completeOfflineReady()
    }

    companion object {
        const val OFFLINE_POLICY_SUMMARY_VI: String =
            "Tóm tắt Điều khoản & Chính sách (100% Ngoại tuyến): " +
                "1. Vị trí GPS chỉ phục vụ dẫn đường và cảnh báo tốc độ, không bán dữ liệu cá nhân. " +
                "2. Thông báo dẫn đường gửi sang đồng hồ chạy hoàn toàn cục bộ qua Bluetooth. " +
                "3. Người lái chịu trách nhiệm tuân thủ biển báo và Luật Giao thông đường bộ."
    }
}
