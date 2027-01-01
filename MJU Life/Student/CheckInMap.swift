import MapKit
import SwiftUI

struct CheckInMap: View {
    let areas: [CheckInArea]
    let location: CLLocation?
    let isExample: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 26.056, longitude: 119.202),
                           latitudinalMeters: 12000, longitudinalMeters: 12000)
    )

    var body: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            ForEach(areas.indices, id: \.self) { index in
                switch areas[index] {
                case let .circle(center, radius):
                    MapCircle(center: center, radius: radius)
                        .foregroundStyle(Color.cobalt.opacity(0.18))
                        .stroke(Color.cobalt, lineWidth: 2)
                case let .polygon(vertices):
                    MapPolygon(coordinates: vertices)
                        .foregroundStyle(Color.cobalt.opacity(0.18))
                        .stroke(Color.cobalt, lineWidth: 2)
                }
            }
            if let location {
                if isExample {
                    Annotation(
                        "我的位置",
                        coordinate: CheckInCoordinate.schoolCoordinate(forGPS: location.coordinate)
                    ) {
                        Circle()
                            .fill(Color.cobalt)
                            .frame(width: 17, height: 17)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                            .background { Circle().fill(Color.cobalt.opacity(0.18)).padding(-6) }
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    }
                    .annotationTitles(.hidden)
                } else {
                    // MapKit places its system marker in the basemap's coordinate space.
                    UserAnnotation()
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
        .onChange(of: fittedBounds, initial: true) { showArea() }
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 8) {
                Button("查看打卡范围", systemImage: "map") { showArea() }
                    .disabled(fittedBounds == nil)
                Button("查看我的位置", systemImage: "location.fill") {
                    showLocation()
                }
                .disabled(location == nil)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .padding(10)
        }
        .clipShape(.rect(cornerRadius: 24))
        .accessibilityIdentifier("checkInMap")
    }

    private func showLocation() {
        guard let location else { return }
        let center = CheckInCoordinate.schoolCoordinate(forGPS: location.coordinate)
        let region = MKCoordinateRegion(
            center: center,
            latitudinalMeters: 600,
            longitudinalMeters: 600
        )
        position = isExample ? .region(region) : .userLocation(fallback: .region(region))
    }

    private func showArea() {
        guard let fittedBounds else { return }
        withAnimation(.campus(reduceMotion)) {
            position = .rect(MKMapRect(x: fittedBounds.minX, y: fittedBounds.minY,
                                       width: fittedBounds.width, height: fittedBounds.height))
        }
    }

    private var fittedBounds: CGRect? {
        let bounds = areas.reduce(MKMapRect.null) { result, area in
            let rect: MKMapRect
            switch area {
            case let .circle(center, radius):
                rect = MKCircle(center: center, radius: radius).boundingMapRect
            case let .polygon(vertices):
                rect = MKPolygon(coordinates: vertices, count: vertices.count).boundingMapRect
            }
            return result.union(rect)
        }
        guard !bounds.isNull else { return nil }
        let padded = bounds.insetBy(dx: -max(bounds.width * 0.30, 110),
                                    dy: -max(bounds.height * 0.30, 110))
        return CGRect(x: padded.minX, y: padded.minY, width: padded.width, height: padded.height)
    }
}

#if DEBUG
    #Preview {
        CheckInMap(areas: CheckInTask.example(requiresPhoto: false).areas,
                   location: CheckInTask.exampleLocation, isExample: true)
            .frame(height: 390)
            .padding()
    }
#endif
