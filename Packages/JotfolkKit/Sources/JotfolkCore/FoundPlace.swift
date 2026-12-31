import Foundation

/// A real place the device's map found: a shop, a clinic, an address.
public struct FoundPlace: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var address: String
    /// How far from the person, or from the place they named, in a straight line.
    public var meters: Int?
    public var phone: String
    public var web: String
    public var latitude: Double
    public var longitude: Double

    public var id: String { "\(name)|\(latitude),\(longitude)" }

    public init(name: String, address: String, meters: Int? = nil, phone: String = "", web: String = "", latitude: Double, longitude: Double) {
        self.name = name
        self.address = address
        self.meters = meters
        self.phone = phone
        self.web = web
        self.latitude = latitude
        self.longitude = longitude
    }

    /// As the model reads it, and as an agent's thread keeps it: where the place is, which anyone
    /// can know, and never where the person is.
    public func json(distance: String?) -> JSONValue {
        var row: [String: JSONValue] = ["name": .string(name), "address": .string(address), "at": .array([.number(latitude), .number(longitude)])]
        if let distance { row["distance"] = .string(distance) }
        if let meters { row["meters"] = .number(Double(meters)) }
        if !phone.isEmpty { row["phone"] = .string(phone) }
        if !web.isEmpty { row["web"] = .string(web) }
        return .object(row)
    }

    public init?(json: JSONValue) {
        guard let name = json["name"]?.stringValue, !name.isEmpty, let at = json["at"]?.arrayValue?.compactMap(\.numberValue), at.count == 2,
              abs(at[0]) <= 90, abs(at[1]) <= 180 else { return nil }
        self.init(name: name, address: json["address"]?.stringValue ?? "", meters: json["meters"]?.numberValue.map { Int(min(max($0, 0), 40_000_000)) },
                  phone: json["phone"]?.stringValue ?? "", web: json["web"]?.stringValue ?? "", latitude: at[0], longitude: at[1])
    }
}

/// The places of one search, for the thread to show on a map.
public struct PlaceGroup: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var places: [FoundPlace]

    public init(id: UUID = UUID(), places: [FoundPlace]) {
        self.id = id
        self.places = places
    }

    /// What `find_places` answered; nil when it found none.
    public init?(response: JSONValue?) {
        let places = (response?["places"]?.arrayValue ?? []).compactMap(FoundPlace.init(json:))
        guard !places.isEmpty else { return nil }
        self.init(places: places)
    }
}
