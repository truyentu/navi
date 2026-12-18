import Foundation
import SwiftUI
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif
import NaviCoreStub

public struct NaviTripActivityState: Codable, Hashable, Sendable {
    public let maneuverId: UInt8
    public let maneuverDistM: UInt32
    public let streetName: String
    public let speedKph: Int
    public let speedLimitKph: UInt8
    public let etaMin: UInt16
    public let camType: UInt8
    public let camDistM: UInt16
    public let watchDetached: Bool

    public init(
        maneuverId: UInt8, maneuverDistM: UInt32, streetName: String,
        speedKph: Int, speedLimitKph: UInt8, etaMin: UInt16,
        camType: UInt8, camDistM: UInt16, watchDetached: Bool
    ) {
        self.maneuverId = maneuverId; self.maneuverDistM = maneuverDistM; self.streetName = streetName
        self.speedKph = speedKph; self.speedLimitKph = speedLimitKph; self.etaMin = etaMin
        self.camType = camType; self.camDistM = camDistM; self.watchDetached = watchDetached
    }

    public init(snapshot: TripSnapshot) {
        self.maneuverId = snapshot.maneuverId; self.maneuverDistM = snapshot.maneuverDistM
        self.streetName = snapshot.streetName
        self.speedKph = Int((Double(snapshot.speedKphX10) / 10.0).rounded())
        self.speedLimitKph = snapshot.speedLimitKph; self.etaMin = snapshot.etaMin
        self.camType = snapshot.camType; self.camDistM = snapshot.camDistM
        self.watchDetached = snapshot.watchDetached
    }
}

#if canImport(ActivityKit)
public struct NaviTripActivityAttributes: ActivityAttributes, Equatable, Sendable {
    public typealias ContentState = NaviTripActivityState
    public let tripId: UInt16
    public let routeTitle: String

    public init(tripId: UInt16, routeTitle: String) {
        self.tripId = tripId; self.routeTitle = routeTitle
    }
}
#else
public struct NaviTripActivityAttributes: Equatable, Sendable {
    public let tripId: UInt16
    public let routeTitle: String

    public init(tripId: UInt16, routeTitle: String) {
        self.tripId = tripId; self.routeTitle = routeTitle
    }
}
#endif

public protocol LiveActivityManaging: AnyObject {
    func start(attributes: NaviTripActivityAttributes, initialState: NaviTripActivityState)
    func update(state: NaviTripActivityState)
    func end()
}

public final class ActivityKitLiveActivityManager: LiveActivityManaging {
    #if canImport(ActivityKit)
    private var activeActivity: Activity<NaviTripActivityAttributes>?
    private var serialTask: Task<Void, Never>?
    #endif

    public init() {}

    public func start(attributes: NaviTripActivityAttributes, initialState: NaviTripActivityState) {
        #if canImport(ActivityKit)
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: initialState, staleDate: nil)
        activeActivity = try? Activity<NaviTripActivityAttributes>.request(attributes: attributes, content: content)
        #endif
    }

    public func update(state: NaviTripActivityState) {
        #if canImport(ActivityKit)
        guard let activity = activeActivity else { return }
        let previous = serialTask
        let content = ActivityContent(state: state, staleDate: nil)
        serialTask = Task {
            await previous?.value
            await activity.update(content)
        }
        #endif
    }

    public func end() {
        #if canImport(ActivityKit)
        guard let activity = activeActivity else { return }
        activeActivity = nil
        let previous = serialTask
        serialTask = Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }
}

public struct DynamicIslandPreviewView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    public let state: NaviTripActivityState

    public init(state: NaviTripActivityState) { self.state = state }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                Label("\(state.maneuverDistM) m", systemImage: UwpManeuverGuide.sfSymbol(for: state.maneuverId))
                    .font(.headline.monospacedDigit())
                Text("\(state.speedKph)/\(state.speedLimitKph) km/h")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            } else {
                HStack {
                    Label("\(state.maneuverDistM) m", systemImage: UwpManeuverGuide.sfSymbol(for: state.maneuverId))
                        .font(.headline.monospacedDigit())
                    Spacer()
                    Text("\(state.speedKph)/\(state.speedLimitKph) km/h")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }
            Text(state.streetName)
                .font(.subheadline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Text("Còn \(state.etaMin) phút" + (state.camType > 0 && state.camDistM > 0 ? " • Cam \(state.camDistM)m" : ""))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("dynamic_island_preview")
    }
}
