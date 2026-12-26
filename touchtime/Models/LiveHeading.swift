//
//  LiveHeading.swift
//  touchtime
//

import CoreLocation
import Observation

/// Which way the iPhone faces, for the sun and wind compasses, and where it
/// is, for the wind there. It only updates between `start()` and `stop()`,
/// and asks for location access the first time it starts, which true north
/// needs.
@Observable
final class LiveHeading: NSObject, CLLocationManagerDelegate {
    /// Degrees clockwise from north that the top of the iPhone faces: from
    /// true north once it knows where it is, magnetic north until then or
    /// without location access. Nil before the first reading.
    private(set) var heading: Double?
    /// Where the iPhone is, near enough for the wind. Nil before the first
    /// fix, and without location access.
    private(set) var location: CLLocation?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var isRunning = false

    override init() {
        super.init()
        manager.delegate = self
        // True north only needs to know roughly where the iPhone is, and the
        // forecast's wind doesn't change much over a few kilometers
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.distanceFilter = 1000
        manager.headingFilter = 1
    }

    func start() {
        // Without a compass, there's no heading to point at true north.
        guard CLLocationManager.headingAvailable() else { return }
        isRunning = true
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        // Kept running after the first fix, as true north needs it.
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stop() {
        isRunning = false
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Granted after starting, as on the first run.
        if isRunning, manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let latest = locations.last {
            location = latest
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
    }
}
