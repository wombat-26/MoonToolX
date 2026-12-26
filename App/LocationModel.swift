import CoreLocation
import Observation

/// Standort des Macs für die Entfernung vom Beobachter.
/// Der Standort wird nur lokal verwendet und zwischengespeichert, damit der Wert beim Start sofort erscheint.
@MainActor
@Observable
final class LocationModel: NSObject {
    enum Status { case pending, denied, available }

    /// Standort mit der wirksamen Höhe
    var observer: Observer? {
        position.map { Observer(latitude: $0.latitude, longitude: $0.longitude, altitudeM: altitudeM) }
    }
    /// In den Einstellungen festgelegte Höhe über dem Meeresspiegel (m), nil = Standard
    private(set) var manualAltitudeM: Double?
    /// Stadt, von der die Höhe übernommen wurde
    private(set) var city: City?
    /// Höhe aus den Ortungsdiensten, falls der Mac eine meldet (selten)
    private(set) var systemAltitudeM: Double?
    /// Wirksame Höhe: Einstellung, sonst Ortungsdienste, sonst Meereshöhe
    var altitudeM: Double { manualAltitudeM ?? systemAltitudeM ?? 0 }

    /// Letzter Standort aus den Ortungsdiensten
    private var position: Observer?
    private(set) var status: Status = .pending

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    private static let cacheKey = "lastObserver"
    private static let altitudeKey = "manualAltitude"
    private static let cityKey = "altitudeCity"
    /// Totes Meer bis Mount Everest, mit etwas Spielraum
    static let altitudeRange: ClosedRange<Double> = -500...9000

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(Observer.self, from: data) {
            position = cached
            systemAltitudeM = cached.altitudeM == 0 ? nil : cached.altitudeM     // 0 = keine Höhe gemeldet
            status = .available
        }
        manualAltitudeM = UserDefaults.standard.object(forKey: Self.altitudeKey) as? Double
        if let id = UserDefaults.standard.string(forKey: Self.cityKey) {
            city = City.all.first { $0.id == id }
        }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Legt die Höhe von Hand fest; nil stellt den Standard wieder her.
    func setAltitude(_ meters: Double?) {
        store(altitude: meters.map { min(max($0.rounded(), Self.altitudeRange.lowerBound), Self.altitudeRange.upperBound) },
              city: nil)
    }

    /// Übernimmt nur die Höhe der Stadt, nicht ihre Koordinaten.
    func setCity(_ city: City) {
        store(altitude: city.altitude, city: city)
    }

    private func store(altitude: Double?, city: City?) {
        manualAltitudeM = altitude
        self.city = city
        // nil entfernt den Eintrag
        UserDefaults.standard.set(altitude, forKey: Self.altitudeKey)
        UserDefaults.standard.set(city?.id, forKey: Self.cityKey)
    }

    /// Fragt beim ersten Mal um Erlaubnis und aktualisiert den Standort danach alle 15 Minuten.
    func start() {
        handle(manager.authorizationStatus)
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(900))
                guard let self else { return }
                if self.isAuthorized(self.manager.authorizationStatus) { self.manager.requestLocation() }
            }
        }
    }

    private func isAuthorized(_ s: CLAuthorizationStatus) -> Bool {
        s == .authorizedAlways
    }

    private func handle(_ s: CLAuthorizationStatus) {
        switch s {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = .denied
            position = nil
            systemAltitudeM = nil
            UserDefaults.standard.removeObject(forKey: Self.cacheKey)
        default:
            if isAuthorized(s) { manager.requestLocation() }
        }
    }

    private func update(latitude: Double, longitude: Double, altitude: Double?) {
        let new = Observer(latitude: latitude, longitude: longitude, altitudeM: altitude ?? 0)
        position = new
        systemAltitudeM = altitude
        status = .available
        if let data = try? JSONEncoder().encode(new) {
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
        }
    }
}

extension LocationModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in self.handle(s) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude, lon = loc.coordinate.longitude
        let alt: Double? = loc.verticalAccuracy > 0 ? loc.altitude : nil
        Task { @MainActor in self.update(latitude: lat, longitude: lon, altitude: alt) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in
            if denied { self.handle(.denied) }
        }
    }
}
