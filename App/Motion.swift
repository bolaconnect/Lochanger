import Combine
import CoreLocation
import Foundation
import MapKit
import UIKit

enum Travel: String, CaseIterable, Identifiable {
    case walk, bike, motorbike, car
    var id: String { rawValue }

    var title: String {
        switch self {
        case .walk: return L("Walk")
        case .bike: return L("Bicycle")
        case .motorbike: return L("Motorbike")
        case .car: return L("Car")
        }
    }

    var icon: String {
        switch self {
        case .walk: return "figure.walk"
        case .bike: return "bicycle"
        // The motorcycle symbol does not exist on every supported version.
        case .motorbike: return UIImage(systemName: "motorcycle") == nil ? "scooter" : "motorcycle"
        case .car: return "car.fill"
        }
    }

    /// km/h
    var speed: Double {
        switch self {
        case .walk: return 5
        case .bike: return 15
        case .motorbike: return 35
        case .car: return 50
        }
    }
}

enum Ending: String, CaseIterable, Identifiable {
    case stop, back, loop
    var id: String { rawValue }

    var title: String {
        switch self {
        case .stop: return L("Stop")
        case .back: return L("Turn back")
        case .loop: return L("Start over")
        }
    }
}

/// A path of points that gives the position at any travelled distance.
struct Path {
    let points: [CLLocationCoordinate2D]
    private let marks: [Double]
    var length: Double { marks.last ?? 0 }

    init(_ points: [CLLocationCoordinate2D]) {
        self.points = points
        var total = 0.0
        var marks: [Double] = points.isEmpty ? [] : [0]
        for i in points.indices.dropFirst() {
            total += Path.meters(points[i - 1], points[i])
            marks.append(total)
        }
        self.marks = marks
    }

    func position(at distance: Double) -> CLLocationCoordinate2D? {
        guard let first = points.first, let last = points.last else { return nil }
        if distance <= 0 { return first }
        if distance >= length { return last }
        var low = 0
        var high = marks.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if marks[middle] <= distance { low = middle } else { high = middle }
        }
        let span = marks[high] - marks[low]
        let t = span > 0 ? (distance - marks[low]) / span : 0
        let a = points[low], b = points[high]
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                      longitude: a.longitude + (b.longitude - a.longitude) * t)
    }

    static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// bearing is in radians, 0 is north, increasing clockwise.
    static func step(from a: CLLocationCoordinate2D, bearing: Double, meters: Double) -> CLLocationCoordinate2D {
        let latitude = min(85, max(-85, a.latitude + meters * cos(bearing) / 111_320))
        let scale = 111_320 * max(0.01, cos(a.latitude * .pi / 180))
        var longitude = a.longitude + meters * sin(bearing) / scale
        if longitude > 180 { longitude -= 360 }
        if longitude < -180 { longitude += 360 }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Updates the position every second from a route or the joystick. Use from the main thread.
final class Mover: ObservableObject {
    static let shared = Mover()
    enum Mode { case idle, route, stick }

    @Published private(set) var mode = Mode.idle
    @Published private(set) var position: CLLocationCoordinate2D?
    @Published private(set) var travelled = 0.0
    @Published private(set) var path = Path([])
    @Published private(set) var ticks = 0
    @Published var paused = false
    @Published var speed: Double = Travel.walk.speed

    /// Joystick direction (radians) and strength from 0 to 1.
    var push: (bearing: Double, strength: Double) = (0, 0)

    private var ending = Ending.stop
    private var forward = true
    private var destination: Place?
    private var timer: Timer?
    private var last = Date()
    private let engine = Engine.shared

    var remaining: Double { forward ? max(0, path.length - travelled) : travelled }
    var progress: Double { path.length > 0 ? min(1, travelled / path.length) : 0 }

    func startRoute(_ path: Path, to destination: Place, speed: Double, ending: Ending) {
        guard let start = path.points.first, path.length > 0 else { return }
        halt()
        self.path = path
        self.destination = destination
        self.speed = speed
        self.ending = ending
        forward = true
        travelled = 0
        position = start
        mode = .route
        engine.simulate(Place(name: L("Going to \(destination.name)"), detail: destination.detail,
                              latitude: start.latitude, longitude: start.longitude))
        run()
    }

    func startStick(from start: CLLocationCoordinate2D) {
        halt()
        position = start
        mode = .stick
        engine.simulate(Place(name: L("Free movement"), detail: "", latitude: start.latitude, longitude: start.longitude))
        run()
    }

    /// Stops moving and stays in place.
    func stay() {
        guard mode != .idle, let point = position else { return }
        halt()
        settle(Place(name: L("Standing here"), detail: "", latitude: point.latitude, longitude: point.longitude))
    }

    /// Ends movement without touching the simulated location.
    func halt() {
        timer?.invalidate()
        timer = nil
        mode = .idle
        paused = false
        push = (0, 0)
        position = nil
        path = Path([])
        travelled = 0
        destination = nil
    }

    private func settle(_ place: Place) {
        engine.move(to: place.coordinate)
        engine.relabel(place)
        Geo.describe(place.coordinate) { name, detail in
            guard Engine.shared.active?.id == place.id else { return }
            var named = place
            named.name = name
            named.detail = detail
            Engine.shared.relabel(named)
        }
    }

    private func run() {
        last = Date()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let now = Date()
        // Avoid a long jump after the app was suspended.
        let elapsed = min(3, now.timeIntervalSince(last))
        last = now
        guard engine.simulating else { return halt() }
        // Wait in place while disconnected.
        guard !paused, engine.phase == .connected else { return }
        let meters = speed / 3.6 * elapsed
        switch mode {
        case .idle:
            return
        case .stick:
            guard push.strength > 0.05, let point = position else { return }
            position = Path.step(from: point, bearing: push.bearing, meters: meters * push.strength)
        case .route:
            travelled += forward ? meters : -meters
            if forward && travelled >= path.length {
                switch ending {
                case .stop: return arrive()
                case .back:
                    travelled = path.length
                    forward = false
                case .loop: travelled = 0
                }
            } else if !forward && travelled <= 0 {
                travelled = 0
                forward = true
            }
            position = path.position(at: travelled)
        }
        guard let point = position else { return }
        engine.move(to: point)
        ticks += 1
        if ticks % 10 == 0, var place = engine.active {
            place.latitude = point.latitude
            place.longitude = point.longitude
            SavedSession.save(place)
        }
    }

    private func arrive() {
        guard let end = path.points.last else { return halt() }
        let name = destination?.name ?? L("End point")
        let place = Place(name: name, detail: destination?.detail ?? "", latitude: end.latitude, longitude: end.longitude)
        halt()
        engine.move(to: end)
        engine.relabel(place)
        Notifier.send(id: "arrived", title: L("Arrived"), body: name)
    }
}

/// Prepares a route before travelling.
final class RoutePlan: ObservableObject {
    @Published var from: Place?
    @Published var to: Place?
    @Published private(set) var path: Path?
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var imported = false
    private var request: MKDirections?

    var isOpen: Bool { to != nil }

    func open(from: Place, to: Place, travel: Travel) {
        self.from = from
        self.to = to
        imported = false
        load(travel)
    }

    func use(points: [CLLocationCoordinate2D], name: String) {
        guard let start = points.first, let end = points.last else { return }
        request?.cancel()
        from = Place(name: L("Start of \(name)"), detail: "", latitude: start.latitude, longitude: start.longitude)
        to = Place(name: name, detail: "", latitude: end.latitude, longitude: end.longitude)
        path = Path(points)
        imported = true
        loading = false
        message = nil
    }

    func close() {
        request?.cancel()
        from = nil
        to = nil
        path = nil
        message = nil
        loading = false
        imported = false
    }

    func load(_ travel: Travel) {
        guard !imported, let from = from, let to = to else { return }
        request?.cancel()
        path = nil
        message = nil
        loading = true
        let query = MKDirections.Request()
        query.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        query.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        query.transportType = travel == .walk || travel == .bike ? .walking : .automobile
        let directions = MKDirections(request: query)
        request = directions
        directions.calculate { [weak self] response, _ in
            DispatchQueue.main.async {
                guard let self = self, self.request === directions else { return }
                self.loading = false
                guard let line = response?.routes.first?.polyline, line.pointCount > 1 else {
                    self.message = L("Apple Maps found no route between these places.")
                    return
                }
                var points = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: line.pointCount)
                line.getCoordinates(&points, range: NSRange(location: 0, length: line.pointCount))
                self.path = Path(points)
            }
        }
    }

    func straight() {
        guard let from = from, let to = to else { return }
        message = nil
        path = Path([from.coordinate, to.coordinate])
    }
}

enum GPX {
    static func read(_ data: Data) -> [CLLocationCoordinate2D] {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        // Prefer recorded tracks, then routes, then loose waypoints.
        return [reader.track, reader.route, reader.points].first { $0.count > 1 } ?? []
    }

    static func write(_ path: Path) -> Data {
        var text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        text += "<gpx version=\"1.1\" creator=\"Lochanger\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>Lochanger</name><trkseg>\n"
        for point in path.points {
            text += "<trkpt lat=\"\(point.latitude)\" lon=\"\(point.longitude)\"/>\n"
        }
        text += "</trkseg></trk></gpx>\n"
        return Data(text.utf8)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var track: [CLLocationCoordinate2D] = []
        var route: [CLLocationCoordinate2D] = []
        var points: [CLLocationCoordinate2D] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            guard let latitude = attributeDict["lat"].flatMap({ Double($0) }),
                  let longitude = attributeDict["lon"].flatMap({ Double($0) }) else { return }
            let point = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            guard CLLocationCoordinate2DIsValid(point) else { return }
            switch elementName.components(separatedBy: ":").last {
            case "trkpt": track.append(point)
            case "rtept": route.append(point)
            case "wpt": points.append(point)
            default: break
            }
        }
    }
}
