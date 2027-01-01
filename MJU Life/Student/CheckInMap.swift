import MapKit
import SwiftUI

struct CheckInMap: View {
    let areas: [CheckInArea]
    let location: CLLocation?
    @State private var position: MapCameraPosition = .automatic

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
                Annotation("我的位置", coordinate: location.coordinate) {
                    Circle()
                        .fill(Color.cobalt)
                        .frame(width: 17, height: 17)
                        .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                        .background { Circle().fill(Color.cobalt.opacity(0.18)).padding(-6) }
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
        .onAppear { showArea() }
        .onChange(of: areas.count) { showArea() }
        .overlay(alignment: .topLeading) {
            Label("打卡范围", systemImage: "square.dashed")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(12)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 8) {
                Button("查看打卡范围", systemImage: "map") { showArea() }
                Button("查看我的位置", systemImage: "location.fill") {
                    if let location {
                        position = .region(MKCoordinateRegion(center: location.coordinate,
                                                              latitudinalMeters: 600, longitudinalMeters: 600))
                    }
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

    private func showArea() {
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
        guard !bounds.isNull else { return }
        let fittedBounds = bounds.insetBy(dx: -max(bounds.width * 0.30, 110),
                                         dy: -max(bounds.height * 0.30, 110))
        position = .rect(fittedBounds)
    }
}

#if DEBUG
#Preview {
    CheckInMap(areas: CheckInTask.example(requiresPhoto: false).areas, location: CheckInTask.exampleLocation)
        .frame(height: 390).padding()
}
#endif
