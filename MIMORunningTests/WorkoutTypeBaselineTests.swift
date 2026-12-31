import XCTest
@testable import MIMORunning

/// 분류 기준선(페이스·거리) — 중앙값 · 기간 창 · 인터벌/대회/3km 미만 제외
final class WorkoutTypeBaselineTests: XCTestCase {

    private let cal = Calendar.current
    private var anchor: Date { cal.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 8))! }

    /// daysAgo일 전, distanceKm, paceSecPerKm 로 러닝 생성. temp = 기온(°C), nil이면 기온 없음.
    private func run(daysAgo: Int, km: Double, pace: Double, temp: Double? = nil, id: UUID = UUID()) -> Activity {
        let d = cal.date(byAdding: .day, value: -daysAgo, to: anchor)!
        return Activity(id: id, type: .running, date: d, duration: pace * km,
                        distance: km * 1000, calories: nil, avgHeartRate: 140, temperatureC: temp)
    }

    /// 15°C 초과 1°C당 속도 1% 감소(bHot1 = −0.01)로 학습된 더위 모델. 25°C → 페이스 ×e^−0.1 ≈ ×0.905.
    private var hotModel: MRHeatModel {
        var m = MRHeatModel(); m.ok = true; m.bHot1 = -0.01; return m
    }

    private func flatSplits(count: Int, pace: Double) -> [SplitData] {
        (1...count).map { SplitData(id: $0, distanceM: 1000, duration: pace, avgHeartRate: 140,
                                    avgCadence: nil, avgPower: nil, avgGroundContactTime: nil,
                                    avgStrideLength: nil, avgVerticalOscillation: nil) }
    }

    private var today: Activity { run(daysAgo: 0, km: 10, pace: 390) }

    // MARK: - median

    func testMedian() {
        XCTAssertEqual(WorkoutTypeClassifier.median([3, 1, 2]), 2)
        XCTAssertEqual(WorkoutTypeClassifier.median([4, 1, 3, 2]), 2.5)
        XCTAssertEqual(WorkoutTypeClassifier.median([]), 0)
    }

    // MARK: - 더위 환산

    func testHeatModelNormalizesBaselineTo15C() {
        // 서늘한 날 400 × 4회 + 더운 날(25°C) 442 × 4회. 442 × 0.905 ≈ 400 → 환산 중앙값은 400 근처
        var runs = (1...4).map { run(daysAgo: $0 * 3, km: 8, pace: 400, temp: 15) }
        runs += (1...4).map { run(daysAgo: $0 * 3 + 1, km: 8, pace: 442, temp: 25) }
        let raw = WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: runs, typeOf: nil)
        let ref = WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: runs, typeOf: nil, heat: hotModel)
        XCTAssertEqual(raw.value!, 421, accuracy: 1)   // 원본은 두 무리 사이
        XCTAssertEqual(ref.value!, 400, accuracy: 1)   // 환산하면 더운 날이 서늘한 날과 같은 자리
    }

    func testHeatModelNotOkIsIdentity() {
        let runs = (1...5).map { run(daysAgo: $0 * 3, km: 8, pace: 442, temp: 30) }
        let off = MRHeatModel()   // ok = false
        XCTAssertEqual(WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: runs, typeOf: nil, heat: off).value, 442)
        XCTAssertEqual(WorkoutTypeClassifier.refPace(runs[0], heat: off), 442)
        // 기온이 없는 러닝은 모델이 있어도 원본
        XCTAssertEqual(WorkoutTypeClassifier.refPace(run(daysAgo: 1, km: 8, pace: 442, temp: nil), heat: hotModel), 442)
    }

    func testHotDayLongRunIsNotMisreadAsEasyWithHeatModel() {
        // 4주 기준선 400(15°C, 8km 6회). 오늘 30°C 12km 530 페이스, 스플릿 균일.
        //  원본: 530 > 400×1.15 → 쉬운 강도(페이스 폴백) + 롱런 거리 → LSD  /  환산: 530×e^−0.15 ≈ 456 → 이지·거리주·LSD 아님 → 롱런
        let hist = (1...6).map { run(daysAgo: $0 * 4, km: 8, pace: 400, temp: 15) }
        let hot = run(daysAgo: 0, km: 12, pace: 530, temp: 30)
        let splits = flatSplits(count: 12, pace: 530)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: hot, history: hist, splits: splits), .lsd)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: hot, history: hist, splits: splits, heat: hotModel), .longRun)
    }

    /// 심박 우선 — 존1~2가 65% 이상이면 기준선보다 빨라도 이지런(체력이 올라 같은 강도로 빨라진 날).
    /// 예전 규칙은 기준선보다 빠르면 이지런에서 빼 템포런이 됐다(2026-09-24 7.20km, 존1~2 77%).
    func testEasyByHeartRateEvenWhenFasterThanBaseline() {
        let hist = (1...6).map { run(daysAgo: $0 * 4, km: 7, pace: 400) }
        let fast = run(daysAgo: 0, km: 7.2, pace: 378)          // 기준 400보다 5% 빠름 → 예전엔 템포
        let splits = flatSplits(count: 7, pace: 378)
        let zones = [
            HRZoneData(id: 1, name: "Z1", minBPM: 90,  maxBPM: 119, seconds: 300,  fraction: 0.10),
            HRZoneData(id: 2, name: "Z2", minBPM: 120, maxBPM: 139, seconds: 2100, fraction: 0.77),
            HRZoneData(id: 3, name: "Z3", minBPM: 140, maxBPM: 154, seconds: 350,  fraction: 0.13),
        ]
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: fast, history: hist, splits: splits), .tempo)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: fast, history: hist, splits: splits, hrZones: zones), .easy)
    }

    /// 쉬운 심박이라도 롱런 거리면 LSD — 거리를 보기 전에 이지런으로 끝나 19.6km(평소 2.2배, Zone 2 63%)가
    /// 이지런이 되던 결함(2026-10-16). 평소 거리면 그대로 이지런.
    func testLongEasyHeartRateIsLSD() {
        let hist = (1...6).map { run(daysAgo: $0 * 4, km: 9, pace: 389) }
        let zones = [
            HRZoneData(id: 1, name: "Z1", minBPM: 90,  maxBPM: 119, seconds: 400,  fraction: 0.05),
            HRZoneData(id: 2, name: "Z2", minBPM: 120, maxBPM: 139, seconds: 4900, fraction: 0.63),
            HRZoneData(id: 3, name: "Z3", minBPM: 140, maxBPM: 154, seconds: 2500, fraction: 0.32),
        ]
        let long = run(daysAgo: 0, km: 19.6, pace: 400)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: long, history: hist,
                                                      splits: flatSplits(count: 19, pace: 400), hrZones: zones), .lsd)
        let normal = run(daysAgo: 0, km: 9, pace: 400)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: normal, history: hist,
                                                      splits: flatSplits(count: 9, pace: 400), hrZones: zones), .easy)
    }

    /// 거리주는 평소 페이스 이상으로 빠를 때만 — 평소 6'25"인 러너의 6'29" 13.6km는 롱런, 6'17" 21km는 거리주(2026-10-30)
    func testDistanceRunNeedsPaceAtOrFasterThanBaseline() {
        let hist = (1...6).map { run(daysAgo: $0 * 4, km: 9, pace: 385) }
        let slowLong = run(daysAgo: 0, km: 13.6, pace: 389)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: slowLong, history: hist, splits: flatSplits(count: 13, pace: 389)), .longRun)
        let fastLong = run(daysAgo: 0, km: 21, pace: 377)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: fastLong, history: hist, splits: flatSplits(count: 21, pace: 377)), .distanceRun)
    }

    // MARK: - baselinePace

    func testPaceBaselineIsMedianNotMean() {
        // 4주 안 6회: 400×5 + 대회급 300 1회 → 평균 383, 중앙값 400
        var runs = (1...5).map { run(daysAgo: $0 * 4, km: 8, pace: 400) }
        runs.append(run(daysAgo: 2, km: 8, pace: 300))
        let b = WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: runs, typeOf: nil)
        XCTAssertEqual(b.value, 400)
        XCTAssertEqual(b.count, 6)
        XCTAssertEqual(b.window, "4주")
    }

    func testPaceBaselineExcludesIntervalRaceAndShortRuns() {
        let interval = run(daysAgo: 1, km: 8, pace: 300)
        let race     = run(daysAgo: 3, km: 10, pace: 310)
        let short    = run(daysAgo: 5, km: 2.5, pace: 500)
        let normal   = (1...5).map { run(daysAgo: 6 + $0 * 3, km: 8, pace: 400) }
        let types: [UUID: WorkoutType] = [interval.id: .interval, race.id: .race]
        let b = WorkoutTypeClassifier.baselinePace(activity: today,
                                                   recentRuns: [interval, race, short] + normal,
                                                   typeOf: { types[$0] })
        XCTAssertEqual(b.value, 400)
        XCTAssertEqual(b.count, 5)
    }

    func testPaceBaselineFallsBackTo8WeeksThenLast10() {
        // 4주 안 3회뿐 → 8주로 확장하면 6회 → 8주 중앙값
        let in4w = (1...3).map { run(daysAgo: $0 * 7, km: 8, pace: 380) }
        let in8w = (1...3).map { run(daysAgo: 28 + $0 * 7, km: 8, pace: 420) }
        let b = WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: in4w + in8w, typeOf: nil)
        XCTAssertEqual(b.window, "8주")
        XCTAssertEqual(b.count, 6)
        XCTAssertEqual(b.value!, 400, accuracy: 1e-9)

        // 8주에도 5회 미만 → 최근 10회 콜드 스타트 (3회 이상이면 OK)
        let sparse = [run(daysAgo: 10, km: 8, pace: 400), run(daysAgo: 70, km: 8, pace: 410), run(daysAgo: 120, km: 8, pace: 390)]
        let c = WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: sparse, typeOf: nil)
        XCTAssertEqual(c.window, "최근10회")
        XCTAssertEqual(c.value, 400)

        // 2회뿐 → nil
        let two = Array(sparse.prefix(2))
        XCTAssertNil(WorkoutTypeClassifier.baselinePace(activity: today, recentRuns: two, typeOf: nil).value)
    }

    // MARK: - baselineDistance

    func testDistanceBaselineIsMedianOf4Weeks() {
        // 7km×4 + 20km 롱런 1회 → 평균 9.6km, 중앙값 7km
        var runs = (1...4).map { run(daysAgo: $0 * 5, km: 7, pace: 400) }
        runs.append(run(daysAgo: 3, km: 20, pace: 420))
        runs.append(run(daysAgo: 40, km: 30, pace: 420))   // 4주 밖 — 무시
        let d = WorkoutTypeClassifier.baselineDistance(activity: today, recentRuns: runs)
        XCTAssertEqual(d, 7000)
    }

    func testDistanceBaselineNilBelow3Runs() {
        let runs = [run(daysAgo: 2, km: 7, pace: 400), run(daysAgo: 4, km: 7, pace: 400)]
        XCTAssertNil(WorkoutTypeClassifier.baselineDistance(activity: today, recentRuns: runs))
    }

    // MARK: - classify (기준선이 판정에 반영되는지)

    /// 롱런 = 그 주 가장 긴 러닝 — 같은 주에 앞서 더 길게 뛰었으면 롱런·LSD가 아니다(2026-11-29: 14.03km 뒤 9.01km)
    func testLongRunOnlyWhenLongestOfWeekSoFar() {
        // anchor 9/6(일). 4주 평소 7km. 오늘 9.5km 느린 페이스 → 평소 1.2배↑ 롱런
        let hist = (1...6).map { run(daysAgo: $0 * 5, km: 7, pace: 400) }
        let today = run(daysAgo: 0, km: 9.5, pace: 405)
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: today, history: hist, splits: flatSplits(count: 9, pace: 405)), .longRun)
        // 같은 주 금요일(9/4)에 14km를 이미 뛰었으면 오늘은 롱런이 아니다
        let withLonger = hist + [run(daysAgo: 2, km: 14, pace: 400)]
        XCTAssertNotEqual(WorkoutTypeClassifier.classify(activity: today, history: withLonger, splits: flatSplits(count: 9, pace: 405)), .longRun)
    }

    func testTenKmIsLongRunAgainstMedianDespitePriorLongRuns() {
        // 4주: 6km×5, 18km×2 → 평균 9.4km(×1.2=11.3 → 10km 탈락), 중앙값 6km(×1.2=7.2 → 10km 롱런)
        var hist = (1...5).map { run(daysAgo: $0 * 4, km: 6, pace: 400) }
        hist += [run(daysAgo: 6, km: 18, pace: 420), run(daysAgo: 13, km: 18, pace: 420)]
        // 페이스 6'30" = 기준 400×1.10=440 미만 → 거리주
        let t = WorkoutTypeClassifier.classify(activity: today, history: hist, splits: [])
        XCTAssertEqual(t, .distanceRun)
    }

    // MARK: - 플랜 인터벌 vs 구성 템포 (2026-12-02)

    /// 몸 풀기 2km → 800m×4(회복 3분) → 마무리. km 스플릿만 보면 몸 풀기→빠른 본 구간→마무리라 구성 템포 모양이다.
    /// 플랜 구간(운동·회복)이 있으면 릴리스(classify)·디버그(classifyWithTrace) 모두 인터벌이어야 한다.
    func testPlanIntervalBeatsStructuredTempoInBothClassifiers() {
        let hist = (1...6).map { run(daysAgo: $0 * 3, km: 8, pace: 390) }   // 기준 6'30"
        let today = run(daysAgo: 0, km: 7.38, pace: 380)
        let paces: [Double] = [378, 404, 347, 346, 338, 380, 459]           // 6'18 6'44 5'47 5'46 5'38 6'20 7'39
        let splits = paces.enumerated().map { i, p in
            let m: Double = i == paces.count - 1 ? 380 : 1000
            return SplitData(id: i + 1, distanceM: m, duration: p * m / 1000, avgHeartRate: 150,
                             avgCadence: nil, avgPower: nil, avgGroundContactTime: nil,
                             avgStrideLength: nil, avgVerticalOscillation: nil)
        }
        var t = today.date
        var segs: [IntervalSegment] = []
        for (label, sec, m) in [("준비운동", 777.0, 2000.0), ("운동", 225, 800), ("회복", 180, 355), ("운동", 228, 800),
                                ("회복", 180, 316), ("운동", 225, 800), ("회복", 180, 330), ("운동", 222, 800)] {
            segs.append(IntervalSegment(id: segs.count + 1, startDate: t, endDate: t.addingTimeInterval(sec), distanceM: m,
                                        avgHeartRate: 160, avgCadence: 180, stepLabel: label))
            t = t.addingTimeInterval(sec)
        }

        // 전제: 플랜이 없으면 구성 템포로 읽히는 스플릿이다
        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: today, history: hist, splits: splits), .tempo)
        XCTAssertEqual(WorkoutTypeClassifier.classifyWithTrace(activity: today, history: hist, splits: splits).type, .tempo)

        XCTAssertEqual(WorkoutTypeClassifier.classify(activity: today, history: hist, splits: splits,
                                                      intervalSegments: segs), .interval)
        XCTAssertEqual(WorkoutTypeClassifier.classifyWithTrace(activity: today, history: hist, splits: splits,
                                                               intervalSegments: segs).type, .interval)
    }

    // MARK: - 구성 템포 심박 조건 (2026-12-31)

    /// 2026-12-22 8.90km — 6'34" 안팎 5km → 6'02"·6'17"·6'12" → 0.9km 6'31". 본 구간 심박 137(이지 상한 139 이하)이면 템포가 아니다.
    func testStructuredTempoNeedsMainBlockAboveEasyCap() {
        let hist = (1...6).map { run(daysAgo: $0 * 3, km: 8, pace: 385) }
        let today = run(daysAgo: 0, km: 8.9, pace: 388)
        let rows: [(Double, Double, Int)] = [(1000, 406, 125), (1000, 390, 132), (1000, 399, 132), (1000, 389, 133), (1000, 405, 135),
                                             (1000, 362, 138), (1000, 377, 137), (1000, 372, 136), (900, 391, 137)]
        let splits = rows.enumerated().map { i, r in
            SplitData(id: i + 1, distanceM: r.0, duration: r.1 * r.0 / 1000, avgHeartRate: r.2,
                      avgCadence: nil, avgPower: nil, avgGroundContactTime: nil,
                      avgStrideLength: nil, avgVerticalOscillation: nil)
        }
        let base = WorkoutTypeClassifier.Baseline(activity: today, recentRuns: hist, typeOf: nil, heat: nil)
        XCTAssertNotNil(MRStructuredSession.detect(splits))
        // 상한을 모르면 지금처럼 페이스로만 — 템포
        XCTAssertTrue(WorkoutTypeClassifier.isStructuredTempo(splits: splits, base: base, easyCap: nil))
        // 본 구간 심박 137 ≤ 상한 139 — 템포 아님
        XCTAssertFalse(WorkoutTypeClassifier.isStructuredTempo(splits: splits, base: base, easyCap: 139))
        // 상한 130이면 본 구간이 상한 위 — 템포
        XCTAssertTrue(WorkoutTypeClassifier.isStructuredTempo(splits: splits, base: base, easyCap: 130))
    }

    // MARK: - 템포 상한(역치 기준 템포 띠) (2026-12-31)

    /// 2026-12-31 10.15km 6'13" — 평소(6'25")보다 2% 넘게 빠르고 고르지만 역치(5'27") + 25초 = 5'52"보다 느리면 템포가 아니다.
    func testTempoNeedsPaceInsideThresholdBand() {
        let hist = (1...6).map { run(daysAgo: $0 * 3, km: 8, pace: 385) }
        let today = run(daysAgo: 0, km: 10, pace: 373)
        let splits = flatSplits(count: 10, pace: 373)
        let base = WorkoutTypeClassifier.Baseline(activity: today, recentRuns: hist, typeOf: nil, heat: nil)
        // 역치를 모르면 지금처럼 평소 대비 2%만 — 템포
        XCTAssertTrue(WorkoutTypeClassifier.isTempo(activity: today, base: base, splits: splits, tempoCeil: nil))
        // 상한 5'52"(352초)보다 느림 — 템포 아님
        XCTAssertFalse(WorkoutTypeClassifier.isTempo(activity: today, base: base, splits: splits, tempoCeil: 352))
        // 띠 안(5'45")이면 템포
        let fast = run(daysAgo: 0, km: 10, pace: 345)
        let fastBase = WorkoutTypeClassifier.Baseline(activity: fast, recentRuns: hist, typeOf: nil, heat: nil)
        XCTAssertTrue(WorkoutTypeClassifier.isTempo(activity: fast, base: fastBase, splits: flatSplits(count: 10, pace: 345), tempoCeil: 352))
    }
}
