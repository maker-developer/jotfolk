import Contacts
import CoreLocation
import Foundation
import JotfolkCore
import MapKit

/// Where the person is, asked of the device only when something they want needs it. Nothing follows
/// them: it's one look each time, never in the background, and it isn't kept anywhere. The models
/// are told the city and its postal code, never the exact spot: distances are worked out here.
@MainActor
final class Whereabouts: NSObject {
    static let shared = Whereabouts()

    struct Trouble: Error { let words: String; init(_ words: String) { self.words = words } }

    private let manager = CLLocationManager()
    private var asking: [CheckedContinuation<Void, Never>] = []
    private var looking: [CheckedContinuation<CLLocation?, Never>] = []
    private var last: CLLocation?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// One look at where they are. The first time, iOS asks them.
    func here() async throws -> CLLocation {
        #if DEBUG
        // -near 25.86,-80.29: a pretend spot, without asking.
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-near"), index + 1 < ProcessInfo.processInfo.arguments.count {
            let at = ProcessInfo.processInfo.arguments[index + 1].split(separator: ",").compactMap { Double($0) }
            if at.count == 2 { return CLLocation(latitude: at[0], longitude: at[1]) }
        }
        #endif
        if let last, last.timestamp.timeIntervalSinceNow > -300 { return last }
        if manager.authorizationStatus == .notDetermined {
            // They take the time they need to answer it.
            await withCheckedContinuation { continuation in
                asking.append(continuation)
                if asking.count == 1 { manager.requestWhenInUseAuthorization() }
            }
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else {
            throw Trouble("The person hasn't let the app know where they are. Don't insist: ask them in one line for their city or postal code and give it in `near`. If they'd rather, they can allow it in iOS Settings › Jotfolk › Location.")
        }
        let found = try? await Patience.wait(12) { await self.look() }
        guard let found = found ?? manager.location else { throw Trouble("The device couldn't tell where it is just now. Ask the person for their city or postal code and give it in `near`.") }
        last = found
        return found
    }

    private func look() async -> CLLocation? {
        await withCheckedContinuation { continuation in
            looking.append(continuation)
            if looking.count == 1 { manager.requestLocation() }
        }
    }

    private func answered() {
        let waiting = asking
        asking = []
        waiting.forEach { $0.resume() }
    }

    private func seen(_ location: CLLocation?) {
        let waiting = looking
        looking = []
        waiting.forEach { $0.resume(returning: location) }
    }

    // MARK: Places

    /// The city they're in, with its postal code: enough for the weather, a rent or a delivery.
    func area() async throws -> [String: JSONValue] {
        guard let place = try? await CLGeocoder().reverseGeocodeLocation(try await here()).first else { throw Trouble("The map didn't answer. Ask the person for their city.") }
        var area: [String: JSONValue] = [:]
        for (key, value) in [("city", place.locality), ("region", place.administrativeArea), ("postal_code", place.postalCode), ("country", place.isoCountryCode)] {
            if let value, !value.isEmpty { area[key] = .string(value) }
        }
        return area
    }

    /// Places on the map, the nearest first: around the person, or around the spot they name.
    func places(_ what: String, near: String, most: Int) async throws -> [FoundPlace] {
        let center: CLLocation
        if near.isEmpty { center = try await here() } else {
            guard let spot = try? await CLGeocoder().geocodeAddressString(near).first?.location else { throw Trouble("The map doesn't know “\(near)”. Give a city, a postal code or a whole address.") }
            center = spot
        }
        // Close by first, and further only when there aren't enough: left to itself, the map gives the
        // best known of the whole city.
        var items: [MKMapItem] = []
        for reach in [5_000.0, 16_000, 60_000] where items.count < min(most, 3) {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = what
            request.region = MKCoordinateRegion(center: center.coordinate, latitudinalMeters: reach, longitudinalMeters: reach)
            request.regionPriority = .required
            do {
                let more = try await MKLocalSearch(request: request).start().mapItems
                items += more.filter { new in !items.contains { $0.name == new.name && $0.location.distance(from: new.location) < 40 } }
            } catch let error as MKError where error.code == .placemarkNotFound { continue } catch {
                if items.isEmpty { throw Trouble("The map didn't answer. Try once more, or say so.") }
            }
        }
        let found = items.compactMap { item -> FoundPlace? in
            guard let name = item.name else { return nil }
            let at = item.location
            return FoundPlace(
                name: name, address: item.addressRepresentations?.fullAddress(includingRegion: false, singleLine: true) ?? item.address?.fullAddress.replacingOccurrences(of: "\n", with: ", ") ?? "", meters: Int(at.distance(from: center)),
                phone: item.phoneNumber ?? "", web: item.url.flatMap { $0.absoluteString.count <= 120 ? $0.absoluteString : nil } ?? "",
                latitude: (at.coordinate.latitude * 100_000).rounded() / 100_000, longitude: (at.coordinate.longitude * 100_000).rounded() / 100_000
            )
        }
        return Array(found.sorted { ($0.meters ?? 0) < ($1.meters ?? 0) }.prefix(most))
    }

    /// "0.9 mi" or "1,4 km", as they measure where they are.
    static func distance(_ meters: Int) -> String {
        Measurement(value: Double(meters), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }
}

extension Whereabouts: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in if status != .notDetermined { self.answered() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let found = locations.last
        Task { @MainActor in self.seen(found) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in self.seen(nil) }
    }
}
