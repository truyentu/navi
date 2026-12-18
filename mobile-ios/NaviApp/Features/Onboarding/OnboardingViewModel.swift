import Combine
import CoreGraphics
import Foundation

public enum OnboardingLayoutSpec {
    public static let minTapTargetPt: CGFloat = 44.0
    public static let policySummaryOfflineOnly: Bool = true
    public static let supportsDynamicType200Percent: Bool = true
}

public struct OfflinePolicySection: Identifiable, Equatable, Sendable {
    public let id: String
    public let titleVi: String
    public let bodyVi: String

    public init(id: String, titleVi: String, bodyVi: String) {
        self.id = id
        self.titleVi = titleVi
        self.bodyVi = bodyVi
    }
}

public enum OfflinePolicyDocument {
    public static let version = "1.0.0-offline"
    public static let headlineVi = "Điều khoản & Quyền riêng tư (Bản ngoại tuyến)"
    public static let summarySections: [OfflinePolicySection] = [
        OfflinePolicySection(
            id: "local-processing",
            titleVi: "1. Dẫn đường & cảnh báo xử lý cục bộ",
            bodyVi: "Tọa độ GPS, cảm biến áp suất và cảnh báo biển báo được xử lý trực tiếp trên máy và tự động chuyển bản đồ ngoại tuyến khi mất sóng."
        ),
        OfflinePolicySection(
            id: "zero-blocker-trial",
            titleVi: "2. Trải nghiệm ngay không cần chờ mạng",
            bodyVi: "Bạn có thể đồng ý điều khoản ngay cả ở Chế độ Máy bay và bắt đầu dùng thử đầy đủ trong 7 ngày mà không cần gắn thẻ thanh toán trước."
        ),
        OfflinePolicySection(
            id: "offline-watch",
            titleVi: "3. Đồng bộ đồng hồ độc lập ngoại tuyến",
            bodyVi: "Cài đặt, cập nhật và gỡ ứng dụng hiển thị trên đồng hồ thực hiện hoàn toàn ngoại tuyến giữa điện thoại và cổ tay của bạn."
        ),
    ]
}

public protocol OnboardingPersistence: AnyObject {
    var hasAcceptedOnboarding: Bool { get set }
}

public final class InMemoryOnboardingStore: OnboardingPersistence {
    public var hasAcceptedOnboarding: Bool

    public init(hasAcceptedOnboarding: Bool = false) {
        self.hasAcceptedOnboarding = hasAcceptedOnboarding
    }
}

public final class UserDefaultsOnboardingStore: OnboardingPersistence {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "vn.navi.onboarding.accepted.v1") {
        self.defaults = defaults
        self.key = key
    }

    public var hasAcceptedOnboarding: Bool {
        get { defaults.bool(forKey: key) }
        set { defaults.set(newValue, forKey: key) }
    }
}

@MainActor
public final class OnboardingViewModel: ObservableObject {
    @Published public var isPolicyAccepted: Bool
    @Published public var isPolicySheetPresented: Bool = false
    @Published public private(set) var isCompleted: Bool
    @Published public var isOfflineMode: Bool

    public let policySections: [OfflinePolicySection] = OfflinePolicyDocument.summarySections
    private let store: OnboardingPersistence

    public var canContinue: Bool { isPolicyAccepted }

    public init(store: OnboardingPersistence = InMemoryOnboardingStore(), isOfflineMode: Bool = false) {
        self.store = store
        self.isCompleted = store.hasAcceptedOnboarding
        self.isPolicyAccepted = store.hasAcceptedOnboarding
        self.isOfflineMode = isOfflineMode
    }

    public func togglePolicyAcceptance() {
        isPolicyAccepted.toggle()
    }

    public func openOfflinePolicySheet() {
        isPolicySheetPresented = true
    }

    @discardableResult
    public func completeOnboarding() -> Bool {
        guard isPolicyAccepted else { return false }
        store.hasAcceptedOnboarding = true
        isCompleted = true
        return true
    }
}
