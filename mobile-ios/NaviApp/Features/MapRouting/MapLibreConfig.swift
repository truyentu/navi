import SwiftUI
import UIKit
#if canImport(MapLibre)
import CoreLocation
import MapLibre
#endif
import NaviCoreStub

public struct MapLibreViewportConfig: Equatable, Sendable {
    public static let maxAllowedLagMultiplier: Double = 0.25
    public static let legacyLagMultiplierToDisable: Double = 1.1

    public let trackingAnimationDurationMultiplier: Double
    public let prefersForwardExtrapolation: Bool
    public let autoDayNightTheme: Bool
    public let styleURLString: String

    public init(
        trackingAnimationDurationMultiplier: Double = 0.20,
        prefersForwardExtrapolation: Bool = true,
        autoDayNightTheme: Bool = true,
        styleURLString: String = "https://tiles.navi.vn/styles/vn-day.json"
    ) {
        self.trackingAnimationDurationMultiplier = min(
            Self.maxAllowedLagMultiplier,
            max(0.0, trackingAnimationDurationMultiplier)
        )
        self.prefersForwardExtrapolation = prefersForwardExtrapolation
        self.autoDayNightTheme = autoDayNightTheme
        self.styleURLString = styleURLString
    }

    public var isLagDisabled: Bool {
        trackingAnimationDurationMultiplier <= Self.maxAllowedLagMultiplier
            && trackingAnimationDurationMultiplier < Self.legacyLagMultiplierToDisable
    }
}

#if canImport(MapLibre)
private struct MapLibreNativeRepresentable: UIViewRepresentable {
    let config: MapLibreViewportConfig
    let selectedCandidate: RouteCandidate?

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero, styleURL: URL(string: config.styleURLString))
        mapView.showsUserLocation = true
        mapView.userTrackingMode = config.prefersForwardExtrapolation ? .followWithCourse : .follow
        mapView.allowsTilting = true
        return mapView
    }

    func updateUIView(_ uiView: MLNMapView, context: Context) {
        let animDuration = config.trackingAnimationDurationMultiplier
        if let first = selectedCandidate?.steps.first?.location {
            let coord = CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)
            let camera = MLNMapCamera(lookingAtCenter: coord, altitude: 1200, pitch: 45, heading: 0)
            uiView.setCamera(camera, withDuration: animDuration, animationTimingFunction: nil)
        }
    }
}
#endif

public struct MapCanvasBridgeView: View {
    public let config: MapLibreViewportConfig
    public let selectedCandidate: RouteCandidate?

    public init(config: MapLibreViewportConfig, selectedCandidate: RouteCandidate?) {
        self.config = config
        self.selectedCandidate = selectedCandidate
    }

    public var body: some View {
        #if canImport(MapLibre)
        MapLibreNativeRepresentable(config: config, selectedCandidate: selectedCandidate)
            .frame(maxWidth: .infinity, minHeight: 180)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("maplibre_canvas_bridge")
        #else
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("MapLibre Native", systemImage: "map.fill")
                    .font(.headline)
                Spacer()
                Text(String(format: "Anim %.2fx", config.trackingAnimationDurationMultiplier))
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.15))
                    .clipShape(Capsule())
            }

            if let route = selectedCandidate {
                Text("Tuyến #\(route.index + 1): \(String(format: "%.1f", Double(route.distanceM) / 1000.0)) km • \(max(1, route.durationS / 60)) phút")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                if let firstStep = route.steps.first {
                    Text("Bước đầu: \(firstStep.streetName)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Chọn điểm đến để xem trước lộ trình & cảnh báo cục bộ.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("maplibre_canvas_bridge")
        #endif
    }
}
