import Foundation
import CoreLocation
import WeatherKit

// MARK: - Sleep score

enum SleepGrade: String, Codable {
    case excellent, good, fair, insufficient, poor

    var label: String {
        let L = AppLanguage.shared
        return switch self {
        case .excellent:    L.s("매우 높음", "Excellent", ja: "とても高い")
        case .good:         L.s("높음",     "Good", ja: "高い")
        case .fair:         L.s("보통",     "Fair", ja: "普通")
        case .insufficient: L.s("낮음",     "Poor", ja: "低い")
        case .poor:         L.s("매우낮음", "Very Poor", ja: "とても低い")
        }
    }
}

/// 애플 수면 점수와 동일한 3요소 구조(시간 50 / 일관성 30 / 중단 20)를
/// 따르되, 애플의 실제 알고리즘은 비공개이므로 값은 일치하지 않는다.
/// 관측 오차 범위: 대체로 ±10점, 수면이 분절된 날은 더 벌어질 수 있음.
/// 앱 내부에서 일관된 상대 비교 지표로 사용한다.
/// Labelled "수면상태" (not "수면 점수") to distinguish from Apple's proprietary score.
struct SleepScore: Codable {
    let score: Int         // 0–100
    let grade: SleepGrade
    let sleepHours: Double // underlying duration, used by InsightEngine

    static let displayName = "수면상태"

    var isInsufficient: Bool { score < 61 }  // 낮음(41-60) + 매우낮음(≤40) 모두 경고
    var chipLabel: String { grade.label }

    // MARK: Factory

    static func compute(durationHours: Double, consistencyPts: Int, interruptionPts: Int) -> SleepScore {
        let durPts = durationScore(hours: durationHours, goalHours: sleepGoalHours())
        let total  = max(0, min(100, durPts + consistencyPts + interruptionPts))
        let grade: SleepGrade
        // iOS 26.2 기준: 80=보통, 81=높음 / 95=높음, 96=매우높음
        switch total {
        case 96...: grade = .excellent      // 매우높음: ≥96
        case 81..<96: grade = .good         // 높음: 81–95
        case 61..<81: grade = .fair         // 보통: 61–80
        case 41..<61: grade = .insufficient // 낮음: 41–60
        default: grade = .poor              // 매우낮음: ≤40
        }
        // 디버그 로그는 querySleepScore 에서 출력 (편차·이력 수·각성 횟수까지 포함)
        return SleepScore(score: total, grade: grade, sleepHours: durationHours)
    }

    /// 수면 목표 대비 비선형 배점 (0–50점). Apple 역산 기반 구간.
    static func durationScore(hours: Double, goalHours: Double = 8.0) -> Int {
        let ratio = hours / goalHours
        switch ratio {
        case 0.95...:     return 50
        case 0.85..<0.95: return 44 + Int(((ratio - 0.85) / 0.10 * 6).rounded())
        case 0.75..<0.85: return 37 + Int(((ratio - 0.75) / 0.10 * 7).rounded())
        case 0.65..<0.75: return 29 + Int(((ratio - 0.65) / 0.10 * 8).rounded())
        case 0.50..<0.65: return 16 + Int(((ratio - 0.50) / 0.15 * 13).rounded())
        default:          return max(0, Int((ratio / 0.50 * 16).rounded()))
        }
    }

    /// HealthKit 수면 스케줄 → UserDefaults → 기본 8시간 순으로 목표 시간 조회.
    static func sleepGoalHours() -> Double {
        // TODO: iOS 17+ HKSleepScheduleQuery 지원 시 HealthKit 우선 조회로 교체
        return UserDefaults.standard.object(forKey: "sleepGoalHours") as? Double ?? 8.0
    }
}

// MARK: - Models

struct WeatherSnapshot: Codable {
    let tempC: Double
    let precipitation: Double   // mm in the hour
    let windKmh: Double

    var isHot:     Bool { tempC >= 28 }
    var isCold:    Bool { tempC <= 2 }
    var isRainy:   Bool { precipitation > 0.1 }
    var isWindy:   Bool { windKmh >= 20 }
    var isAdverse: Bool { isHot || isCold || isRainy || isWindy }

    /// 러닝 시작 시각 기준 아이콘 — 밤(19시~6시)엔 해 대신 달.
    func systemIcon(at date: Date) -> String {
        let night = Self.isNight(date)
        if isRainy { return night ? "cloud.moon.rain.fill" : "cloud.rain.fill" }
        if isHot   { return night ? "moon.fill" : "sun.max.fill" }
        if isCold  { return "snowflake" }
        if isWindy { return "wind" }
        return night ? "cloud.moon.fill" : "cloud.sun.fill"
    }

    /// 날씨 스냅샷 없이 HealthKit 기온·습도만 있을 때의 아이콘 — 인사이트 카드·구간 기록 카드가 같은 값을 쓴다.
    static func icon(tempC: Double, humidityPercent: Double?, at date: Date) -> String {
        let night = isNight(date)
        if let h = humidityPercent, h >= 80 { return night ? "cloud.moon.rain.fill" : "cloud.rain.fill" }
        if tempC >= 28 { return night ? "moon.fill" : "sun.max.fill" }
        if tempC <= 2  { return "snowflake" }
        return night ? "cloud.moon.fill" : "cloud.sun.fill"
    }

    /// 해 진 뒤·해 뜨기 전인가 — 서울 기준 월 중순 해돋이·해넘이(시, 소수). 19~6시 고정이면 10월 18:10(해넘이 17:55 무렵)
    /// 러닝에 해 아이콘이 나왔다(2026-10-14). 앱 사용자가 국내 중심이라 서울 값으로 충분하다(다른 지역은 몇십 분 차).
    static let seoulSunrise: [Double] = [7.75, 7.4, 6.75, 6.0, 5.4, 5.2, 5.3, 5.75, 6.2, 6.6, 7.1, 7.6]
    static let seoulSunset:  [Double] = [17.65, 18.15, 18.6, 19.05, 19.45, 19.9, 19.9, 19.5, 18.85, 17.9, 17.4, 17.25]
    static func isNight(_ date: Date) -> Bool {
        let c = Calendar.current.dateComponents([.month, .hour, .minute], from: date)
        let m = max(1, min(12, c.month ?? 1)) - 1
        let t = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        return t >= seoulSunset[m] || t < seoulSunrise[m]
    }

    var formattedTemp: String { String(format: "%.0f°C", tempC) }
}

struct ActivityCondition: Codable {
    var weather: WeatherSnapshot?
    var sleepScore: SleepScore?
    var hrvRecovery: HRVRecovery?
    /// 수면 조회를 완료했음을 표시(HRV는 더 이상 여기서 보지 않는다 — MRHRVTrend). 이전 캐시는 false로 디코딩되어 1회 재조회 후 true로 갱신.
    var sleepChecked: Bool = false
    /// 수면 점수 계산 공식 버전. 공식 변경 시 올려서 기존 캐시를 자동 무효화.
    /// 이전 캐시는 필드 없으므로 0으로 디코딩 → 자동 재계산 트리거.
    var sleepVersion: Int = 0

    static let currentSleepVersion = 19  // v19: 과보정 롤백 — asleep 합산·순환편차·26.2 등급만 유지

    nonisolated init(weather: WeatherSnapshot? = nil, sleepScore: SleepScore? = nil, hrvRecovery: HRVRecovery? = nil, sleepChecked: Bool = false, sleepVersion: Int = 0) {
        self.weather = weather
        self.sleepScore = sleepScore
        self.hrvRecovery = hrvRecovery
        self.sleepChecked = sleepChecked
        self.sleepVersion = sleepVersion
    }

    var hasAdverseSignal: Bool {
        weather?.isAdverse == true
    }
}

// MARK: - Condition cache (memory + disk, keyed by activity UUID)

actor ConditionCache {
    static let shared = ConditionCache()
    private init() {}

    private var store: [UUID: ActivityCondition] = [:]

    private static let cacheDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MIMOCondition", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private func cacheURL(_ id: UUID) -> URL {
        Self.cacheDir.appendingPathComponent("condition_\(id.uuidString).json")
    }

    /// Checks memory first, then disk on miss. Returns nil only if truly unavailable.
    func condition(for activityID: UUID) -> ActivityCondition? {
        if let hit = store[activityID] { return hit }
        guard let data = try? Data(contentsOf: cacheURL(activityID)),
              let disk = try? JSONDecoder().decode(ActivityCondition.self, from: data)
        else { return nil }
        store[activityID] = disk
        return disk
    }

    /// Saves to memory and disk atomically.
    func cache(_ condition: ActivityCondition, for activityID: UUID) {
        store[activityID] = condition
        guard let data = try? JSONEncoder().encode(condition) else { return }
        try? data.write(to: cacheURL(activityID), options: .atomic)
    }
}

// MARK: - Weather fetch (Apple WeatherKit)

// Open-Meteo 무료 API는 비상업용만 허용 — 구독 앱이라 약관 위반이었고, 출발 좌표가 해외 서버 로그에 90일 남았다.
// WeatherKit은 Apple 개발자 멤버십에 포함(월 50만 호출)되고, 기록 날씨는 2021-08-01부터 받을 수 있다(2026-10-19 교체).
// 이미 캐시된 옛 Open-Meteo 값(ConditionCache)은 그대로 둔다 — 같은 시간대 값이라 표시 차이가 거의 없다.

/// 날씨 조회 실패 기억(앱 실행 중 메모리만) — 실패한 러닝을 열 때마다 WeatherKit을 다시 부르지 않게 한다.
/// 디스크에 남기지 않으므로 앱을 다시 켜면 한 번 더 시도한다(오프라인이던 기록이 나중에 채워지게).
actor WeatherFailureGate {
    static let shared = WeatherFailureGate()
    private init() {}
    /// 실패 뒤 다시 시도하기까지 기다리는 시간
    static let retryInterval: TimeInterval = 10 * 60
    private var lastFailure: [Int: Date] = [:]

    func shouldTry(_ key: Int, now: Date = Date()) -> Bool {
        guard let t = lastFailure[key] else { return true }
        return now.timeIntervalSince(t) >= Self.retryInterval
    }
    func markFailed(_ key: Int, now: Date = Date()) { lastFailure[key] = now }
    func clear(_ key: Int) { lastFailure[key] = nil }
}

struct ConditionService {

    /// WeatherKit 기록 날씨가 시작되는 날(2021-08-01) — 이보다 앞선 러닝은 요청해도 늘 실패하므로 부르지 않는다.
    static let weatherHistoryStart: Date = {
        var c = DateComponents(); c.year = 2021; c.month = 8; c.day = 1
        return Calendar(identifier: .gregorian).date(from: c) ?? .distantPast
    }()

    /// 러닝 시작 시각이 든 1시간의 날씨. 좌표가 없거나, 조회 실패(네트워크·권한·2021-08 이전 기록)면 nil.
    /// 실패한 시각은 앱 실행 중 10분 동안 다시 요청하지 않는다(WeatherFailureGate).
    static func fetchWeather(
        date: Date,
        coordinate: CLLocationCoordinate2D?
    ) async -> WeatherSnapshot? {
        guard let coord = coordinate else { return nil }
        guard date >= weatherHistoryStart else { return nil }
        let failKey = Int(date.timeIntervalSince1970)
        guard await WeatherFailureGate.shared.shouldTry(failKey) else { return nil }
        let location = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        // 시작 시각 앞뒤 1시간 — 가장 가까운 시간대를 고른다
        let start = date.addingTimeInterval(-3600)
        let end = date.addingTimeInterval(3600)
        do {
            let hours = try await WeatherService.shared.weather(
                for: location, including: .hourly(startDate: start, endDate: end))
            guard let h = hours.forecast.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) })
            else { await WeatherFailureGate.shared.markFailed(failKey); return nil }
            await WeatherFailureGate.shared.clear(failKey)
            return WeatherSnapshot(
                tempC: h.temperature.converted(to: .celsius).value,
                precipitation: h.precipitationAmount.converted(to: .millimeters).value,
                windKmh: h.wind.speed.converted(to: .kilometersPerHour).value
            )
        } catch {
            #if DEBUG
            print("[날씨] WeatherKit 실패 \(date): \(error.localizedDescription)")
            #endif
            await WeatherFailureGate.shared.markFailed(failKey)
            return nil
        }
    }
}
