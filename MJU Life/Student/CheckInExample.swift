#if DEBUG
    import CoreLocation
    import Foundation

    extension CheckInTask {
        static let examplePhotoKey = "debugCheckInPhoto"

        static var exampleLocation: CLLocation {
            CLLocation(latitude: 26.05672, longitude: 119.19794)
        }

        static func example(requiresPhoto: Bool) -> Self {
            let vertices = [
                CLLocationCoordinate2D(latitude: 26.05534, longitude: 119.19823),
                CLLocationCoordinate2D(latitude: 26.05678, longitude: 119.19920),
                CLLocationCoordinate2D(latitude: 26.05635, longitude: 119.20042),
                CLLocationCoordinate2D(latitude: 26.05490, longitude: 119.19951),
            ].map { CheckInCoordinate.schoolCoordinate(forGPS: $0) }
            let center = CheckInCoordinate.schoolCoordinate(forGPS: exampleLocation.coordinate)
            let now = Date.now
            return Self(
                id: "example", title: "闽江学院返校打卡",
                start: dateFormatter.string(from: now.addingTimeInterval(-3600)),
                end: dateFormatter.string(from: now.addingTimeInterval(10800)),
                completedAt: "", completed: false, allowsCheckIn: true,
                requiresPhoto: requiresPhoto,
                photoInstructions: "",
                areas: [.circle(center: center, radius: 105), .polygon(vertices)]
            )
        }
    }
#endif
