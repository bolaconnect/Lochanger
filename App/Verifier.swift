import Combine
import CoreLocation
import Foundation

/// Watches the location iOS reports to apps and remembers the last real one.
final class Verifier: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Verifier()

    @Published private(set) var reported: CLLocationCoordinate2D?
    @Published private(set) var isFake = false
    @Published private(set) var real: CLLocationCoordinate2D?
    /// True once the user has allowed or refused location access.
    @Published private(set) var answered = CLLocationManager().authorizationStatus != .notDetermined
    private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let fake = last.sourceInformation?.isSimulatedBySoftware ?? false
        if fake != isFake { isFake = fake }
        if moved(from: reported, to: last) { reported = last.coordinate }
        if !fake, moved(from: real, to: last) { real = last.coordinate }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let now = manager.authorizationStatus != .notDetermined
        if now != answered { answered = now }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    /// After simulation stops, forget the simulated point and ask iOS for a fresh fix.
    func returnedToReal() {
        if let real = real { reported = real }
        manager.stopUpdatingLocation()
        manager.startUpdatingLocation()
    }

    private func moved(from old: CLLocationCoordinate2D?, to new: CLLocation) -> Bool {
        guard let old = old else { return true }
        return new.distance(from: CLLocation(latitude: old.latitude, longitude: old.longitude)) > 1
    }
}
