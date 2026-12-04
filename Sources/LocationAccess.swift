import Foundation
import CoreLocation

/// Since macOS 14 the Wi-Fi network name is only readable with Location permission.
final class LocationAccess: NSObject, CLLocationManagerDelegate {
    static let shared = LocationAccess()
    private let manager = CLLocationManager()
    private var onChange: (() -> Void)?

    func request(_ done: @escaping () -> Void) {
        onChange = done
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { self.onChange?() }
    }
}
