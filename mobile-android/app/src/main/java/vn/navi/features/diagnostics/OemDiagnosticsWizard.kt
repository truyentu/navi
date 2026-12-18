package vn.navi.features.diagnostics

import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

enum class OemProfile(
    val displayNameVi: String,
    val requiresAssociatedLaunch: Boolean,
) {
    HYPER_OS("Xiaomi HyperOS / MIUI", true),
    ONE_UI("Samsung One UI", false),
    COLOR_OS("Oppo ColorOS / Realme / OnePlus", true),
    ORIGIN_OS("Vivo OriginOS / FuntouchOS", true),
    EMUI("Huawei EMUI / HarmonyOS", false),
    STOCK_ANDROID("Android chuẩn", false),
}

data class DiagnosticStep(
    val titleVi: String,
    val detailVi: String,
    val completed: Boolean,
)

data class OemDiagnosticsState(
    val profile: OemProfile,
    val requiresAssociatedLaunch: Boolean,
    val locationGranted: Boolean = false,
    val notificationAccessGranted: Boolean = false,
    val batteryUnrestricted: Boolean = false,
    val associatedLaunchAllowed: Boolean = false,
    val stepsVi: List<DiagnosticStep> = emptyList(),
    val blockingError: LocalizedError? = null,
    val isReady: Boolean = false,
)

class OemDiagnosticsWizard(
    private val profile: OemProfile,
    private val catalog: ErrorCatalog,
) {
    var state: OemDiagnosticsState = buildState(
        locationGranted = false,
        notificationAccessGranted = false,
        batteryUnrestricted = false,
        associatedLaunchAllowed = !profile.requiresAssociatedLaunch,
    )
        private set

    fun updateChecklist(
        locationGranted: Boolean = state.locationGranted,
        notificationAccessGranted: Boolean = state.notificationAccessGranted,
        batteryUnrestricted: Boolean = state.batteryUnrestricted,
        associatedLaunchAllowed: Boolean = state.associatedLaunchAllowed,
    ): OemDiagnosticsState {
        state = buildState(
            locationGranted = locationGranted,
            notificationAccessGranted = notificationAccessGranted,
            batteryUnrestricted = batteryUnrestricted,
            associatedLaunchAllowed = associatedLaunchAllowed,
        )
        return state
    }

    private fun buildState(
        locationGranted: Boolean,
        notificationAccessGranted: Boolean,
        batteryUnrestricted: Boolean,
        associatedLaunchAllowed: Boolean,
    ): OemDiagnosticsState {
        val steps = buildSteps(
            locationGranted,
            notificationAccessGranted,
            batteryUnrestricted,
            associatedLaunchAllowed,
        )
        val assocMissing = profile.requiresAssociatedLaunch && !associatedLaunchAllowed
        val blocking = if (assocMissing) {
            catalog.resolveOrFallback("OEM_ASSOCIATED_LAUNCH_DENIED")
        } else {
            null
        }
        val ready = locationGranted && batteryUnrestricted && (!profile.requiresAssociatedLaunch || associatedLaunchAllowed)
        return OemDiagnosticsState(
            profile = profile,
            requiresAssociatedLaunch = profile.requiresAssociatedLaunch,
            locationGranted = locationGranted,
            notificationAccessGranted = notificationAccessGranted,
            batteryUnrestricted = batteryUnrestricted,
            associatedLaunchAllowed = associatedLaunchAllowed,
            stepsVi = steps,
            blockingError = blocking,
            isReady = ready,
        )
    }

    private fun buildSteps(
        locationGranted: Boolean,
        notificationAccessGranted: Boolean,
        batteryUnrestricted: Boolean,
        associatedLaunchAllowed: Boolean,
    ): List<DiagnosticStep> {
        val base = mutableListOf(
            DiagnosticStep(
                titleVi = "Quyền vị trí chính xác khi dẫn đường",
                detailVi = "Cấp quyền vị trí chính xác để dịch vụ nền đọc tín hiệu vệ tinh và tốc độ ổn định.",
                completed = locationGranted,
            ),
            DiagnosticStep(
                titleVi = "Quyền đọc thông báo (Zalo đến & Gương dẫn đường)",
                detailVi = "Chỉ cần bật nếu muốn báo cuộc gọi Zalo đến trên đồng hồ hoặc bật gương dẫn đường tùy chọn.",
                completed = notificationAccessGranted,
            ),
        )
        val oemStep = when (profile) {
            OemProfile.HYPER_OS -> DiagnosticStep(
                titleVi = "HyperOS: Tự khởi chạy & Không giới hạn pin",
                detailVi = "Mở Cài đặt ứng dụng → Bật Tự khởi chạy nền, chọn Tiết kiệm pin: Không hạn chế, và khóa thẻ Navi trong Đa nhiệm.",
                completed = batteryUnrestricted && associatedLaunchAllowed,
            )
            OemProfile.ONE_UI -> DiagnosticStep(
                titleVi = "One UI: Tắt chế độ ngủ sâu cho Navi",
                detailVi = "Mở Chăm sóc thiết bị → Pin → Giới hạn sử dụng nền → Thêm Navi vào Ứng dụng không bao giờ ngủ và chọn Pin: Không hạn chế.",
                completed = batteryUnrestricted,
            )
            OemProfile.COLOR_OS -> DiagnosticStep(
                titleVi = "ColorOS: Bật Tự khởi chạy & Khởi chạy liên kết",
                detailVi = "Mở Quản lý ứng dụng → Navi & Mi Fitness → Bật Tự khởi chạy, Khởi chạy liên kết và Cho phép hoạt động nền.",
                completed = batteryUnrestricted && associatedLaunchAllowed,
            )
            OemProfile.ORIGIN_OS -> DiagnosticStep(
                titleVi = "OriginOS: Cho phép tiêu thụ pin nền cao",
                detailVi = "Mở Cài đặt → Pin → Quản lý tiêu thụ nền → Bật Cho phép tiêu thụ nền cao, Tự khởi chạy và Khởi chạy liên kết cho Navi.",
                completed = batteryUnrestricted && associatedLaunchAllowed,
            )
            OemProfile.EMUI -> DiagnosticStep(
                titleVi = "EMUI: Quản lý thủ công cho Navi & Huawei Health",
                detailVi = "Mở Cài đặt → Pin → Khởi chạy ứng dụng → Tắt Quản lý tự động và bật đủ 3 mục (Tự chạy, Chạy thứ cấp, Chạy nền) cho Navi và Huawei Health.",
                completed = batteryUnrestricted,
            )
            OemProfile.STOCK_ANDROID -> DiagnosticStep(
                titleVi = "Pin: Chọn Không hạn chế cho dịch vụ dẫn đường",
                detailVi = "Mở Thông tin ứng dụng Navi → Mức sử dụng pin → Chọn Không hạn chế.",
                completed = batteryUnrestricted,
            )
        }
        base.add(oemStep)
        return base
    }

    companion object {
        fun detectProfile(manufacturer: String?, brand: String?): OemProfile {
            val key = "${manufacturer.orEmpty()} ${brand.orEmpty()}".lowercase()
            return when {
                key.contains("xiaomi") || key.contains("redmi") || key.contains("poco") -> OemProfile.HYPER_OS
                key.contains("samsung") -> OemProfile.ONE_UI
                key.contains("oppo") || key.contains("realme") || key.contains("oneplus") -> OemProfile.COLOR_OS
                key.contains("vivo") || key.contains("iqoo") -> OemProfile.ORIGIN_OS
                key.contains("huawei") || key.contains("honor") -> OemProfile.EMUI
                else -> OemProfile.STOCK_ANDROID
            }
        }
    }
}
