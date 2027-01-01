import CoreLocation
import Foundation
import MapKit

nonisolated struct CheckInTask: Sendable {
    let id: String
    let title: String
    let start: String
    let end: String
    let completedAt: String
    let completed: Bool
    let allowsCheckIn: Bool
    let requiresPhoto: Bool
    let photoInstructions: String
    let areas: [CheckInArea]

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = CampusCalendar.calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = CampusCalendar.calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    func isWithinWindow(at date: Date) -> Bool {
        let startDate = Self.dateFormatter.date(from: start)
        let endDate = Self.dateFormatter.date(from: end)
        return (startDate.map { date >= $0 } ?? true) && (endDate.map { date <= $0 } ?? true)
    }
}

nonisolated enum CheckInArea: Sendable {
    case circle(center: CLLocationCoordinate2D, radius: CLLocationDistance)
    case polygon([CLLocationCoordinate2D])

    init?(_ row: JSONMap) {
        let rawAddress = row["jtdz"]
        let shape: Any?
        if let json = rawAddress as? String {
            shape = try? JSONSerialization.jsonObject(with: Data(json.utf8))
        } else {
            shape = rawAddress
        }

        switch row.text("xqfs") {
        case "1", "半径范围":
            guard let point = shape as? JSONMap, let center = Self.coordinate(point),
                  let radius = Double(row.text("qdfw", "xjfw")), radius.isFinite, radius > 0
            else { return nil }
            self = .circle(center: center, radius: radius)
        default:
            guard let points = shape as? [JSONMap], points.count >= 3 else { return nil }
            let vertices = points.compactMap(Self.coordinate)
            guard vertices.count == points.count else { return nil }
            self = .polygon(vertices)
        }
    }

    private static func coordinate(_ point: JSONMap) -> CLLocationCoordinate2D? {
        guard let latitude = Double(point.text("lat")), let longitude = Double(point.text("lng"))
        else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        return AMapCoordinate.toWGS84(coordinate)
    }

    func contains(_ location: CLLocation) -> Bool {
        switch self {
        case let .circle(center, radius):
            return location.distance(from: CLLocation(latitude: center.latitude, longitude: center.longitude)) <= radius
        case let .polygon(vertices):
            let path = CGMutablePath()
            path.addLines(between: vertices.map { MKMapPoint($0).point })
            path.closeSubpath()
            let point = MKMapPoint(location.coordinate).point
            return path.contains(point, using: .evenOdd)
        }
    }
}

private nonisolated extension MKMapPoint {
    var point: CGPoint { CGPoint(x: x, y: y) }
}

private nonisolated enum AMapCoordinate {
    // The school draws its boundaries with AMap (GCJ-02). Core Location supplies WGS-84.
    static func toWGS84(_ point: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        var estimate = point
        for _ in 0..<3 {
            let projected = offset(latitude: estimate.latitude, longitude: estimate.longitude)
            estimate.latitude = point.latitude - projected.latitude
            estimate.longitude = point.longitude - projected.longitude
        }
        return estimate
    }

    private static func offset(latitude: Double, longitude: Double) -> CLLocationCoordinate2D {
        let x = longitude - 105
        let y = latitude - 35
        let pi = Double.pi
        let common = (20 * sin(6 * x * pi) + 20 * sin(2 * x * pi)) * 2 / 3
        let latitudeWave = (20 * sin(y * pi) + 40 * sin(y * pi / 3)
                            + 160 * sin(y * pi / 12) + 320 * sin(y * pi / 30)) * 2 / 3
        let longitudeWave = (20 * sin(x * pi) + 40 * sin(x * pi / 3)
                             + 150 * sin(x * pi / 12) + 300 * sin(x * pi / 30)) * 2 / 3
        let latitudeDelta = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y
            + 0.2 * sqrt(abs(x)) + common + latitudeWave
        let longitudeDelta = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y
            + 0.1 * sqrt(abs(x)) + common + longitudeWave
        let radians = latitude * pi / 180
        let eccentricity = 0.006693421622965943
        let earthRadius = 6_378_245.0
        let sine = sin(radians)
        let magic = 1 - eccentricity * sine * sine
        let root = sqrt(magic)
        return CLLocationCoordinate2D(
            latitude: latitudeDelta * 180 / (earthRadius * (1 - eccentricity) / (magic * root) * pi),
            longitude: longitudeDelta * 180 / (earthRadius / root * cos(radians) * pi)
        )
    }
}
