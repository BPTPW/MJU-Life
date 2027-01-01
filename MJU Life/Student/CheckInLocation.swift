import CoreLocation
import MapKit
import Observation

@MainActor @Observable
final class CheckInLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var tracking = false
    private(set) var latest: CLLocation?
    private(set) var issue: String?
    private(set) var needsSettings = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
    }

    func start() {
        tracking = true
        updateAuthorization()
    }

    func stop() {
        tracking = false
        manager.stopUpdatingLocation()
    }

    func current(at date: Date) -> CLLocation? {
        guard !needsSettings, let latest, date.timeIntervalSince(latest.timestamp) < 30,
              latest.horizontalAccuracy >= 0, latest.horizontalAccuracy <= 100 else { return nil }
        return latest
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if tracking { updateAuthorization() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard tracking, let location = locations.last,
              CLLocationCoordinate2DIsValid(location.coordinate) else { return }
        latest = location
        issue = location.horizontalAccuracy > 100 ? "定位精度不足，请移到开阔处。" : nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard tracking else { return }
        if (error as? CLError)?.code == .denied { updateAuthorization() }
        else { issue = "暂时无法定位，请移到开阔处或重试。" }
    }

    private func updateAuthorization() {
        issue = nil
        needsSettings = false
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            if manager.accuracyAuthorization == .fullAccuracy {
                manager.startUpdatingLocation()
            } else {
                latest = nil
                needsSettings = true
                issue = "请在系统设置中开启精确位置。"
                manager.stopUpdatingLocation()
            }
        case .denied, .restricted:
            latest = nil
            needsSettings = true
            issue = "需要允许定位，才能判断你是否在打卡范围内。"
            manager.stopUpdatingLocation()
        @unknown default:
            latest = nil
            issue = "暂时无法获取定位权限。"
        }
    }

    static func address(for location: CLLocation) async throws -> String {
        guard let request = MKReverseGeocodingRequest(location: location) else {
            throw CampusError.malformed("无法读取当前位置的地址，请重新定位。")
        }
        request.preferredLocale = Locale(identifier: "zh_CN")
        let items = try await request.mapItems
        guard let address = items.first?.address?.fullAddress, !address.isEmpty else {
            throw CampusError.malformed("无法读取当前位置的地址，请重新定位。")
        }
        return address
    }
}
