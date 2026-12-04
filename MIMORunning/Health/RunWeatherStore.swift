import Foundation
import CoreLocation
import WeatherKit
import Observation

// MARK: - 홈 날씨 — 위치·예보 조회 (설계 2026-12-05-home-weather-design.md)
//
// 위치 권한은 사용자가 "날씨 보기"를 누를 때만 묻는다. 좌표는 WeatherKit 조회에만 쓰고 저장하지 않는다 —
// 기기에 남기는 것은 시간 예보와 받은 시각뿐.

@MainActor
@Observable
final class RunWeatherStore: NSObject {
    static let shared = RunWeatherStore()

    enum Access { case notAsked, allowed, denied }

    private(set) var hours: [RunHour] = []
    private(set) var access: Access = .notAsked
    /// 위치를 못 써서 최근 야외 러닝 출발 지점의 예보를 보여 주는 중
    private(set) var usesLastRun = false
    private(set) var isLoading = false

    private var fetchedAt: Date?
    private let manager = CLLocationManager()
    private var locationWaiters: [CheckedContinuation<CLLocation?, Never>] = []
    private var authWaiters: [CheckedContinuation<Void, Never>] = []

    private static let cacheKey = "mimo.homeWeather.v1"
    private static let staleAfter: TimeInterval = 30 * 60

    private struct Cache: Codable {
        let hours: [RunHour]
        let fetchedAt: Date
        let usesLastRun: Bool
    }

    private override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
        access = Self.access(from: manager.authorizationStatus)
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let c = try? JSONDecoder().decode(Cache.self, from: data) {
            hours = c.hours
            fetchedAt = c.fetchedAt
            usesLastRun = c.usesLastRun
        }
    }

    /// 권한을 묻지 않는다. 아직 안 물었으면 아무것도 하지 않는다.
    func refresh(fallback: CLLocationCoordinate2D?) async {
        access = Self.access(from: manager.authorizationStatus)
        guard access != .notAsked, !isLoading else { return }
        let wantsLastRun = access == .denied
        if let fetchedAt, Date().timeIntervalSince(fetchedAt) < Self.staleAfter,
           usesLastRun == wantsLastRun, !hours.isEmpty { return }

        isLoading = true
        defer { isLoading = false }

        var location: CLLocation?
        if access == .allowed { location = await currentLocation() }
        let fromLastRun = location == nil
        if location == nil, let f = fallback {
            location = CLLocation(latitude: f.latitude, longitude: f.longitude)
        }
        guard let location else { return }

        let now = Date()
        let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        do {
            let forecast = try await WeatherService.shared.weather(
                for: location, including: .hourly(startDate: start, endDate: start.addingTimeInterval(25 * 3600)))
            let fresh = forecast.forecast.map { h in
                RunHour(date: h.date,
                        symbol: h.symbolName,
                        tempC: h.temperature.converted(to: .celsius).value,
                        feelsC: h.apparentTemperature.converted(to: .celsius).value,
                        precipChance: h.precipitationChance,
                        precipMM: h.precipitationAmount.converted(to: .millimeters).value,
                        windKmh: h.wind.speed.converted(to: .kilometersPerHour).value,
                        isDaylight: h.isDaylight)
            }
            guard !fresh.isEmpty else { return }
            hours = fresh
            fetchedAt = now
            usesLastRun = fromLastRun
            if let data = try? JSONEncoder().encode(Cache(hours: fresh, fetchedAt: now, usesLastRun: fromLastRun)) {
                UserDefaults.standard.set(data, forKey: Self.cacheKey)
            }
        } catch {
            // 실패하면 남아 있는 예보를 그대로 둔다(지난 시간은 화면에서 빠진다)
            #if DEBUG
            print("[홈 날씨] WeatherKit 실패: \(error.localizedDescription)")
            #endif
        }
    }

    /// "날씨 보기" 버튼 — 여기서만 권한을 묻는다
    func requestAccess(fallback: CLLocationCoordinate2D?) async {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { c in
                authWaiters.append(c)
                manager.requestWhenInUseAuthorization()
            }
        }
        await refresh(fallback: fallback)
    }

    private func currentLocation() async -> CLLocation? {
        await withCheckedContinuation { c in
            locationWaiters.append(c)
            if locationWaiters.count == 1 { manager.requestLocation() }
        }
    }

    private func finishLocation(_ location: CLLocation?) {
        let waiters = locationWaiters
        locationWaiters = []
        waiters.forEach { $0.resume(returning: location) }
    }

    private func authorizationChanged() {
        let status = manager.authorizationStatus
        access = Self.access(from: status)
        guard status != .notDetermined else { return }
        let waiters = authWaiters
        authWaiters = []
        waiters.forEach { $0.resume() }
    }

    private static func access(from status: CLAuthorizationStatus) -> Access {
        switch status {
        case .notDetermined: .notAsked
        case .authorizedAlways, .authorizedWhenInUse: .allowed
        default: .denied
        }
    }
}

extension RunWeatherStore: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.authorizationChanged() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finishLocation(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finishLocation(nil) }
    }
}
