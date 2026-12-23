import Combine
import CoreLocation
import Foundation
import MapKit
import SwiftUI

enum PlaceGroup: String, Codable, CaseIterable, Identifiable {
    case home, work, travel, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return L("Home")
        case .work: return L("Work")
        case .travel: return L("Travel")
        case .other: return L("Other")
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .work: return "briefcase.fill"
        case .travel: return "suitcase.fill"
        case .other: return "star.fill"
        }
    }
}

struct Place: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var detail: String
    var latitude: Double
    var longitude: Double
    var group: PlaceGroup?

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var coordinateText: String {
        String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
    }

    func isSame(as other: Place?) -> Bool {
        guard let other = other else { return false }
        return abs(latitude - other.latitude) < 0.00002 && abs(longitude - other.longitude) < 0.00002
    }
}

final class PlaceStore: ObservableObject {
    static let shared = PlaceStore()

    @Published private(set) var favorites: [Place] = PlaceStore.load("favorites")
    @Published private(set) var recents: [Place] = PlaceStore.load("recents")

    func isFavorite(_ place: Place) -> Bool { favorites.contains { $0.isSame(as: place) } }

    func toggleFavorite(_ place: Place) {
        if isFavorite(place) {
            favorites.removeAll { $0.isSame(as: place) }
        } else {
            favorites.insert(place, at: 0)
        }
        save()
    }

    func rename(_ place: Place, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = favorites.firstIndex(where: { $0.id == place.id }) else { return }
        favorites[index].name = clean
        save()
    }

    func setGroup(_ group: PlaceGroup, for place: Place) {
        guard let index = favorites.firstIndex(where: { $0.id == place.id }) else { return }
        favorites[index].group = group
        save()
    }

    func places(in group: PlaceGroup) -> [Place] { favorites.filter { ($0.group ?? .other) == group } }

    /// Reorders within one group. Groups keep their fixed order.
    func move(in group: PlaceGroup, from offsets: IndexSet, to target: Int) {
        var changed = places(in: group)
        changed.move(fromOffsets: offsets, toOffset: target)
        favorites = PlaceGroup.allCases.flatMap { $0 == group ? changed : places(in: $0) }
        save()
    }

    func icon(_ place: Place) -> String {
        guard let saved = favorites.first(where: { $0.isSame(as: place) }) else { return "clock" }
        return (saved.group ?? .other).icon
    }

    func backup() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(favorites)
    }

    /// Merges a backup into the current list, skipping saved places. Returns how many were added.
    func restore(_ data: Data) throws -> Int {
        let incoming = try JSONDecoder().decode([Place].self, from: data)
            .filter { CLLocationCoordinate2DIsValid($0.coordinate) }
        var added = 0
        for var place in incoming where !isFavorite(place) {
            place.id = UUID()
            favorites.append(place)
            added += 1
        }
        save()
        return added
    }

    /// Fills in the address of a saved place that was stored before its name was known.
    func describe(_ place: Place, name: String, detail: String) {
        for index in recents.indices where recents[index].id == place.id {
            recents[index].name = name
            recents[index].detail = detail
        }
        for index in favorites.indices where favorites[index].id == place.id && favorites[index].detail.isEmpty {
            favorites[index].name = name
            favorites[index].detail = detail
        }
        save()
    }

    func used(_ place: Place) {
        recents.removeAll { $0.isSame(as: place) }
        recents.insert(place, at: 0)
        if recents.count > 20 { recents.removeLast(recents.count - 20) }
        save()
    }

    func removeRecents(at offsets: IndexSet) {
        recents.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        let grouped = PlaceGroup.allCases.flatMap { places(in: $0) }
        if grouped != favorites { favorites = grouped }
        let encoder = JSONEncoder()
        UserDefaults.standard.set(try? encoder.encode(favorites), forKey: "favorites")
        UserDefaults.standard.set(try? encoder.encode(recents), forKey: "recents")
    }

    private static func load(_ key: String) -> [Place] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Place].self, from: data)) ?? []
    }
}

enum Geo {
    private static let geocoder = CLGeocoder()

    private static var request = 0

    /// Looks up a name and address. Retries because the network often drops while reconnecting.
    /// A newer lookup cancels an older one. Call from the main thread.
    static func describe(_ coordinate: CLLocationCoordinate2D, done: @escaping (String, String) -> Void) {
        request += 1
        geocoder.cancelGeocode()
        lookUp(coordinate, id: request, attempt: 1, done: done)
    }

    private static func lookUp(_ coordinate: CLLocationCoordinate2D, id: Int, attempt: Int,
                               done: @escaping (String, String) -> Void) {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        geocoder.reverseGeocodeLocation(location, preferredLocale: Language.locale) { marks, _ in
            DispatchQueue.main.async {
                guard id == request else { return }
                guard let mark = marks?.first, let name = mark.name ?? mark.locality ?? mark.country else {
                    guard attempt < 4 else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2 * Double(attempt)) {
                        if id == request { lookUp(coordinate, id: id, attempt: attempt + 1, done: done) }
                    }
                    return
                }
                var parts: [String] = []
                for part in [mark.subLocality, mark.locality, mark.administrativeArea, mark.country] {
                    if let part = part, part != name, !parts.contains(part) { parts.append(part) }
                }
                done(name, parts.joined(separator: ", "))
            }
        }
    }

    static func distanceText(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> String {
        let meters = CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        let locale = Language.locale
        if meters < 1000 { return String(format: "%.0f m", locale: locale, meters) }
        if meters < 100_000 { return String(format: "%.1f km", locale: locale, meters / 1000) }
        let whole = NumberFormatter()
        whole.locale = locale
        whole.numberStyle = .decimal
        whole.maximumFractionDigits = 0
        return (whole.string(from: NSNumber(value: meters / 1000)) ?? "") + " km"
    }

    /// Accepts "21.0285, 105.8542" or a Google Maps link containing ...@21.0285,105.8542...
    static func parse(_ text: String) -> CLLocationCoordinate2D? {
        let number = "(-?\\d{1,3}(?:\\.\\d+)?)"
        let patterns = ["^\\s*\(number)\\s*[,\\s]\\s*\(number)\\s*$", "@\(number),\(number)"]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let first = Range(match.range(at: 1), in: text), let second = Range(match.range(at: 2), in: text),
                  let latitude = Double(text[first]), let longitude = Double(text[second]) else { continue }
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            if CLLocationCoordinate2DIsValid(coordinate) { return coordinate }
        }
        return nil
    }
}

/// Apple Maps suggestions while typing.
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var results: [MKLocalSearchCompletion] = []
    @Published private(set) var message: String?
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ text: String) {
        message = nil
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            completer.cancel()
            results = []
        } else {
            completer.queryFragment = text
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
        message = results.isEmpty ? L("No places found. Try another name or enter coordinates.") : nil
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
        message = L("Search failed. Check your Internet connection and type again.")
    }

    func resolve(_ completion: MKLocalSearchCompletion, done: @escaping (Place) -> Void) {
        MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start { response, _ in
            DispatchQueue.main.async {
                guard let item = response?.mapItems.first else {
                    self.message = L("Could not open this place. Choose another one.")
                    return
                }
                let point = item.placemark.coordinate
                done(Place(name: completion.title, detail: completion.subtitle,
                           latitude: point.latitude, longitude: point.longitude))
            }
        }
    }
}
