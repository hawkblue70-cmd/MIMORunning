import Foundation
import SwiftUI
import Combine
import HealthKit

// ⚠ 두 배열로 나눠 그리면 날짜 순서가 무너진다.
//   계획 유무가 아니라 대회 날짜가 정렬 기준이다.
enum MRRaceItem: Identifiable {
    case planned(MRGoalCheck)
    case planless(MRTargetRace)
    /// A 계획 안의 "대회 주"로 흡수된 튠업 — 독립 계획 없음
    case tuneUp(MRTargetRace, planName: String)

    var id: String {
        switch self {
        case .planned(let c):     return c.race.id.uuidString
        case .planless(let r):    return r.id.uuidString
        case .tuneUp(let r, _):   return r.id.uuidString
        }
    }
    var date: Date {
        switch self {
        case .planned(let c):     return c.race.date
        case .planless(let r):    return r.date
        case .tuneUp(let r, _):   return r.date
        }
    }
}

/// 엔진 파이프라인 전체를 한 번 돌리고 결과를 들고 있는다.
///
/// ⚠ HealthKit 읽기가 수 초 걸리므로 화면마다 다시 돌리면 안 된다.
///   앱에 하나만 두고 `@EnvironmentObject`로 공유한다.
@MainActor
final class MREngineStore: ObservableObject {

    enum State { case idle, loading, ready, failed(String) }

    @Published var state: State = .idle
    @Published var userInput = MRUserInputStore.load()

    // 결과
    @Published private(set) var runs: [MRWorkout] = []
    @Published private(set) var phys = MRPhysiology()
    @Published private(set) var heat = MRHeatModel()
    /// 기온 보정 심박 — 심박을 과거와 비교·판정하는 모든 자리가 이 모델 하나를 쓴다.
    @Published private(set) var heatHR = MRHeatHRModel()
    @Published private(set) var hrPace = MRHRPaceModel()
    @Published private(set) var easyPaceLookup: MRHRPaceLookup?
    @Published private(set) var efforts: [MRRaceEffort] = []
    /// 예측 앵커 후보(550일 창 안에서 다시 고른 노력 포함) — `mrAnchorPool`
    @Published private(set) var anchorPool: [MRRaceEffort] = []
    @Published private(set) var fit = MRExponentFit()
    @Published private(set) var profile = MRProfile()
    @Published private(set) var predictions: [MRPrediction] = []
    /// 역치 페이스·심박 최근 6개월 월별 추세(월말 기준 + 지금, 날짜 오름차순). 성장 탭 카드가 쓴다.
    /// 설계: docs/superpowers/specs/2026-10-01-threshold-estimate-design.md
    @Published private(set) var thresholdTrend: MRThresholdTrendResult?
    /// 성장 탭 안정시 심박 추세(월별 중앙값). 표본 부족이면 nil — 카드가 빠진다.
    @Published private(set) var restingHRTrend: MRRestingHRTrend?
    @Published private(set) var plans: [MRRacePlan] = []
    @Published private(set) var checks: [MRGoalCheck] = []
    @Published private(set) var planlessRaces: [MRTargetRace] = []
    /// A 계획의 "대회 주"로 흡수된 튠업 대회와 그 계획 이름
    @Published private(set) var absorbedTuneUps: [(race: MRTargetRace, planName: String)] = []
    @Published private(set) var advice: [MRAdvice] = []
    @Published private(set) var streakWeeks: Int = 0
    /// 수면 HRV 밤별 중앙값(60일). 총평·조언이 `mrHRVTrend(nights:asOf:)`로 러닝 날짜 기준 추세를 만든다.
    @Published private(set) var hrvNights: [(date: Date, value: Double)] = []
    /// 밤 활력 징후 — 호흡수(회/분)·손목 온도(°C) 밤 값. 아침 제안 이상 징후 규칙만 쓴다(화면 없음). HRV와 같이 읽는다.
    private var respNights: [(date: Date, value: Double)] = []
    /// 밤별 잠든 시간(시간) — 아침 강도 판정의 짧은 수면 관문(MRIntensityGate.shortSleep)
    private var sleepNights: [(date: Date, value: Double)] = []
    private var tempNights: [(date: Date, value: Double)] = []
    /// 활력 징후 캐시를 한 번이라도 읽었나 — 업데이트 직후엔 HRV 캐시가 신선해도 활력 징후가 없어 재조회해야 한다
    private var vitalsLoaded = false
    /// 앱 쪽 고강도 판정(분류 유형·체감 강도·존 분포)으로 고강도인 러닝의 시작 시각. 홈이 주입한다(`updateHardRunStarts`).
    /// 엔진의 `isInterval`은 WorkoutKit 구조화 운동만 잡아 "인터벌"로 분류된 일반 러닝을 놓친다 — 아침 제안·hrvReady가 이걸 합쳐 본다.
    @Published private(set) var hardRunStarts: Set<Date> = []
    /// 앱 저장 유형이 포인트 유형(인터벌·템포·빌드업·거리주·대회)인 러닝의 시작 시각 → 유형. 최근 180일, 홈이 주입(`updatePointRunTypes`).
    /// 고강도 집합(15일)으로는 지난 주차의 포인트 완료와 대회 없을 때 번갈이를 못 본다.
    @Published private(set) var pointRunTypes: [Date: WorkoutType] = [:]
    /// 앱 저장 유형 전부(이지런·롱런 포함) — 훈련일지 러닝 줄의 이름 표시용. 최근 180일, 홈이 주입(`updateRunTypes`).
    /// 판정에는 쓰지 않는다(포인트 완료·번갈이는 `pointRunTypes`).
    @Published private(set) var runTypes: [Date: WorkoutType] = [:]

    /// 본인 최근 인터벌 요약(최근 12주 인터벌 유형 최신 3건, 오래된 → 최근). 홈이 주입(`updateRecentIntervals`).
    @Published private(set) var recentIntervals: [MRIntervalHistory] = []

    /// 본인 강도 훈련 습관 간격 — 계획·리듬이 쓴다. 러닝·주입값에서 그때그때 계산.
    /// 실제로 힘들게 뛴 러닝(최근 84일) → 근거("강도 8" · "존4+ 14분"). 홈이 주입(`updateIntenseRuns`). 습관 간격의 재료.
    @Published private(set) var intenseRuns: [Date: String] = [:]
    /// 홈이 한 번이라도 넣어 줬는가 — 그 전에는 강도 훈련이 0건으로 보여 습관이 "3주"로 잘못 잡힌다.
    private var intenseRunsInjected = false
    private var pointHabitEveryWeeks: Int? { pointHabitEveryWeeks(runs: runs, asOf: Date()) }
    /// asOf 재계산용 — asOf 이전 러닝·강도 러닝만으로 센다.
    private func pointHabitEveryWeeks(runs: [MRWorkout], asOf: Date) -> Int? {
        guard intenseRunsInjected else { return nil }   // 모름 → 주당 횟수 규칙만(폴백)
        return mrHabitualPointEveryWeeks(runs: runs, intenseStarts: Set(intenseRuns.keys.filter { $0 < asOf }), asOf: asOf)
    }
    /// 월간 계획 카드용(읽기 전용) — 강도 훈련 습관 간격. 설계 2026-10-07-monthly-volume-goal-design.md
    var monthlyPlanPointHabit: Int? { pointHabitEveryWeeks }
    @Published private(set) var todayCard: MRTodayCard?
    @Published private(set) var raceDayCard: MRRaceDayCard?
    @Published private(set) var backtest: [MRBacktestRow] = []
    /// 워치 VO2max 전체 이력 — 나 탭 대회 기록의 환산표 비교 줄용(refreshDetail에서 채움)
    @Published private(set) var vo2Samples: [(date: Date, value: Double)] = []
    /// 대회 준비 비교(B) — 등록 대회 id(uuidString) → 결과. 비교할 지난 대회가 없으면 항목 없음.
    @Published private(set) var prepComparisons: [String: MRPrepComparison.Result] = [:]
    @Published private(set) var drift = MRDriftModel()
    @Published private(set) var profileFull = MRProfileFull()
    @Published private(set) var gaps: [MRGap] = []
    @Published private(set) var stepsDaily: [Date: Double] = [:]
    @Published private(set) var healthMetrics = MRHealthMetrics()
    @Published var adviceLog = MRAdviceLogStore.load()

    // 로컬 저장: backtest / advice 재계산용
    private var rhrSamples: [(date: Date, value: Double)] = []
    private var rhrLastFetchedAt: Date? = nil
    private var hrvLastFetchedAt: Date? = nil
    // 대회별 계획 시작 월요일 고정값 (MeView에서 스냅샷 앵커로 업데이트).
    // refreshCore와 recomputePlans가 동일한 앵커를 참조해 계획 길이를 일치시킨다.
    private var storedSnapshotAnchors: [String: Date] = [:]
    /// 스냅샷 주차(mrArchiveKey → 확정 주차). 자기 계획 있는 단거리의 "따르는 주"와 이번 주 목표는 이 값을 쓴다 —
    /// 라이브 재계산 값은 오늘 프로필로 다시 만들어져 주차표(스냅샷)와 어긋날 수 있다.
    private var storedSnapshotWeeks: [String: [MRPlanWeekSummary]] = [:]
    /// 끝난 대회 중 자기 계획(스냅샷)이 있던 것 — 나 탭이 대회 다음 날 예정 목록에서 지워도(deletePastRaces)
    /// A 계획은 그 대회의 겹치는 주를 계속 "따른" 것으로 다시 만든다. 사용자가 지운 대회(분리 스냅샷)는 넣지 않는다.
    private var storedFinishedRaces: [MRTargetRace] = []

    // v3: 조회 범위 400일 → 1200일(2026-10-02). 옛 캐시는 범위가 좁아 버린다.
    private static let rhrCacheDateKey    = "mimo.rhrCache.fetchedAt.v3"
    private static let rhrCacheSamplesKey = "mimo.rhrCache.samples.v3"

    private func loadPersistedRHR() -> (fetchedAt: Date, samples: [(date: Date, value: Double)])? {
        let ud = UserDefaults.standard
        guard let ts = ud.object(forKey: Self.rhrCacheDateKey) as? Double,
              let rawArr = ud.array(forKey: Self.rhrCacheSamplesKey) as? [[Double]] else { return nil }
        let samples = rawArr.compactMap { arr -> (date: Date, value: Double)? in
            guard arr.count == 2 else { return nil }
            return (Date(timeIntervalSince1970: arr[0]), arr[1])
        }
        guard !samples.isEmpty else { return nil }
        return (Date(timeIntervalSince1970: ts), samples)
    }

    private func persistRHR(fetchedAt: Date, samples: [(date: Date, value: Double)]) {
        let ud = UserDefaults.standard
        ud.set(fetchedAt.timeIntervalSince1970, forKey: Self.rhrCacheDateKey)
        ud.set(samples.map { [$0.date.timeIntervalSince1970, $0.value] }, forKey: Self.rhrCacheSamplesKey)
    }

    private static let hrvCacheDateKey   = "mimo.hrvCache.fetchedAt"
    private static let hrvCacheNightsKey = "mimo.hrvCache.nights"
    private static let hrvCacheRuleKey   = "mimo.hrvCache.rule"
    /// 밤 묶기 규칙 버전 — 바뀌면 캐시를 버리고 다시 읽는다. 1 = 창 규칙(15시~12시) · 2 = 잠든 구간 한정(2026-09-23)
    ///   · 3 = 수면 세션(잠깐 깬 시간 포함, 2026-10-09)
    private static let hrvNightRuleVersion = 3
    /// 처음 한 번 400일을 읽었는지(값 = 그때의 밤 묶기 규칙 버전) — 이후엔 60일만 읽어 저장값에 덧붙인다(2026-11-11)
    private static let hrvBackfillKey = "mimo.hrvCache.backfill400"
    private static let hrvBackfillDays = 400
    private static let hrvRecentDays = 60

    private func loadPersistedHRV() -> (fetchedAt: Date, nights: [(date: Date, value: Double)])? {
        let ud = UserDefaults.standard
        // 다른 규칙으로 만든 밤 값은 쓰지 않는다 — 오늘 밤이 있어도 재조회로 간다
        guard ud.integer(forKey: Self.hrvCacheRuleKey) == Self.hrvNightRuleVersion else { return nil }
        guard let ts = ud.object(forKey: Self.hrvCacheDateKey) as? Double,
              let rawArr = ud.array(forKey: Self.hrvCacheNightsKey) as? [[Double]] else { return nil }
        let nights = rawArr.compactMap { arr -> (date: Date, value: Double)? in
            guard arr.count == 2 else { return nil }
            return (Date(timeIntervalSince1970: arr[0]), arr[1])
        }
        guard !nights.isEmpty else { return nil }
        return (Date(timeIntervalSince1970: ts), nights)
    }

    // 활력 징후 캐시 — HRV 캐시와 같은 시점에 저장·복원. 빈 배열도 '읽음'으로 남긴다(워치 없이 자는 사람이 매번 재조회하지 않게).
    private static let vitalRespKey = "mimo.vitalCache.resp.v1"
    private static let vitalTempKey = "mimo.vitalCache.temp.v1"
    private static let sleepNightsKey = "mimo.sleepNights.v1"

    private func loadPersistedVitals() -> (resp: [(date: Date, value: Double)], temp: [(date: Date, value: Double)])? {
        let ud = UserDefaults.standard
        guard ud.integer(forKey: Self.hrvCacheRuleKey) == Self.hrvNightRuleVersion,
              let r = ud.array(forKey: Self.vitalRespKey) as? [[Double]],
              let t = ud.array(forKey: Self.vitalTempKey) as? [[Double]] else { return nil }
        func decode(_ a: [[Double]]) -> [(date: Date, value: Double)] {
            a.compactMap { $0.count == 2 ? (Date(timeIntervalSince1970: $0[0]), $0[1]) : nil }
        }
        return (decode(r), decode(t))
    }

    /// 저장된 밤별 잠든 시간에서 그날(러닝한 날) 아침까지의 밤 — 러닝 뒤 총평의 짧은 수면 관문용. 없으면 nil.
    static func persistedSleepHours(asOf: Date, calendar: Calendar = .current) -> Double? {
        guard let a = UserDefaults.standard.array(forKey: sleepNightsKey) as? [[Double]] else { return nil }
        return a.last(where: { $0.count == 2 && calendar.isDate(Date(timeIntervalSince1970: $0[0]), inSameDayAs: asOf) })?[1]
    }

    /// 그날(러닝 날짜) 아침 전 28밤의 잠든 시간 중앙값 — 밸런스 탭 수면 막대 기준. 그날 밤은 제외, 7밤 미만이면 nil.
    static func usualSleepHours(nights: [(date: Date, value: Double)], asOf: Date, calendar: Calendar = .current) -> Double? {
        let dayStart = calendar.startOfDay(for: asOf)
        guard let from = calendar.date(byAdding: .day, value: -28, to: dayStart) else { return nil }
        let vals = nights.filter { $0.date >= from && $0.date < dayStart }.map(\.value)
        return vals.count >= 7 ? mrMedian(vals) : nil
    }

    /// 저장된 밤별 잠든 시간(sleepNightsKey)으로 본인 평소 수면 시간. 없거나 7밤 미만이면 nil.
    static func persistedUsualSleepHours(asOf: Date, calendar: Calendar = .current) -> Double? {
        guard let a = UserDefaults.standard.array(forKey: sleepNightsKey) as? [[Double]] else { return nil }
        let nights = a.compactMap { $0.count == 2 ? (date: Date(timeIntervalSince1970: $0[0]), value: $0[1]) : nil }
        return usualSleepHours(nights: nights, asOf: asOf, calendar: calendar)
    }

    /// 그날(러닝 날짜) 밤 HRV가 평소(4주)보다 15% 넘게 낮았나 — 총평·아침 근거의 "(평소보다 낮음)"과 같은 판정.
    /// 러닝 뒤 "같은 페이스 심박이 높다" 원인 자리에 쓴다(2026-11-11: 아침 HRV 64 · 평소 81인데 "컨디션"으로만 나왔다).
    static func persistedLastNightHRVLow(asOf: Date, calendar: Calendar = .current) -> Bool {
        let ud = UserDefaults.standard
        guard ud.integer(forKey: hrvCacheRuleKey) == hrvNightRuleVersion,
              let raw = ud.array(forKey: hrvCacheNightsKey) as? [[Double]] else { return false }
        let nights = raw.compactMap { a -> (date: Date, value: Double)? in
            a.count == 2 ? (Date(timeIntervalSince1970: a[0]), a[1]) : nil
        }
        guard let n = nights.last(where: { calendar.isDate($0.date, inSameDayAs: asOf) })?.value,
              let t = mrHRVTrend(nights: nights, asOf: asOf, calendar: calendar) else { return false }
        return MRReadiness.lastNightDeviation(n, trend: t) < 0
    }

    /// 저장된 밤 활력 징후로 그날 아침의 이상 징후(손목 온도·호흡수) — 러닝 뒤 "같은 페이스 심박이 높다" 문장이
    /// 아침 카드와 같은 사실을 원인 자리에 적도록(2026-10-18). 캐시가 없거나 벗어난 게 없으면 nil.
    static func persistedVitalSignal(asOf: Date) -> MRVitalSignal? {
        let ud = UserDefaults.standard
        guard ud.integer(forKey: hrvCacheRuleKey) == hrvNightRuleVersion,
              let r = ud.array(forKey: vitalRespKey) as? [[Double]],
              let t = ud.array(forKey: vitalTempKey) as? [[Double]] else { return nil }
        func decode(_ a: [[Double]]) -> [(date: Date, value: Double)] {
            a.compactMap { $0.count == 2 ? (Date(timeIntervalSince1970: $0[0]), $0[1]) : nil }
        }
        return mrVitalSignal(respNights: decode(r), tempNights: decode(t), asOf: asOf)
    }

    private func persistVitals(resp: [(date: Date, value: Double)], temp: [(date: Date, value: Double)]) {
        let ud = UserDefaults.standard
        ud.set(resp.map { [$0.date.timeIntervalSince1970, $0.value] }, forKey: Self.vitalRespKey)
        ud.set(temp.map { [$0.date.timeIntervalSince1970, $0.value] }, forKey: Self.vitalTempKey)
    }

    private func persistHRV(fetchedAt: Date, nights: [(date: Date, value: Double)]) {
        let ud = UserDefaults.standard
        ud.set(fetchedAt.timeIntervalSince1970, forKey: Self.hrvCacheDateKey)
        ud.set(nights.map { [$0.date.timeIntervalSince1970, $0.value] }, forKey: Self.hrvCacheNightsKey)
        ud.set(Self.hrvNightRuleVersion, forKey: Self.hrvCacheRuleKey)
    }
    private var storedDob: Date? = nil
    private var storedSex: MRSex = .unknown
    private var storedStrengthPerWeek: Double = 0
    private var storedFatigue: [MRLongRunFatigue] = []
    private var storedCadenceShift: MRFormShift? = nil
    private var storedConfirmedMatches: [PersistedRaceMatch] = []
    /// 대회 준비 비교를 마지막으로 계산한 날(자정) — 날이 바뀌면 D-N·창이 달라지므로 다시 계산한다.
    private var prepComputedDay: Date?
    /// 지난 시점 예상 기록 메모 — "종목|시점 자정" → 분(nil도 기억). 러닝·안정심박·기온 모델이 바뀌면 비운다.
    private var asOfMemo: [String: Double?] = [:]
    private var asOfMemoStamp = ""
    private var storedSigmaObs: Double = 0
    /// 러닝 직전·직후 역치 추정 메모 — 키 = 러닝 시작 시각. 러닝 목록이 바뀌면(refreshCore·증분 재읽기) 비운다.
    private var thresholdChangeMemo: [Date: (before: MRThresholdEstimate?, after: MRThresholdEstimate?)] = [:]

    /// 뷰에서 주입 — HealthKitManager.persistedConfirmedMatches() 래퍼.
    /// refreshBacktest 진입부에서 storedConfirmedMatches가 비었을 때 폴백으로 호출.
    var persistedMatchesProvider: (() -> [PersistedRaceMatch]) = { [] }
    /// 대회 준비 비교(B) — 확정 매칭 → 대회 DB 시리즈. 앱 수준(ContentView)이 RaceDetector로 채운다.
    var seriesForMatch: (PersistedRaceMatch) -> String? = { _ in nil }
    /// 대회 준비 비교(B) — 등록 대회(이름·날짜) → 대회 DB 시리즈.
    var seriesForRace: (String, Date) -> String? = { _, _ in nil }

    /// 백테스트 중복 계산 방지 — updateConfirmedMatches는 앱 수준(ContentView)·성장 탭 두 곳에서
    /// 같은 목록으로 거의 동시에 불릴 수 있고, refreshDetail의 백테스트와도 겹친다.
    /// 같은 키가 계산 중이면 건너뛰고, 늦게 끝난 이전 키 결과는 버린다(최신 요청 키만 반영).
    private var backtestInFlightKeys: Set<String> = []
    private var backtestLatestKey: String? = nil

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    var halfEquivMin: Double {
        predictions.first { $0.label == "하프" }?.midMin ?? 0
    }
    // 회귀(hrPace)는 그래프용으로만 쓴다.
    // 이지 페이스 값은 항상 실측 구간 중앙값(easyPaceLookup)에서 가져온다.
    var easyPaceSecPerKm: Double? { easyPaceLookup?.paceSec }

    var raceItems: [MRRaceItem] {
        (checks.map { MRRaceItem.planned($0) }
         + planlessRaces.map { MRRaceItem.planless($0) }
         + absorbedTuneUps.map { MRRaceItem.tuneUp($0.race, planName: $0.planName) })
            .sorted { $0.date < $1.date }
    }

    /// 계획의 롱런 출발점에서 뺄 대회 러닝 — 앱이 '대회'로 분류한 러닝 + 등록·끝난 대회 날짜·거리(`mrProfile`이 같은 날·±10%로 맞춘다).
    private func planRaceExclusions() -> (starts: Set<Date>, days: [(date: Date, distanceM: Double)]) {
        let starts = Set(pointRunTypes.filter { $0.value == .race }.keys)
        let days = (userInput.races + storedFinishedRaces).map { (date: $0.date, distanceM: $0.distanceM) }
        return (starts, days)
    }

    // MARK: - 주간 거리 상한 열기 (설계 2026-11-21-volume-cap-unlock-design.md)

    /// 대회별 열림 결정 — 시작된 상향은 고정, 시작 전 결정은 조건이 계속 맞을 때만 유지(`MRVolumeUnlockStore.resolve`).
    private var volumeUnlocks: [String: MRVolumeUnlock] = MRVolumeUnlockStore.load()

    /// 직전 14일 중 아침 판정이 '휴식'인 날 수 — 계획 맥락 없이(HRV·안정시 심박·호흡·손목 온도 등 몸 상태 신호만) 그날 아침을 다시 계산한다.
    /// 신호가 비어 있으면 판정이 '휴식'이 되지 않아 0 — 건강 자료가 없는 사용자는 이 조건 없이 판정한다(폴백).
    private var restDayCache: (day: Date, runCount: Int, n: Int)?

    private func restDayCount(asOf now: Date) -> Int {
        let cal = Calendar.current
        // 하루·러닝 수가 같으면 다시 계산하지 않는다 — 나 탭을 열 때마다 아침 판정 14번을 돌리지 않게
        if let c = restDayCache, cal.isDate(c.day, inSameDayAs: now), c.runCount == runs.count { return c.n }
        var n = 0
        for back in 1...MRVolumeUnlockRules.restLookbackDays {
            guard let day = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now)),
                  let morning = cal.date(byAdding: .hour, value: 7, to: day) else { continue }
            if let r = mrReadinessAsOf(runs: runs, phys: phys, heatHR: heatHR, hrvNights: hrvNights,
                                       planPhase: nil, asOf: morning,
                                       restingHR: rhrSamples, respNights: respNights,
                                       tempNights: tempNights, sleepNights: sleepNights),
               r.level == .rest { n += 1 }
        }
        restDayCache = (now, runs.count, n)
        return n
    }

    /// 하프 이상 대회 계획에 넘길 상한 열림 — 상한이 52주 최대에 실제로 걸릴 때만 판정한다.
    private func volumeUnlock(for r: MRTargetRace, planProfile: MRProfile, now: Date) -> MRVolumeUnlock? {
        let cal = Calendar.current
        let key = mrArchiveKey(raceDate: r.date, distanceM: r.distanceM)
        let cap = planProfile.maxWeeklyKm52w
        let base = mrWeeklyVolumeTarget(distanceM: r.distanceM, currentWeeklyKm: max(planProfile.weeklyKm4w, 10),
                                        maxWeekly52w: cap)
        let stored = volumeUnlocks[key]
        guard r.distanceM >= MRDistance.dH, cap > 0, base >= cap - 0.5 else {
            if stored != nil { volumeUnlocks[key] = nil; MRVolumeUnlockStore.save(volumeUnlocks) }
            return nil
        }
        // 이미 시작된 상향은 다시 판정하지 않는다(무거운 아침 판정 14번을 피한다)
        let fresh: MRVolumeUnlockDecision
        if let s = stored, cal.startOfDay(for: s.fromMonday) <= cal.startOfDay(for: now) {
            fresh = .notYet(reason: "고정")
        } else {
            fresh = mrVolumeUnlock(runs: runs, asOf: now, capKm: cap, raceDate: r.date,
                                   restDays: { restDayCount(asOf: now) })
        }
        let result = MRVolumeUnlockStore.resolve(stored: stored, fresh: fresh, today: now)
        if result != stored {
            volumeUnlocks[key] = result
            MRVolumeUnlockStore.save(volumeUnlocks)
        }
        #if DEBUG
        switch (result, fresh) {
        case (let u?, _): print(String(format: "[상한열기] %@ — %@ 주부터 %.0f → %.0fkm (직전 4주 %@)", r.name,
                                       { let f = DateFormatter(); f.dateFormat = "M/d"; return f.string(from: u.fromMonday) }(),
                                       u.baseCapKm, u.raisedCapKm,
                                       u.windowKm.map { String(format: "%.0f", $0) }.joined(separator: "/")))
        case (nil, .notYet(let why)): print("[상한열기] \(r.name) — 아직: \(why)")
        default: break
        }
        #endif
        return result
    }

    // MARK: - 대회 ↔ 계획 짝짓기
    //
    // A 레이스(하프 이상)에만 계획을 만들고, 그 기간 안의 5K·10K(풀 계획 안의 하프)는
    // "대회 주"로 흡수한다. 감싸는 계획이 없는 단거리만 독립 계획을 만든다.
    // refreshCore와 recomputePlans가 같은 규칙을 써야 하므로 한 곳에 둔다.
    private func buildRacePairs(upcoming: [MRTargetRace], profile planProfile: MRProfile,
                                anchors: [String: Date], raceTempByID: [UUID: Double],
                                now: Date, caller: String)
        -> (paired: [(race: MRTargetRace, plan: MRRacePlan?)],
            absorbed: [(race: MRTargetRace, planName: String)]) {
        let cal = Calendar.current
        let he = halfEquivMin
        // 대회 거리 직접 예측(15°C) — 나 탭 대회 비교의 예상 기록과 같은 출처. 표준 거리(±2%)만.
        func directRefMin(_ distanceM: Double) -> Double? {
            predictions.first { abs($0.distanceM - distanceM) / distanceM < 0.02 }?.midMin
        }
        var prevPlanInfo: (date: Date, name: String, distanceM: Double, peakLong: Double, peakVol: Double)? = nil
        var absorbed: [(race: MRTargetRace, planName: String)] = []
        var aPairs: [(race: MRTargetRace, plan: MRRacePlan?)] = []
        #if DEBUG
        print("[강도훈련:기록] 습관 간격=\(pointHabitEveryWeeks.map { "\($0)주" } ?? "없음(폴백)") · 인터벌 기록=\(recentIntervals.last.map { "\(Int($0.repKm * 1000))m×\($0.reps)" } ?? "없음(일반 기준)")")
        // 습관 근거 — 지난 12주 주별로 실제 강도로 센 러닝(롱런 제외)과 근거. "—"는 없음.
        if intenseRunsInjected {
            let cal = Calendar.current
            let thisMon = MRPlanGovernance.weekMonday(of: Date())
            let df = DateFormatter(); df.dateFormat = "M/d"
            let weeks: [String] = (1...12).reversed().compactMap { k in
                guard let mon = cal.date(byAdding: .day, value: -7 * k, to: thisMon),
                      let end = cal.date(byAdding: .day, value: 7, to: mon) else { return nil }
                let ws = runs.filter { $0.start >= mon && $0.start < end }
                guard !ws.isEmpty else { return "\(df.string(from: mon)) 러닝없음" }
                let pr = mrWeekIntenseRun(ws, intenseStarts: Set(intenseRuns.keys))
                let label = pr.map { r in
                    let t = pointRunTypes[r.start]?.koreanLabel ?? "러닝"
                    return "\(t) \(String(format: "%.1f", r.distanceKm ?? 0))km(\(intenseRuns[r.start] ?? ""))"
                } ?? "—"
                return "\(df.string(from: mon)) \(label)"
            }
            print("[강도훈련:습관] " + weeks.joined(separator: " · "))
        }
        #endif

        // ① 자기 계획(앵커)이 있는 단거리 먼저 — A 계획이 겹치는 주에 이 숫자를 따라야 하므로.
        var ownPlanWeeksByKey: [String: [MRPlanWeek]] = [:]
        var shortPairs: [(race: MRTargetRace, plan: MRRacePlan?)] = []
        for r in upcoming where r.distanceM < MRDistance.dH {
            let key = mrArchiveKey(raceDate: r.date, distanceM: r.distanceM)
            guard let anchor = anchors[key] else { continue }
            let pl = mrBuildPlan(raceDate: r.date, distanceM: r.distanceM, today: now,
                                 profile: planProfile, halfEquivMin: he,
                                 easyPaceSecPerKm: easyPaceSecPerKm, heat: heat,
                                 raceTempC: raceTempByID[r.id] ?? MR_REF_TEMP,
                                 runsPerWeek: planProfile.runsPerWeek,
                                 priorRace: nil, forcedMonday: anchor,
                                 pointHabitEveryWeeks: pointHabitEveryWeeks,
                                 intervalHistory: recentIntervals.last,
                                 thresholdPace: thresholdTrend?.current.paceSecPerKm,
                                 nowRefMin: directRefMin(r.distanceM),
                                 caller: caller, raceName: r.name)
            // ⚠ A 계획이 따를 숫자는 사용자가 주차표에서 보는 스냅샷 값이어야 한다.
            //   라이브 주차는 오늘 프로필로 다시 만들어져 스냅샷(48)과 다른 숫자(41)가 나올 수 있고,
            //   그러면 두 카드가 같은 주에 다른 주간 거리를 보여 준다.
            if let pl {
                ownPlanWeeksByKey[key] = MRPlanGovernance.applyingSnapshot(
                    pl.weeks, snapshot: storedSnapshotWeeks[key] ?? [], easyPaceSecPerKm: easyPaceSecPerKm)
            }
            shortPairs.append((r, pl))
        }

        // ② A 레이스(하프 이상)
        for r in upcoming where r.distanceM >= MRDistance.dH {
            let key = mrArchiveKey(raceDate: r.date, distanceM: r.distanceM)
            // 앞선 대회는 반드시 대상 대회보다 하루 이상 앞선 날이어야 한다.
            // 다가오는 앞 대회가 없으면 막 끝난 하프·풀(자기 계획 스냅샷 있음)을 쓴다 — 대회 다음 날 앞 대회가 목록에서 빠지면
            // 풀 계획이 "하프를 따르고 · 대회 주 · 회복 1주 뒤 시작"을 잃고 다시 짜였다(2026-11-15). 플래너가 다음 월요일까지만 쓴다.
            let prior = prevPlanInfo.flatMap { p in
                cal.startOfDay(for: p.date) < cal.startOfDay(for: r.date) ? p : nil
            } ?? storedFinishedRaces
                .filter { f in
                    guard f.distanceM >= MRDistance.dH, f.distanceM < r.distanceM + 1,
                          cal.startOfDay(for: f.date) < cal.startOfDay(for: now),
                          cal.startOfDay(for: f.date) < cal.startOfDay(for: r.date) else { return false }
                    let since = cal.dateComponents([.day], from: cal.startOfDay(for: f.date), to: cal.startOfDay(for: now)).day ?? 99
                    if since <= 7 { return true }
                    // 이 계획이 바로 그 대회 다음 주에 시작했으면 시작 뒤에도 회복 블록·60% 재시작을 계속 쓴다(2026-11-23)
                    guard let anchor = anchors[key],
                          let nextMon = cal.date(byAdding: .day, value: 7, to: MRPlanGovernance.weekMonday(of: f.date)) else { return false }
                    return cal.startOfDay(for: anchor) == cal.startOfDay(for: nextMon)
                }
                .max { $0.date < $1.date }
                .flatMap { f -> (date: Date, name: String, distanceM: Double, peakLong: Double, peakVol: Double)? in
                    let snap = storedSnapshotWeeks[mrArchiveKey(raceDate: f.date, distanceM: f.distanceM)] ?? []
                    guard let long = snap.map(\.longRunKm).max(), let vol = snap.map(\.weeklyKm).max() else { return nil }
                    return (f.date, f.name, f.distanceM, long, vol)
                }
            var tune = mrTuneUpCandidates(for: r, among: upcoming, today: now,
                                          plannedKeys: Set(anchors.keys)).map { t -> MRTuneUpRace in
                var t = t
                t.ownPlanWeeks = ownPlanWeeksByKey[mrArchiveKey(raceDate: t.date, distanceM: t.distanceM)] ?? []
                return t
            }
            // 끝난 단거리 대회(자기 계획 있음) — 지난 주를 다시 시뮬레이션할 때 그 대회를 모르면
            // 겹치던 주가 A 계획 자체 진행(17.7→19.4→21)으로 바뀌고, 대회 뒤 재개 진행·"대회 뒤 14일 강도 훈련 없음"도 사라진다(2026-10-05 10K 다음 날).
            for f in storedFinishedRaces where f.distanceM < MRDistance.dH
                && cal.startOfDay(for: f.date) < cal.startOfDay(for: now)
                && cal.startOfDay(for: f.date) < cal.startOfDay(for: r.date)
                && (prior.map { cal.startOfDay(for: $0.date) < cal.startOfDay(for: f.date) } ?? true)
                && !tune.contains(where: { cal.isDate($0.date, inSameDayAs: f.date) }) {
                let snap = storedSnapshotWeeks[mrArchiveKey(raceDate: f.date, distanceM: f.distanceM)] ?? []
                guard !snap.isEmpty else { continue }
                let weeks = snap.map { s in
                    MRPlanWeek(idx: s.idx, monday: s.monday, phase: s.phase,
                               longRunKm: s.longRunKm, longRunMin: (s.longRunKm * (easyPaceSecPerKm ?? 420) / 60.0).rounded(),
                               weeklyKm: s.weeklyKm, projectedMin: 0, isNewMax: false,
                               breakdown: s.breakdown, point: s.point)
                }
                tune.append(MRTuneUpRace(date: f.date, name: f.name, distanceM: f.distanceM,
                                         hasOwnPlan: true, ownPlanWeeks: weeks))
            }
            tune.sort { $0.date < $1.date }
            let pl = mrBuildPlan(raceDate: r.date, distanceM: r.distanceM, today: now,
                                 profile: planProfile, halfEquivMin: he,
                                 easyPaceSecPerKm: easyPaceSecPerKm, heat: heat,
                                 raceTempC: raceTempByID[r.id] ?? MR_REF_TEMP,
                                 runsPerWeek: planProfile.runsPerWeek,
                                 priorRace: prior, forcedMonday: anchors[key],
                                 tuneUps: tune,
                                 pointHabitEveryWeeks: pointHabitEveryWeeks,
                                 intervalHistory: recentIntervals.last,
                                 thresholdPace: thresholdTrend?.current.paceSecPerKm,
                                 nowRefMin: directRefMin(r.distanceM),
                                 volUnlock: volumeUnlock(for: r, planProfile: planProfile, now: now),
                                 actualWeeklyKm: { [runs] mon in
                                     let end = cal.date(byAdding: .day, value: 7, to: mon) ?? mon
                                     return runs.filter { $0.start >= mon && $0.start < end }.compactMap(\.distanceKm).reduce(0, +)
                                 },
                                 caller: caller, raceName: r.name)
            if let pl {
                prevPlanInfo = (date: r.date, name: r.name, distanceM: r.distanceM,
                                peakLong: pl.reachableLongKm, peakVol: pl.peakWeeklyKm)
                // ⚠ 이미 스냅샷(진행 중인 계획)이 있는 단거리 대회는 흡수하지 않는다.
                //   "진행 중인 계획은 바꾸지 않는다" — 주차 테이블·이행 기호가 사라지면 안 된다.
                //   A 계획 쪽 "대회 주" 표시는 그대로 두고, 독립 계획도 유지한다.
                for t in upcoming where t.id != r.id
                    && anchors[mrArchiveKey(raceDate: t.date, distanceM: t.distanceM)] == nil
                    && pl.absorbedTuneUpDates.contains(where: { cal.isDate($0, inSameDayAs: t.date) })
                    && !absorbed.contains(where: { $0.race.id == t.id }) {
                    absorbed.append((t, r.name))
                }
            }
            aPairs.append((r, pl))
        }

        // ③ 앵커 없고 흡수도 안 된 단거리 — 독립 계획
        let absorbedIDs = Set(absorbed.map { $0.race.id })
        for r in upcoming where r.distanceM < MRDistance.dH && !absorbedIDs.contains(r.id) {
            let key = mrArchiveKey(raceDate: r.date, distanceM: r.distanceM)
            guard anchors[key] == nil else { continue }   // ①에서 처리됨
            let pl = mrBuildPlan(raceDate: r.date, distanceM: r.distanceM, today: now,
                                 profile: planProfile, halfEquivMin: he,
                                 easyPaceSecPerKm: easyPaceSecPerKm, heat: heat,
                                 raceTempC: raceTempByID[r.id] ?? MR_REF_TEMP,
                                 runsPerWeek: planProfile.runsPerWeek,
                                 priorRace: nil, forcedMonday: anchors[key],
                                 pointHabitEveryWeeks: pointHabitEveryWeeks,
                                 intervalHistory: recentIntervals.last,
                                 thresholdPace: thresholdTrend?.current.paceSecPerKm,
                                 nowRefMin: directRefMin(r.distanceM),
                                 caller: caller, raceName: r.name)
            shortPairs.append((r, pl))
        }
        #if DEBUG
        for a in absorbed { print("[계획:\(caller)] 튠업 흡수 — \(a.race.name) → 「\(a.planName)」 계획의 대회 주") }
        #endif
        return ((aPairs + shortPairs).sorted { $0.race.date < $1.race.date }, absorbed)
    }

    private let hk = MRHealthKit()

    // MARK: - 퍼블릭 진입점

    func refresh() async {
        state = .loading
        do {
            try await hk.requestAuthorization()
            try await refreshCore()
            // 2단계는 기다리지 않는다 — 화면은 이미 그려졌다
            Task { await self.refreshDetail() }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // MARK: - 러닝별 최고 심박 보정

    /// 러닝 시작(초) → 시계열로 다시 잰 최고 심박. −1 = 잴 수 없음(표본 부족 — 원래 값 유지). 한 번 잰 러닝은 다시 묻지 않는다.
    private static let robustHRMaxKey = "mimo.robustRunHRMax.v4"   // v4: 러닝 중간 오래 튄 구간(20분 이하) 제외 → 다시 잼 · v3: 첫 3분 제외 · v2: 첫 5분

    /// HRmax(상위 5개 중앙값)를 정하는 상위 러닝들만 심박 시계열로 다시 잰다(`mrRobustRunHRMax`).
    /// HealthKit 통계의 최고치는 한두 표본짜리 광학 튐도 그대로라 HRmax를 끌어올렸고, 이지 상한(0.80×HRmax)이
    /// 존 경계(Zone 4 시작)에 걸렸다(2026-10-22, 관측 198 vs 공식 186). 다시 잰 값은 원래 값보다 커지지 않는다.
    /// 영향 최소화: 진짜 최고를 낸 러닝은 1~3bpm만 내려가고, 바뀌는 건 튐이 상위를 차지하던 사람뿐.
    private func applyRobustHRMax(_ runs: [MRWorkout]) async -> [MRWorkout] {
        var cache = (UserDefaults.standard.dictionary(forKey: Self.robustHRMaxKey) as? [String: Double]) ?? [:]
        func key(_ w: MRWorkout) -> String { String(Int(w.start.timeIntervalSince1970)) }
        func effective(_ w: MRWorkout) -> Double? {
            guard let raw = w.hrMax else { return nil }
            if let v = cache[key(w)], v > 0 { return min(raw, v) }
            return raw
        }
        let cutoff = Date().addingTimeInterval(-730 * 86400)
        let eligible = runs.filter { $0.hrMax != nil && $0.durationMin >= 10 && $0.start >= cutoff }
        var queried = 0
        // 다시 잰 값이 내려가면 다음 러닝이 상위로 올라온다 — 상위 8개가 모두 확인될 때까지(최대 24건)
        for _ in 0..<3 {
            let top = eligible.sorted { (effective($0) ?? 0) > (effective($1) ?? 0) }.prefix(8)
            let todo = top.filter { cache[key($0)] == nil }
            guard !todo.isEmpty, queried < 24 else { break }
            for w in todo where queried < 24 {
                queried += 1
                let samples = await hk.fetchHRSamples(start: w.start, end: w.start.addingTimeInterval(w.durationMin * 60))
                cache[key(w)] = mrRobustRunHRMax(samples, durationMin: w.durationMin, isInterval: w.isInterval) ?? -1
            }
        }
        if queried > 0 { UserDefaults.standard.set(cache, forKey: Self.robustHRMaxKey) }
        #if DEBUG
        let changed = eligible.filter { w in (cache[key(w)] ?? -1) > 0 && (cache[key(w)] ?? 0) < (w.hrMax ?? 0) - 0.5 }
        // 저장값만 쓴 호출도 구분되게 — 같은 줄이 앱 시작·목록 재읽기마다 찍혀 "0건"이 미적용으로 읽혔다(2026-10-23)
        let top8 = eligible.sorted { (effective($0) ?? 0) > (effective($1) ?? 0) }.prefix(8)
        let fromCache = top8.filter { cache[key($0)] != nil }.count
        print("[HRmax 보정 \(Self.robustHRMaxKey.split(separator: ".").last ?? "")] 새로 잰 러닝 \(queried)건"
              + (queried == 0 ? " (저장값 사용 · 상위 8개 중 \(fromCache)건 저장됨)" : "")
              + " · 원래보다 낮아진 러닝 \(changed.count)건"
              + changed.prefix(5).map { " \(Int($0.hrMax ?? 0))→\(Int(cache[key($0)] ?? 0))" }.joined()
              + " · 상위 8개 " + top8.map { "\(Int(effective($0) ?? 0))" }.joined(separator: "·"))
        #endif
        return runs.map { w in
            guard let raw = w.hrMax, let v = cache[key(w)], v > 0, v < raw else { return w }
            return MRWorkout(start: w.start, durationMin: w.durationMin, distanceKm: w.distanceKm, hrAvg: w.hrAvg,
                             hrMax: v, tempC: w.tempC, humidity: w.humidity, indoor: w.indoor, isInterval: w.isInterval)
        }
    }

    // MARK: - 1단계: 화면에 즉시 필요한 것 (목표 ~2초)

    private func refreshCore() async throws {
        let now = Date()
        thresholdChangeMemo.removeAll()

        // 증분 fetch — 캐시 히트 시 WorkoutKit 쿼리 0회
        var fetched = try await timed("fetchRunsIncremental") { try await hk.fetchRunsIncremental() }

        // ⚠ 인터벌 판정이 폭주하면(전체의 40% 초과) 기준이 잘못된 것이다.
        let flagged = fetched.filter(\.isInterval).count
        if Double(flagged) / Double(max(fetched.count, 1)) > 0.40 {
            fetched = fetched.map {
                MRWorkout(start: $0.start, durationMin: $0.durationMin,
                          distanceKm: $0.distanceKm, hrAvg: $0.hrAvg,
                          hrMax: $0.hrMax, tempC: $0.tempC,
                          humidity: $0.humidity, indoor: $0.indoor,
                          isInterval: false)
            }
            print("⚠ 인터벌 판정 \(flagged)/\(fetched.count) — 기준이 잘못됨. 무시함")
        }

        // 러닝별 최고 심박을 심박 시계열로 다시 잰 값으로(광학 튐·출발 직후 오독 제거) — HRmax·이지 상한이 쓰는 값
        fetched = await applyRobustHRMax(fetched)

        // 앱 재시작 후에도 유효한 캐시가 있으면 복원
        if rhrSamples.isEmpty, let persisted = loadPersistedRHR() {
            rhrSamples    = persisted.samples
            rhrLastFetchedAt = persisted.fetchedAt
        }
        let rhr: [(date: Date, value: Double)]
        let rhrAge = rhrLastFetchedAt.map { Date().timeIntervalSince($0) } ?? .infinity
        // 아침 제안(안정시 심박 며칠째 높음)은 어제 값이 필요하다 — 어제 값이 없으면 다시 읽는다.
        // ⚠ 캐시는 24시간이 아니라 "오늘 읽었나"로 본다: 어제 아침에 읽은 캐시엔 어제 값이 아침 시점 값(하루 중 갱신 전)으로 들어 있어,
        //   24시간 규칙이면 오늘 아침 판정이 그 덜 된 값을 쓴다(2026-10-02 로그: 저장일 오늘·마지막 값 오늘 → 캐시 히트).
        let rhrHasYesterday: Bool = {
            guard let last = rhrSamples.last?.date else { return false }
            let y = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!
            return last >= y
        }()
        // 어제 값이 원래 없는 사람(워치 안 찬 날)이 매번 다시 읽지 않게 — 재조회는 한 시간에 한 번까지
        let rhrFetchedToday = rhrLastFetchedAt.map { Calendar.current.isDateInToday($0) } ?? false
        if !rhrSamples.isEmpty && rhrFetchedToday && (rhrHasYesterday || rhrAge < 3600) {
            rhr = rhrSamples
            #if DEBUG
            let saveDateStr: String = {
                let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
                return rhrLastFetchedAt.map { df.string(from: $0) } ?? "?"
            }()
            let lastDf = DateFormatter(); lastDf.dateFormat = "MM-dd"
            let lastStr = rhrSamples.last.map { lastDf.string(from: $0.date) } ?? "?"
            print("[⏱ fetchRestingHR] 캐시 히트(저장일 \(saveDateStr)) · \(rhrSamples.count)건 · 마지막 값 \(lastStr)")
            #endif
        } else {
            let t0 = CFAbsoluteTimeGetCurrent()
            rhr = try await hk.fetchRestingHR()
            let fetchedAt = Date()
            rhrLastFetchedAt = fetchedAt
            persistRHR(fetchedAt: fetchedAt, samples: rhr)
            #if DEBUG
            let lastDf = DateFormatter(); lastDf.dateFormat = "MM-dd"
            print(String(format: "[⏱ fetchRestingHR] %.2fs · 조회범위 1200일 · 결과 %d건 · 마지막 값 %@ · 캐시 미스",
                         CFAbsoluteTimeGetCurrent() - t0, rhr.count, rhr.last.map { lastDf.string(from: $0.date) } ?? "?"))
            #endif
        }

        // ── 수면 HRV: 안정시심박과 같은 캐시 정책(24시간). 실패하면 빈 배열 — 기능 전체가 조용히 빠진다.
        if hrvNights.isEmpty, let persisted = loadPersistedHRV() {
            hrvNights = persisted.nights
            hrvLastFetchedAt = persisted.fetchedAt
        }
        if !vitalsLoaded, let v = loadPersistedVitals() {
            respNights = v.resp
            tempNights = v.temp
            vitalsLoaded = true
        }
        if sleepNights.isEmpty, let a = UserDefaults.standard.array(forKey: Self.sleepNightsKey) as? [[Double]] {
            sleepNights = a.compactMap { $0.count == 2 ? (Date(timeIntervalSince1970: $0[0]), $0[1]) : nil }
        }
        let hrvAge = hrvLastFetchedAt.map { Date().timeIntervalSince($0) } ?? .infinity
        // 오늘 키의 밤이 없으면(워치가 아침에 동기화) 24시간 안이어도 다시 읽는다 — 아침 제안이 어젯밤을 봐야 한다
        let hasTonight = hrvNights.contains { Calendar.current.isDateInToday($0.date) }   // last가 아니라 검색 — 15시 이후 샘플은 내일 키로 묶인다
        // ⚠ HRV 조회는 화면 준비(.ready)를 막지 않는다 — 캐시로 먼저 그리고, 필요하면 뒤에서 다시 읽어 조언·오늘 카드만 갱신한다.
        //   HealthKit 쿼리 하나가 늦거나 멈춰도 홈이 멈추지 않게. (2026-09-23: 빌드 후 앱이 멈춘다는 보고)
        // ⚠ 캐시를 오늘 이전에 읽었으면 다시 읽는다 — 어제 저녁 15시 이후 샘플(러닝 직후 19ms)이 수면 기록 없이
        //   창 규칙으로 '오늘 밤' 키를 먼저 차지해, 아침에 hasTonight=true·24시간 안으로 캐시를 그대로 써
        //   실제 수면 값(28·50·27)이 아니라 19가 어젯밤 값이 됐다(2026-10-08).
        //   오늘 아침 일찍 읽은 캐시도 기상 전일 수 있어 정오 전에는 1시간이 지나면 다시 읽는다.
        let cal = Calendar.current
        let fetchedToday = hrvLastFetchedAt.map { cal.isDateInToday($0) } ?? false
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        let fetchedBeforeWake = hrvLastFetchedAt.map { $0 < noon && hrvAge >= 3600 } ?? true
        let hrvStale = hrvNights.isEmpty || hrvAge >= 24 * 3600 || !hasTonight || !fetchedToday || fetchedBeforeWake || !vitalsLoaded
        #if DEBUG
        print("[HRV] 캐시 \(hrvNights.count)밤 · 오늘 밤 \(hasTonight ? "있음" : "없음") · \(hrvStale ? "뒤에서 재조회" : "캐시 사용")")
        #endif
        if hrvStale { Task { await self.reloadHRV(reason: "시작") } }
        #if DEBUG
        // 캐시를 쓰는 날도 활력 징후 로그를 남긴다 — 재조회 때만 찍으면 같은 날 두 번째 실행부터 안 나온다
        if !hrvStale { logVitals(now: now) }
        #endif
        #if DEBUG
        if let t = mrHRVTrend(nights: hrvNights, asOf: now) {
            let stateStr: String = {
                switch t.state { case .above: return "위"; case .within: return "범위 안"; case .below: return "아래" }
            }()
            print(String(format: "[HRV] 60일 %d밤 · 7일 평균 %.0fms(%d) · 4주 %.0f±%.0fms(%d) · CV 7일 %.0f%% / 4주 %.0f%% · %@%@",
                         hrvNights.count, t.sevenDayMean, t.sevenDayNights, t.baseline, t.baselineSD, t.baselineNights,
                         t.sevenDayCV * 100, t.baselineCV * 100, stateStr,
                         t.isVolatile ? "·불안정" : (t.isStableRise ? "·안정 상승" : "")))
            // 밤별 값(잠든 동안 중앙값) — 건강 앱 화면과 대조용. 7일 창 = 0~6일 전, 4주 창 = 7~34일 전
            let cal = Calendar.current, today = cal.startOfDay(for: now)
            let df = DateFormatter(); df.dateFormat = "M/d"
            func line(_ lo: Int, _ hi: Int) -> String {
                hrvNights.filter { n in
                    let d = cal.dateComponents([.day], from: cal.startOfDay(for: n.date), to: today).day ?? -1
                    return d >= lo && d <= hi
                }.map { "\(df.string(from: $0.date)) \(Int($0.value.rounded()))" }.joined(separator: " · ")
            }
            print("[HRV] 7일 밤: " + line(0, 6))
            print("[HRV] 4주 밤: " + line(7, 34))
        } else {
            print("[HRV] 60일 \(hrvNights.count)밤 · 추세 없음(7일 4밤·4주 14밤 미만)")
        }
        #endif

        let dob = hk.dateOfBirth()
        let sexRaw = hk.biologicalSex()
        let sex: MRSex = sexRaw == .female ? .female : (sexRaw == .male ? .male : .unknown)

        runs = fetched
        thresholdChangeMemo.removeAll()   // fetch 대기 중에 옛 목록으로 채워진 메모를 버린다
        // ⚠ 연속 주는 한 곳에서만 계산한다.
        //   홈·성장 탭·공유 카드가 같은 값을 가리켜야 사용자가 믿을 수 있다.
        streakWeeks = mrActiveWeekStreak(runs: fetched, asOf: now)
        rhrSamples = rhr
        storedDob = dob
        storedSex = sex

        phys = mrPhysiology(runs: fetched, restingHRSamples: rhr,
                            dateOfBirth: dob, sex: sex, asOf: now)
        // 러닝 유형 분류(이지 판정)가 아침과 같은 이지 상한을 쓰게 저장 — 값이 2bpm 넘게 바뀌면(처음 저장 포함)
        // 유형 캐시 재분류 플래그를 내려 다음 새로고침에 다시 분류한다(2026-11-29)
        if let lt1 = phys.lt1HR?.value {
            let cap = Int(lt1.rounded())
            let old = WorkoutTypeClassifier.storedEasyCapHR
            UserDefaults.standard.set(cap, forKey: WorkoutTypeClassifier.easyCapKey)
            if old == nil || abs((old ?? 0) - cap) >= 2 {
                UserDefaults.standard.set(false, forKey: HealthKitManager.workoutTypeCacheKey + ".ready")
            }
        }
        heat = mrFitHeatModel(runs: fetched)
        heatHR = mrFitHeatHRModel(runs: fetched, asOf: now)
        // mrFitHRPaceModel 내부 #if DEBUG 에서 회귀 통계(n·구간별 실측·R²)가 출력된다.
        hrPace = mrFitHRPaceModel(runs: fetched, asOf: now)

        // mrEasyPaceFromRuns 내부 #if DEBUG 에서 구간 중앙값 결과가 출력된다.
        if let targetHR = phys.easyCeilingHR {
            easyPaceLookup = mrEasyPaceFromRuns(runs: fetched, targetHR: targetHR, asOf: now)
        } else {
            easyPaceLookup = nil
        }
        #if DEBUG
        do {
            let hrMaxStr = phys.hrMax.map { String(format: "%.0f", $0.value) } ?? "—"
            let lt1Str   = phys.lt1HR.map  { String(format: "%.0f", $0.value) } ?? "—"
            let thrStr   = phys.easyCeilingHR.map { String(format: "%.0f", $0) } ?? "—"
            print("[HRPace] tier=\(hrPace.tier) n=\(hrPace.n) · HRmax=\(hrMaxStr) LT1=\(lt1Str) 목표심박=\(thrStr)")
            if let lk = easyPaceLookup {
                print("[HRPace] → 이지페이스 \(mrFormatPace(lk.paceSec))  근거: \(lk.basis)")
            } else {
                print("[HRPace] → 이지페이스 계산 불가 (구간 n<5 또는 목표심박 없음)")
            }
        }
        #endif

        efforts = mrApplyHeat(mrDetectEfforts(runs: fetched, phys: phys), heat: heat)
        anchorPool = mrAnchorPool(runs: fetched, efforts: efforts, phys: phys, heat: heat, asOf: now)
        fit = mrFitExponent(efforts)

        // 걸음 수는 2단계에서 — stage 1은 firstDataDate nil로 profileFull 추산
        profileFull = mrProfileFull(
            runs: fetched, efforts: efforts,
            firstDataDate: nil,
            dateOfBirth: dob,
            hasGoalTime: userInput.goals.tenKSec != nil
                      || userInput.goals.halfSec  != nil
                      || userInput.goals.fullSec  != nil,
            hasGoalRace: !userInput.upcomingRaces(asOf: now).isEmpty,
            asOf: now)
        // gaps는 stepsDaily가 필요 — 2단계에서 채워진다
        gaps = []

        // 캐시 백테스트에서 관측 노이즈를 추출 — 첫 실행시 캐시 없으면 0(순수 드리프트 모델)
        let cachedBT = MRBacktestCacheStore.load()?.rows.map(\.row) ?? []
        let sigmaObs = mrSigmaObs(backtest: cachedBT)
        storedSigmaObs = sigmaObs
        #if DEBUG
        print(String(format: "[σ_obs] 백테스트 %d건 → σ_obs=%.4f (±%.1f%%)",
                     cachedBT.count, sigmaObs, (exp(sigmaObs) - 1) * 100))
        #endif
        profile = mrProfile(runs: fetched, efforts: efforts, sigmaObs: sigmaObs, asOf: now)

        // 플래너 전용 프로필: 이번 주 월요일 자정 기준으로 계산.
        // 주 중간에 뛰어도 계획의 시작 수치(롱런·주간거리)가 바뀌지 않는다.
        // 다음 월요일이 되면 이번 주 실적이 자연스럽게 반영된다.
        let planCutoff: Date = {
            let cal = Calendar.current
            let wd = cal.component(.weekday, from: now)   // Sun=1, Mon=2 … Sat=7
            let daysSinceMon = (wd + 5) % 7               // Mon=0, Tue=1 … Sun=6
            let mondayStart = cal.date(byAdding: .day, value: -daysSinceMon,
                                       to: cal.startOfDay(for: now)) ?? now
            // ⚠ days()는 startOfDay(asOf)를 기준으로 계산한다.
            //   asOf = 월요일 00:00:00 이면 당일 런(date=월요일 00:00:00)도 days=0으로 포함된다.
            //   1초 빼면 startOfDay(asOf) = 일요일 → 이번 주 런 전체가 제외된다.
            return mondayStart.addingTimeInterval(-1)
        }()
        let raceEx = planRaceExclusions()
        let planProfile = mrProfile(runs: fetched, efforts: efforts, sigmaObs: sigmaObs, asOf: planCutoff,
                                    raceRunStarts: raceEx.starts, raceDays: raceEx.days)

        predictions = mrPredict(efforts: efforts, fit: fit, profile: profile,
                                heat: heat, asOf: now, anchorPool: anchorPool)
        thresholdTrend = mrThresholdTrend(runs: fetched, restingHRSamples: rhr,
                                          dateOfBirth: dob, sex: sex, heat: heat, now: now)
        // 러닝 유형 분류(템포 판정)가 본인 역치 기준 템포 띠를 쓰게 저장 — 5초 넘게 바뀌면(처음 저장 포함) 다시 분류한다(2026-12-31)
        if let thr = thresholdTrend?.current.paceSecPerKm, thr > 0 {
            let ceil = Int((thr + MRTempoEfficiency.bandHiSec).rounded())
            let old = WorkoutTypeClassifier.storedTempoCeilPace
            UserDefaults.standard.set(ceil, forKey: WorkoutTypeClassifier.tempoCeilKey)
            if old == nil || abs((old ?? 0) - Double(ceil)) >= 5 {
                UserDefaults.standard.set(false, forKey: HealthKitManager.workoutTypeCacheKey + ".ready")
            }
        }
        let firstRun = fetched.map(\.start).min()
        restingHRTrend = mrRestingHRTrend(samples: rhr,
                                          runs: fetched.compactMap { r in r.distanceKm.map { (r.start, $0) } },
                                          asOf: now)
        #if DEBUG
        logRestingHR(samples: rhr, firstRun: firstRun, trend: restingHRTrend, now: now)
        #endif
        #if DEBUG
        if let t = thresholdTrend {
            let last = t.current
            let hrStr = last.hr.map { "심박 \(Int($0.rounded()))(\(last.hrConfidence.label))" } ?? "심박 없음"
            print("[역치] 현재 \(mrFormatPace(last.paceSecPerKm)) · \(hrStr) · 강한 러닝 \(t.points.count)점 · 문장 \(t.sentence ?? "없음")")
            MRCriticalSpeedDiag.thresholdPace = last.paceSecPerKm
            MRTempoEfficiencyDiag.paceSlope = hrPace.ok && hrPace.bSpeed > 0 ? hrPace.bSpeed : nil
            MRTempoEfficiencyDiag.heat = heatHR
            MRTempoEfficiencyDiag.thresholdPace = last.paceSecPerKm
        } else {
            print("[역치] 추정 불가(하프 예측 없음)")
        }
        #endif

        let he = halfEquivMin
        let upcoming = userInput.upcomingRaces(asOf: now)
        let raceTempByID = Dictionary(upcoming.map { r in
            (r.id, mrSeasonalTemp(runs: fetched, for: r.date) ?? MR_REF_TEMP)
        }, uniquingKeysWith: { old, _ in old })
        #if DEBUG
        do {
            let goalFmt = DateFormatter(); goalFmt.dateFormat = "yyyy-MM-dd"
            print(String(format: "[계획:등록대회] %d건", upcoming.count))
            for r in upcoming {
                let distStr = String(format: "%.1fkm", r.distanceM / 1000.0)
                let goalMin = userInput.goals.minutes(for: r.distanceM)
                let goalStr: String
                if let gm = goalMin {
                    let h = Int(gm) / 60; let m = Int(gm) % 60
                    goalStr = h > 0 ? String(format: "%d:%02d:00", h, m) : String(format: "%02d:00", m)
                } else { goalStr = "--:--" }
                print("  · \(r.name) — \(goalFmt.string(from: r.date)) · \(distStr) · 목표 \(goalStr)")
            }
        }
        #endif
        let (paired, absorbed) = buildRacePairs(upcoming: upcoming, profile: planProfile,
                                                anchors: storedSnapshotAnchors, raceTempByID: raceTempByID,
                                                now: now, caller: "refreshCore")
        absorbedTuneUps = absorbed
        let validPairs = paired.compactMap { p -> (MRTargetRace, MRRacePlan)? in
            guard let pl = p.plan else { return nil }
            return (p.race, pl)
        }
        plans = validPairs.map(\.1)
        checks = validPairs.map { (r, pl) in
            let others = validPairs.filter { $0.0.id != r.id }
            return mrCheckGoal(race: r, plan: pl, goals: userInput.goals,
                               profile: profile, halfEquivMin: he, heat: heat,
                               raceTempC: raceTempByID[r.id] ?? MR_REF_TEMP,
                               otherPlans: others)
        }
        let absorbedIDs = Set(absorbed.map { $0.race.id })
        planlessRaces = paired.filter { $0.plan == nil && !absorbedIDs.contains($0.race.id) }.map(\.race)
        advice = mrBuildAdvice(runs: fetched, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: [], strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        // ⚠ record()는 여기서 호출하지 않는다.
        //   조언 카드가 화면에 실제로 그려지는 .onAppear에서 호출해야 한다.
        //   판정 시점에 기록하면 화면에 뜬 적 없는 항목이 "보여줬다"로 기록돼
        //   신선도가 차감되어 영영 노출되지 않는다.
        raceDayCard = computeRaceDayCard(plans: plans, asOf: now)
        // 오늘 카드는 아래 refreshPrepComparisons가 만든다(같은 메인 액터 흐름 — .ready 직후 동기 실행)

        #if DEBUG
        print("[추론] 레벨 \(profileFull.level) · 모드 \(profileFull.mode) · 노력 \(efforts.count)건 · 예측 \(predictions.count)건")
        #endif

        // ★ 여기서 화면이 그려진다
        state = .ready
        refreshPrepComparisons(now: now)   // 준비 비교 + 오늘 카드
    }

    // MARK: - 2단계: 백그라운드 (화면 이미 표시됨)

    private func refreshDetail() async {
        guard case .ready = state else { return }
        let now = Date()

        let floor = Calendar.current.date(byAdding: .year, value: -1,
                                          to: runs.first?.start ?? now) ?? now

        // ① steps·VO2 fetch를 먼저 시작한다.
        //   HK 콜백은 백그라운드 스레드에서 오므로, 아래 드리프트·백테스트가
        //   메인 액터에서 실행되는 동안 실제로 병렬 진행된다.
        async let stepsTask = hk.fetchDailyStepsIncremental(floor: floor)
        async let vo2Task   = hk.fetchVO2Max()

        // ④ 드리프트 (stepsDaily 불필요 — 대기 없이 실행)
        await timed("refreshDrift") { await self.refreshDrift() }

        // ⑤ 백테스트 (stepsDaily 불필요)
        await timed("refreshBacktest") { await self.refreshBacktest() }

        // steps 결과 수거 — 드리프트·백테스트와 겹쳐 있었으면 이미 도착했을 것
        let steps = (try? await stepsTask) ?? [:]
        stepsDaily = steps

        // ② profileFull 재계산 (firstDataDate 포함) + gaps
        let firstData = steps.keys.min()
        profileFull = mrProfileFull(
            runs: runs, efforts: efforts,
            firstDataDate: firstData,
            dateOfBirth: storedDob,
            hasGoalTime: userInput.goals.tenKSec != nil
                      || userInput.goals.halfSec  != nil
                      || userInput.goals.fullSec  != nil,
            hasGoalRace: !userInput.upcomingRaces(asOf: now).isEmpty,
            asOf: now)
        gaps = mrDetectGaps(runs: runs, stepsDaily: steps)

        // gaps가 채워졌으니 advice/todayCard 재계산
        advice = mrBuildAdvice(runs: runs, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: gaps, strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        // ⚠ record()는 조언 카드 .onAppear에서 — 판정 시점 호출 금지
        todayCard = buildTodayCard(runs: runs, now: now)

        #if DEBUG
        logConditionCheck(now: now)
        let sorted14 = runs.sorted { $0.date < $1.date }
        let gap14 = sorted14.count > 1
            ? (0..<(sorted14.count - 1)).filter { i in
                (Calendar.current.dateComponents([.day], from: sorted14[i].date, to: sorted14[i + 1].date).day ?? 0) >= 14
              }.count
            : 0
        // 경력 상세는 mrProfileFull 내부 #if DEBUG 에서 출력됨
        print(String(format: "[추론] 경력 %.2f년 · 레벨 %@",
                     profileFull.trainingAgeYears?.value ?? 0, profileFull.level))
        #endif

        // ③ VO2max + 건강 지표 (vo2도 ①에서 시작했으므로 이미 도착했을 것)
        let vo2 = (try? await vo2Task) ?? []
        vo2Samples = vo2
        healthMetrics = mrHealthMetrics(runs: runs,
                                        restingHRSamples: rhrSamples,
                                        vo2Samples: vo2,
                                        stepsDaily: stepsDaily,
                                        asOf: now)
        let h = healthMetrics
        let dn = ["", "일", "월", "화", "수", "목", "금", "토"]
        #if DEBUG
        print("[건강] 루틴 \(h.habitDays.map { dn[$0] }.joined(separator: "·")) · 30일 중 \(h.days30)일 · 90일 \(h.sessions90)회 \(Int(h.km90))km")
        do {
            let rhrNow = h.restingHR.map { String(format: "%.0f", $0) } ?? "없음"
            let rhrLY  = h.restingHRLY.map { String(format: "%.0f", $0) } ?? "없음"
            let vo2Now = h.vo2max.map { String(format: "%.1f", $0) } ?? "없음"
            let vo2LY  = h.vo2maxLY.map { String(format: "%.1f", $0) } ?? "없음"
            print("[성장] 안정시 심박 올해 \(rhrNow) (중앙값·90일) · 작년 \(rhrLY) (중앙값·재계산)")
            print("[성장] VO2max 올해 \(vo2Now) · 작년 \(vo2LY)")
        }
        logVO2Compare(vo2: vo2, now: now)
        logAnchorExpiry(now: now)
        #endif
    }

    #if DEBUG
    /// [앵커만료] 로그 — 예측 앵커가 550일 창에서 빠지는 날마다 다음 앵커와 예측이 어떻게 바뀌는지.
    /// 체력은 그대로인데 날짜만 지나 예측이 계단처럼 바뀌는지 보려는 확인용(2026-10-02). 지금의 fit·profile·노력 그대로, 날짜만 옮긴다.
    private func logAnchorExpiry(now: Date) {
        let cal = Calendar.current
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        func line(_ asOf: Date, _ tag: String) -> MRRaceEffort? {
            let pool = mrAnchorPool(runs: runs, efforts: efforts, phys: phys, heat: heat, asOf: asOf)
            guard let a = mrPredictionAnchor(efforts: pool, asOf: asOf) else {
                print("[앵커만료] \(tag) \(df.string(from: asOf)) · 앵커 없음 → 예측 없음")
                return nil
            }
            let preds = mrPredict(efforts: efforts, fit: fit, profile: profile, heat: heat, asOf: asOf,
                                  anchorPool: pool)
            let p = ["5K", "10K", "하프", "풀"].map { l in
                "\(l) \(preds.first { $0.label == l }.map { mrFormatHMS($0.midMin) } ?? "-")"
            }.joined(separator: " · ")
            let until = mrAnchorDropDate(a)
            print("[앵커만료] \(tag) \(df.string(from: asOf)) · 앵커 \(df.string(from: a.date)) \(a.label) \(mrFormatHMS(a.timeMin)) (\(df.string(from: until))에 빠짐) · \(p)")
            return a
        }
        let window = mrAnchorPool(runs: runs, efforts: efforts, phys: phys, heat: heat, asOf: now)
        print("[앵커만료] 창 안 노력 \(window.count)건: " + window.sorted { $0.date < $1.date }
            .map { "\(df.string(from: $0.date)) \($0.label) \(mrFormatHMS($0.timeMin))" }.joined(separator: " · "))
        guard var a = line(now, "지금") else { return }
        // 앵커가 빠지는 날로 차례로 옮겨 본다(최대 6번)
        for _ in 0..<6 {
            guard let b = line(mrAnchorDropDate(a), "이후") else { return }
            a = b
        }
    }
    #endif

    #if DEBUG
    /// [VO2예측] 로그 — 가민·블로그식(워치 VO2max를 VDOT로) 예측과 앱 예측을 과거 대회에서 나란히 본다.
    /// 백테스트는 ⑤에서 이미 끝나 있다. 화면에는 쓰지 않는다 — 결과를 보고 쓸지 정한다(2026-10-02).
    private func logVO2Compare(vo2: [(date: Date, value: Double)], now: Date) {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        func pct(_ v: Double?) -> String { v.map { String(format: "%+.1f%%", $0) } ?? "-" }
        func hms(_ v: Double?) -> String { v.map(mrFormatHMS) ?? "없음" }
        print("[VO2예측] 표본 \(vo2.count)개 · \(vo2.first.map { df.string(from: $0.date) } ?? "-") ~ \(vo2.last.map { df.string(from: $0.date) } ?? "-") · 백테스트 \(backtest.count)건 (오차 음수 = 실제보다 빠르게 예측 · 앱은 그날 기온 반영, VO2는 기온 무관)")
        let rows = mrVO2Compare(backtest: backtest, vo2Samples: vo2)
        for r in rows {
            let vo2Str = r.vo2.map { String(format: "%.1f(%d일 전)", $0, r.vo2AgeDays ?? 0) } ?? "없음(60일 내)"
            print(String(format: "[VO2예측] %@ %@ 실제 %@ (기록 VDOT %.1f) · 앱 %@ %@ · VO2 %@ → %@ %@",
                         df.string(from: r.date), r.label, mrFormatHMS(r.actualMin), r.raceVDOT,
                         hms(r.appMin), pct(r.appErrPct), vo2Str, hms(r.vo2Min), pct(r.vo2ErrPct)))
        }
        for s in mrVO2CompareSummary(rows) {
            print(String(format: "[VO2예측] 요약 %@ %d건 · 평균 오차 앱 %.1f%% (치우침 %+.1f%%) · VO2 %.1f%% (치우침 %+.1f%%)",
                         s.label, s.n, s.appMAE, s.appBias, s.vo2MAE, s.vo2Bias))
        }
        // 지금 시점 — 가민·블로그 표에 나올 숫자와 앱 예측
        if let cur = mrVO2Before(vo2, raceDate: Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now) {
            let parts = ["5K", "10K", "하프", "풀"].map { label -> String in
                let app = predictions.first { $0.label == label }?.midMin
                let v = mrTimeForVDOT(cur.value, distanceM: mrDistanceForLabel(label))
                return "\(label) 앱 \(hms(app)) / VO2 \(hms(v))"
            }
            print(String(format: "[VO2예측] 현재 VO2max %.1f(%d일 전) · ", cur.value, cur.ageDays) + parts.joined(separator: " · "))
        } else {
            print("[VO2예측] 현재 — 최근 60일 VO2max 없음")
        }
    }
    #endif

    #if DEBUG
    /// [안정시심박] 로그 — 성장 탭 추세의 근거(월별·12개월 이동평균·같은 달 비교)와, 첫 러닝 날짜(참고), 아침 제안 보조 규칙(평소+5bpm 3일 연속)의 발동 빈도 확인용.
    private func logRestingHR(samples: [(date: Date, value: Double)], firstRun: Date?,
                              trend: MRRestingHRTrend?, now: Date) {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let mf = DateFormatter(); mf.dateFormat = "yy-MM"
        let span = samples.first.map { "\(df.string(from: $0.date)) ~ \(df.string(from: samples.last!.date))" } ?? "없음"
        print("[안정시심박] 표본 \(samples.count)일 · \(span) · 첫 러닝 \(firstRun.map { df.string(from: $0) } ?? "없음")")
        // 월별 중앙값(표본 일수와 함께 — 10일 미만 달은 추세에서 빠진다)
        let cal = Calendar.current
        var byMonth: [Date: [Double]] = [:]
        for s in samples {
            byMonth[cal.date(from: cal.dateComponents([.year, .month], from: s.date))!, default: []].append(s.value)
        }
        let monthStr = byMonth.keys.sorted().map { m in
            let v = byMonth[m]!
            return "\(mf.string(from: m)) \(String(format: "%.0f", mrMedian(v)))(\(v.count)\(v.count < MR_RHR_MONTH_MIN_DAYS ? "·제외" : ""))"
        }.joined(separator: " · ")
        print("[안정시심박] 월별 \(monthStr)")
        if let t = trend {
            let roll = t.rolling.map { "\(mf.string(from: $0.date)) \(String(format: "%.1f", $0.value))" }.joined(separator: " · ")
            print("[안정시심박] 12개월 이동평균 \(roll.isEmpty ? "없음(12개월 중 \(MR_RHR_ROLLING_MIN_MONTHS)달 미만)" : roll)")
            let yoy = t.yearChange.map { String(format: "%+.1f", $0) } ?? "없음"
            print("[안정시심박] 선 \(t.months.count)개월 · 최근 90일 \(String(format: "%.1f", t.recent))(\(t.recentDays)일) · 1년 전 같은 90일 \(t.recentLY.map { String(format: "%.1f", $0) } ?? "없음") · 같은 달 대비 \(yoy)(짝 \(t.yearPairs), 화면 미사용)")
        } else {
            print("[안정시심박] 추세 없음(달 \(MR_RHR_MIN_MONTHS)개·최근 90일 \(MR_RHR_WINDOW_MIN_DAYS)일 미만)")
        }
        // 아침 제안 보조 규칙 후보 — 최근 1년에 몇 번 걸렸을지
        let yearAgo = cal.date(byAdding: .day, value: -365, to: now)!
        for rise in [4.0, 5.0, 6.0] {
            let r = mrRestingHRRiseEpisodes(samples: samples, from: yearAgo, to: now, rise: rise, run: 3)
            print("[안정시심박] 최근 1년 평소(28일 중앙값)+\(Int(rise)) 이상 · 해당 \(r.flaggedDays)일 · 3일 연속 \(r.episodes)회")
        }
    }
    #endif

    // MARK: - 드리프트 (세그먼트 fetch 병렬화 + 캐시)

    private func refreshDrift() async {
        // ⚠ 기온 범위 15°C 이상이 필요하므로 1년으로 확대.
        //   캐시가 있으면 재계산 안 하므로 첫 실행만 느리다.

        // 빠른 캐시 확인: self.runs는 이미 채워져 있으므로
        // HealthKit 쿼리 없이 마지막 런 시작일로 캐시 적중 여부를 먼저 판단한다.
        let t0 = Date()
        if let lastRunStart = runs.last?.start,
           let cached = MRDriftCacheStore.load(),
           abs(cached.lastWorkoutStart.timeIntervalSince(lastRunStart)) < 1 {
            let m = cached.drift.model
            let elapsed = Date().timeIntervalSince(t0)
            #if DEBUG
            print(String(format: "[드리프트] 캐시 히트 · %@ · %d세션 [⏱ drift-캐시읽기] %.3fs",
                         m.ok ? "성공" : "실패", m.sessions, elapsed))
            #endif
            if m.ok {
                drift = m
                return
            }
            // ok=false: 실패 사유별 TTL — 세그먼트 쿼리 반복 방지
            // 표본 부족·기온 범위 부족 → 7일 (계절 데이터 누적 필요)
            // 기타 실패 → 24시간
            let isSampleOrTempFailure = m.sessions < 15 || m.tempSpanC < 15
            let ttl: TimeInterval = isSampleOrTempFailure ? 7 * 24 * 3600 : 24 * 3600
            let cacheAge = Date().timeIntervalSince(cached.computedAt ?? .distantPast)
            // 러닝 20건 이상 증가 시 TTL 무관 재시도 (계절성 데이터 누적 감지)
            let runGrowth = runs.count - (cached.workoutCountAtCompute ?? runs.count)
            if cacheAge < ttl, runGrowth < 20 {
                drift = m
                #if DEBUG
                let reasonStr: String
                if m.sessions < 15 { reasonStr = "표본부족" }
                else if m.tempSpanC < 15 { reasonStr = "기온범위" }
                else { reasonStr = "기타" }
                let retryDate = (cached.computedAt ?? Date()).addingTimeInterval(ttl)
                let retryDf = DateFormatter(); retryDf.dateFormat = "yyyy-MM-dd"
                print(String(format: "[드리프트] 실패(\(reasonStr)) · 다음 재시도 %@ · %.0fh/%.0fh → HK 쿼리 생략",
                             retryDf.string(from: retryDate), cacheAge / 3600, ttl / 3600))
                #endif
                return
            }
            #if DEBUG
            if runGrowth >= 20 {
                print("[드리프트] 캐시 ok=false · 런 \(runGrowth)건 증가 → TTL 무시, 재계산")
            } else {
                let reasonStr: String
                if m.sessions < 15 { reasonStr = "표본부족" }
                else if m.tempSpanC < 15 { reasonStr = "기온범위" }
                else { reasonStr = "기타" }
                print("[드리프트] 캐시 ok=false TTL 만료 · 실패(\(reasonStr)) · \(Int(cacheAge/3600))h/\(Int(ttl/3600))h → 재계산")
            }
            #endif
        }
        #if DEBUG
        print(String(format: "[드리프트] [⏱ drift-캐시읽기] %.3fs → 미스, HealthKit 쿼리 시작",
                     Date().timeIntervalSince(t0)))
        #endif

        // 캐시 미스: 365일 HKWorkout 목록을 읽어 세그먼트 계산
        let cutoff = Date().addingTimeInterval(-365 * 86400)
        let tHK = Date()
        let recent: [HKWorkout] = (try? await hk.fetchRawRunsSince(cutoff)) ?? []
        #if DEBUG
        print(String(format: "[드리프트] [⏱ drift-HK쿼리] %.3fs · %d건",
                     Date().timeIntervalSince(tHK), recent.count))
        #endif

        // 드물게 runs와 recent의 마지막 워크아웃이 1초 이내면 캐시 재사용
        if let cached = MRDriftCacheStore.load(),
           let lastStart = recent.last?.startDate,
           abs(cached.lastWorkoutStart.timeIntervalSince(lastStart)) < 1 {
            let m = cached.drift.model
            drift = m
            // computedAt이 nil이면 TTL 체크가 항상 만료로 판정 → 갱신해 반복 HK 쿼리 방지
            if cached.computedAt == nil {
                MRDriftCacheStore.save(MRDriftCache(
                    lastWorkoutStart: lastStart, computedAt: Date(), drift: cached.drift,
                    workoutCountAtCompute: cached.workoutCountAtCompute ?? recent.count
                ))
            }
            #if DEBUG
            print("[드리프트] 캐시 히트(HK확인 후) · \(m.ok ? "성공" : "실패") · \(m.sessions)세션")
            #endif
            return
        }

        // 최대 6개 동시 실행 (세마포어 패턴)
        let segs: [MRSegment] = await withTaskGroup(of: (Int, [MRSegment]).self) { group in
            let maxConcurrent = 6
            var started = 0

            for i in 0..<min(maxConcurrent, recent.count) {
                let w = recent[i]
                group.addTask { (i, (try? await self.hk.fetchSegments(for: w)) ?? []) }
                started += 1
            }

            var results: [(Int, [MRSegment])] = []
            for await (i, s) in group {
                results.append((i, s))
                if started < recent.count {
                    let next = started
                    let w = recent[next]
                    group.addTask { (next, (try? await self.hk.fetchSegments(for: w)) ?? []) }
                    started += 1
                }
            }
            return results.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
        #if DEBUG
        print("[T3] 대상 \(recent.count)건 · 세그먼트 \(segs.count)점")
        #endif

        let intervalStarts = Set(runs.filter(\.isInterval).map(\.start))
        #if DEBUG
        let nonIntSegs    = segs.filter { !intervalStarts.contains($0.workoutStart) }
        let byNonInt      = Dictionary(grouping: nonIntSegs, by: \.workoutStart)
        let goodSessions  = byNonInt.filter { $0.value.count >= 8 }.count
        let thinSessions  = byNonInt.count - goodSessions
        // 필터 단계: HK건수 → 인터벌 제외 → 세그<8 제외 → 최종 유효 세션
        print(String(format: "[드리프트] HK %d건 → 인터벌%d건 제외 → %d세션(세그<8: %d제외) → 세그≥8 %d세션 · 세그먼트 %d점(임계 300점)",
                     recent.count, intervalStarts.count,
                     byNonInt.count, thinSessions, goodSessions, nonIntSegs.count))
        #endif
        let m = mrFitDrift(segments: segs, excludeIntervalStarts: intervalStarts)
        drift = m

        if let last = recent.last?.startDate {
            MRDriftCacheStore.save(MRDriftCache(lastWorkoutStart: last,
                                                computedAt: Date(),
                                                drift: MRDriftModelCodable(m),
                                                workoutCountAtCompute: recent.count))
        }
        #if DEBUG
        print("[드리프트] \(m.ok ? "성공" : "실패") · 15°C기준 \(String(format: "%.1f", m.bpmPer10MinAtRef))bpm/10분 · 기온범위 \(Int(m.tempSpanC))°C · \(m.sessions)세션")
        if !m.ok {
            var reasons = [String]()
            if m.sessions < 15 {
                reasons.append("세션 \(m.sessions)개 (최소 15개 필요)")
            }
            if m.tempSpanC < 15 {
                reasons.append("기온범위 \(Int(m.tempSpanC))°C (최소 15°C 필요)")
            }
            if !(m.bpmPer10MinAtRef > 0 && m.bpmPer10MinAtRef < 15) {
                reasons.append("드리프트 \(String(format: "%.1f", m.bpmPer10MinAtRef))bpm/10분 (0–15 범위 밖)")
            }
            if !reasons.isEmpty {
                print("[드리프트] 실패 사유: \(reasons.joined(separator: " · "))")
            }
        }
        #endif
    }

    // MARK: - 백테스트 (노력 핑거프린트 캐시)

    private func refreshBacktest() async {
        // storedConfirmedMatches가 비었으면 영속 키 폴백 — 310·585·600 세 진입 경로 모두 보장
        if storedConfirmedMatches.filter(\.isConfirmed).isEmpty {
            let fallback = persistedMatchesProvider()
            if !fallback.isEmpty {
                storedConfirmedMatches = fallback
                #if DEBUG
                print("[백테스트] storedConfirmedMatches 비어 있음 → 영속 키 \(fallback.filter(\.isConfirmed).count)건 로드")
                #endif
            }
        }

        // 캐시 키: 자동 감지 노력 핑거프린트 + 확인된 대회 목록
        let effortPart = MRBacktestCacheStore.effortKey(efforts)
        let matchPart = storedConfirmedMatches
            .filter { $0.isConfirmed }
            .sorted { $0.activityID.uuidString < $1.activityID.uuidString }
            .map { "\($0.activityID.uuidString)_\(Int($0.distanceKm * 10))" }
            .joined(separator: "|")
        let key = effortPart + "||" + matchPart
        backtestLatestKey = key
        if backtestInFlightKeys.contains(key) {
            #if DEBUG
            print("[백테스트] 같은 키 계산 중 — 중복 호출 건너뜀")
            #endif
            return
        }

        let rows: [MRBacktestRow]
        if let cached = MRBacktestCacheStore.load(), cached.effortKey == key {
            rows = cached.rows.map(\.row)
            #if DEBUG
            print("[백테스트] 캐시 히트 · \(rows.count)건")
            #endif
        } else {
            // 변환은 main actor에서 미리 처리 → Task.detached에는 Sendable [MRRaceEffort]만 전달
            let addl = mrEffortsFromConfirmedMatches(storedConfirmedMatches, runs: runs)
            let r = runs, rhr = rhrSamples, d = storedDob, s = storedSex, h = heat
            let matchCount = addl.count
            // defer로 계산 중 표시를 반드시 지운다 — 이 블록에 이른 return이 생겨도 키가 새지 않게
            let result: [MRBacktestRow]
            do {
                backtestInFlightKeys.insert(key)
                defer { backtestInFlightKeys.remove(key) }
                result = await Task.detached(priority: .userInitiated) {
                    mrBacktest(runs: r, restingHRSamples: rhr,
                               dateOfBirth: d, sex: s, heat: h,
                               additionalTargets: addl, asOf: Date())
                }.value
            }
            // 계산하는 동안 대회 목록·노력이 바뀌어 새 키가 요청됐으면 이 결과는 낡았다 — 캐시·화면 모두 건드리지 않음
            guard key == backtestLatestKey else {
                #if DEBUG
                print("[백테스트] 계산 중 새 요청이 들어와 이전 결과 폐기")
                #endif
                return
            }
            rows = result
            MRBacktestCacheStore.save(MRBacktestCache(
                effortKey: key,
                rows: result.map(MRBacktestRowCodable.init)
            ))
            #if DEBUG
            print("[백테스트] 완료 · \(result.count)건 → 캐시 저장 (확인 대회 \(matchCount)건 포함)")
            #endif
        }

        backtest = rows

        // σ_obs 재계산 — 백테스트 결과가 startup 캐시와 다르면 profile·predictions 갱신
        let newSigma = mrSigmaObs(backtest: rows)
        if newSigma != storedSigmaObs {
            storedSigmaObs = newSigma
            let now = Date()
            profile = mrProfile(runs: runs, efforts: efforts, sigmaObs: newSigma, asOf: now)
            predictions = mrPredict(efforts: efforts, fit: fit, profile: profile, heat: heat, asOf: now,
                                    anchorPool: anchorPool)
            // 계획의 예측 폭도 새 σ_obs로 — 저장된 스냅샷·앵커 그대로 다시 짠다
            recomputePlans()
            #if DEBUG
            print(String(format: "[σ_obs] 백테스트 %d건 → σ_obs=%.4f (±%.1f%%) · 재계산",
                         rows.count, newSigma, (exp(newSigma) - 1) * 100))
            #endif
        } else {
            #if DEBUG
            print(String(format: "[σ_obs] 백테스트 %d건 → σ_obs=%.4f (±%.1f%%)",
                         rows.count, newSigma, (exp(newSigma) - 1) * 100))
            #endif
        }
    }

    // MARK: - 성장 탭에서 수동 트리거

    func computeBacktestIfNeeded() {
        guard backtest.isEmpty, case .ready = state else { return }
        Task { await self.refreshBacktest() }
    }

    /// 확인된 대회 목록이 바뀌면 캐시 키가 달라져 자동으로 재계산된다.
    /// raceDetectorReady=false 시 영속 키 폴백 매치로 진행 — onChange(of: isReady)가 이후 정식 목록으로 재실행.
    func updateConfirmedMatches(_ matches: [PersistedRaceMatch], raceDetectorReady: Bool = true) {
        guard case .ready = state else { return }
        let confirmedCount = matches.filter(\.isConfirmed).count
        #if DEBUG
        print("[백테스트] raceDetector 준비 = \(raceDetectorReady) · 대회 \(confirmedCount)건")
        if !raceDetectorReady && confirmedCount > 0 {
            print("[백테스트] raceDetector 미준비 — 영속 키 \(confirmedCount)건으로 대체")
        }
        #endif
        storedConfirmedMatches = matches
        refreshPrepComparisons()
        Task { await self.refreshBacktest() }
    }

    /// 대회 준비 비교(B)를 다시 계산하고 홈 오늘 카드(한 줄)도 다시 만든다.
    func refreshPrepComparisons(now: Date = Date()) {
        guard case .ready = state else { return }
        let confirmed = storedConfirmedMatches.filter(\.isConfirmed).map {
            MRPrepComparison.PastRace(name: $0.raceName, date: $0.raceDate,
                                      distanceKm: $0.distanceKm, series: seriesForMatch($0))
        }
        let points = runs.compactMap { w in
            w.distanceKm.map { MRPrepComparison.RunPoint(date: w.date, km: $0) }
        }
        var out: [String: MRPrepComparison.Result] = [:]
        for race in userInput.upcomingRaces(asOf: now) {
            let label = race.label
            // 예상 기록은 두 시점 모두 **이번 대회 날 예년 기온**으로 — 나 탭 대회 카드("지금 상태로 …")와 같은 값.
            //   engine.predictions는 표준 조건(15°C)이라 그대로 쓰면 같은 화면에 예상 기록이 둘로 보인다.
            let raceTemp = mrSeasonalTemp(runs: runs, for: race.date) ?? MR_REF_TEMP
            let nowMin = mrPredict(efforts: efforts, fit: fit, profile: profile, heat: heat,
                                   asOf: now, targetTempC: raceTemp, anchorPool: anchorPool)
                .first { abs($0.distanceM - race.distanceM) / race.distanceM < 0.02 }?.midMin
            if let r = MRPrepComparison.build(
                raceDate: race.date, raceDistanceKm: race.distanceM / 1000,
                raceSeries: seriesForRace(race.name, race.date),
                confirmed: confirmed, runs: points, today: now,
                nowPredictedMin: nowMin,
                // 지금 예상이 없으면 예상 기록 줄이 안 나오므로 지난 시점 계산(무거움)을 건너뛴다
                predictionAt: { point in nowMin == nil ? nil : self.asOfPrediction(label: label, at: point, tempC: raceTemp) }) {
                out[race.id.uuidString] = r
            }
        }
        if out != prepComparisons { prepComparisons = out }   // 바뀔 때만 발행 — 나 탭 불필요한 다시 그리기 방지
        prepComputedDay = Calendar.current.startOfDay(for: now)
        todayCard = buildTodayCard(runs: runs, now: now)
    }

    /// 그 시점(자정) 직전까지의 데이터만으로 낸 예상 기록(분) — 성장 탭 예측 목록(mrBacktest)과 같은 방식.
    /// ⚠ 시점은 지난 대회일 − N일의 자정이다. 전날 자정을 기준으로 자르면 전날 러닝이 빠지므로
    ///   러닝은 시점 이전 전부(`< point`), 기준 시각은 시점 1초 전(= 전날 23:59:59)으로 둔다.
    private func asOfPrediction(label: String, at point: Date, tempC: Double) -> Double? {
        guard ["5K", "10K", "하프", "풀"].contains(label) else { return nil }
        let stamp = "\(runs.count)|\(runs.last?.start.timeIntervalSince1970 ?? 0)|\(rhrSamples.count)|\(heat.ok)"
        if stamp != asOfMemoStamp {
            asOfMemo.removeAll()
            asOfMemoStamp = stamp
        }
        let key = "\(label)|\(Int(Calendar.current.startOfDay(for: point).timeIntervalSince1970))|\(Int((tempC * 10).rounded()))"
        if let hit = asOfMemo[key] { return hit }
        let v = computeAsOfPrediction(label: label, at: point, tempC: tempC)
        asOfMemo.updateValue(v, forKey: key)   // nil도 기억(subscript 대입은 nil이면 키를 지운다)
        return v
    }

    private func computeAsOfPrediction(label: String, at point: Date, tempC: Double) -> Double? {
        let asOf = point.addingTimeInterval(-1)
        let pastRuns = runs.filter { $0.date < point }
        let phys2 = mrPhysiology(runs: pastRuns, restingHRSamples: rhrSamples,
                                 dateOfBirth: storedDob, sex: storedSex, asOf: asOf)
        // 노력은 pastRuns(모두 < point)에서 w.date 그대로 나오므로 따로 날짜를 거를 필요 없다
        let prior = mrApplyHeat(mrDetectEfforts(runs: pastRuns, phys: phys2), heat: heat)
        guard prior.count >= 3 else { return nil }
        let fit2 = mrFitExponent(prior)
        let prof2 = mrProfile(runs: pastRuns, efforts: prior, asOf: asOf)
        let pool = mrAnchorPool(runs: pastRuns, efforts: prior, phys: phys2, heat: heat, asOf: asOf)
        return mrPredict(efforts: prior, fit: fit2, profile: prof2, heat: heat, asOf: asOf, targetTempC: tempC,
                         anchorPool: pool)
            .first { $0.label == label }?.midMin
    }

    // MARK: - 근력 횟수·롱런 피로·케이던스 이동 업데이트 (HealthKit 재읽기 없음)

    /// - cadenceShift: 바깥 nil = 변경 없음, 안쪽 nil(.some(nil)) = "이동 없음"으로 설정
    func updateAdvice(strengthPerWeek: Double,
                      fatigue: [MRLongRunFatigue]? = nil,
                      cadenceShift: MRFormShift?? = nil) {
        // ⚠ 입력은 준비 여부와 무관하게 보관한다 — refreshCore/refreshDetail이 이 값을 그대로 쓴다.
        //   준비 전에 guard로 빠지면 성장 탭 첫 진입의 롱런 피로가 영영 비어 있게 된다.
        storedStrengthPerWeek = strengthPerWeek
        if let f = fatigue { storedFatigue = f }
        if let c = cadenceShift { storedCadenceShift = c }
        guard case .ready = state else { return }   // 재계산만 건너뛴다
        #if DEBUG
        // 롱런 후반 진단은 성장 탭이 넘겨 줄 때 채워진다 — 그때 한 번 더 찍어 ⑦까지 보이게
        if fatigue != nil { logConditionCheck(now: Date()) }
        #endif
        let now = Date()
        advice = mrBuildAdvice(runs: runs, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: gaps, strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        // ⚠ record()는 조언 카드 .onAppear에서 — 판정 시점 호출 금지
        todayCard = buildTodayCard(runs: runs, now: now)
    }

    /// 오늘 카드 생성 — 호출부 5곳이 이 하나만 쓴다(대회 D-day 가시성·아침 제안 입력을 한 곳에서).
    private func buildTodayCard(runs: [MRWorkout], now: Date) -> MRTodayCard? {
        let raceDayVisible = raceDayCard.map { MRRaceDayView.shouldShow($0) } ?? false
        let inputs = readinessInputs(runs: runs, now: now, hardRunStarts: hardRunStarts)
        var card: MRTodayCard? = mrTodayCard(runs: runs, phys: phys, plans: plans,
                           raceDayCardVisible: raceDayVisible,
                           advice: advice, asOf: now,
                           heatHR: heatHR, hrvNights: hrvNights,
                           planPhase: inputs.planPhase,
                           hardRunStarts: hardRunStarts,
                           planWeek: inputs.planWeek,
                           pointRunTypes: pointRunTypes, rhythm: inputs.rhythm,
                           easyTarget: easyTarget,
                           grayZone: inputs.grayZone,
                           restingHR: rhrSamples,
                           respNights: respNights, tempNights: tempNights, sleepNights: sleepNights)
        let line = prepLine(for: card, now: now)
        card?.prepLine = line
        return card
    }

    /// 아침 제안 조립 입력(계획 주차·리듬·회색 지대) — 홈 오늘 카드와 asOf 재계산이 같이 쓴다.
    private struct ReadinessInputs {
        let planPhase: String?
        let planWeek: MRPlanWeekContext?
        let rhythm: MRRhythmContext?
        let grayZone: MRGrayZoneWeek?
    }

    /// `runs`·`hardRunStarts`는 호출부가 기준 시각에 맞춰 넘긴다(asOf 재계산은 미리 거른 값).
    /// 강도 러닝 주입값은 `now` 이전 것만 — 홈(now = 지금)에서는 전부라 동작이 같다.
    private func readinessInputs(runs: [MRWorkout], now: Date, hardRunStarts: Set<Date>) -> ReadinessInputs {
        let governing = governingPlanWeek(for: now)
        let intenseStarts = intenseRunsInjected ? Set(intenseRuns.keys.filter { $0 < now }) : hardRunStarts
        return ReadinessInputs(
            planPhase: governing?.week.phase,
            planWeek: governing.map { planWeekContext(plan: $0.plan, week: $0.week, now: now) },
            rhythm: governing == nil ? rhythmContext(now: now, runs: runs) : nil,
            grayZone: easyTarget.flatMap { t in
                mrGrayZoneWeek(runs: runs, lt1HR: t.lt1HR, intenseStarts: intenseStarts, asOf: now)
            })
    }

    /// 그 시각 아침에 앱이 했을 제안을 다시 계산한다(인사이트 내보내기 — 앱을 안 연 날도).
    /// 러닝·밤 값·포인트 유형·강도 러닝은 asOf 이전 것만 쓴다. `hardRunStarts`는 호출부가 asOf 기준 14일로 만든다
    /// (`RunSummaryBuilder.hardRunStarts`) — 스토어 값은 오늘 기준 15일뿐이다.
    /// 한계: 계획 주차·LT1·이지 페이스는 현재 모델(설계 §6). 엔진 준비 전이면 nil.
    func readiness(asOf: Date, hardRunStarts: Set<Date>) -> MRReadiness? {
        guard case .ready = state else { return nil }
        let past = mrRunsBefore(runs, asOf: asOf)
        let hard = hardRunStarts.filter { $0 < asOf }
        let inputs = readinessInputs(runs: past, now: asOf, hardRunStarts: hard)
        return mrReadinessAsOf(runs: past, phys: phys, heatHR: heatHR, hrvNights: hrvNights,
                               planPhase: inputs.planPhase, asOf: asOf, hardRunStarts: hard,
                               planWeek: inputs.planWeek, pointRunTypes: pointRunTypes,
                               rhythm: inputs.rhythm, easyTarget: easyTarget, grayZone: inputs.grayZone,
                               restingHR: rhrSamples, respNights: respNights, tempNights: tempNights,
                               sleepNights: sleepNights)
    }

    /// 홈 대회 안내 줄 아래 한 줄 — 안내 줄이 가리키는 대회(가장 가까운 계획 대회)의 준비 비교.
    /// 안내 줄이 없으면(D-day 카드가 떠 있거나 계획 대회 없음) 없다.
    /// ⚠ checks는 plans와 1:1·같은 순서(validPairs)이고 plan.raceDate == race.date라,
    ///   mrTodayCard의 linkLine(plans.filter { raceDate > asOf }.min)과 같은 대회를 고른다.
    private func prepLine(for card: MRTodayCard?, now: Date) -> String? {
        guard card?.linkLine != nil,
              let id = checks.filter({ $0.race.date > now }).min(by: { $0.race.date < $1.race.date })?.race.id,
              let r = prepComparisons[id.uuidString] else { return nil }
        return MRPrepComparison.homeLine(r)
    }

    /// 아침 제안의 세션 추론 입력 — 이번 주 계획 구성. 이지 횟수는 계획과 같은 규칙(본인 4주 빈도 − 1),
    /// 대회 페이스는 계획 문구와 같은 함수(예측 기록 기준).
    private func planWeekContext(plan: MRRacePlan, week: MRPlanWeek, now: Date) -> MRPlanWeekContext {
        let cal = Calendar.current
        // 이지 횟수·거리는 훈련일지 문구(week.breakdown)에서 읽는다 — 계획이 만들어질 때 빈도로 적힌 숫자라
        // 오늘 빈도(profile.runsPerWeek)로 다시 세면 "이지 2/5회" vs 일지 "6.4km × 4회"처럼 어긋난다. 못 읽으면 계산값.
        let parsed = mrParsePlanBreakdown(week.breakdown)
        let n = max(Int(profile.runsPerWeek.rounded()), 2)
        let isRacePace = week.phase == "대회 페이스"
        let pace: Double? = isRacePace
            ? mrTrainingRacePaceSecPerKm(halfEquivMin: halfEquivMin, distanceM: plan.distanceM,
                                         weeklyKm: plan.projectionWeeklyKm, longestKm: plan.projectionLongKm,
                                         finishes: profile.marathonFinishes) * plan.projectionScale
            : nil
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: plan.raceDate)).day ?? 999
        return MRPlanWeekContext(phase: week.phase, longRunKm: week.longRunKm, weeklyKm: week.weeklyKm,
                                 easyRuns: parsed.easyRuns ?? max(n - 1, 1),
                                 racePaceSecPerKm: pace,
                                 racePaceSegmentMin: isRacePace ? mrRacePaceSegmentMinutes(longRunMin: week.longRunMin) : nil,
                                 daysToRace: days,
                                 easyKm: parsed.easyKm, point: week.point)
    }

    /// 본인 이지 기준(워치 사용자만) — LT1 심박이 있어야 한다. 이지 페이스는 LT1 아래 러닝의 중앙값(`easyPaceLookup`).
    private var easyTarget: MREasyTarget? {
        guard let lt1 = phys.lt1HR?.value, lt1 > 0 else { return nil }
        return MREasyTarget(lt1HR: Int(lt1.rounded()), paceSecPerKm: easyPaceSecPerKm)
    }

    /// 대회 계획이 오늘을 덮지 않을 때의 2주 리듬 입력(설계 9절). 최근 14일 대회는 등록 대회 우선, 없으면 저장 유형 '대회'.
    /// 등록 대회가 오늘~13일 뒤에 있으면 nil — 계획 없는 대회(3주 안 등록)는 D-day 카드가 테이퍼를 말하는데
    /// 리듬이 롱런·포인트를 권하면 두 카드가 부딪힌다.
    private func rhythmContext(now: Date, runs: [MRWorkout]) -> MRRhythmContext? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func daysFromToday(_ d: Date) -> Int { cal.dateComponents([.day], from: today, to: cal.startOfDay(for: d)).day ?? -999 }
        if userInput.races.contains(where: { (0..<MRRhythmContext.preRaceQuietDays).contains(daysFromToday($0.date)) }) {
            return nil
        }
        // 거리별 회복 기간 안에 끝난 대회인가
        func withinRecovery(_ d: Date, distanceM: Double?) -> Bool {
            let n = -daysFromToday(d)
            return n >= 1 && n < MRRhythmContext.postRaceEasyDays(distanceM: distanceM)
        }
        // 끝난 대회는 나 탭이 예정 목록에서 지우므로(deletePastRaces) 끝난 대회 목록도 함께 본다 — 이름이 '대회'로만 나오지 않게
        // 대회 날 그 거리의 러닝 기록이 있어야 뛴 대회로 본다(대회 기록 보관과 같은 `mrFindRaceDayRun`) —
        // 등록만 하고 DNF·불참한 대회가 "대회 뒤 회복"을 띄우지 않게(2026-10-09, 다른 사용자 10/4 대회 DNF)
        let registered = (userInput.races + storedFinishedRaces)
            .filter { withinRecovery($0.date, distanceM: $0.distanceM)
                && mrFindRaceDayRun(runs: runs, raceDate: $0.date, distanceM: $0.distanceM) != nil }
            .max { $0.date < $1.date }
        func runDistanceM(_ start: Date) -> Double? { runs.first { $0.start == start }?.distanceKm.map { $0 * 1000 } }
        // 포인트 유형·인터벌 기록은 now 이전 것만 — 홈(now = 지금)에서는 전부라 동작이 같고, asOf 재계산은 미래를 안 본다
        let pastTypes = pointRunTypes.filter { $0.key < now }
        let typed = pastTypes.filter { $0.value == .race && withinRecovery($0.key, distanceM: runDistanceM($0.key)) }.keys.max()
        var c = MRRhythmContext(runsPerWeek: profile.runsPerWeek,
                                paces: mrPointPaces(halfEquivMin: halfEquivMin, thresholdPace: thresholdTrend?.current.paceSecPerKm),
                                pointTypes: pastTypes)
        c.habitEveryWeeks = pointHabitEveryWeeks(runs: runs, asOf: now)
        c.intervalHistory = recentIntervals.last { $0.date < now }
        c.noUpcomingRace = userInput.upcomingRaces(asOf: now).isEmpty
        if let r = registered {
            c.recentRaceName = r.name; c.recentRaceDate = r.date; c.recentRaceDistanceM = r.distanceM
        } else if let t = typed {
            c.recentRaceName = AppLanguage.shared.s("대회", "the race", ja: "レース"); c.recentRaceDate = t
            c.recentRaceDistanceM = runDistanceM(t)
        }
        return c
    }

    /// 홈이 훈련일지 확정 주차(스냅샷)를 넣어 준다 — 나 탭을 열기 전에도 아침 제안이 일지와 같은 주차 문구를 읽게.
    /// 계획 재계산은 하지 않는다(그건 나 탭의 recomputePlans 몫). 비어 있지 않을 때만, 바뀌었을 때만 오늘 카드를 다시 만든다.
    func updateSnapshotWeeksIfEmpty(_ weeks: [String: [MRPlanWeekSummary]]) {
        guard storedSnapshotWeeks.isEmpty, !weeks.isEmpty else { return }
        storedSnapshotWeeks = weeks
        guard case .ready = state else { return }
        let now = Date()
        todayCard = buildTodayCard(runs: runs, now: now)
        // D-day 카드도 스냅샷 주차를 읽으므로 같이 — 안 그러면 나 탭을 열기 전까지 라이브 주차 문구가 남는다.
        raceDayCard = computeRaceDayCard(plans: plans, asOf: now)
    }

    /// 홈이 앱 쪽 고강도 판정을 넣어 준다. 바뀌었을 때만 조언·오늘 카드를 다시 만든다(HealthKit 재읽기 없음).
    func updateHardRunStarts(_ starts: Set<Date>) {
        guard starts != hardRunStarts else { return }
        hardRunStarts = starts
        guard case .ready = state else { return }
        let now = Date()
        advice = mrBuildAdvice(runs: runs, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: gaps, strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        todayCard = buildTodayCard(runs: runs, now: now)
    }

    /// 홈이 포인트 유형 러닝을 넣어 준다. 바뀌었을 때만 오늘 카드를 다시 만든다.
    func updatePointRunTypes(_ types: [Date: WorkoutType]) {
        guard types != pointRunTypes else { return }
        pointRunTypes = types
        guard case .ready = state else { return }
        todayCard = buildTodayCard(runs: runs, now: Date())
    }

    /// 홈이 러닝 유형 전부를 넣어 준다(표시용) — 계산은 다시 하지 않는다.
    func updateRunTypes(_ types: [Date: WorkoutType]) {
        guard types != runTypes else { return }
        runTypes = types
    }

    /// 홈이 실제 강도 러닝(최근 84일)을 넣어 준다. 계획은 다음 재계산(나 탭)에서, 오늘 카드(리듬)는 바로.
    func updateIntenseRuns(_ runs: [Date: String]) {
        intenseRunsInjected = true
        guard runs != intenseRuns else { return }
        intenseRuns = runs
        guard case .ready = state else { return }
        todayCard = buildTodayCard(runs: self.runs, now: Date())
    }

    /// 홈이 본인 최근 인터벌 요약을 넣어 준다. 계획은 다음 재계산(나 탭)에서 쓰고, 오늘 카드(리듬)는 바로 다시 만든다.
    func updateRecentIntervals(_ items: [MRIntervalHistory]) {
        guard items != recentIntervals else { return }
        recentIntervals = items
        guard case .ready = state else { return }
        todayCard = buildTodayCard(runs: runs, now: Date())
    }

    /// 앱이 앞으로 올 때 — 오늘 키의 밤이 아직 없거나, 있어도 오늘 기상 전에 만든 값이면(시작 경로의 `fetchedBeforeWake`와 같은 규칙)
    /// 마지막 조회가 30분 이상 전일 때 HRV만 다시 읽고 조언·오늘 카드를 다시 만든다. HealthKit 전체 재읽기는 하지 않는다.
    /// ⚠ '오늘 밤 있음'만 보면 어제 저녁에 만든 값(잠들기 전 표본)이 아침 내내 남았다(2026-10-11: 앱 16ms, 재조회하면 37.5ms).
    func refreshHRVIfStale() async {
        guard case .ready = state else { return }
        let cal = Calendar.current
        let hasTonight = hrvNights.contains { cal.isDateInToday($0.date) }   // last가 아니라 검색 — 15시 이후 샘플은 내일 키로 묶인다
        let age = hrvLastFetchedAt.map { Date().timeIntervalSince($0) } ?? .infinity
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        let fetchedToday = hrvLastFetchedAt.map { cal.isDateInToday($0) } ?? false
        let fetchedBeforeWake = hrvLastFetchedAt.map { $0 < noon } ?? true
        guard !hasTonight || !fetchedToday || fetchedBeforeWake, age >= 30 * 60 else { return }
        await reloadHRV(reason: "앞으로 옴")
    }

    private var hrvReloading = false

    /// HRV 60일 + 잠든 구간을 순서대로 읽고(동시 실행 없음) 밤 묶기는 메인 밖에서. 끝나면 조언·오늘 카드만 다시 만든다.
    /// 화면 준비(.ready)와 무관하게 돈다 — 준비 전에 끝나면 refreshCore가 만드는 카드가 새 값을 쓰고, 뒤에 끝나면 여기서 갱신한다.
    private func reloadHRV(reason: String) async {
        guard !hrvReloading else { return }
        hrvReloading = true
        defer { hrvReloading = false }
        let t0 = CFAbsoluteTimeGetCurrent()
        #if DEBUG
        print("[HRV] 재조회 시작(\(reason))")
        #endif
        // 처음 한 번은 400일(과거 러닝 밸런스 탭 HRV·수면 막대), 그 뒤엔 60일만 읽어 저장값에 덧붙인다
        let backfilled = UserDefaults.standard.integer(forKey: Self.hrvBackfillKey) == Self.hrvNightRuleVersion
        let days = backfilled ? Self.hrvRecentDays : Self.hrvBackfillDays
        let windowStart = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        func merge(_ old: [(date: Date, value: Double)], _ new: [(date: Date, value: Double)]) -> [(date: Date, value: Double)] {
            backfilled ? mrMergeNights(old: old, new: new, windowStart: windowStart) : new
        }
        let raw = (try? await hk.fetchSleepHRV(days: days)) ?? []
        #if DEBUG
        print(String(format: "[⏱ HRV 샘플] %.2fs · %d건 · %d일%@", CFAbsoluteTimeGetCurrent() - t0, raw.count, days,
                     backfilled ? " (저장값에 덧붙임)" : " (처음 한 번 전체)"))
        #endif
        let asleep: [(start: Date, end: Date)] = mrHRVUseSleepIntervals ? ((try? await hk.fetchAsleepIntervals(days: days)) ?? []) : []
        #if DEBUG
        print(String(format: "[⏱ HRV 잠든 구간] %.2fs · %d개%@", CFAbsoluteTimeGetCurrent() - t0, asleep.count,
                     mrHRVUseSleepIntervals ? "" : " (꺼짐 — 창 규칙)"))
        #endif
        // 밤 활력 징후 — 같은 잠든 구간으로 묶는다. 권한이 없거나 워치를 안 차고 자면 빈 배열(규칙이 조용히 빠진다).
        let respRaw = (try? await hk.fetchRespiratoryRate(days: days)) ?? []
        let tempRaw = (try? await hk.fetchWristTemperature(days: days)) ?? []
        let t1 = CFAbsoluteTimeGetCurrent()
        let nights = await Task.detached(priority: .userInitiated) { mrHRVNightMedians(samples: raw, asleep: asleep) }.value
        // 호흡수는 HRV와 같은 밤 묶기(수면 세션 안 값만). 바닥값 4회/분 아래는 측정 잡음.
        let resp = await Task.detached(priority: .userInitiated) {
            mrHRVNightMedians(samples: respRaw, asleep: asleep, noiseFloor: 4)
        }.value
        let temp = mrWristTempNights(samples: tempRaw)
        respNights = merge(respNights, resp)
        tempNights = merge(tempNights, temp)
        vitalsLoaded = true
        if !asleep.isEmpty {
            sleepNights = merge(sleepNights, mrSleepNightHours(asleep))
            UserDefaults.standard.set(sleepNights.map { [$0.date.timeIntervalSince1970, $0.value] }, forKey: Self.sleepNightsKey)
        }
        persistVitals(resp: respNights, temp: tempNights)
        #if DEBUG
        logVitals(now: Date())
        #endif
        #if DEBUG
        print(String(format: "[⏱ HRV 밤 묶기] %.3fs · %d밤", CFAbsoluteTimeGetCurrent() - t1, nights.count))
        #endif
        #if DEBUG
        logLastNightHRV(raw: raw, asleep: asleep, nights: nights)
        #endif
        let fetchedAt = Date()
        hrvLastFetchedAt = fetchedAt
        // 일시적 조회 실패(빈 결과)가 복원된 캐시를 메모리에서 지우지 않게 — 결과가 있을 때만 교체
        if !nights.isEmpty {
            hrvNights = merge(hrvNights, nights)
            persistHRV(fetchedAt: fetchedAt, nights: hrvNights)
            if !backfilled { UserDefaults.standard.set(Self.hrvNightRuleVersion, forKey: Self.hrvBackfillKey) }
        }
        guard case .ready = state else { return }   // 준비 전이면 refreshCore가 이어서 카드를 만든다
        let now = Date()
        advice = mrBuildAdvice(runs: runs, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: gaps, strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        todayCard = buildTodayCard(runs: runs, now: now)
        #if DEBUG
        if let t = mrHRVTrend(nights: hrvNights, asOf: now) {
            print(String(format: "[HRV] 재조회 끝(%@) · %d밤 · 이번 주 %.0fms · 평소 %.0f±%.0f · %@", reason, hrvNights.count,
                         t.sevenDayMean, t.baseline, t.baselineSD, t.gradeLabel))
        } else {
            print("[HRV] 재조회 끝(\(reason)) · \(hrvNights.count)밤 · 추세 없음")
        }
        #endif
    }

    #if DEBUG
    /// 활력 징후 로그 — 최근 7밤 값과 판정. 임계값 후보별 1년 집계는 하루 한 번(뒤에서 400일 조회).
    /// 어젯밤 HRV 대조용 — 최근 30시간 수면 세션과 샘플 하나하나(시각·값·세션 안/밖)를 찍는다.
    /// 건강 앱 '심박 변이' 1일 화면은 자정에서 끊겨 전날 저녁 값이 안 보이므로, 앱 값과 다를 때 이 로그로 맞춘다.
    private func logLastNightHRV(raw: [(Date, Double)], asleep: [(start: Date, end: Date)],
                                 nights: [(date: Date, value: Double)]) {
        let now = Date()
        let from = now.addingTimeInterval(-30 * 3600)
        let df = DateFormatter(); df.dateFormat = "M/d HH:mm"
        let sessions = mrSleepSessions(asleep).filter { $0.end >= from }
        print("[HRV 어젯밤] 수면 세션: " + (sessions.isEmpty ? "없음"
            : sessions.map { "\(df.string(from: $0.start))~\(df.string(from: $0.end))" }.joined(separator: " · ")))
        let margin: TimeInterval = 15 * 60
        for (t, v) in raw where t >= from {
            let inside = sessions.contains { t >= $0.start.addingTimeInterval(-margin) && t <= $0.end.addingTimeInterval(margin) }
            let tag = v < 10 ? "제외(10ms 미만)" : (inside ? "세션 안" : "세션 밖")
            print(String(format: "[HRV 어젯밤]   %@  %.0fms  %@", df.string(from: t), v, tag))
        }
        let cal = Calendar.current
        if let n = nights.last(where: { cal.isDate($0.date, inSameDayAs: now) }) {
            print(String(format: "[HRV 어젯밤] 오늘 키 밤 값(중앙값) %.1fms", n.value))
        } else {
            print("[HRV 어젯밤] 오늘 키 밤 값 없음")
        }
    }

    /// `[컨디션 점검]` — 최근 7일 vs 평소 부하·기온·같은 속도 심박·안정시 심박·HRV·활력·장거리 후반(MRConditionCheck.swift).
    private func logConditionCheck(now: Date) {
        for line in mrConditionCheckLines(runs: runs, heatHR: heatHR, restingHR: rhrSamples,
                                          hrvNights: hrvNights, respNights: respNights, tempNights: tempNights,
                                          fatigue: storedFatigue, hardRunStarts: hardRunStarts, asOf: now) {
            print(line)
        }
    }

    private func logVitals(now: Date) {
        let df = DateFormatter(); df.dateFormat = "M/d"
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        func recent(_ n: [(date: Date, value: Double)], _ fmt: String) -> String {
            n.filter { (cal.dateComponents([.day], from: $0.date, to: today).day ?? 99) <= 6 }
             .map { "\(df.string(from: $0.date)) \(String(format: fmt, $0.value))" }.joined(separator: " · ")
        }
        print("[활력] 호흡수 \(respNights.count)밤 · 7일: " + recent(respNights, "%.1f"))
        print("[활력] 손목 온도 \(tempNights.count)밤 · 7일: " + recent(tempNights, "%.2f"))
        if let v = mrVitalSignal(respNights: respNights, tempNights: tempNights, asOf: now) {
            print("[활력] 판정 \(v.isRest ? "휴식" : "이지") · " + v.pieces.joined(separator: " · "))
        } else {
            print("[활력] 판정 없음(평소 범위·어젯밤 값 없음·4주 14밤 미만)")
        }
        let key = "mimo.vitalReport.day.v2"   // v2 — 임계값 확정 뒤 울린 날짜 목록 추가
        let dayStamp = Int(today.timeIntervalSince1970)
        guard UserDefaults.standard.integer(forKey: key) != dayStamp else { return }
        UserDefaults.standard.set(dayStamp, forKey: key)
        let hk = self.hk
        Task.detached(priority: .utility) {
            let respRaw = (try? await hk.fetchRespiratoryRate(days: 400)) ?? []
            let tempRaw = (try? await hk.fetchWristTemperature(days: 400)) ?? []
            let asleep = (try? await hk.fetchAsleepIntervals(days: 400)) ?? []
            let resp = mrHRVNightMedians(samples: respRaw, asleep: asleep, noiseFloor: 4)
            let temp = mrWristTempNights(samples: tempRaw)
            print("[활력] 1년 집계 — 호흡수 \(resp.count)밤 · 손목 온도 \(temp.count)밤")
            for line in mrVitalThresholdReport(respNights: resp, tempNights: temp, asOf: now) {
                print("[활력]   " + line)
            }
        }
    }
    #endif

    /// 이 러닝 직전(시작 −1초)·직후(끝) 기준 역치 추정 — 오늘의 인사이트 "역치를 밀어올린 러닝"·템포 역치 대비용.
    /// as-of 파이프라인을 두 번 돌리므로 러닝 시작 시각별로 메모한다. 러닝 목록이 아직 없으면 메모하지 않고 nil.
    func thresholdChange(runStart: Date, runEnd: Date) -> (before: MRThresholdEstimate?, after: MRThresholdEstimate?) {
        if let hit = thresholdChangeMemo[runStart] { return hit }
        guard !runs.isEmpty else { return (nil, nil) }
        func est(_ asOf: Date) -> MRThresholdEstimate? {
            mrThresholdAsOf(runs: runs, restingHRSamples: rhrSamples, dateOfBirth: storedDob,
                            sex: storedSex, heat: heat, asOf: asOf)
        }
        let r = (before: est(runStart.addingTimeInterval(-1)), after: est(runEnd))
        thresholdChangeMemo[runStart] = r
        return r
    }

    /// 앱을 켜둔 채 러닝을 마치고 돌아온 경우 — 기록 탭에 새 러닝이 들어오거나 앱이 앞으로 올 때 부른다.
    /// 워크아웃을 증분으로 다시 읽어(캐시 히트면 오늘 것 하나만 HealthKit 조회) 목록이 달라졌을 때만
    /// 조언·오늘 카드(이번 주·이번 달·올해·누적 거리 행)를 다시 만든다. 전체 refresh(state=.loading)는 하지 않는다 —
    /// 화면이 깜빡이지 않고, 예측·레벨 같은 무거운 2단계는 그대로 둔다.
    private var isRefreshingRuns = false
    func refreshRunsIfNeeded() async {
        guard case .ready = state, !isRefreshingRuns else { return }
        isRefreshingRuns = true
        defer { isRefreshingRuns = false }
        guard let fetched = try? await hk.fetchRunsIncremental() else { return }
        let changed = fetched.count != runs.count || fetched.last?.start != runs.last?.start
        #if DEBUG
        print("[오늘카드] 러닝 증분 재읽기 — \(runs.count)→\(fetched.count)건 · \(changed ? "갱신" : "변화 없음")")
        #endif
        guard changed else { return }
        runs = await applyRobustHRMax(fetched)   // 1단계와 같은 보정 — 목록마다 HRmax 근거가 달라지지 않게
        thresholdChangeMemo.removeAll()
        let now = Date()
        advice = mrBuildAdvice(runs: runs, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: gaps, strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        // 러닝이 바뀌면 준비 비교의 지금 창도 바뀐다 — 비교를 다시 계산하고 오늘 카드도 그 안에서 만든다
        refreshPrepComparisons(now: now)
    }

    // 언어가 바뀌었을 때 HealthKit 재읽기 없이 todayCard 문자열만 재생성한다.
    // 날이 바뀐 뒤(앱을 켜둔 채 자정을 넘김)면 준비 비교의 D-N·창이 달라지므로 비교부터 다시 계산한다.
    func recomputeTodayCard() {
        guard case .ready = state else { return }
        let now = Date()
        if let day = prepComputedDay, Calendar.current.isDate(day, inSameDayAs: now) {
            todayCard = buildTodayCard(runs: runs, now: now)
        } else {
            refreshPrepComparisons(now: now)   // 오늘 카드도 다시 만든다
        }
    }

    // MARK: - 대회·목표 변경 (HealthKit 재읽기 없음)

    /// 대회·목표가 바뀌거나 앱 재기동 직후 플랜만 다시 계산한다.
    /// snapshotAnchors: 대회별 고정 시작 월요일 (mrArchiveKey → monday).
    /// 키가 있으면 계획이 재시작되지 않는다 — 스냅샷 저장 이후 주차 구조가 동결된다.
    /// snapshotWeeks: 대회별 확정 주차 — 따르는 주·이번 주 목표의 단일 소스.
    /// 둘 다 nil이면 마지막에 받은 값을 그대로 쓴다 (언어 전환 재계산이 앵커를 지우지 않게).
    func recomputePlans(snapshotAnchors: [String: Date]? = nil,
                        snapshotWeeks: [String: [MRPlanWeekSummary]]? = nil,
                        finishedRaces: [MRTargetRace]? = nil) {
        if let finishedRaces { storedFinishedRaces = finishedRaces }   // 준비 전이어도 저장 — refreshCore가 쓴다
        guard case .ready = state else { return }
        if let snapshotAnchors { storedSnapshotAnchors = snapshotAnchors }   // refreshCore가 같은 앵커를 쓸 수 있도록 저장
        if let snapshotWeeks { storedSnapshotWeeks = snapshotWeeks }
        let snapshotAnchors = storedSnapshotAnchors
        MRUserInputStore.save(userInput)
        let now = Date()
        let planCutoff2: Date = {
            let cal = Calendar.current
            let wd = cal.component(.weekday, from: now)
            let daysSinceMon = (wd + 5) % 7
            let mondayStart2 = cal.date(byAdding: .day, value: -daysSinceMon,
                                        to: cal.startOfDay(for: now)) ?? now
            return mondayStart2.addingTimeInterval(-1)  // 이번 주 런 전체 제외 (월요일 포함)
        }()
        // ⚠ σ_obs(지난 대회 예측 오차)를 꼭 넘긴다 — 빠지면 예측 폭에서 대회 날 흔들림(a)이 0이 되어
        //   풀코스 범위가 좁게 나왔다(2026-11-21 실기기: a=0 → ±6.2%, 넣으면 약 ±8%).
        let raceEx2 = planRaceExclusions()
        let planProfile2 = mrProfile(runs: runs, efforts: efforts, sigmaObs: storedSigmaObs, asOf: planCutoff2,
                                     raceRunStarts: raceEx2.starts, raceDays: raceEx2.days)
        let he = halfEquivMin
        let upcoming = userInput.upcomingRaces(asOf: now)
        let raceTempByID = Dictionary(upcoming.map { r in
            (r.id, mrSeasonalTemp(runs: runs, for: r.date) ?? MR_REF_TEMP)
        }, uniquingKeysWith: { old, _ in old })
        let (paired, absorbed) = buildRacePairs(upcoming: upcoming, profile: planProfile2,
                                                anchors: snapshotAnchors, raceTempByID: raceTempByID,
                                                now: now, caller: "recomputePlans")
        absorbedTuneUps = absorbed
        let validPairs = paired.compactMap { p -> (MRTargetRace, MRRacePlan)? in
            guard let pl = p.plan else { return nil }
            return (p.race, pl)
        }
        plans = validPairs.map(\.1)
        checks = validPairs.map { (r, pl) in
            let others = validPairs.filter { $0.0.id != r.id }
            return mrCheckGoal(race: r, plan: pl, goals: userInput.goals,
                               profile: profile, halfEquivMin: he, heat: heat,
                               raceTempC: raceTempByID[r.id] ?? MR_REF_TEMP,
                               otherPlans: others)
        }
        let absorbedIDs = Set(absorbed.map { $0.race.id })
        planlessRaces = paired.filter { $0.plan == nil && !absorbedIDs.contains($0.race.id) }.map(\.race)
        advice = mrBuildAdvice(runs: runs, phys: phys, plans: plans,
                               races: userInput.races,
                               gaps: gaps, strengthPerWeek: storedStrengthPerWeek,
                               fatigue: storedFatigue, cadenceShift: storedCadenceShift,
                               heatHR: heatHR,
                               hrvTrend: mrHRVTrend(nights: hrvNights, asOf: now),
                               hardRunStarts: hardRunStarts,
                               log: adviceLog, asOf: now)
        // ⚠ record()는 조언 카드 .onAppear에서 — 판정 시점 호출 금지
        raceDayCard = computeRaceDayCard(plans: plans, asOf: now)
        refreshPrepComparisons(now: now)   // 같은 .ready 가드 — 준비 비교 + 오늘 카드
    }

    // MARK: - 내부 헬퍼

    // MARK: - 이번 주를 다스리는 계획

    /// `date`가 속한 주의 (계획, 주차) — 계획이 둘 이상 겹치면 대회일이 가장 이른 계획(그 대회 주까지).
    /// 스냅샷이 있는 계획은 주차표와 같은 숫자를 돌려준다. MRPlanGovernance 참조.
    func governingPlanWeek(for date: Date) -> (plan: MRRacePlan, week: MRPlanWeek)? {
        guard let g = MRPlanGovernance.governingWeek(plans: plans, monday: date) else { return nil }
        let key = mrArchiveKey(raceDate: g.plan.raceDate, distanceM: g.plan.distanceM)
        guard let snap = storedSnapshotWeeks[key], !snap.isEmpty else { return g }
        let fixed = MRPlanGovernance.applyingSnapshot([g.week], snapshot: snap, easyPaceSecPerKm: easyPaceSecPerKm)
        return (g.plan, fixed.first ?? g.week)
    }

    private func computeRaceDayCard(plans: [MRRacePlan], asOf: Date) -> MRRaceDayCard? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: asOf)
        let racesWithD = userInput.races.compactMap { race -> (MRTargetRace, Int)? in
            let d = cal.dateComponents([.day], from: today,
                                       to: cal.startOfDay(for: race.date)).day ?? -999
            guard d >= -14 else { return nil }
            return (race, d)
        }
        let upcoming = racesWithD.filter { $0.1 >= 0 }.min { $0.1 < $1.1 }
        let recovery = racesWithD.filter { $0.1 <  0 }.max { $0.1 < $1.1 }
        guard let (race, _) = upcoming ?? recovery else { return nil }

        let goalMin = userInput.goals.minutes(for: race.distanceM)
        var plan = plans.first {
            abs($0.distanceM - race.distanceM) < 1 &&
            abs($0.raceDate.timeIntervalSince(race.date)) < 86400
        }
        // ⚠ D-day 카드의 "이번 주는 계획대로 Nkm — …"도 주차표(스냅샷)와 같은 숫자여야 한다.
        //   라이브 계획은 오늘 프로필로 다시 계산돼 빈도가 바뀌면 45km · 이지 5.8km × 5회처럼
        //   주차표(41km · 6.3km × 4회)와 다른 말을 했다(2026-09-27, 10K D-7). governingPlanWeek와 같은 규칙.
        if let p = plan,
           let snap = storedSnapshotWeeks[mrArchiveKey(raceDate: p.raceDate, distanceM: p.distanceM)],
           !snap.isEmpty {
            plan?.weeks = MRPlanGovernance.applyingSnapshot(p.weeks, snapshot: snap,
                                                            easyPaceSecPerKm: easyPaceSecPerKm)
        }
        let raceTemp = mrSeasonalTemp(runs: runs, for: race.date) ?? MR_REF_TEMP
        return mrRaceDayCard(race: race, plan: plan,
                             predictions: predictions,
                             heat: heat,
                             raceTempC: raceTemp,
                             goalMin: goalMin,
                             runs: runs,
                             asOf: asOf)
    }

    // 대회 매칭 → MRRaceEffort 변환 (main actor에서 실행, Sendable 타입만 Task.detached로 전달)
    private func mrEffortsFromConfirmedMatches(_ matches: [PersistedRaceMatch],
                                               runs: [MRWorkout]) -> [MRRaceEffort] {
        let cal = Calendar.current
        return matches
            .filter { $0.isConfirmed }
            .compactMap { match -> MRRaceEffort? in
                let stdDistM = match.distanceKm * 1000
                let label = mrLabelFor(distanceM: stdDistM)
                guard ["5K", "10K", "하프", "풀"].contains(label) else { return nil }

                let sameDayRuns = runs.filter { cal.isDate($0.start, inSameDayAs: match.raceDate) }
                guard let run = sameDayRuns.min(by: {
                    abs(($0.distanceKm ?? 0) - match.distanceKm) < abs(($1.distanceKm ?? 0) - match.distanceKm)
                }), let km = run.distanceKm, km > 0 else { return nil }

                let timeMin = run.durationMin * (stdDistM / (km * 1000))
                return MRRaceEffort(date: run.date, distanceM: stdDistM,
                                   timeMin: timeMin, timeMinRef: timeMin,
                                   tempC: run.tempC, label: label,
                                   isConfirmedRace: true)
            }
    }

    @discardableResult
    private func timed<T>(_ label: String, _ work: () async throws -> T) async rethrows -> T {
        let t0 = CFAbsoluteTimeGetCurrent()
        let result = try await work()
        #if DEBUG
        print(String(format: "[⏱ %@] %.2fs", label, CFAbsoluteTimeGetCurrent() - t0))
        #endif
        return result
    }
}
