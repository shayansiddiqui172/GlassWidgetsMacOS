import CoreLocation
import Foundation
import MapKit
import WidgetKit

/// The host app owns the location permission prompt and shares coordinates + a place name
/// with the Weather widget through the App Group.
@MainActor
final class LocationSharer: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationSharer()

    @Published private(set) var statusLine = "Weather location: not set"
    private let manager = CLLocationManager()
    private var timer: Timer?

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        if let saved = SharedLocation.load() { statusLine = "Weather location: \(saved.name)" }
    }

    func start() {
        refresh()
        let t = Timer(timeInterval: 30 * 60, repeats: true) { _ in
            Task { @MainActor in LocationSharer.shared.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: statusLine = "Weather location: permission denied"
        default: manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = manager.authorizationStatus
            if status != .notDetermined && status != .denied && status != .restricted { manager.requestLocation() }
            if status == .denied { self.statusLine = "Weather location: permission denied" }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in await self.store(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        NSLog("GlassWidgets: location error \(error.localizedDescription)")
    }

    private func store(_ location: CLLocation) async {
        let previous = SharedLocation.load()
        var name = previous?.name ?? "Current Location"
        if let request = MKReverseGeocodingRequest(location: location),
           let item = try? await request.mapItems.first {
            name = item.addressRepresentations?.cityName ?? item.name ?? name
        }
        let shared = SharedLocation(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                                    name: name, updated: Date())
        try? shared.save()
        statusLine = "Weather location: \(name)"
        // Only reload when the place meaningfully moved (> ~2 km) or the name changed.
        let moved = previous.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: location) > 2000 || $0.name != name
        } ?? true
        if moved { WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.weather) }
    }
}
