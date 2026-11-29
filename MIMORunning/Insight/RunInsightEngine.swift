import Foundation

// MARK: - Output Types

enum InsightCategory: String {
    case cardio          = "심폐 컨디션"
    case intensity       = "강도 · 페이스"
    case form            = "주법"
    case endurance       = "지구력 · 후반부"
    case efficiency      = "심박 효율"
    case environment     = "환경"
    case load            = "훈련량"
    case intervalQuality = "인터벌 수행"
    case recovery        = "회복"
    case fadeCause       = "후반 감속 원인"
}

enum InsightTone { case good, neutral, caution }

struct RunInsight: Identifiable {
    let id = UUID()
    let category: InsightCategory
    let tone: InsightTone
    let badge: String
    let message: String
    let highlights: [String]
    /// 같은 `.efficiency` 카테고리라도 카디악 드리프트는 '같은 페이스 비교'가 아니다 — 요약·히어로는 비교만 받는다.
    var source: Source = .other

    /// `efficiencyComparisonHigher` = 같은 페이스 비교에서 "심박이 높습니다"(더위로 설명되는 '평소 수준'은 제외) — 요약 P4 판별용
    enum Source: Equatable { case efficiencyComparison, efficiencyComparisonHigher, other }

    static func efficiencyComparison(in list: [RunInsight]) -> RunInsight? {
        list.first { $0.source == .efficiencyComparison || $0.source == .efficiencyComparisonHigher }
    }
}

// MARK: - Segment Types

struct RunSegment {
    let index: Int
    let isWork: Bool
    let startKm: Double
    let endKm: Double
    let duration: TimeInterval
    let paceSecPerKm: Double
    let avgHR: Int?
    let peakHR: Int?
    let endHR: Int?
}

enum RunSegmentSource { case watchPlan, detected, none }

// MARK: - Baseline Types

enum BaselineMode {
    case ageNorm
    case recentRuns
    case personalBaseline
}

struct RunBaseline {
    let mode: BaselineMode
    let sampleCount: Int
    let medianPaceSec: Double?
    let medianHR: Int?
    let medianCadence: Int?
    let vo2MaxThen: Double?
    let weeklyLoadKm: Double
    let prevWeeklyLoadKm: Double     // 지난주 전체 (RunInsightTabCard 등 다른 카드에서 사용)
    let weekDayIndex: Int            // 1=월, 7=일
    let prevSameDayKm: Double        // 지난주 같은 요일까지 누적 km
    let planWeeklyTargetKm: Double?  // 이번 주 계획 목표 km (nil = 계획 없음)
    let planLabel: String?           // 목표를 준 계획의 라벨("10K") — 계획이 둘 이상일 때만, 한 계획이면 nil
    let thisWeekRunCount: Int        // 이번 주 러닝 횟수 (현재 활동 포함)
    let thisWeekFastestPaceSec: Double?  // 이번 주 최고(빠른) 페이스 sec/km
    let thisWeekSlowestPaceSec: Double?  // 이번 주 최저(느린) 페이스 sec/km
}

// MARK: - Fade Analysis Types

enum FadeCause {
    case overpace       // 초반 오버페이스
    case threshold      // 역치 초과
    case enduranceGap   // 지구력 부족
    case mixed          // 복합 요인
    case unclear        // 판단 어려움
}

struct FadeAnalysis {
    let dropPercent: Double       // 후반 감속률 (%)
    let fadeStartKm: Double?      // 감속 시작 지점
    let hrHeldUp: Bool            // 심박은 유지됐는가
    let earlyOverpace: Bool       // 초반 평균보다 빨랐는가
    let earlyHighHR: Bool         // 전반부 Z4+ 심박 여부
    let recentLongRunKm: Double   // 최근 4주 최장 거리
    let cause: FadeCause
}

// MARK: - Engine

@MainActor
enum RunInsightEngine {

    // MARK: - Baseline

    static func baseline(for activity: Activity,
                         history: [Activity],
                         planWeeklyTargetKm: Double? = nil,
                         planLabel: String? = nil) -> RunBaseline {
        let calendar = Calendar.current
        let now = activity.date

        let runHistory = history.filter {
            $0.type == .running && $0.id != activity.id && $0.date < activity.date
        }.sorted { $0.date > $1.date }

        let twoMonthsAgo = calendar.date(byAdding: .month, value: -2, to: now) ?? .distantPast
        let mode: BaselineMode
        if runHistory.count < 5 {
            mode = .ageNorm
        } else if runHistory.filter({ $0.date >= twoMonthsAgo }).count >= 5 {
            mode = .personalBaseline
        } else {
            mode = .recentRuns
        }

        let sixteenWeeksAgo = calendar.date(byAdding: .weekOfYear, value: -16, to: now) ?? .distantPast
        let windowRuns = runHistory.filter { $0.date >= sixteenWeeksAgo }

        let medianPace: Double? = {
            let sorted = windowRuns.compactMap { $0.paceSecPerKm }.sorted()
            guard !sorted.isEmpty else { return nil }
            return sorted[sorted.count / 2]
        }()

        let medianHR: Int? = {
            let sorted = windowRuns.compactMap { $0.avgHeartRate }.sorted()
            guard !sorted.isEmpty else { return nil }
            return sorted[sorted.count / 2]
        }()

        // 이번 주 / 지난 주: 7일 롤링이 아닌 월요일 시작 달력 주 기준
        var mondayCal = calendar
        mondayCal.firstWeekday = 2  // 월요일 시작
        let startOfThisWeek = mondayCal.date(
            from: mondayCal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        ) ?? calendar.date(byAdding: .day, value: -7, to: now) ?? .distantPast
        let startOfLastWeek = mondayCal.date(byAdding: .weekOfYear, value: -1, to: startOfThisWeek)
            ?? calendar.date(byAdding: .day, value: -14, to: now) ?? .distantPast

        // 합계는 러닝마다 둘째 자리 버림한 값의 합 — 훈련일지 주간(40.16)과 같은 숫자(원 거리 합은 40.18, 2026-11-29)
        let thisWeekKm = mrSumKmFloored(runHistory
            .filter { $0.date >= startOfThisWeek }
            .map { $0.distance / 1000 } + [activity.distance / 1000])

        let prevWeekKm = runHistory
            .filter { $0.date >= startOfLastWeek && $0.date < startOfThisWeek }
            .reduce(0.0) { $0 + $1.distance } / 1000.0

        // 주 내 요일 인덱스: 1=월, 7=일 (Gregorian: Sun=1, Mon=2,..., Sat=7)
        let gregWD = calendar.component(.weekday, from: now)
        let weekDayIndex = gregWD == 1 ? 7 : gregWD - 1

        // 지난 주 같은 요일까지 누적 (0 = 지난 주 데이터 없음)
        let prevSameDayKm: Double = {
            guard let sameWdStart = mondayCal.date(
                byAdding: .day, value: weekDayIndex - 1, to: startOfLastWeek
            ) else { return 0.0 }
            let dayStart = calendar.startOfDay(for: sameWdStart)
            let dayEnd = dayStart.addingTimeInterval(86_400)
            return runHistory
                .filter { $0.date >= startOfLastWeek && $0.date < dayEnd }
                .reduce(0.0) { $0 + $1.distance } / 1000.0
        }()

        // 이번 주 러닝 구성: 횟수·페이스 범위 (현재 활동 포함)
        let thisWeekPriorRuns = runHistory.filter { $0.date >= startOfThisWeek }
        let thisWeekRunCount = thisWeekPriorRuns.count + 1
        let thisWeekPaces = thisWeekPriorRuns.compactMap { $0.paceSecPerKm }
            + [activity.paceSecPerKm].compactMap { $0 }
        let thisWeekFastestPaceSec = thisWeekPaces.min()
        let thisWeekSlowestPaceSec = thisWeekPaces.max()

        return RunBaseline(
            mode: mode,
            sampleCount: runHistory.count,
            medianPaceSec: medianPace,
            medianHR: medianHR,
            medianCadence: nil,
            vo2MaxThen: nil,
            weeklyLoadKm: thisWeekKm,
            prevWeeklyLoadKm: prevWeekKm,
            weekDayIndex: weekDayIndex,
            prevSameDayKm: prevSameDayKm,
            planWeeklyTargetKm: planWeeklyTargetKm,
            planLabel: planLabel,
            thisWeekRunCount: thisWeekRunCount,
            thisWeekFastestPaceSec: thisWeekFastestPaceSec,
            thisWeekSlowestPaceSec: thisWeekSlowestPaceSec
        )
    }

    // MARK: - Segment Extraction

    static func segments(
        activity: Activity,
        detail: ActivityDetail?,
        hrSamples: [(offset: TimeInterval, bpm: Int)]
    ) -> (segments: [RunSegment], source: RunSegmentSource) {
        let splits    = detail?.splits ?? []
        let intervals = detail?.intervalSegments ?? []

        // B: Apple Watch workout plan → convert directly
        if !intervals.isEmpty {
            let converted = convertWatchPlanSegments(
                activity: activity, intervals: intervals,
                splits: splits, hrSamples: hrSamples
            )
            return converted.isEmpty ? ([], .none) : (converted, .watchPlan)
        }

        // A: Auto-detect from splits (interval workouts only)
        if detail?.workoutType == .interval {
            let detected = detectSegmentsFromSplits(splits)
            return detected.isEmpty ? ([], .none) : (detected, .detected)
        }

        return ([], .none)
    }

    private static func convertWatchPlanSegments(
        activity: Activity,
        intervals: [IntervalSegment],
        splits: [SplitData],
        hrSamples: [(offset: TimeInterval, bpm: Int)]
    ) -> [RunSegment] {
        let totalKm       = activity.distance / 1000.0
        let totalDuration = activity.duration

        return intervals.enumerated().compactMap { (i, seg) in
            let dur = seg.duration
            guard dur > 0 else { return nil }

            let startOffset = max(0, seg.startDate.timeIntervalSince(activity.date))
            let endOffset   = startOffset + dur

            let startKm = interpolateKm(offset: startOffset, splits: splits,
                                        totalDuration: totalDuration, totalKm: totalKm)
            let endKm   = interpolateKm(offset: endOffset, splits: splits,
                                        totalDuration: totalDuration, totalKm: totalKm)
            let distKm  = endKm - startKm

            let pace: Double
            if let distM = seg.distanceM, distM > 0 {
                pace = dur / (distM / 1000.0)
            } else if distKm > 0 {
                pace = dur / distKm
            } else {
                return nil
            }

            let segSamples = hrSamples.filter { $0.offset >= startOffset && $0.offset <= endOffset }
            let avgHR: Int?
            if !segSamples.isEmpty {
                avgHR = segSamples.map(\.bpm).reduce(0, +) / segSamples.count
            } else {
                avgHR = seg.avgHeartRate
            }
            let peakHR = segSamples.map(\.bpm).max()
            let endHR  = hrInWindow(around: endOffset, hrSamples: hrSamples)

            return RunSegment(
                index: i + 1,
                isWork: seg.stepLabel == "운동",
                startKm: startKm,
                endKm: max(startKm + 0.001, endKm),
                duration: dur,
                paceSecPerKm: pace,
                avgHR: avgHR,
                peakHR: peakHR,
                endHR: endHR
            )
        }
    }

    private static func detectSegmentsFromSplits(_ splits: [SplitData]) -> [RunSegment] {
        guard splits.count >= 6 else { return [] }

        let rawPaces = splits.map { $0.paceSecPerKm }.filter { $0 > 0 }
        guard rawPaces.count >= 6 else { return [] }

        let smoothed = movingMedian(rawPaces, window: 5)
        let sortedSm = smoothed.sorted()
        let globalMedian = sortedSm[sortedSm.count / 2]
        guard globalMedian > 0 else { return [] }

        let fastThresh = globalMedian * 0.88  // 12% faster than median = work

        let tags: [Bool] = rawPaces.map { $0 <= fastThresh }

        // Build cumulative km boundary array
        var cumKm: [Double] = [0]
        for split in splits { cumKm.append((cumKm.last ?? 0) + split.distanceM / 1000.0) }

        // Group consecutive same-tag splits
        struct Group { let isWork: Bool; let startIdx: Int; var endIdx: Int }
        var groups: [Group] = []
        if !tags.isEmpty {
            var cur = Group(isWork: tags[0], startIdx: 0, endIdx: 0)
            for i in 1 ..< tags.count {
                if tags[i] == cur.isWork {
                    cur.endIdx = i
                } else {
                    groups.append(cur)
                    cur = Group(isWork: tags[i], startIdx: i, endIdx: i)
                }
            }
            groups.append(cur)
        }

        struct RawSeg { let isWork: Bool; let startKm: Double; let endKm: Double; let duration: TimeInterval }
        var rawSegs: [RawSeg] = []
        for g in groups {
            guard g.endIdx + 1 < cumKm.count else { continue }
            let startKm = cumKm[g.startIdx]
            let endKm   = cumKm[g.endIdx + 1]
            let dur     = splits[g.startIdx ... g.endIdx].reduce(0.0) { $0 + $1.duration }
            rawSegs.append(RawSeg(isWork: g.isWork, startKm: startKm, endKm: endKm, duration: dur))
        }

        // Merge very short groups into previous (safety for sub-split data)
        var merged: [RawSeg] = []
        for seg in rawSegs {
            if seg.duration < 15, !merged.isEmpty {
                let last = merged.removeLast()
                merged.append(RawSeg(isWork: last.isWork, startKm: last.startKm,
                                     endKm: seg.endKm, duration: last.duration + seg.duration))
            } else {
                merged.append(seg)
            }
        }

        guard merged.filter({ $0.isWork }).count >= 3 else { return [] }

        return merged.enumerated().map { (i, seg) in
            let distKm = seg.endKm - seg.startKm
            let pace   = distKm > 0 ? seg.duration / distKm : 0
            return RunSegment(
                index: i + 1,
                isWork: seg.isWork,
                startKm: seg.startKm,
                endKm: seg.endKm,
                duration: seg.duration,
                paceSecPerKm: pace,
                avgHR: nil, peakHR: nil, endHR: nil
            )
        }
    }

    // MARK: - HRmax 추정
    //
    // ⚠ 220−나이는 쓰지 않는다.
    //   Tanaka 2001 (JACC 37(1):153–156, 351편 메타 / 18,712명):
    //   220−나이는 50대 이상에서 체계적으로 과소추정한다.
    //   우선순위: (1) 엔진이 관측한 값, (2) 208−0.7×나이(Tanaka), (3) nil.
    static nonisolated func estimatedHRMax(hrMax: Double?, age: Int?) -> Int? {
        if let h = hrMax { return Int(h.rounded()) }
        guard let a = age else { return nil }
        return Int((208.0 - 0.7 * Double(a)).rounded())
    }

    // MARK: - Insights (main entry point)

    static func insights(
        for activity: Activity,
        detail: ActivityDetail? = nil,
        history: [Activity],
        age: Int?,
        isMale: Bool?,
        restingHR: Int?,
        hrSamples: [(offset: TimeInterval, bpm: Int)] = [],
        hrMax: Double? = nil,
        lt1HR: Double? = nil,
        lt1SD: Double = 0,
        easyCeilingHR: Double? = nil,
        heat: MRHeatModel,
        heatHR: MRHeatHRModel = MRHeatHRModel(),
        planWeeklyTargetKm: Double? = nil,
        planLabel: String? = nil,
        effort: ResolvedEffort? = nil,
        effortBaseline: Int? = nil,
        typeOf: ((UUID) -> WorkoutType?)? = nil
    ) -> (insights: [RunInsight], segmentSource: RunSegmentSource, fadeStartKm: Double?) {
        let base        = Self.baseline(for: activity, history: history,
                                        planWeeklyTargetKm: planWeeklyTargetKm, planLabel: planLabel)
        let workoutType = detail?.workoutType ?? .general
        var results:   [RunInsight]       = []
        var segSource: RunSegmentSource   = .none

        switch workoutType {

        case .interval:
            let (segs, src) = Self.segments(activity: activity, detail: detail, hrSamples: hrSamples)
            if !segs.isEmpty {
                segSource = src
                let workSegs = segs.filter { $0.isWork }
                let intervalGens: [() -> RunInsight?] = [
                    { intervalConsistencyInsight(workSegs: workSegs) },
                    { intervalFadeInsight(workSegs: workSegs) },
                    { intervalRecoveryInsight(segments: segs, hrSamples: hrSamples) },
                    { intervalVolumeInsight(workSegs: workSegs, activity: activity) },
                ]
                for gen in intervalGens where results.count < 4 {
                    if let i = gen() { results.append(i) }
                }
                if results.count < 4, let i = cardioInsight(detail: detail, age: age, isMale: isMale) {
                    results.append(i)
                }
            } else {
                appendGeneralInsights(into: &results, activity: activity, detail: detail,
                                      history: history, base: base, age: age, isMale: isMale,
                                      hrSamples: hrSamples, heatHR: heatHR, type: workoutType, typeOf: typeOf)
            }

        case .tempo:
            let generators: [() -> RunInsight?] = [
                { tempoPaceStabilityInsight(detail: detail) },
                { cardiacDriftInsight(activity: activity, hrSamples: hrSamples, category: .efficiency, heatHR: heatHR) },
                { cardioInsight(detail: detail, age: age, isMale: isMale) },
                { efficiencyInsight(activity: activity, history: history, heatHR: heatHR, typeOf: typeOf) },
                { loadInsight(baseline: base) },
            ]
            for gen in generators where results.count < 4 {
                if let i = gen() { results.append(i) }
            }

        case .easy:
            let generators: [() -> RunInsight?] = [
                { easyOverpaceInsight(activity: activity, age: age, hrMax: hrMax, heatHR: heatHR) },
                { environmentInsight(activity: activity) },
                { cardioInsight(detail: detail, age: age, isMale: isMale) },
                { loadInsight(baseline: base) },
            ]
            for gen in generators where results.count < 4 {
                if let i = gen() { results.append(i) }
            }

        case .longRun, .lsd:
            let mhrLL = estimatedHRMax(hrMax: hrMax, age: age)
            let generators: [() -> RunInsight?] = [
                { cardiacDriftInsight(activity: activity, hrSamples: hrSamples, category: .efficiency, heatHR: heatHR) },
                { lateDiagnosisCovers(activity: activity, detail: detail) ? nil
                  : (fadeCauseInsight(activity: activity, detail: detail, history: history, hrSamples: hrSamples, maxHR: mhrLL)
                     ?? enduranceInsight(detail: detail)) },
                { cardioInsight(detail: detail, age: age, isMale: isMale) },
                { environmentInsight(activity: activity) },
                { loadInsight(baseline: base) },
            ]
            for gen in generators where results.count < 4 {
                if let i = gen() { results.append(i) }
            }

        case .buildUp:
            // efficiencyInsight 제외 — 빌드업 평균 페이스는 느린 전반에 가려져 비슷한 페이스 심박 비교가 편향된다
            let generators: [() -> RunInsight?] = [
                { buildUpInsight(activity: activity, detail: detail) },
                { cardioInsight(detail: detail, age: age, isMale: isMale) },
                { loadInsight(baseline: base) },
            ]
            for gen in generators where results.count < 4 {
                if let i = gen() { results.append(i) }
            }

        case .distanceRun:
            let mhrDR = estimatedHRMax(hrMax: hrMax, age: age)
            let generators: [() -> RunInsight?] = [
                { distanceRunInsight(activity: activity, baseline: base, heat: heat, heatHR: heatHR,
                                     lt1HR: lt1HR, lt1SD: lt1SD, easyCeilingHR: easyCeilingHR) },
                { lateDiagnosisCovers(activity: activity, detail: detail) ? nil
                  : (fadeCauseInsight(activity: activity, detail: detail, history: history, hrSamples: hrSamples, maxHR: mhrDR)
                     ?? enduranceInsight(detail: detail)) },
                { efficiencyInsight(activity: activity, history: history, heatHR: heatHR, typeOf: typeOf) },
                { cardioInsight(detail: detail, age: age, isMale: isMale) },
            ]
            for gen in generators where results.count < 4 {
                if let i = gen() { results.append(i) }
            }

        default:
            appendGeneralInsights(into: &results, activity: activity, detail: detail,
                                  history: history, base: base, age: age, isMale: isMale,
                                  hrSamples: hrSamples, heatHR: heatHR, hrMax: hrMax,
                                  lt1HR: lt1HR, lt1SD: lt1SD, easyCeilingHR: easyCeilingHR, typeOf: typeOf)
        }

        let maxHRForFade = estimatedHRMax(hrMax: hrMax, age: age)
        let fadeKm = analyzeFade(activity: activity, detail: detail, history: history,
                                 hrSamples: hrSamples, maxHR: maxHRForFade)?.fadeStartKm
        // 운동 강도(RPE) 규칙 — 유형별 생성기와 독립. 앞에 끼워 강도 섹션에서 먼저 보이게 한다.
        var effortCount = 0
        if let effort {
            let ruleOut = EffortRules.evaluate(EffortRuleInput(
                effort: effort, type: workoutType, baseline: effortBaseline,
                splits: detail?.splits ?? [],
                temperatureC: activity.temperatureC, humidityPercent: activity.humidityPercent))
            if ruleOut.replacesEnvironment {
                results.removeAll { $0.category == .environment }
            }
            results.insert(contentsOf: ruleOut.insights, at: 0)
            effortCount = ruleOut.insights.count
        }
        return (Array(results.prefix(4 + effortCount)), segSource, fadeKm)
    }

    private static func appendGeneralInsights(
        into results: inout [RunInsight],
        activity: Activity,
        detail: ActivityDetail?,
        history: [Activity],
        base: RunBaseline,
        age: Int?,
        isMale: Bool?,
        hrSamples: [(offset: TimeInterval, bpm: Int)],
        heatHR: MRHeatHRModel,
        hrMax: Double? = nil,
        lt1HR: Double? = nil,
        lt1SD: Double = 0,
        easyCeilingHR: Double? = nil,
        type: WorkoutType = .general,
        typeOf: ((UUID) -> WorkoutType?)? = nil
    ) {
        let maxHR = estimatedHRMax(hrMax: hrMax, age: age)
        let generators: [() -> RunInsight?] = [
            { cardioInsight(detail: detail, age: age, isMale: isMale) },
            { intensityInsight(activity: activity, detail: detail, age: age,
                               hrMax: hrMax, lt1HR: lt1HR, lt1SD: lt1SD, easyCeilingHR: easyCeilingHR,
                               heatHR: heatHR) },
            { lateDiagnosisCovers(activity: activity, detail: detail) ? nil
              : (fadeCauseInsight(activity: activity, detail: detail, history: history, hrSamples: hrSamples, maxHR: maxHR)
                 ?? enduranceInsight(detail: detail)) },
            { efficiencyComparisonApplies(to: type) ? efficiencyInsight(activity: activity, history: history, heatHR: heatHR, typeOf: typeOf) : nil },
            { formInsight(detail: detail) },
            { environmentInsight(activity: activity) },
            { loadInsight(baseline: base) },
        ]
        for gen in generators where results.count < 4 {
            if let i = gen() { results.append(i) }
        }
    }

    // MARK: - Interval Insights

    private static func intervalConsistencyInsight(workSegs: [RunSegment]) -> RunInsight? {
        guard workSegs.count >= 2 else { return nil }
        let L = AppLanguage.shared
        let paces = workSegs.map { $0.paceSecPerKm }.filter { $0 > 0 }
        guard paces.count >= 2 else { return nil }

        let mean = paces.reduce(0.0, +) / Double(paces.count)
        guard mean > 0 else { return nil }

        let diff    = paces.last! - paces.first!  // positive = slower at end
        let absDiff = Int(abs(diff).rounded())
        let countStr   = "\(workSegs.count)"
        let avgPaceStr = String(format: "%d'%02d\"", Int(mean.rounded()) / 60, Int(mean.rounded()) % 60)
        let diffStr    = AppLanguage.shared.s("\(absDiff)초", "\(absDiff)s", ja: "\(absDiff)秒")

        let tone: InsightTone; let badge: String; let msg: String
        if absDiff <= 10 {
            tone = .good; badge = L.s("일관적", "Consistent", ja: "安定")
            msg = L.s(
                "\(countStr)회 반복 평균 \(avgPaceStr) — 첫 구간과 마지막 차이 \(diffStr)로 일관됐습니다.",
                "\(countStr) reps at avg \(avgPaceStr) — only \(diffStr) between first and last. Consistent!", ja: "\(countStr)本の平均 \(avgPaceStr) — 最初と最後の差は\(diffStr)で安定していました。"
            )
        } else if absDiff <= 20 {
            tone = .neutral; badge = L.s("보통", "Moderate", ja: "標準")
            msg = L.s(
                "\(countStr)회 반복 평균 \(avgPaceStr) — 첫 구간과 마지막 차이 \(diffStr)입니다.",
                "\(countStr) reps at avg \(avgPaceStr) — \(diffStr) between first and last rep.", ja: "\(countStr)本の平均 \(avgPaceStr) — 最初と最後の差は\(diffStr)です。"
            )
        } else {
            tone = .caution; badge = L.s("참고", "Note", ja: "参考")
            msg = L.s(
                "\(countStr)회 반복 평균 \(avgPaceStr) — 마지막 구간이 \(diffStr) 느려졌습니다. 세트 수나 강도 조정을 시도해 볼 수 있습니다.",
                "\(countStr) reps at avg \(avgPaceStr) — last rep was \(diffStr) slower. Consider adjusting set count or intensity.", ja: "\(countStr)本の平均 \(avgPaceStr) — 最後の1本が\(diffStr)遅くなりました。本数や強度を調整してみるのも一案です。"
            )
        }
        return RunInsight(category: .intervalQuality, tone: tone, badge: badge,
                          message: msg, highlights: [AppLanguage.shared.s(countStr + "회", countStr, ja: countStr + "本"), avgPaceStr])
    }

    private static func intervalFadeInsight(workSegs: [RunSegment]) -> RunInsight? {
        guard workSegs.count >= 4 else { return nil }
        let L = AppLanguage.shared
        let paces = workSegs.map { $0.paceSecPerKm }.filter { $0 > 0 }
        guard paces.count >= 4 else { return nil }

        let avgFirst = Array(paces.dropLast(2)).reduce(0.0, +) / Double(paces.count - 2)
        let avgLast  = Array(paces.suffix(2)).reduce(0.0, +) / 2.0
        guard avgFirst > 0 else { return nil }

        let diffSec = Int((avgLast - avgFirst).rounded())
        guard diffSec > 10 else { return nil }  // < 10s 차이는 무시

        let diffStr = AppLanguage.shared.s("\(diffSec)초", "\(diffSec)s", ja: "\(diffSec)秒")
        let msg = L.s(
            "마지막 2구간이 앞부분보다 평균 \(diffStr) 느려졌습니다. 세트 수나 회복 시간 조정을 시도해 볼 수 있습니다.",
            "Last 2 reps averaged \(diffStr) slower than earlier reps. Consider adjusting set count or recovery time.", ja: "最後の2本が前半より平均\(diffStr)遅くなりました。本数や回復時間を調整してみるのも一案です。"
        )
        return RunInsight(category: .intervalQuality, tone: .caution, badge: L.s("후반 처짐", "Late Fade", ja: "後半の失速"),
                          message: msg, highlights: [diffStr])
    }

    private static func intervalRecoveryInsight(
        segments: [RunSegment],
        hrSamples: [(offset: TimeInterval, bpm: Int)]
    ) -> RunInsight? {
        guard !hrSamples.isEmpty else { return nil }
        let L = AppLanguage.shared

        var hrDrops: [Int] = []
        for i in 0 ..< segments.count - 1 {
            let curr = segments[i]; let next = segments[i + 1]
            guard curr.isWork, !next.isWork else { continue }
            guard let workEndHR = curr.endHR, let recovEndHR = next.endHR else { continue }
            let drop = workEndHR - recovEndHR
            if drop > 0 { hrDrops.append(drop) }
        }
        guard !hrDrops.isEmpty else { return nil }

        let avgDrop = hrDrops.reduce(0, +) / hrDrops.count
        let dropStr = "\(avgDrop)"
        let tone: InsightTone = avgDrop >= 20 ? .good : .neutral
        let badge = tone == .good ? L.s("회복 우수", "Good Recovery", ja: "回復良好") : L.s("회복 능력", "Recovery", ja: "回復力")
        let msg = L.s(
            "회복 구간에서 심박이 평균 \(dropStr)bpm 떨어졌습니다.",
            "HR dropped an average of \(dropStr) bpm during recovery intervals.", ja: "回復区間で心拍が平均\(dropStr)bpm下がりました。"
        )
        return RunInsight(category: .recovery, tone: tone, badge: badge,
                          message: msg, highlights: [dropStr + "bpm"])
    }

    private static func intervalVolumeInsight(workSegs: [RunSegment], activity: Activity) -> RunInsight? {
        let L = AppLanguage.shared
        let workKm  = workSegs.reduce(0.0) { $0 + ($1.endKm - $1.startKm) }
        let totalKm = activity.distance / 1000.0
        guard workKm > 0, totalKm > 0 else { return nil }

        let workStr  = mrRunKmInText(workKm)    // 거리 표기 공용(둘째 자리 버림)
        let totalStr = mrRunKmInText(totalKm)
        let msg = L.s(
            "운동 구간 합계 \(workStr)km / 회복 포함 총 \(totalStr)km",
            "Work intervals total \(workStr) km / \(totalStr) km incl. recovery", ja: "本練習の合計\(workStr)km / 回復込みの合計\(totalStr)km"
        )
        return RunInsight(category: .intervalQuality, tone: .neutral, badge: L.s("운동량", "Volume", ja: "運動量"),
                          message: msg, highlights: [workStr + "km", totalStr + "km"])
    }

    // MARK: - Tempo Insights

    private static func tempoPaceStabilityInsight(detail: ActivityDetail?) -> RunInsight? {
        guard let splits = detail?.splits, splits.count >= 3 else { return nil }
        let L = AppLanguage.shared
        let paces = splits.map { $0.paceSecPerKm }.filter { $0 > 0 }
        guard paces.count >= 3 else { return nil }

        let mean = paces.reduce(0.0, +) / Double(paces.count)
        guard mean > 0 else { return nil }
        let sd    = (paces.map { pow($0 - mean, 2) }.reduce(0.0, +) / Double(paces.count)).squareRoot()
        let sdInt = Int(sd.rounded())
        let avgPaceStr = String(format: "%d'%02d\"", Int(mean.rounded()) / 60, Int(mean.rounded()) % 60)
        let sdStr      = AppLanguage.shared.s("\(sdInt)초", "\(sdInt)s", ja: "\(sdInt)秒")

        let tone: InsightTone; let badge: String; let msg: String
        if sdInt <= 10 {
            tone = .good; badge = L.s("안정적", "Steady", ja: "安定")
            msg = L.s("평균 템포 페이스 \(avgPaceStr), 편차 \(sdStr) — 안정적으로 유지했습니다.",
                      "Avg tempo pace \(avgPaceStr), SD \(sdStr) — very steady.", ja: "平均テンポペース \(avgPaceStr)、ばらつき\(sdStr) — 安定して保ちました。")
        } else if sdInt <= 20 {
            tone = .neutral; badge = L.s("페이스 유지", "Pacing", ja: "ペース維持")
            msg = L.s("평균 템포 페이스 \(avgPaceStr), 편차 \(sdStr)입니다.",
                      "Avg tempo pace \(avgPaceStr), SD \(sdStr).", ja: "平均テンポペース \(avgPaceStr)、ばらつき\(sdStr)です。")
        } else {
            tone = .caution; badge = L.s("페이스 변동", "Variable", ja: "ペース変動")
            msg = L.s(
                "평균 페이스 \(avgPaceStr)이지만 편차 \(sdStr)으로 다소 변동이 있었습니다. 일정한 리듬을 시도해 볼 수 있습니다.",
                "Avg pace \(avgPaceStr) but SD \(sdStr) shows some variation. A steadier rhythm may help next time.", ja: "平均ペース\(avgPaceStr)ですが、ばらつき\(sdStr)でやや変動がありました。一定のリズムを意識してみるのも一案です。"
            )
        }
        return RunInsight(category: .intensity, tone: tone, badge: badge,
                          message: msg, highlights: [avgPaceStr, sdStr])
    }

    static func cardiacDriftInsight(
        activity: Activity,
        hrSamples: [(offset: TimeInterval, bpm: Int)],
        category: InsightCategory,
        heatHR: MRHeatHRModel = MRHeatHRModel()
    ) -> RunInsight? {
        guard hrSamples.count >= 10 else { return nil }
        let L = AppLanguage.shared
        let mid   = activity.duration / 2
        let front = hrSamples.filter { $0.offset < mid }.map(\.bpm)
        let back  = hrSamples.filter { $0.offset >= mid }.map(\.bpm)
        guard !front.isEmpty, !back.isEmpty else { return nil }

        let frontAvg = Double(front.reduce(0, +)) / Double(front.count)
        let backAvg  = Double(back.reduce(0,  +)) / Double(back.count)
        guard frontAvg > 0 else { return nil }

        let driftBpm = Int((backAvg - frontAvg).rounded())
        let driftPct = (backAvg - frontAvg) / frontAvg * 100
        let driftStr = "\(abs(driftBpm))bpm"

        // "올랐어요"는 후반이 실제로 오른(양수) 경우에만 — 큰 하락까지 상승으로 잘못 읽히면 안 된다.
        let tone: InsightTone = driftPct > 6 ? .neutral : .good
        let badge = tone == .good ? L.s("드리프트 낮음", "Low Drift", ja: "ドリフト小") : L.s("심박 드리프트", "Cardiac Drift", ja: "心拍ドリフト")
        var msg: String
        if driftPct > 6 {
            msg = L.s("후반 심박이 전반보다 \(driftStr) 올랐습니다.",
                      "HR rose \(driftStr) in the second half.", ja: "後半の心拍が前半より\(driftStr)上がりました。")
            // 더운 날엔 드리프트 자체가 정상 범위 — 과장된 경고로 읽히지 않게 한마디 붙인다
            if heatHR.delta(activity.temperatureC) >= 5, driftPct <= 10, let t = activity.temperatureC {
                let tempStr = "\(Int(t.rounded()))°C"
                msg += L.s(" \(tempStr)에서는 흔한 폭입니다.", " Common at \(tempStr).", ja: " \(tempStr)ではよくある幅です。")
            }
        } else {
            msg = L.s("전반/후반 심박 차이 \(driftStr) — 카디악 드리프트 적습니다.",
                      "Front/back HR drift \(driftStr) — minimal cardiac drift.", ja: "前半/後半の心拍差\(driftStr) — カーディアックドリフトは小さいです。")
        }
        return RunInsight(category: category, tone: tone, badge: badge,
                          message: msg, highlights: [driftStr])
    }

    // MARK: - Easy Run Insight

    static func easyOverpaceInsight(activity: Activity, age: Int?, hrMax: Double? = nil,
                                    heatHR: MRHeatHRModel = MRHeatHRModel()) -> RunInsight? {
        guard let avgHR = activity.avgHeartRate,
              let mhr = estimatedHRMax(hrMax: hrMax, age: age), mhr > 0 else { return nil }
        let L = AppLanguage.shared
        let adjustedHR = heatHR.toRef(Double(avgHR), tempC: activity.temperatureC)
        let pct    = adjustedHR / Double(mhr) * 100
        let pctStr = String(format: "%.0f%%", pct)
        let heatSuffix: String = {
            guard heatHR.explains(tempC: activity.temperatureC), let t = activity.temperatureC else { return "" }
            let tempStr = "\(Int(t.rounded()))°C"
            return heatHR.isFallback
                ? L.s(" (일반적인 더위 영향 감안 · \(tempStr))", " (allowing for typical heat at \(tempStr))", ja: " (一般的な暑さの影響を考慮 · \(tempStr))")
                : L.s(" (\(tempStr) 감안)", " (adjusted for \(tempStr))", ja: " (\(tempStr)を考慮)")
        }()

        if pct > 75 {
            let msg = L.s(
                "이지런 기준 심박이 \(pctStr)로 다소 높았습니다 — 더 여유롭게 가도 좋습니다.\(heatSuffix)",
                "HR at \(pctStr) of max for an easy run — it's fine to go a bit easier.\(heatSuffix)", ja: "イージーランとしては心拍が\(pctStr)とやや高めでした — もっとゆったりでも大丈夫です。\(heatSuffix)"
            )
            return RunInsight(category: .intensity, tone: .caution, badge: L.s("강도 참고", "Effort Note", ja: "強度の参考"),
                              message: msg, highlights: [pctStr])
        }
        let msg = L.s(
            "심박 \(pctStr)로 여유 있는 강도의 이지런이었습니다.\(heatSuffix)",
            "HR at \(pctStr) of max — good easy effort level.\(heatSuffix)", ja: "心拍\(pctStr)で、ゆとりのある強度のイージーランでした。\(heatSuffix)"
        )
        return RunInsight(category: .intensity, tone: .good, badge: L.s("좋은 강도", "Good Effort", ja: "適切な強度"),
                          message: msg, highlights: [pctStr])
    }

    // MARK: - Build-Up Insight

    private static func buildUpInsight(activity: Activity, detail: ActivityDetail?) -> RunInsight? {
        guard let splits = detail?.splits, splits.count >= 3 else { return nil }
        let L = AppLanguage.shared
        let paces = splits.map { $0.paceSecPerKm }.filter { $0 > 0 }
        guard paces.count >= 3 else { return nil }

        var decreasingPairs = 0
        for i in 1 ..< paces.count where paces[i] < paces[i - 1] { decreasingPairs += 1 }

        let ratio   = Double(decreasingPairs) / Double(paces.count - 1)
        let gainSec = Int((paces[0] - paces[paces.count - 1]).rounded())
        let gainStr = AppLanguage.shared.s("\(gainSec)초", "\(gainSec)s", ja: "\(gainSec)秒")

        if gainSec > 0, ratio >= 0.6 {
            let msg = L.s(
                "전체적으로 \(gainStr) 빨라졌습니다 — 빌드업이 잘 됐습니다.",
                "Overall \(gainStr) faster from start to finish — great build-up execution.", ja: "全体で\(gainStr)速くなりました — ビルドアップがうまくいきました。"
            )
            return RunInsight(category: .intensity, tone: .good, badge: L.s("빌드업 성공", "Build-Up ✓", ja: "ビルドアップ成功"),
                              message: msg, highlights: [gainStr])
        }
        let msg = L.s(
            "이번 빌드업은 구간별 속도 변화가 일정하지 않았습니다. 다음에 점진적 가속을 시도해 볼 수 있습니다.",
            "Pacing varied in this build-up. A more gradual acceleration may help next time.", ja: "今回のビルドアップは区間ごとの速度変化が一定ではありませんでした。次は段階的な加速を試してみるのも一案です。"
        )
        return RunInsight(category: .intensity, tone: .neutral, badge: L.s("페이스 패턴", "Pace Pattern", ja: "ペースパターン"),
                          message: msg, highlights: [])
    }

    // MARK: - Distance Run Insight

    private static func distanceRunInsight(
        activity: Activity,
        baseline: RunBaseline,
        heat: MRHeatModel,
        heatHR: MRHeatHRModel = MRHeatHRModel(),
        lt1HR: Double? = nil,
        lt1SD: Double = 0,
        easyCeilingHR: Double? = nil
    ) -> RunInsight? {
        guard let currentPace = activity.paceSecPerKm,
              let medianPace  = baseline.medianPaceSec,
              medianPace > 0, baseline.sampleCount >= 3 else { return nil }
        let L = AppLanguage.shared
        let tempC = activity.temperatureC

        // ① 기온 보정: 오늘 페이스 → 15°C 기준 환산
        // ⚠ 여름 러닝은 기온 탓에 항상 "느렸어요"가 나온다.
        //   본인 더위 계수로 보정 후 비교해야 공정하다.
        let adjustedPace = currentPace * exp(heat.logDelta(tempC))
        let raw  = currentPace - medianPace    // 미보정 차이 (양수 = 느림)
        let diff = adjustedPace - medianPace   // 보정 후 차이
        let heatExplains = heat.ok
            && (tempC.map { abs($0 - MR_REF_TEMP) >= 5 } ?? false)
            && abs(raw - diff) >= 5            // 보정이 5초 이상 차이를 만들었을 때

        let diffToShow = heatExplains ? diff : raw
        guard heatExplains || abs(diffToShow) > 5 else { return nil }

        let currentStr = String(format: "%d'%02d\"", Int(currentPace.rounded()) / 60, Int(currentPace.rounded()) % 60)
        var parts: [String] = []
        var highlights: [String] = [currentStr]
        var tone: InsightTone = .neutral

        // ① 페이스 비교 문장
        if heatExplains && abs(diff) < 5 {
            let tempStr = tempC.map { "\(Int($0.rounded()))°C" } ?? ""
            parts.append(L.s(
                "평균 페이스 \(currentStr) — \(tempStr)를 감안하면 평소와 같습니다.",
                "Avg pace \(currentStr) — on par with recent average for \(tempStr).", ja: "平均ペース\(currentStr) — \(tempStr)を考慮すると普段どおりです。"
            ))
            tone = .good
        } else {
            let absDiff = abs(diffToShow)
            let diffStr = AppLanguage.shared.s("\(Int(absDiff.rounded()))초", "\(Int(absDiff.rounded()))s", ja: "\(Int(absDiff.rounded()))秒")
            highlights.append(diffStr)
            let direction = diffToShow < 0 ? L.s("빨랐습니다", "faster", ja: "速かったです") : L.s("느렸습니다", "slower", ja: "遅かったです")
            tone = diffToShow < 0 ? .good : .neutral
            if heatExplains {
                let tempStr = tempC.map { "\(Int($0.rounded()))°C" } ?? ""
                parts.append(L.s(
                    "평균 페이스 \(currentStr) — \(tempStr) 감안해도 \(diffStr) \(direction).",
                    "Avg pace \(currentStr) — \(diffStr) \(direction) even after heat adjustment.", ja: "平均ペース\(currentStr) — \(tempStr)を考慮しても\(diffStr)\(direction)。"
                ))
            } else {
                parts.append(L.s(
                    "평균 페이스 \(currentStr) — 최근 평균보다 \(diffStr) \(direction).",
                    "Avg pace \(currentStr) — \(diffStr) \(direction) than recent average.", ja: "平均ペース\(currentStr) — 最近の平均より\(diffStr)\(direction)。"
                ))
            }
        }

        // ② 심박 / LT1 해석 문장
        // ⚠ 임계 비교는 15°C 기준 심박 — 더운 날 이지런이 "세게 밀어붙였다"로 읽히지 않게.
        if let ceil = easyCeilingHR, let lt1 = lt1HR, let avgHR = activity.avgHeartRate {
            let refHR = heatHR.refHR(of: activity) ?? Double(avgHR)
            let bucket = hrEffortBucket(refHR: refHR, easyCeilingHR: ceil, lt1HR: lt1, lt1SD: lt1SD)
            if bucket == .aerobic { tone = .good }
            let hrText = hrEffortSentence(bucket) + heatHRSuffix(heatHR: heatHR, tempC: tempC)
            parts.append(hrText)
            highlights.append("\(avgHR)bpm")
        }

        let badge = heatExplains ? L.s("기온 감안", "Heat-Adjusted", ja: "気温を考慮") : L.s("페이스 비교", "Pace vs History", ja: "ペース比較")
        return RunInsight(category: .intensity, tone: tone, badge: badge,
                          message: parts.joined(separator: " "), highlights: highlights)
    }

    // MARK: - Fade Cause Analysis

    static func analyzeFade(
        activity: Activity,
        detail: ActivityDetail?,
        history: [Activity],
        hrSamples: [(offset: TimeInterval, bpm: Int)],
        maxHR: Int?
    ) -> FadeAnalysis? {
        // 인터벌·빌드업은 감속이 정상 — 분석 제외
        // [99] .race 추가: 대회 감속 분석 필요. .easy/.tempo: 감속이 의미 있는 신호.
        let wt = detail?.workoutType ?? .general
        #if DEBUG
        let df99 = DateFormatter(); df99.dateFormat = "M/d"
        let dateStr99 = df99.string(from: activity.date)
        let distStr99 = String(format: "%.1f", activity.distance / 1000)
        func wtKo(_ w: WorkoutType) -> String {
            switch w {
            case .race: return "대회"
            case .longRun: return "롱런"
            case .lsd: return "LSD"
            case .distanceRun: return "거리주"
            case .general: return "일반"
            case .easy: return "이지런"
            case .tempo: return "템포"
            case .interval: return "인터벌"
            case .buildUp: return "빌드업"
            }
        }
        #endif
        switch wt {
        case .race, .longRun, .lsd, .distanceRun, .easy, .tempo, .general: break
        default:
            #if DEBUG
            print("[감속] \(dateStr99) \(distStr99)km type=\(wtKo(wt)) → 인터벌/빌드업 제외")
            #endif
            return nil
        }

        guard let splits = detail?.splits, splits.count >= 6 else {
            #if DEBUG
            let cnt = detail?.splits.count ?? 0
            print("[감속] \(dateStr99) \(distStr99)km type=\(wtKo(wt)) → 스플릿 \(cnt)개 (최소 6개 필요) → 분석 안 함")
            #endif
            return nil
        }

        // 전반/후반 페이스 드리프트
        let half      = splits.count / 2
        let frontPaces = Array(splits[..<half]).map { $0.paceSecPerKm }.filter { $0 > 0 }
        let backPaces  = Array(splits[half...]).map { $0.paceSecPerKm }.filter { $0 > 0 }
        guard !frontPaces.isEmpty, !backPaces.isEmpty else { return nil }

        let avgFront = frontPaces.reduce(0.0, +) / Double(frontPaces.count)
        let avgBack  = backPaces.reduce(0.0,  +) / Double(backPaces.count)
        guard avgFront > 0 else { return nil }

        let dropPercent = (avgBack - avgFront) / avgFront * 100
        guard dropPercent >= 8 else {
            #if DEBUG
            print("[감속] \(dateStr99) \(distStr99)km type=\(wtKo(wt)) · 감속 \(String(format:"%.1f", dropPercent))% (기준 8% 미만) → 분석 안 함")
            #endif
            return nil
        }

        // fadeStartKm: 앞 1/3 중앙 페이스 대비 연속 2구간 이상 10% 이상 느린 첫 지점
        let frontThirdCount = max(1, splits.count / 3)
        var ftSorted = Array(splits[..<frontThirdCount]).map { $0.paceSecPerKm }.filter { $0 > 0 }
        ftSorted.sort()
        let frontMedian: Double = ftSorted.isEmpty ? avgFront : ftSorted[ftSorted.count / 2]

        var fadeStartKm: Double? = nil
        if frontMedian > 0 {
            var cumKm: Double = 0; var consecutiveSlow = 0; var candidateKm: Double? = nil
            for split in splits {
                if split.paceSecPerKm > frontMedian * 1.10 {
                    consecutiveSlow += 1
                    if consecutiveSlow == 1 { candidateKm = cumKm }
                    if consecutiveSlow >= 2 { fadeStartKm = candidateKm; break }
                } else {
                    consecutiveSlow = 0; candidateKm = nil
                }
                cumKm += split.distanceM / 1000.0
            }
        }

        // HR 분석
        let mid      = activity.duration / 2
        let frontHRs = hrSamples.filter { $0.offset < mid  }.map(\.bpm)
        let backHRs  = hrSamples.filter { $0.offset >= mid }.map(\.bpm)

        let hrHeldUp: Bool
        if !frontHRs.isEmpty, !backHRs.isEmpty {
            let fAvg = Double(frontHRs.reduce(0, +)) / Double(frontHRs.count)
            let bAvg = Double(backHRs.reduce(0,  +)) / Double(backHRs.count)
            hrHeldUp = fAvg > 0 && bAvg >= fAvg * 0.95
        } else {
            hrHeldUp = false
        }

        // earlyOverpace: 전반 페이스가 최근 8주 중앙보다 5%+ 빠른가
        let eightWeeksAgo = Calendar.current.date(byAdding: .weekOfYear, value: -8, to: activity.date) ?? .distantPast
        var recentPaces = history.filter {
            $0.type == .running && $0.id != activity.id &&
            $0.date >= eightWeeksAgo && $0.date < activity.date
        }.compactMap { $0.paceSecPerKm }
        recentPaces.sort()

        let earlyOverpace: Bool
        if !recentPaces.isEmpty {
            let recentMedian = recentPaces[recentPaces.count / 2]
            earlyOverpace = recentMedian > 0 && avgFront < recentMedian * 0.95
        } else {
            earlyOverpace = false
        }

        // earlyHighHR: 전반 평균 심박 >= maxHR * 0.85
        let earlyHighHR: Bool
        if let mhr = maxHR, mhr > 0, !frontHRs.isEmpty {
            let fAvg = Double(frontHRs.reduce(0, +)) / Double(frontHRs.count)
            earlyHighHR = fAvg >= Double(mhr) * 0.85
        } else {
            earlyHighHR = false
        }

        // 최근 4주 최장 거리
        let fourWeeksAgo = Calendar.current.date(byAdding: .weekOfYear, value: -4, to: activity.date) ?? .distantPast
        let recentLongRunKm = history.filter {
            $0.type == .running && $0.id != activity.id &&
            $0.date >= fourWeeksAgo && $0.date < activity.date
        }.map { $0.distance / 1000.0 }.max() ?? 0

        // 원인 판정
        let actDistKm = activity.distance / 1000.0
        let cause: FadeCause
        if earlyOverpace && earlyHighHR {
            cause = .overpace
        } else if earlyHighHR && !hrHeldUp {
            cause = .threshold
        } else if actDistKm > 0 && recentLongRunKm < actDistKm * 0.6 {
            // [106] hrHeldUp 조건 제거 — 심박이 오히려 떨어지면서 페이스가 무너지는 것이
            //        근지구력 소진의 전형적 패턴. hrHeldUp 요구시 가장 명확한 사례를 놓침.
            cause = .enduranceGap
        } else if earlyOverpace || earlyHighHR {
            cause = .mixed
        } else {
            cause = .unclear
        }

        #if DEBUG
        func causeKo(_ c: FadeCause) -> String {
            switch c {
            case .overpace: return "초반 과속"
            case .threshold: return "젖산역치"
            case .enduranceGap: return "지구력 부족"
            case .mixed: return "복합"
            case .unclear: return "원인 미상"
            }
        }
        let fadeKmStr = fadeStartKm.map { String(format: "%.1f", $0) + "km" } ?? "특정 불가"
        print("[감속] \(dateStr99) \(distStr99)km type=\(wtKo(wt)) · 후반 감속 \(String(format:"%.1f", dropPercent))%")
        print("[감속]   감속 시작 = \(fadeKmStr) · 원인 = \(causeKo(cause))")
        // [104] 원인 판정 근거 상세 로그
        print("[감속]   hrHeldUp=\(hrHeldUp) · earlyOverpace=\(earlyOverpace) · earlyHighHR=\(earlyHighHR)")
        print("[감속]   최근4주 최장=\(String(format:"%.1f",recentLongRunKm))km · 당일=\(distStr99)km")
        if cause == .enduranceGap, recentLongRunKm > 0 {
            let ratio = actDistKm / recentLongRunKm
            print("[감속] 원인 = 지구력 부족 (준비 최장 \(String(format:"%.1f",recentLongRunKm))km / 당일 \(distStr99)km · \(String(format:"%.1f",ratio))배)")
        }
        #endif
        return FadeAnalysis(
            dropPercent: dropPercent,
            fadeStartKm: fadeStartKm,
            hrHeldUp: hrHeldUp,
            earlyOverpace: earlyOverpace,
            earlyHighHR: earlyHighHR,
            recentLongRunKm: recentLongRunKm,
            cause: cause
        )
    }

    /// 총평 '후반' 줄(`LateRunDiagnosis`)이 이 러닝의 후반을 말하는가 — 그렇다면 감속 원인·후반 페이스 인사이트는
    /// 같은 말을 두 번 하지 않게 생략한다. 여기선 기준선이 없어 폼 없이 판정한다 — 유지·심박·에너지 판정은
    /// 폼과 무관하게 같고 폼은 다리 신호만 바꾸므로, 폼 없는 판정이 말하면 총평도 말한다
    /// (예외: 심박 없는 워치 러닝에서 원값 다리 신호만 있는 경우 — 실사용에선 드묾).
    static func lateDiagnosisCovers(activity: Activity, detail: ActivityDetail?) -> Bool {
        guard let det = detail else { return false }
        let mins = activity.duration / 60
        guard LateRunDiagnosis.applies(to: det.workoutType, durationMin: mins,
                                       splits: det.splits, pausedSpans: det.pausedSpans) else { return false }
        return LateRunDiagnosis.diagnose(splits: det.splits, durationMin: mins, form: nil,
                                         altitudeProfile: det.altitudeProfile) != nil
    }

    private static func fadeCauseInsight(
        activity: Activity,
        detail: ActivityDetail?,
        history: [Activity],
        hrSamples: [(offset: TimeInterval, bpm: Int)],
        maxHR: Int?
    ) -> RunInsight? {
        guard let fa = analyzeFade(activity: activity, detail: detail, history: history,
                                   hrSamples: hrSamples, maxHR: maxHR) else { return nil }
        let L = AppLanguage.shared
        let suffix = L.s(" 당일 컨디션이나 날씨 영향일 수도 있습니다.",
                         " Day-of conditions or weather may also have played a role.", ja: " 当日のコンディションや天候の影響かもしれません。")
        let fkmStr     = fa.fadeStartKm.map { String(format: "%.1f", $0) + "km" }
        let recentStr  = mrRunKmInText(fa.recentLongRunKm) + "km"

        let tone: InsightTone; let badge: String; let msg: String; var highlights: [String] = []

        switch fa.cause {
        case .overpace:
            tone = .caution; badge = L.s("페이스 배분", "Pacing", ja: "ペース配分")
            if let fkm = fkmStr {
                msg = L.s(
                    "초반 페이스가 최근 평균보다 빨랐고 심박도 높게 시작했습니다. \(fkm) 부터 감속이 시작된 걸 보면 초반 배분이 원인일 가능성이 있습니다." + suffix,
                    "Early pace was faster than recent average and HR started high. Deceleration appeared around \(fkm), which may suggest pacing was too aggressive early on." + suffix,
                    ja: "序盤のペースが最近の平均より速く、心拍も高く始まりました。\(fkm)から減速が始まったことから、序盤の配分が原因の可能性があります。" + suffix
                )
                highlights = [fkm]
            } else {
                msg = L.s(
                    "초반 페이스가 최근 평균보다 빨랐고 심박도 높게 시작했습니다. 초반 배분이 원인일 가능성이 있습니다." + suffix,
                    "Early pace was faster than recent average and HR started high. This may suggest pacing was too aggressive early on." + suffix,
                    ja: "序盤のペースが最近の平均より速く、心拍も高く始まりました。序盤の配分が原因の可能性があります。" + suffix
                )
            }

        case .threshold:
            tone = .caution; badge = L.s("강도", "Intensity", ja: "強度")
            msg = L.s(
                "전반부터 심박이 역치 구간(최대심박 85% 이상)에 머물렀습니다. 그 강도를 오래 유지하기 어려워 후반에 느려진 것으로 보입니다." + suffix,
                "HR stayed in the threshold zone (85%+ of max HR) from the start. Sustaining that intensity may have led to the slowdown." + suffix,
                ja: "前半から心拍が閾値域(最大心拍の85%以上)にとどまりました。その強度を長く保つのが難しく、後半に遅くなったとみられます。" + suffix
            )

        case .enduranceGap:
            tone = .neutral; badge = L.s("지구력", "Endurance", ja: "持久力")
            let ratio = fa.recentLongRunKm > 0 ? activity.distance / 1000 / fa.recentLongRunKm : 0
            let ratioStr = String(format: "%.1f", ratio)
            // [106] 문구: 관찰 수준만 — 메커니즘 표현 없음
            msg = L.s(
                "준비한 최장 거리(\(recentStr))의 \(ratioStr)배를 뛰었습니다." + suffix,
                "Today's run was \(ratioStr)× your longest preparation run (\(recentStr))." + suffix,
                ja: "準備した最長距離(\(recentStr))の\(ratioStr)倍を走りました。" + suffix
            )
            highlights = [recentStr]

        case .mixed:
            tone = .neutral; badge = L.s("복합", "Mixed", ja: "複合")
            msg = L.s(
                "초반 강도와 지구력 요인이 함께 작용한 것으로 보입니다." + suffix,
                "Both early intensity and endurance factors may have contributed." + suffix,
                ja: "序盤の強度と持久力の要因が重なったとみられます。" + suffix
            )

        case .unclear:
            tone = .neutral; badge = L.s("참고", "Note", ja: "参考")
            if let fkm = fkmStr {
                msg = L.s(
                    "\(fkm) 부터 감속이 있었습니다. 컨디션·기온·보급 등 기록에 없는 요인도 영향을 줬을 수 있습니다.",
                    "Deceleration appeared around \(fkm). Factors not in the record — such as conditions, temperature, or fueling — may also have had an effect.", ja: "\(fkm)から減速がありました。コンディション・気温・補給など記録にない要因も影響した可能性があります。"
                )
                highlights = [fkm]
            } else {
                msg = L.s(
                    "후반 감속이 있었습니다. 컨디션·기온·보급 등 기록에 없는 요인도 영향을 줬을 수 있습니다.",
                    "Deceleration in the second half. Factors not in the record — such as conditions, temperature, or fueling — may also have had an effect.", ja: "後半に減速がありました。コンディション・気温・補給など記録にない要因も影響した可能性があります。"
                )
            }
        }

        return RunInsight(category: .fadeCause, tone: tone, badge: badge,
                          message: msg, highlights: highlights)
    }

    // MARK: - General Insights (existing rules)

    private static func cardioInsight(
        detail: ActivityDetail?,
        age: Int?,
        isMale: Bool?
    ) -> RunInsight? {
        guard let vo2 = detail?.vo2Max, let age else { return nil }
        let L = AppLanguage.shared
        let voStr = String(format: "%.1f", vo2)
        let useMale = isMale ?? true
        let (level, norm) = vo2MaxLevel(vo2: vo2, age: age, isMale: useMale)
        let levelLabel = L.s(level.rawValue, level.enLabel)

        // Age group string (e.g. "50대" / "50s")
        let ageDecade: String
        if let n = norm {
            let lo = n.range.lowerBound
            ageDecade = lo >= 60 ? L.s("60대 이상", "60+", ja: "60代以上") : L.s("\(lo / 10 * 10)대", "\(lo)s", ja: "\(lo / 10 * 10)代")
        } else {
            ageDecade = L.s("해당 연령대", "your age group", ja: "該当年代")
        }
        let genderSuffix = isMale == nil ? "" : L.s(useMale ? " 남성" : " 여성", useMale ? " male" : " female", ja: useMale ? " 男性" : " 女性")

        let suffix = ""

        let mainMsg: String
        switch level {
        case .high:
            mainMsg = L.s(
                "유산소 피트니스 \(voStr)는 \(ageDecade)\(genderSuffix) 기준 '높음'입니다.",
                "Cardio fitness \(voStr) is 'High' for \(ageDecade)\(genderSuffix).", ja: "心肺フィットネス\(voStr)は\(ageDecade)\(genderSuffix)基準で「高い」です。"
            )
        case .aboveAvg:
            mainMsg = L.s(
                "유산소 피트니스 \(voStr)는 \(ageDecade)\(genderSuffix) 기준 '평균 이상'입니다.",
                "Cardio fitness \(voStr) is 'Above Average' for \(ageDecade)\(genderSuffix).", ja: "心肺フィットネス\(voStr)は\(ageDecade)\(genderSuffix)基準で「平均以上」です。"
            )
        case .belowAvg:
            mainMsg = L.s(
                "유산소 피트니스 \(voStr)는 \(ageDecade)\(genderSuffix) 기준 '평균 이하'입니다. 꾸준한 유산소 운동으로 올릴 수 있습니다.",
                "Cardio fitness \(voStr) is 'Below Average' for \(ageDecade)\(genderSuffix). Consistent aerobic training can help.", ja: "心肺フィットネス\(voStr)は\(ageDecade)\(genderSuffix)基準で「平均以下」です。継続した有酸素運動で上げられます。"
            )
        case .low:
            mainMsg = L.s(
                "유산소 피트니스 \(voStr)는 \(ageDecade)\(genderSuffix) 기준 '낮음' 구간입니다. 가벼운 유산소부터 쌓아가면 좋습니다.",
                "Cardio fitness \(voStr) is in the 'Low' range for \(ageDecade)\(genderSuffix). Building up with easy aerobic runs will help.", ja: "心肺フィットネス\(voStr)は\(ageDecade)\(genderSuffix)基準で「低い」区間です。軽い有酸素運動から積み上げるとよいです。"
            )
        }

        return RunInsight(
            category: .cardio,
            tone: level.tone,
            badge: levelLabel,
            message: mainMsg + suffix,
            highlights: [voStr, levelLabel]
        )
    }

    /// LT1·이지 상한 대비 심박 판정 — `intensityInsight`·`distanceRunInsight`가 같은 문턱값을 쓴다.
    private enum HREffortBucket { case aerobic, tempo, hard }

    private static func hrEffortBucket(refHR: Double, easyCeilingHR: Double, lt1HR: Double, lt1SD: Double) -> HREffortBucket {
        if refHR < easyCeilingHR { return .aerobic }
        if refHR < lt1HR + lt1SD { return .tempo }
        return .hard
    }

    /// 버킷별 짧은 판정 문장 — `distanceRunInsight`는 그대로 쓰고, `intensityInsight`는 뒤에 한 문장을 더 붙인다.
    private static func hrEffortSentence(_ bucket: HREffortBucket) -> String {
        let L = AppLanguage.shared
        switch bucket {
        case .aerobic:
            return L.s("유산소 구간 안에서 달리셨습니다.", "You stayed in the aerobic zone.", ja: "有酸素域の中で走りました。")
        case .tempo:
            return L.s("이지보다 템포에 가까운 날이었습니다.", "Closer to tempo than easy today.", ja: "イージーよりテンポに近い日でした。")
        case .hard:
            return L.s("꽤 강하게 밀어붙이셨습니다.", "You pushed pretty hard today.", ja: "かなり強く追い込みました。")
        }
    }

    /// "기온 감안" 접미사 — `easyOverpaceInsight`와 같은 규칙(보정이 표시할 만큼 클 때만).
    private static func heatHRSuffix(heatHR: MRHeatHRModel, tempC: Double?) -> String {
        guard heatHR.explains(tempC: tempC), let t = tempC else { return "" }
        let L = AppLanguage.shared
        let tempStr = "\(Int(t.rounded()))°C"
        return heatHR.isFallback
            ? L.s(" (일반적인 더위 영향 감안 · \(tempStr))", " (allowing for typical heat at \(tempStr))", ja: " (一般的な暑さの影響を考慮 · \(tempStr))")
            : L.s(" (\(tempStr) 감안)", " (adjusted for \(tempStr))", ja: " (\(tempStr)を考慮)")
    }

    static func intensityInsight(
        activity: Activity,
        detail: ActivityDetail?,
        age: Int?,
        hrMax: Double? = nil,
        lt1HR: Double? = nil,
        lt1SD: Double = 0,
        easyCeilingHR: Double? = nil,
        heatHR: MRHeatHRModel = MRHeatHRModel()
    ) -> RunInsight? {
        guard let avgHR = activity.avgHeartRate else { return nil }
        let L = AppLanguage.shared
        var parts: [String] = []
        var highlights: [String] = []
        var tone: InsightTone = .neutral

        // ⚠ LT1이 있으면 인구 평균(%HRmax)이 아니라 **본인 역치**로 말한다.
        //   Nuuttila 2025 (n=165): LT1은 남 78.5% · 여 80.0% HRmax.
        //   같은 82%라도 LT1이 80%면 임계 위, 84%면 임계 아래다. %HRmax는 구분 못 한다.
        // ⚠ 임계 비교는 15°C 기준 심박 — 더운 날 이지런이 "세게 밀어붙였다"로 읽히지 않게.
        if let ceil = easyCeilingHR, let lt1 = lt1HR {
            let refHR = heatHR.refHR(of: activity) ?? Double(avgHR)
            let bucket = hrEffortBucket(refHR: refHR, easyCeilingHR: ceil, lt1HR: lt1, lt1SD: lt1SD)
            let extra: String
            switch bucket {
            case .aerobic:
                extra = L.s(" 이런 날이 오래 가는 다리를 만듭니다.", " Runs like this build lasting endurance.", ja: " こうした日が長く走れる脚をつくります。")
                tone = .good
            case .tempo:
                extra = L.s(" 나쁜 건 아니고, 다음 한 번을 조금 느리게 잡아두면 균형이 맞습니다.",
                            " Nothing wrong with that — one easy session next time keeps the balance.", ja: " 悪いことではなく、次の1回を少しゆっくりにすればバランスが取れます。")
                tone = .neutral
            case .hard:
                extra = L.s(" 내일은 가볍게 가셔도 좋습니다.", " Tomorrow can be an easy one.", ja: " 明日は軽めでも大丈夫です。")
                tone = .good
            }
            let text = hrEffortSentence(bucket) + extra + heatHRSuffix(heatHR: heatHR, tempC: activity.temperatureC)
            parts.append(text)
            highlights.append("\(avgHR)bpm")
        } else if let mhr = estimatedHRMax(hrMax: hrMax, age: age), mhr > 0 {
            // LT1 없음 — %HRmax 폴백 (Tanaka, 엔진 관측값 우선)
            let pct = Double(avgHR) / Double(mhr) * 100
            let zoneName: String
            switch pct {
            case ..<60:   zoneName = L.s("저강도", "low intensity", ja: "低強度")
            case 60..<70: zoneName = L.s("저강도", "low-moderate", ja: "低強度")
            case 70..<80: zoneName = L.s("중강도", "moderate", ja: "中強度");        tone = .good
            case 80..<90: zoneName = L.s("중고강도", "moderate-high", ja: "中高強度"); tone = .good
            default:      zoneName = L.s("고강도", "high intensity", ja: "高強度");  tone = .caution
            }
            let pctStr = String(format: "%.0f%%", pct)
            parts.append(L.s(
                "평균 심박 \(avgHR)은 추정 최대심박의 약 \(pctStr) — \(zoneName)입니다.",
                "Avg HR \(avgHR) is ~\(pctStr) of estimated max — \(zoneName).", ja: "平均心拍\(avgHR)は推定最大心拍の約\(pctStr) — \(zoneName)です。"
            ))
            highlights += ["\(avgHR)", pctStr]
        } else {
            parts.append(L.s("평균 심박 \(avgHR) bpm입니다.", "Avg HR \(avgHR) bpm.", ja: "平均心拍は\(avgHR) bpmです。"))
            highlights.append("\(avgHR)")
        }

        if let splits = detail?.splits, splits.count >= 3 {
            let paces = splits.map { $0.paceSecPerKm }
            let mean  = paces.reduce(0.0, +) / Double(paces.count)
            if mean > 0 {
                let sd    = (paces.map { pow($0 - mean, 2) }.reduce(0.0, +) / Double(paces.count)).squareRoot()
                let sdInt = Int(sd.rounded())
                let sdStr = L.s("\(sdInt)초", "\(sdInt)s", ja: "\(sdInt)秒")
                let stability = sdInt <= 15
                    ? L.s("안정적이었습니다", "was steady", ja: "安定していました")
                    : L.s("다소 변동이 있었습니다", "varied somewhat", ja: "やや変動がありました")
                parts.append(L.s(
                    "페이스 편차 \(sdStr)로 \(stability).",
                    "Pace SD \(sdStr) — \(stability).", ja: "ペースのばらつき\(sdStr)で\(stability)。"
                ))
                highlights.append(sdStr)
            }
        }

        let badge = tone == .good ? L.s("적정 강도", "Good Effort", ja: "適切な強度") : L.s("강도 확인", "Intensity", ja: "強度の確認")
        return RunInsight(category: .intensity, tone: tone, badge: badge,
                          message: parts.joined(separator: " "), highlights: highlights)
    }

    private static func enduranceInsight(detail: ActivityDetail?) -> RunInsight? {
        // 300m 미만 끝 조각은 뺀다 — 0.14km 마무리 조각 하나가 후반 평균을 끌어내려 실제 4.7% 처짐이 "1.1%"로 나왔다(2026-10-08).
        // 반쪽 평균도 km 페이스 단순 평균이 아니라 시간 합 ÷ 거리 합.
        guard let splits = detail?.splits.filter({ $0.distanceM >= 300 && $0.duration > 0 }), splits.count >= 4 else { return nil }
        // 몸 풀기 → 본 구간 → 마무리로 나눈 러닝은 전후반 페이스 편차가 배분을 말해 주지 않는다(2026-11-11)
        if MRStructuredSession.detect(splits) != nil { return nil }
        let L = AppLanguage.shared
        let half     = splits.count / 2
        let front    = Array(splits[..<half])
        let back     = Array(splits[half...])
        let avgFront = front.overallPaceSecPerKm
        let avgBack  = back.overallPaceSecPerKm
        guard avgFront > 0 else { return nil }

        let drift    = (avgBack - avgFront) / avgFront * 100
        let driftStr = String(format: "%.1f%%", abs(drift))

        let tone: InsightTone; let badge: String; let msg: String
        if drift <= -1 {
            // 후반이 더 빨랐으면 "편차"가 아니라 빨라진 사실(2026-11-11: 편차 5.7%를 "끝까지 잘 유지"로 적었다)
            tone = .good; badge = L.s("후반 가속", "Negative Split", ja: "後半加速")
            msg = L.s("후반이 전반보다 \(driftStr) 빨랐습니다.",
                      "The back half was \(driftStr) faster than the front half.", ja: "後半が前半より\(driftStr)速かったです。")
        } else if drift <= 3 {
            tone = .good; badge = L.s("후반 유지", "Strong Finish", ja: "後半維持")
            msg = L.s(
                "전반 대비 후반 페이스 편차 \(driftStr) — 끝까지 잘 유지했습니다.",
                "Pace drift \(driftStr) vs. first half — great consistency to the end.", ja: "前半に対する後半のペース差\(driftStr) — 最後までよく保ちました。"
            )
        } else if drift <= 5 {
            tone = .neutral; badge = L.s("완만한 처짐", "Minor Fade", ja: "緩やかな失速")
            msg = L.s(
                "후반 페이스가 전반보다 \(driftStr) 느려졌습니다.",
                "Back-half pace was \(driftStr) slower than the front half.", ja: "後半のペースが前半より\(driftStr)遅くなりました。"
            )
        } else {
            tone = .caution; badge = L.s("참고", "Note", ja: "参考")
            msg = L.s(
                "후반 페이스가 전반보다 \(driftStr) 느려졌습니다. 다음번 페이스 배분에 참고해 볼 수 있습니다.",
                "Pace fell \(driftStr) in the back half — consider pacing strategy next time.", ja: "後半のペースが前半より\(driftStr)遅くなりました。次回のペース配分の参考にできます。"
            )
        }
        return RunInsight(category: .endurance, tone: tone, badge: badge,
                          message: msg, highlights: [driftStr])
    }

    /// "비슷한 페이스 최근 N회 대비 심박" 비교가 성립하는 유형인지.
    /// 빌드업·인터벌은 러닝 평균 페이스가 느린 구간(전반·회복)에 가려져 같은 평균 페이스의 러닝과
    /// 심박을 비교하면 편향된다 → 인사이트 자체를 내지 않는다(참고 문구를 붙여도 숫자가 틀린 채 남으므로).
    nonisolated static func efficiencyComparisonApplies(to type: WorkoutType) -> Bool {
        type != .buildUp && type != .interval
    }

    /// "높아요" 뒤에 붙는 원인 한 마디 — 14일 이상 공백이면 공백, 아니면 컨디션
    private static func efficiencyCause(activity: Activity, history: [Activity], comparable: [Activity] = []) -> String {
        let L = AppLanguage.shared
        let sorted = history.filter { $0.type == .running && $0.date < activity.date }.sorted { $0.date < $1.date }
        if let last = sorted.last {
            let g = Calendar.current.dateComponents([.day], from: last.date, to: activity.date).day ?? 0
            if g >= 14 { return L.s("\(g)일 공백의 영향일 수 있습니다.", "\(g)-day break may be a factor.", ja: "\(g)日のブランクの影響かもしれません。") }
        }
        // 그날 아침 손목 온도·호흡수가 평소보다 높았으면 그 사실을 원인 자리에 — 아침 카드가 짚은 것을 러닝 뒤에도 잇는다(2026-10-18)
        if let v = MREngineStore.persistedVitalSignal(asOf: activity.date) { return v.postRunCause }
        // 어젯밤 수면이 짧았으면 그 사실 — 아침 강도 관문과 같은 5시간 기준(2026-11-10: 잠을 못 잔 날 24bpm 높았는데 "컨디션"으로만 나왔다)
        if let h = MREngineStore.persistedSleepHours(asOf: activity.date), h > 0, h < MRIntensityGate.shortSleepHours {
            return MRIntensityGate.fact(.shortSleep(hours: h))
        }
        // 어젯밤 HRV가 평소보다 낮았으면 그 사실 — 아침 카드가 짚은 것을 러닝 뒤에도 잇는다(2026-11-11)
        if MREngineStore.persistedLastNightHRVLow(asOf: activity.date) {
            return MRIntensityGate.fact(.lastNightHRVLow)
        }
        if let t = efficiencyTerrainCause(activity: activity, comparable: comparable) { return t }
        return L.s("오늘 컨디션을 반영한 것일 수 있습니다.", "may reflect today's condition.", ja: "今日のコンディションを反映しているのかもしれません。")
    }

    /// 비교 러닝보다 오르내림이 분명히 많은 코스였으면 그 사실 — km당 상승이 10m↑이고 비교 러닝 중앙값보다 8m↑ 많을 때만.
    /// 상승 158m 코스가 "오늘 컨디션"으로 설명되던 것(2026-11-07 다른 러너). 상승 값은 운동 기록 메타데이터(`WorkoutElevationStore`).
    static func efficiencyTerrainCause(activity: Activity, comparable: [Activity],
                                       gain: (UUID) -> Double? = { WorkoutElevationStore.shared.gain($0) }) -> String? {
        let L = AppLanguage.shared
        func perKm(_ a: Activity) -> Double? {
            guard a.distance > 0, let g = gain(a.id) else { return nil }
            return g / (a.distance / 1000)
        }
        guard let mine = perKm(activity) else { return nil }
        let others = comparable.compactMap(perKm).sorted()
        guard others.count >= 3 else { return nil }
        let median = others[others.count / 2]
        guard mine >= 10, mine - median >= 8 else { return nil }
        let a = Int(mine.rounded()), b = Int(median.rounded())
        return L.s("오르내림이 많은 코스였습니다(km당 상승 \(a)m · 비교 러닝 \(b)m).",
                   "The course was hillier (\(a) m gain per km vs \(b) m for the comparison runs).",
                   ja: "起伏の多いコースでした(1kmあたり上昇\(a)m · 比較ラン\(b)m)。")
    }

    /// 심박 효율 비교 표본 — 퍼포먼스 카드의 산점도 제목("심박 효율 ↓N bpm")·히어로·맨 아래 문장이 **이 함수 하나**를 쓴다.
    /// 이 러닝 이전 최근 8주 · 러닝 · 심박 있음 · 페이스 ±15초 · 거리 0.5~2배 · 인터벌·빌드업 제외(섞인 평균).
    /// (예전엔 문장이 기간 제한 없이 전체 기록 178회와, 산점도는 8주와 비교해 9 vs 7 bpm으로 갈렸다.)
    static let efficiencyWindowWeeks = 8
    static func efficiencySample(activity: Activity, history: [Activity],
                                 typeOf: ((UUID) -> WorkoutType?)? = nil) -> [Activity] {
        guard let currentPace = activity.paceSecPerKm, currentPace > 0, activity.distance > 0 else { return [] }
        let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -efficiencyWindowWeeks, to: activity.date) ?? .distantPast
        return history.filter {
            $0.type == .running && $0.id != activity.id && $0.date >= cutoff && $0.date < activity.date &&
            $0.avgHeartRate != nil && $0.distance > 0 &&
            abs(($0.paceSecPerKm ?? -999) - currentPace) <= 15.0 &&
            (0.5...2.0).contains(activity.distance / $0.distance)
        }
        .filter { a in
            guard let wt = typeOf?(a.id) else { return true }
            return wt != .interval && wt != .buildUp
        }
    }

    /// 개선 주장은 원본과 보정 둘 다 3 bpm 이상 낮을 때만; 보정만으로 개선을 말하지 않는다.
    static func efficiencyInsight(activity: Activity, history: [Activity],
                                  heatHR: MRHeatHRModel = MRHeatHRModel(),
                                  typeOf: ((UUID) -> WorkoutType?)? = nil) -> RunInsight? {
        guard let currentHR   = activity.avgHeartRate,
              let currentPace = activity.paceSecPerKm, currentPace > 0 else { return nil }
        let L = AppLanguage.shared

        // 이 러닝 이전 최근 8주 — 산점도와 같은 표본
        let comparable = efficiencySample(activity: activity, history: history, typeOf: typeOf)
        guard comparable.count >= 3 else { return nil }
        let sampleStr = "\(comparable.count)"
        let tempStr = activity.temperatureC.map { "\(Int($0.rounded()))°C" } ?? ""
        let heatExplains = heatHR.explains(tempC: activity.temperatureC)

        // 과거 기록의 기온 커버리지 — 오늘 기온이 없거나(보정 자체가 불가능) 과거 절반 미만에
        // 기온이 있으면(한쪽만 보정하는 셈) 양쪽 다 원본으로 비교한다.
        let withTemp = comparable.filter { $0.temperatureC != nil }.count
        let coverageOK = activity.temperatureC != nil && Double(withTemp) / Double(comparable.count) >= 0.5

        let histRaw = comparable.compactMap { $0.avgHeartRate.map(Double.init) }
        let avgHistRaw = histRaw.reduce(0, +) / Double(histRaw.count)
        let rawDiff = avgHistRaw - Double(currentHR)                 // 양수 = 오늘이 낮음

        if !coverageOK {
            guard abs(rawDiff) >= 3 else { return nil }
            let diffStr = "\(Int(abs(rawDiff).rounded()))"
            if rawDiff > 0 {
                return RunInsight(category: .efficiency, tone: .good, badge: L.s("효율 향상", "Efficient", ja: "効率向上"),
                    message: L.s("비슷한 페이스의 최근 8주 \(sampleStr)회보다 심박이 \(diffStr)bpm 낮았습니다.",
                                 "HR was \(diffStr) bpm lower than \(sampleStr) similar-pace runs in the last 8 weeks.", ja: "近いペースの直近8週\(sampleStr)回より心拍が\(diffStr) bpm低かったです。"),
                    highlights: [diffStr + "bpm", AppLanguage.shared.s(sampleStr + "회", sampleStr, ja: sampleStr + "回")],
                    source: .efficiencyComparison)
            }
            let cause = heatExplains
                ? L.s("\(tempStr) 더위 영향일 수 있습니다.", "the \(tempStr) heat may be a factor.", ja: "\(tempStr)の暑さの影響かもしれません。")
                : Self.efficiencyCause(activity: activity, history: history, comparable: comparable)
            return RunInsight(category: .efficiency, tone: .neutral, badge: L.s("참고", "Note", ja: "参考"),
                message: L.s("비슷한 페이스의 최근 8주 \(sampleStr)회보다 심박이 \(diffStr)bpm 높습니다. \(cause)",
                             "HR is \(diffStr) bpm higher vs \(sampleStr) similar-pace runs — \(cause)", ja: "近いペースの直近8週\(sampleStr)回と比べて心拍が\(diffStr) bpm高いです。\(cause)"),
                highlights: [diffStr + "bpm", AppLanguage.shared.s(sampleStr + "회", sampleStr, ja: sampleStr + "回")],
                source: .efficiencyComparisonHigher)
        }

        // 양쪽 모두 15°C 환산 — 더운 날의 과거 심박이 "높았던 기준"으로 남지 않게
        let currentRef = heatHR.toRef(Double(currentHR), tempC: activity.temperatureC)
        let histRefs = comparable.compactMap { heatHR.refHR(of: $0) }
        let avgHistRef = histRefs.reduce(0, +) / Double(histRefs.count)
        let diff = avgHistRef - currentRef

        // ① 더위가 차이를 통째로 설명 — 원본으론 3bpm 이상 높았지만(rawDiff<=-3), 양쪽을 15°C로
        //   맞추면 그 차이가 사라진다(diff > -3, 즉 보정 후엔 오늘이 3bpm 넘게 낮지 않다).
        //   원본 상승분과 더위 예상치를 직접 비교하면 과거도 더웠던 경우 더위 보정이 두 번
        //   상쇄돼 "훨씬 좋아짐"으로 잘못 읽히므로, 반드시 양쪽 다 보정한 diff로 판정한다.
        if rawDiff <= -3, diff > -3, heatExplains {
            let rawStr = "\(Int(abs(rawDiff).rounded()))"
            if heatHR.isFallback {
                return RunInsight(category: .efficiency, tone: .neutral, badge: L.s("참고", "Note", ja: "参考"),
                    message: L.s("비슷한 페이스의 최근 8주 \(sampleStr)회보다 심박이 \(rawStr)bpm 높지만 일반적인 더위 영향(\(tempStr))을 감안하면 평소 수준으로 보입니다.",
                                 "HR is \(rawStr) bpm higher vs \(sampleStr) similar-pace runs, but allowing for typical heat effects (\(tempStr)) it looks like your usual level.", ja: "近いペースの直近8週\(sampleStr)回と比べて心拍が\(rawStr) bpm高いですが、一般的な暑さの影響(\(tempStr))を考慮すると普段の水準とみられます。"),
                    highlights: [rawStr + "bpm", tempStr],
                    source: .efficiencyComparison)
            }
            return RunInsight(category: .efficiency, tone: .neutral, badge: L.s("기온 감안", "Heat-Adjusted", ja: "気温を考慮"),
                message: L.s("비슷한 페이스의 최근 8주 \(sampleStr)회보다 심박이 \(rawStr)bpm 높지만 \(tempStr) 기온을 감안하면 평소 수준입니다.",
                             "HR is \(rawStr) bpm higher vs \(sampleStr) similar-pace runs, but at \(tempStr) that is your usual level.", ja: "近いペースの直近8週\(sampleStr)回と比べて心拍が\(rawStr) bpm高いですが、\(tempStr)の気温を考慮すると普段の水準です。"),
                highlights: [rawStr + "bpm", tempStr],
                source: .efficiencyComparison)
        }
        guard abs(diff) >= 3 else { return nil }
        let diffStr = "\(Int(abs(diff).rounded()))"

        // 개선("낮아요") 주장은 원본 비교도 3bpm 이상 낮을 때만 — 보정만으로 만들어진 개선은 말하지 않는다.
        if diff >= 3 {
            guard rawDiff >= 3 else { return nil }
            return RunInsight(category: .efficiency, tone: .good, badge: L.s("효율 향상", "Efficient", ja: "効率向上"),
                message: L.s("비슷한 페이스의 최근 8주 \(sampleStr)회보다 심박이 \(diffStr)bpm 낮았습니다.",
                             "HR was \(diffStr) bpm lower than \(sampleStr) similar-pace runs in the last 8 weeks.", ja: "近いペースの直近8週\(sampleStr)回より心拍が\(diffStr) bpm低かったです。"),
                highlights: [diffStr + "bpm", AppLanguage.shared.s(sampleStr + "회", sampleStr, ja: sampleStr + "回")],
                source: .efficiencyComparison)
        }
        let cause = Self.efficiencyCause(activity: activity, history: history, comparable: comparable)
        // 오늘 기온이 설명할 만큼 덥지 않아도, 과거 기록 쪽이 평균적으로 더 더웠다면
        // 그걸 15°C로 맞췄다는 걸 밝혀야 "왜 과거 심박이 낮아 보이는지"가 왜곡 없이 읽힌다.
        let histHeatDelta = avgHistRaw - avgHistRef
        let prefix: String
        if heatExplains {
            prefix = heatHR.isFallback
                ? L.s("일반적인 더위 영향(\(tempStr))을 감안해도 ", "Even allowing for typical heat effects (\(tempStr)), ", ja: "一般的な暑さの影響(\(tempStr))を考慮しても")
                : L.s("\(tempStr) 기온을 감안해도 ", "Even allowing for \(tempStr), ", ja: "\(tempStr)の気温を考慮しても")
        } else if histHeatDelta >= MRHeatHRModel.explainThresholdBpm {
            prefix = L.s("최근 기록에 더운 날이 많아 15°C 기준으로 맞춰 비교했습니다. ", "With the recent, hotter runs adjusted to 15°C, ", ja: "暑い日が多かった最近の記録を15°C基準に揃えると")
        } else {
            prefix = ""
        }
        return RunInsight(category: .efficiency, tone: .neutral, badge: L.s("참고", "Note", ja: "参考"),
            message: L.s("\(prefix)비슷한 페이스의 최근 8주 \(sampleStr)회보다 심박이 \(diffStr)bpm 높습니다. \(cause)",
                         "\(prefix)HR is \(diffStr) bpm higher vs \(sampleStr) similar-pace runs — \(cause)", ja: "\(prefix)近いペースの直近8週\(sampleStr)回と比べて心拍が\(diffStr) bpm高いです。\(cause)"),
            highlights: [diffStr + "bpm", AppLanguage.shared.s(sampleStr + "회", sampleStr, ja: sampleStr + "回")],
            source: .efficiencyComparisonHigher)
    }

    private static func formInsight(detail: ActivityDetail?) -> RunInsight? {
        guard let cadence = detail?.avgCadence else { return nil }
        let L = AppLanguage.shared
        var parts: [String] = []
        var highlights: [String] = []
        let tone: InsightTone = .good
        let cadStr = "\(cadence)"

        // ⚠ "175~185로 올려보세요"를 근거 없이 말하지 않는다.
        //   최적 케이던스는 신장·다리길이·페이스에 따라 달라진다.
        //   Cavanagh & Williams (1982 Med Sci Sports Exerc): 선수들은 자신에게 맞는 케이던스를 자연스럽게 선택.
        //   Heiderscheit (2011 J Orthop Sports Phys Ther): 5–10% 증가로 하중 감소 — 목표 수치는 제시 안 함.
        //   180spm은 Daniels의 엘리트 선수 관찰값이지, 일반 러너 처방 범위가 아니다.
        parts.append(L.s("케이던스 \(cadStr)spm", "Cadence \(cadStr) spm", ja: "ケイデンス \(cadStr)spm"))
        highlights.append(cadStr)

        if let gct = detail?.avgGroundContactTime {
            let ms = Int(gct.rounded())
            parts.append(L.s("지면접촉 \(ms)ms.", "Ground contact \(ms)ms.", ja: "接地時間 \(ms)ms。"))
            highlights.append("\(ms)ms")
        }

        if let stride = detail?.avgStrideLength {
            let strideStr = String(format: "%.2fm", stride)
            parts.append(L.s("보폭 \(strideStr)입니다.", "Stride length \(strideStr).", ja: "ストライドは\(strideStr)です。"))
            highlights.append(strideStr)
        }

        let badge = L.s("주법", "Form", ja: "走法")
        return RunInsight(category: .form, tone: tone, badge: badge,
                          message: parts.joined(separator: " "), highlights: highlights)
    }

    private static func environmentInsight(activity: Activity) -> RunInsight? {
        guard activity.temperatureC != nil || activity.humidityPercent != nil else { return nil }
        let L = AppLanguage.shared
        var header = ""
        if let t = activity.temperatureC { header += "\(Int(t.rounded()))°C" }
        if let h = activity.humidityPercent {
            if !header.isEmpty { header += " · " }
            header += L.s("습도 \(Int(h.rounded()))%", "\(Int(h.rounded()))% humidity", ja: "湿度 \(Int(h.rounded()))%")
        }

        let isHot   = (activity.temperatureC ?? 0) > 25
        let isHumid = (activity.humidityPercent ?? 0) > 75
        let isCool  = (activity.temperatureC ?? 100) < 10

        let msg: String; let tone: InsightTone; let badge: String
        if isHot && isHumid {
            tone = .caution; badge = L.s("날씨 감안", "Conditions", ja: "天候を考慮")
            msg = L.s("\(header) — 더위와 습도가 높아 체감 부담이 있었을 것입니다.",
                      "\(header) — hot and humid conditions add extra strain.", ja: "\(header) — 暑さと湿度が高く、体感の負担があったと考えられます。")
        } else if isHot {
            tone = .caution; badge = L.s("날씨 감안", "Conditions", ja: "天候を考慮")
            msg = L.s("\(header) — 더운 날씨라 체감 부담이 있었을 것입니다.",
                      "\(header) — warm conditions can increase perceived effort.", ja: "\(header) — 暑い天候で、体感の負担があったと考えられます。")
        } else if isHumid {
            tone = .caution; badge = L.s("날씨 감안", "Conditions", ja: "天候を考慮")
            msg = L.s("\(header) — 습한 편이라 체감 부담이 있었을 것입니다.",
                      "\(header) — high humidity can increase perceived effort.", ja: "\(header) — 湿度が高めで、体感の負担があったと考えられます。")
        } else if isCool {
            tone = .neutral; badge = L.s("날씨", "Conditions", ja: "天候")
            msg = L.s("\(header) — 서늘한 날씨였습니다.", "\(header) — cool conditions.", ja: "\(header) — 涼しい天候でした。")
        } else {
            tone = .good; badge = L.s("쾌적", "Pleasant", ja: "快適")
            msg = L.s("\(header) — 쾌적한 날씨였습니다.", "\(header) — comfortable conditions.", ja: "\(header) — 快適な天候でした。")
        }
        return RunInsight(category: .environment, tone: tone, badge: badge,
                          message: msg, highlights: [header])
    }

    private static func paceStr(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        return "\(s / 60)'\(String(format: "%02d", s % 60))\""
    }

    private static func loadInsight(baseline: RunBaseline) -> RunInsight? {
        guard baseline.weeklyLoadKm > 0 else { return nil }
        let L = AppLanguage.shared
        let badge = L.s("주간 거리", "Weekly Load", ja: "週間距離")
        let thisStr = mrTotalKm(baseline.weeklyLoadKm)
        let wd = baseline.weekDayIndex
        let dayNames = ["", "월", "화", "수", "목", "금", "토", "일"]

        // ── 1일차(월) ─────────────────────────────────────────────
        if wd == 1 {
            #if DEBUG
            print("[주간] 1일차(월) → 문구 없음")
            #endif
            return nil
        }

        // ── 7일차(일) : 마무리 ────────────────────────────────────
        if wd == 7 {
            let msg: String
            var hi = [thisStr + "km"]
            if let target = baseline.planWeeklyTargetKm, target > 0 {
                let targetStr = String(format: "%.0f", target)
                msg = L.s("이번 주 \(thisStr)km · 계획 \(targetStr)km.",
                           "This week \(thisStr) km · plan \(targetStr) km.", ja: "今週\(thisStr)km · 計画\(targetStr)km。")
                hi.append(targetStr + "km")
                #if DEBUG
                print("[주간] 7일차(일) · \(thisStr)km / 계획 \(targetStr)km → 마무리 문구")
                #endif
            } else {
                msg = L.s("이번 주 \(thisStr)km 마쳤습니다.", "This week: \(thisStr) km.", ja: "今週は\(thisStr)kmを走り終えました。")
                #if DEBUG
                print("[주간] 7일차(일) · \(thisStr)km → 마무리 문구 (계획 없음)")
                #endif
            }
            return RunInsight(category: .load, tone: .neutral, badge: badge,
                              message: msg, highlights: hi)
        }

        // ── 6일차(토) : 내일이 마지막 ────────────────────────────
        if wd == 6 {
            let msg: String
            var hi = [thisStr + "km"]
            if let target = baseline.planWeeklyTargetKm, target > 0 {
                let targetStr = String(format: "%.0f", target)
                // 실제/계획 나눗셈("16.2 / 53km")은 진행률 표시 — 2026-09-22 결정대로 쓰지 않고 두 값을 따로 적는다(2026-10-14)
                let planName = baseline.planLabel.map { L.s("\($0) 계획", "\($0) plan", ja: "\($0)の計画") } ?? L.s("계획", "plan", ja: "計画")
                msg = L.s("내일이 이번 주 마지막 날입니다 · 지금까지 \(thisStr)km · \(planName) 주간 \(targetStr)km.",
                           "Tomorrow is the last day this week · \(thisStr) km so far · \(planName) week \(targetStr) km.", ja: "明日が今週最後の日です · ここまで\(thisStr)km · \(planName)は週\(targetStr)km。")
                hi.append(targetStr + "km")
                #if DEBUG
                print("[주간] 6일차(토) · \(thisStr)/\(targetStr)km → 마지막 안내")
                #endif
            } else {
                msg = L.s("내일이 이번 주 마지막 날입니다 · 지금까지 \(thisStr)km.",
                           "Tomorrow is the last day this week · \(thisStr) km so far.", ja: "明日が今週最後の日です · ここまで\(thisStr)km。")
                #if DEBUG
                print("[주간] 6일차(토) · \(thisStr)km → 마지막 안내 (계획 없음)")
                #endif
            }
            return RunInsight(category: .load, tone: .neutral, badge: badge,
                              message: msg, highlights: hi)
        }

        // ── 4~5일차(목·금) : 페이스 범위 구성 ───────────────────
        if wd >= 4,
           let fastest = baseline.thisWeekFastestPaceSec,
           let slowest = baseline.thisWeekSlowestPaceSec,
           baseline.thisWeekRunCount >= 2,
           fastest < slowest {
            let fastStr = paceStr(fastest)
            let slowStr = paceStr(slowest)
            let count = baseline.thisWeekRunCount
            let msg = L.s("이번 주 \(count)회 · \(fastStr)~\(slowStr)에 걸쳐 있습니다.",
                           "This week \(count) runs · \(fastStr) to \(slowStr).", ja: "今週\(count)回 · \(fastStr)~\(slowStr)の範囲です。")
            #if DEBUG
            print("[주간] \(wd)일차(\(dayNames[wd])) · \(count)회 · 페이스 \(fastStr)~\(slowStr) → 구성 문구")
            #endif
            return RunInsight(category: .load, tone: .neutral, badge: badge,
                              message: msg, highlights: [fastStr, slowStr])
        }

        // ── 2~3일차(화·수) + 4~5일차 폴백 : 진행률 ──────────────
        let daysLeft = 7 - wd
        if let target = baseline.planWeeklyTargetKm, target > 0 {
            let targetStr = String(format: "%.0f", target)
            // 실제/계획 나눗셈·남은 일수는 진행률 표시 — 2026-09-22 결정대로 두 값을 따로 적는다(2026-10-14)
            let planName = baseline.planLabel.map { L.s("\($0) 계획", "\($0) plan", ja: "\($0)の計画") } ?? L.s("계획", "plan", ja: "計画")
            let msg = L.s("이번 주 \(thisStr)km · \(planName) 주간 \(targetStr)km입니다.",
                           "This week \(thisStr) km · \(planName) week \(targetStr) km.", ja: "今週\(thisStr)km · \(planName)は週\(targetStr)kmです。")
            #if DEBUG
            print("[주간] \(wd)일차(\(dayNames[wd])) · \(thisStr)/\(targetStr)km · \(daysLeft)일 남음 → 진행률 문구")
            #endif
            return RunInsight(category: .load, tone: .neutral, badge: badge,
                              message: msg, highlights: [thisStr + "km", targetStr + "km"])
        }
        if baseline.prevSameDayKm > 0 {
            let prevStr = mrTotalKm(baseline.prevSameDayKm)
            let msg = L.s("이번 주 \(wd)일째 \(thisStr)km — 지난주 같은 시점엔 \(prevStr)km였습니다.",
                           "Day \(wd) this week: \(thisStr) km — same point last week: \(prevStr) km.", ja: "今週\(wd)日目で\(thisStr)km — 先週の同じ時点では\(prevStr)kmでした。")
            #if DEBUG
            print("[주간] \(wd)일차(\(dayNames[wd])) · \(wd)일째 \(thisStr)km / 지난주 \(prevStr)km → 비교 문구")
            #endif
            return RunInsight(category: .load, tone: .neutral, badge: badge,
                              message: msg, highlights: [thisStr + "km", prevStr + "km"])
        }
        let msg = L.s("이번 주 \(wd)일째 \(thisStr)km입니다.", "Day \(wd) this week: \(thisStr) km.", ja: "今週\(wd)日目で\(thisStr)kmです。")
        return RunInsight(category: .load, tone: .neutral, badge: badge,
                          message: msg, highlights: [thisStr + "km"])
    }

    // MARK: - VO2max Norm Table (FRIEND / Apple Health)

    // FRIEND = Fitness Registry and Importance of Exercise National Database
    // Thresholds confirmed against Apple Health cardio fitness norms
    private enum VO2MaxLevel: String {
        case high = "높음"; case aboveAvg = "평균 이상"; case belowAvg = "평균 이하"; case low = "낮음"
        var enLabel: String {
            switch self {
            case .high:     return "High"
            case .aboveAvg: return "Above Average"
            case .belowAvg: return "Below Average"
            case .low:      return "Low"
            }
        }
        var tone: InsightTone {
            switch self { case .high, .aboveAvg: return .good; case .belowAvg, .low: return .neutral }
        }
    }

    // (ageRange, High threshold, Above Average threshold, Below Average threshold)
    // vo2 >= high → .high; >= aboveAvg → .aboveAvg; >= belowAvg → .belowAvg; else → .low
    // Values confirmed against Apple Health cardio fitness screens (FRIEND database)
    private static let maleNormsFriend: [(range: ClosedRange<Int>, high: Double, aboveAvg: Double, belowAvg: Double)] = [
        (20...29, 57, 48, 38),
        (30...39, 52, 43, 34),
        (40...49, 47, 38, 31),
        (50...59, 41, 33, 26),
        (60...120, 36, 28, 18)
    ]
    private static let femaleNormsFriend: [(range: ClosedRange<Int>, high: Double, aboveAvg: Double, belowAvg: Double)] = [
        (20...29, 47, 38, 29),
        (30...39, 38, 30, 24),
        (40...49, 34, 27, 21),
        (50...59, 29, 23, 19),
        (60...120, 25, 20, 15)
    ]

    private static func vo2MaxLevel(
        vo2: Double, age: Int, isMale: Bool
    ) -> (level: VO2MaxLevel, norm: (range: ClosedRange<Int>, high: Double, aboveAvg: Double, belowAvg: Double)?) {
        let norms = isMale ? maleNormsFriend : femaleNormsFriend
        guard let row = norms.first(where: { $0.range.contains(age) }) else { return (.belowAvg, nil) }
        let level: VO2MaxLevel
        if vo2 >= row.high          { level = .high }
        else if vo2 >= row.aboveAvg { level = .aboveAvg }
        else if vo2 >= row.belowAvg { level = .belowAvg }
        else                        { level = .low }
        return (level, row)
    }

    // MARK: - Public VO2 Fitness Info

    struct VO2FitnessInfo {
        let levelLabel: String
        let normBelowAvg: Double
        let normAboveAvg: Double
        let normHigh: Double
        let ageDecade: String
        let genderLabel: String
    }

    static func vo2FitnessInfo(vo2: Double, age: Int, isMale: Bool?) -> VO2FitnessInfo? {
        let male = isMale ?? true
        let result = vo2MaxLevel(vo2: vo2, age: age, isMale: male)
        guard let norm = result.norm else { return nil }
        let L = AppLanguage.shared
        let decade: String
        switch age {
        case ..<30: decade = L.s("20대", "20s", ja: "20代")
        case ..<40: decade = L.s("30대", "30s", ja: "30代")
        case ..<50: decade = L.s("40대", "40s", ja: "40代")
        case ..<60: decade = L.s("50대", "50s", ja: "50代")
        default:    decade = L.s("60대+", "60s+", ja: "60代以上")
        }
        let gender = isMale == nil ? "" : (male ? L.s("남성", "M", ja: "男性") : L.s("여성", "F", ja: "女性"))
        return VO2FitnessInfo(
            levelLabel: result.level.rawValue,
            normBelowAvg: norm.belowAvg,
            normAboveAvg: norm.aboveAvg,
            normHigh: norm.high,
            ageDecade: decade,
            genderLabel: gender
        )
    }

    // MARK: - Helpers

    private static func interpolateKm(
        offset: TimeInterval,
        splits: [SplitData],
        totalDuration: TimeInterval,
        totalKm: Double
    ) -> Double {
        guard !splits.isEmpty else {
            guard totalDuration > 0 else { return 0 }
            return totalKm * min(1, max(0, offset / totalDuration))
        }
        var t: TimeInterval = 0; var km: Double = 0
        for split in splits {
            let nextT  = t + split.duration
            let nextKm = km + split.distanceM / 1000.0
            if offset < nextT {
                guard split.duration > 0 else { return km }
                return km + (split.distanceM / 1000.0) * (offset - t) / split.duration
            }
            t = nextT; km = nextKm
        }
        return min(totalKm, km)
    }

    private static func hrInWindow(
        around offset: TimeInterval,
        window: TimeInterval = 15,
        hrSamples: [(offset: TimeInterval, bpm: Int)]
    ) -> Int? {
        let nearby = hrSamples.filter { abs($0.offset - offset) <= window }
        guard !nearby.isEmpty else { return nil }
        return nearby.map(\.bpm).reduce(0, +) / nearby.count
    }

    private static func movingMedian(_ values: [Double], window: Int) -> [Double] {
        let w = max(1, window)
        return values.indices.map { i in
            let lo = max(0, i - w / 2)
            let hi = min(values.count, i + w / 2 + 1)
            var slice = Array(values[lo ..< hi])
            slice.sort()
            return slice.isEmpty ? 0 : slice[slice.count / 2]
        }
    }
}
