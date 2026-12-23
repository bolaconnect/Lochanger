import Combine
import CoreLocation
import Foundation
import MapKit

enum PlaceGroup: String, Codable, CaseIterable, Identifiable {
    case home, work, travel, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Nhà"
        case .work: return "Công việc"
        case .travel: return "Du lịch"
        case .other: return "Khác"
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

    func icon(_ place: Place) -> String {
        guard let saved = favorites.first(where: { $0.isSame(as: place) }) else { return "clock" }
        return (saved.group ?? .other).icon
    }

    func backup() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(favorites)
    }

    /// Gộp file sao lưu vào danh sách hiện có, bỏ qua nơi đã lưu. Trả về số nơi được thêm.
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

    static func describe(_ coordinate: CLLocationCoordinate2D, done: @escaping (String, String) -> Void) {
        geocoder.cancelGeocode()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "vi_VN")) { marks, _ in
            guard let mark = marks?.first else { return }
            let name = mark.name ?? mark.locality ?? mark.country ?? ""
            var parts: [String] = []
            for part in [mark.subLocality, mark.locality, mark.administrativeArea, mark.country] {
                if let part = part, part != name, !parts.contains(part) { parts.append(part) }
            }
            guard !name.isEmpty else { return }
            DispatchQueue.main.async { done(name, parts.joined(separator: ", ")) }
        }
    }

    static func distanceText(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> String {
        let meters = CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        let vi = Locale(identifier: "vi_VN")
        if meters < 1000 { return String(format: "%.0f m", locale: vi, meters) }
        if meters < 100_000 { return String(format: "%.1f km", locale: vi, meters / 1000) }
        let whole = NumberFormatter()
        whole.locale = vi
        whole.numberStyle = .decimal
        whole.maximumFractionDigits = 0
        return (whole.string(from: NSNumber(value: meters / 1000)) ?? "") + " km"
    }

    /// Nhận "21.0285, 105.8542" hoặc link Google Maps có dạng ...@21.0285,105.8542...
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

/// Gợi ý địa điểm của Apple Maps khi đang gõ.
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
        message = results.isEmpty ? "Không thấy địa điểm nào. Thử tên khác hoặc nhập tọa độ." : nil
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
        message = "Chưa tìm được. Kiểm tra kết nối Internet rồi gõ lại."
    }

    func resolve(_ completion: MKLocalSearchCompletion, done: @escaping (Place) -> Void) {
        MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start { response, _ in
            DispatchQueue.main.async {
                guard let item = response?.mapItems.first else {
                    self.message = "Không mở được địa điểm này. Chọn địa điểm khác."
                    return
                }
                let point = item.placemark.coordinate
                done(Place(name: completion.title, detail: completion.subtitle,
                           latitude: point.latitude, longitude: point.longitude))
            }
        }
    }
}
