import Combine
import CoreLocation
import CoreMotion
import Foundation
import NaviCoreStub

public protocol LocationSensorDriverProtocol: AnyObject {
    func start(
        onSample: @escaping @MainActor (SensorSample) -> Void,
        onInvalidFix: @escaping @MainActor () -> Void
    )
    func stop()
}

public final class NativeIOSLocationSensorDriver: LocationSensorDriverProtocol {
    private static let gravityMps2 = 9.80665
    private static let accelWindowSize = 5

    private let stateLock = NSLock()
    private var latestPressureHpa: Float?
    private var accelWindowMps2: [Double] = []
    private var latestAccelVar: Float?
    private var latestGyroNorm: Float?

    private let altimeter = CMAltimeter()
    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "vn.navi.motion.sensors"
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private var backgroundSession: CLBackgroundActivitySession?
    private var serviceSessionHolder: AnyObject?
    private var updateTask: Task<Void, Never>?

    public init() {}

    deinit {
        stop()
    }

    public static func kPaToHpa(_ kPa: Double) -> Float {
        Float(kPa * 10.0)
    }

    public static func rollingVarianceMps2(_ magnitudesMps2: [Double]) -> Float? {
        guard magnitudesMps2.count >= 2 else { return nil }
        let mean = magnitudesMps2.reduce(0, +) / Double(magnitudesMps2.count)
        let variance = magnitudesMps2.reduce(0) { acc, val in
            let diff = val - mean
            return acc + diff * diff
        } / Double(magnitudesMps2.count)
        return Float(variance)
    }

    public static func convertLocation(
        _ location: CLLocation,
        pressureHpa: Float?,
        accelVar: Float?,
        gyroNorm: Float?
    ) -> SensorSample? {
        guard location.horizontalAccuracy >= 0 else { return nil }
        return SensorSample(
            timestampMs: UInt64(max(0, location.timestamp.timeIntervalSince1970 * 1000.0)),
            lat: location.coordinate.latitude,
            lon: location.coordinate.longitude,
            accuracyM: Float(location.horizontalAccuracy),
            dopplerSpeedMps: location.speed >= 0 ? Float(location.speed) : nil,
            bearingDeg: location.course >= 0 ? Float(location.course) : nil,
            accelVar: accelVar,
            gyroNorm: gyroNorm,
            pressureHpa: pressureHpa
        )
    }

    public func start(
        onSample: @escaping @MainActor (SensorSample) -> Void,
        onInvalidFix: @escaping @MainActor () -> Void
    ) {
        stop()
        backgroundSession = CLBackgroundActivitySession()
        if #available(iOS 18.0, *) {
            serviceSessionHolder = CLServiceSession(authorization: .whenInUse)
        }
        startBarometerAndImu()

        updateTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.automotiveNavigation) {
                    if Task.isCancelled { break }
                    guard let self else { break }
                    guard let loc = update.location else {
                        await MainActor.run { onInvalidFix() }
                        continue
                    }
                    if let sample = self.buildSample(from: loc) {
                        await MainActor.run { onSample(sample) }
                    } else {
                        await MainActor.run { onInvalidFix() }
                    }
                }
            } catch {
                // Live updates terminated or cancelled cleanly
            }
        }
    }

    public func stop() {
        updateTask?.cancel()
        updateTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
        if #available(iOS 18.0, *) {
            (serviceSessionHolder as? CLServiceSession)?.invalidate()
        }
        serviceSessionHolder = nil
        altimeter.stopRelativeAltitudeUpdates()
        motionManager.stopDeviceMotionUpdates()
        stateLock.lock()
        latestPressureHpa = nil
        accelWindowMps2.removeAll()
        latestAccelVar = nil
        latestGyroNorm = nil
        stateLock.unlock()
    }

    private func startBarometerAndImu() {
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, let data else { return }
                let hpa = Self.kPaToHpa(data.pressure.doubleValue)
                self.stateLock.lock()
                self.latestPressureHpa = hpa
                self.stateLock.unlock()
            }
        }
        if motionManager.isDeviceMotionAvailable {
            motionManager.deviceMotionUpdateInterval = 0.2
            motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
                guard let self, let motion else { return }
                let a = motion.userAcceleration
                let g = motion.rotationRate
                let magMps2 = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot() * Self.gravityMps2
                let gyroMag = Float((g.x * g.x + g.y * g.y + g.z * g.z).squareRoot())
                self.stateLock.lock()
                self.accelWindowMps2.append(magMps2)
                if self.accelWindowMps2.count > Self.accelWindowSize {
                    self.accelWindowMps2.removeFirst()
                }
                self.latestAccelVar = Self.rollingVarianceMps2(self.accelWindowMps2)
                self.latestGyroNorm = gyroMag
                self.stateLock.unlock()
            }
        }
    }

    private func buildSample(from location: CLLocation) -> SensorSample? {
        stateLock.lock()
        let pressure = latestPressureHpa
        let accel = latestAccelVar
        let gyro = latestGyroNorm
        stateLock.unlock()
        return Self.convertLocation(location, pressureHpa: pressure, accelVar: accel, gyroNorm: gyro)
    }
}

@MainActor
public final class BackgroundLocationService: ObservableObject {
    public static let weakGnssAccuracyThresholdM: Float = 35.0

    @Published public private(set) var isTracking: Bool = false
    @Published public private(set) var sampleCount: Int = 0
    @Published public private(set) var latestSnapshot: TripSnapshot?
    @Published public private(set) var gnssBannerError: LocalizedNaviError?

    private let coreSession: NaviCoreSessionProtocol
    private let driver: LocationSensorDriverProtocol
    private let liveActivity: LiveActivityManaging
    private let voiceNavigator: VietnameseVoiceNavigator
    private let catalog: NaviErrorCatalog

    public init(
        coreSession: NaviCoreSessionProtocol,
        driver: LocationSensorDriverProtocol = NativeIOSLocationSensorDriver(),
        liveActivity: LiveActivityManaging = ActivityKitLiveActivityManager(),
        voiceNavigator: VietnameseVoiceNavigator? = nil,
        catalog: NaviErrorCatalog = .shared
    ) {
        self.coreSession = coreSession
        self.driver = driver
        self.liveActivity = liveActivity
        self.voiceNavigator = voiceNavigator ?? VietnameseVoiceNavigator()
        self.catalog = catalog
    }

    public func startTracking(tripId: UInt16, routeTitle: String) {
        guard !isTracking else { return }
        isTracking = true
        gnssBannerError = nil

        let initialSnap = coreSession.getTripSnapshot()
        latestSnapshot = initialSnap
        liveActivity.start(
            attributes: NaviTripActivityAttributes(tripId: tripId, routeTitle: routeTitle),
            initialState: NaviTripActivityState(snapshot: initialSnap)
        )

        driver.start(
            onSample: { [weak self] sample in self?.handleSensorSample(sample) },
            onInvalidFix: { [weak self] in self?.handleInvalidFix() }
        )
    }

    public func stopTracking() {
        driver.stop()
        liveActivity.end()
        voiceNavigator.stop()
        isTracking = false
        gnssBannerError = nil
    }

    private func handleInvalidFix() {
        guard isTracking else { return }
        gnssBannerError = catalog.resolve(.gnssSignalWeak)
    }

    private func handleSensorSample(_ sample: SensorSample) {
        guard isTracking else { return }
        sampleCount += 1
        coreSession.pushSensorSample(sample: sample)

        if sample.accuracyM > Self.weakGnssAccuracyThresholdM {
            gnssBannerError = catalog.resolve(.gnssSignalWeak)
        } else {
            gnssBannerError = nil
        }

        let snap = coreSession.getTripSnapshot()
        latestSnapshot = snap
        liveActivity.update(state: NaviTripActivityState(snapshot: snap))
        voiceNavigator.announceIfNeeded(snapshot: snap)
    }
}
