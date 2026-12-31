import Foundation

// MARK: - Classifier

struct WorkoutTypeClassifier {

    /// Classifies a running workout into one of eight types.
    /// Priority: race (existing confirmed) → plan (WorkoutKit) → easy (Zone2 HR / pace fallback)
    ///           → buildUp → distanceRun → LSD → longRun → tempo → general.
    /// 페이스·거리 기준은 개인 상대값이다. 절대 기준은 장거리 8km·템포 4km 하한뿐.
    ///
    /// 기준선(baseline)은 `baselinePace` / `baselineDistance` 참고 — 직전 4주 **중앙값**.
    /// `typeOf`: 과거 러닝의 캐시된 유형. 인터벌·대회를 페이스 기준선에서 빼는 데 쓴다. nil이면 제외 없음.
    /// `heat`: 페이스 더위 모델. 있으면 기준선의 과거 페이스와 오늘 페이스를 모두 15°C로 환산해 비교한다 —
    ///   폭염 첫 주에 평소 강도 러닝이 "기준보다 느림"에 걸려 LSD로, 가을 첫 선선한 날이 거리주로 잘못 잡히는 것을 막는다.
    ///   모델이 없거나 학습이 안 됐으면(ok=false) 원본 페이스 그대로.
    static func classify(
        activity: Activity,
        history: [Activity],
        splits: [SplitData],
        intervalSegments: [IntervalSegment] = [],
        hrZones: [HRZoneData]? = nil,
        existingType: WorkoutType? = nil,
        typeOf: ((UUID) -> WorkoutType?)? = nil,
        heat: MRHeatModel? = nil
    ) -> WorkoutType {
        guard activity.type == .running, activity.distance >= 1000 else { return .general }
        if existingType == .race { return .race }  // 대회 확정 — 재분류 없이 유지

        let recentRuns = history
            .filter { $0.type == .running
                      && $0.id != activity.id
                      && $0.date < activity.date }   // 미래 데이터 오염 방지 — 분류 결과 시점 고정
            .sorted { $0.date > $1.date }
        let base = Baseline(activity: activity, recentRuns: recentRuns, typeOf: typeOf, heat: heat)

        if isPlanInterval(intervalSegments: intervalSegments)              { return .interval    }
        // 롱런 거리면 롱런 판정이 먼저 — 마지막에 대회 페이스를 넣고 식힌 롱런이 템포가 되지 않게
        if !isLongRun(activity: activity, base: base),
           isStructuredTempo(splits: splits, base: base)                   { return .tempo       }
        // 쉬운 강도라도 롱런 거리면 LSD — 길게·천천히·고르게. 거리를 보기 전에 이지런으로 끝나
        // 평소 2.2배 19.6km(Zone 2 63%)가 "편안한 페이스로 회복하는 러닝"이 됐다(2026-10-16)
        // 평균 심박이 이지 상한(LT1) 아래면 이지런 — 존(공식)으로는 Zone 3가 50%라 빠져, 아침 "이지 8.5km" 제안대로 6'42"·138로 뛴
        // 9.01km가 "롱런 · 장거리 완주"가 됐다(2026-11-29, 그 주 롱런 14.03km는 이미 끝남). 총평·아침과 같은 기준.
        // 이지 강도 + 롱런(그 주 가장 긴 러닝, 평소 1.2배↑)이면 LSD — 기존 v13 규칙과 같다
        if isEasyByCap(activity) {
            return isLongRun(activity: activity, base: base) ? .lsd : .easy
        }
        if isEasy(activity: activity, base: base, hrZones: hrZones) {
            return isLongRun(activity: activity, base: base) ? .lsd : .easy
        }
        if isBuildUp(splits: splits, referencePace: buildUpReference(activity: activity, base: base)) { return .buildUp }
        if isDistanceRun(activity: activity, base: base)                   { return .distanceRun }
        if isLSD(activity: activity, base: base, splits: splits)           { return .lsd         }
        if isLongRun(activity: activity, base: base)                       { return .longRun     }
        if isTempo(activity: activity, base: base, splits: splits)         { return .tempo       }
        return .general
    }

    // MARK: - Baselines (본인 기준선)

    /// 분류에 쓰는 본인 기준선. 회수 창이 아니라 기간 창, 평균이 아니라 중앙값.
    struct Baseline {
        /// 페이스 기준선 (sec/km, 15°C 환산). nil = 표본 부족.
        let pace: Double?
        /// 오늘 페이스 (sec/km, 기준선과 같은 15°C 환산). 모든 페이스 비교는 원본 대신 이 값을 쓴다.
        let todayPace: Double?
        /// 거리 기준선 (m). nil = 직전 4주 3회 미만 → 12km 절대 폴백.
        let distance: Double?
        /// 같은 주(월요일 시작)에 이 러닝보다 앞서 더 길게 뛴 러닝이 있는가 — 있으면 롱런·LSD가 아니다(롱런 = 그 주 가장 긴 러닝)
        var longerEarlierThisWeek: Bool = false
        /// 로그용 — 페이스 기준선 표본 수와 창
        let paceSampleCount: Int
        let paceWindowLabel: String
        /// 더위 환산이 실제로 적용됐는가(모델 ok + 오늘 기온 있음) — 트레이스용
        let heatApplied: Bool

        init(activity: Activity, recentRuns: [Activity], typeOf: ((UUID) -> WorkoutType?)?, heat: MRHeatModel? = nil) {
            let p = WorkoutTypeClassifier.baselinePace(activity: activity, recentRuns: recentRuns, typeOf: typeOf, heat: heat)
            pace = p.value; paceSampleCount = p.count; paceWindowLabel = p.window
            todayPace = WorkoutTypeClassifier.refPace(activity, heat: heat)
            distance = WorkoutTypeClassifier.baselineDistance(activity: activity, recentRuns: recentRuns)
            heatApplied = (heat?.ok ?? false) && activity.temperatureC != nil
            var cal = Calendar(identifier: .gregorian)
            cal.firstWeekday = 2
            cal.timeZone = .current
            if let week = cal.dateInterval(of: .weekOfYear, for: activity.date) {
                longerEarlierThisWeek = recentRuns.contains {
                    $0.date >= week.start && $0.date < activity.date && $0.distance > activity.distance
                }
            }
        }
    }

    /// 러닝의 페이스를 15°C 기준으로 환산(sec/km). 더위 모델이 없거나 학습이 안 됐거나 기온이 없으면 원본 그대로.
    /// `MRHeatModel.toRef`와 같은 계수 — 페이스는 시간에 비례하므로 같은 배율이 붙는다.
    static func refPace(_ run: Activity, heat: MRHeatModel?) -> Double? {
        guard let p = run.paceSecPerKm else { return nil }
        guard let h = heat, h.ok, let t = run.temperatureC else { return p }
        return p * exp(h.logDelta(t))
    }

    /// 페이스 기준선 — 직전 4주 중앙값(최소 5회). 부족하면 8주, 그래도 부족하면 최근 10회 중 3회 이상(콜드 스타트).
    /// 인터벌·대회·3km 미만은 제외 — 목적이 다른 러닝이 기준선을 흔들지 않게.
    /// `heat`가 있으면 각 러닝의 페이스를 15°C로 환산한 뒤 중앙값을 낸다(`refPace`).
    static func baselinePace(activity: Activity, recentRuns: [Activity],
                             typeOf: ((UUID) -> WorkoutType?)?,
                             heat: MRHeatModel? = nil) -> (value: Double?, count: Int, window: String) {
        let eligible = recentRuns.filter { run in
            guard run.distance >= 3000, run.paceSecPerKm != nil else { return false }
            if let t = typeOf?(run.id), t == .interval || t == .race { return false }
            return true
        }
        let cal = Calendar.current
        for weeks in [4, 8] {
            let cutoff = cal.date(byAdding: .weekOfYear, value: -weeks, to: activity.date) ?? .distantPast
            let paces = eligible.filter { $0.date >= cutoff }.compactMap { refPace($0, heat: heat) }
            if paces.count >= 5 { return (median(paces), paces.count, "\(weeks)주") }
        }
        let paces = eligible.prefix(10).compactMap { refPace($0, heat: heat) }
        guard paces.count >= 3 else { return (nil, paces.count, "최근10회") }
        return (median(paces), paces.count, "최근10회")
    }

    /// 거리 기준선 — 직전 4주 러닝 거리 중앙값 (3회 이상). 롱런 몇 번이 평균을 끌어올리는 문제를 피한다.
    static func baselineDistance(activity: Activity, recentRuns: [Activity]) -> Double? {
        let cutoff = Calendar.current.date(byAdding: .weekOfYear, value: -4, to: activity.date) ?? .distantPast
        let recent = recentRuns.filter { $0.date >= cutoff && $0.date < activity.date }.map(\.distance)
        guard recent.count >= 3 else { return nil }
        return median(recent)
    }

    static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        let n = s.count
        guard n > 0 else { return 0 }
        return n % 2 == 0 ? (s[n / 2 - 1] + s[n / 2]) / 2 : s[n / 2]
    }

    // MARK: - Sub-checks

    /// ≥ 2 labelled "운동" (work) steps from a WorkoutKit plan → definite interval.
    /// Requires both work AND recovery labels to exist — rules out warmup-only plans.
    private static func isPlanInterval(intervalSegments: [IntervalSegment]) -> Bool {
        let hasWork     = intervalSegments.contains { $0.stepLabel == "운동" }
        let hasRecovery = intervalSegments.contains { $0.stepLabel == "회복" }
        let workCount   = intervalSegments.filter { $0.stepLabel == "운동" }.count
        return hasWork && hasRecovery && workCount >= 2
    }

    /// Progressive buildup: first-to-last improvement ≥5%, AND either
    ///   (a) each of three pace-thirds is strictly faster than the previous, OR
    ///   (b) linear regression slope < 0 with R² ≥ 0.40 (catches noisy but real build-ups).
    /// 빌드업 — 페이스를 **실제로 단계적으로** 올린 러닝.
    /// ⚠ 예전 기준(3등분 평균이 1초라도 순차 감소, 또는 R² ≥ 0.40)은 첫 km(몸 풀기·신호 대기)가 느리고
    ///   마지막 km(스퍼트)가 빠른 평범한 러닝을 빌드업으로 잡았다 — 4주 18회 중 11회(2026-09-28).
    ///   이제 구간 6개 이상이면 양 끝 km를 빼고 추세를 보며, 단계마다 1.5% 이상 또는 추세선 4% 이상 빨라져야 한다.
    /// 추세선 빌드업의 마지막 단계(가운데 1/3 → 마지막 1/3) 최소 상승 — 임의로 정함(6'00" 기준 약 4초)
    static let buildUpLateStageMinGain = 0.01

    static func isBuildUp(splits: [SplitData], referencePace: Double? = nil) -> Bool {
        buildUpVerdict(splits: splits, referencePace: referencePace).isBuildUp
    }

    /// 몸 풀기로 보는 출발 km — 본인 평소 페이스보다 이만큼(초/km) 넘게 느린 km(앞에서부터 이어진 것). 임의로 정함.
    static let buildUpWarmupSlowerSec = 20.0
    /// 빌드업의 끝(마지막 1/3) 평균이 본인 평소 페이스보다 이만큼 빨라야 — 임의로 정함(6'30" 기준 약 12초).
    static let buildUpFinishFasterFrac = 0.03

    /// 빌드업 판정의 본인 기준 페이스(오늘 기온의 원본 페이스 잣대로 되돌린 평소 페이스 = 4주 중앙값).
    /// 구간 페이스는 기온 환산 전 원본이라, 15°C 환산 기준선을 오늘 환산 배율로 나눠 같은 잣대로 맞춘다.
    static func buildUpReference(activity: Activity, base: Baseline) -> Double? {
        guard let ref = base.pace, let today = base.todayPace, let raw = activity.paceSecPerKm, today > 0 else { return base.pace }
        return ref * raw / today
    }

    /// 빌드업 판정 + 트레이스 문구. `isBuildUp`과 디버그 트레이스가 같은 계산을 쓴다.
    /// `referencePace`(본인 평소 페이스)가 있으면(2026-10-28 사용자 결정):
    ///   ① 앞에서부터 평소보다 20초/km 넘게 느린 km는 몸 풀기로 빼고 본다 — 아주 느린 출발(7'10"·7'05"·6'59") 뒤 평탄한 러닝이
    ///      "처음보다 끝이 빠르다"로 빌드업이 됐다. 출발이 빠른 빌드업(6'00"→5'30")은 뺄 km가 없어 그대로 빌드업.
    ///   ② 끝(마지막 1/3) 평균이 평소보다 3% 이상 빨라야 — 평소 페이스 안에서 오르내린 러닝은 빌드업이 아니다.
    static func buildUpVerdict(splits: [SplitData], referencePace: Double? = nil) -> (isBuildUp: Bool, note: String) {
        func pf(_ s: Double) -> String { String(format: "%d'%02d\"", Int(s) / 60, Int(s) % 60) }
        let full = splits.filter { $0.distanceM >= 900 }
        guard full.count >= 4 else { return (false, "빌드업탈락: splits \(full.count) < 4") }
        var all = full.map(\.paceSecPerKm)
        if let ref = referencePace {
            let warm = all.prefix { $0 > ref + buildUpWarmupSlowerSec }.count
            if warm > 0 { all = Array(all.dropFirst(warm)) }
            guard all.count >= 4 else { return (false, "빌드업탈락: 몸 풀기 \(warm)km 빼면 \(all.count)km") }
            let tail = all.suffix(max(1, all.count / 3))
            let finish = tail.reduce(0, +) / Double(tail.count)
            guard finish <= ref * (1 - buildUpFinishFasterFrac) else {
                return (false, "빌드업탈락: 끝 1/3 \(pf(finish)) > 평소 \(pf(ref))×0.97" + (warm > 0 ? " (몸 풀기 \(warm)km 뺌)" : ""))
            }
        }
        let firstPace = all[0], lastPace = all[all.count - 1]
        guard lastPace < firstPace * 0.95 else {   // ≥5% first-to-last gain
            return (false, "빌드업탈락: 초→말 개선 \(Int((1 - lastPace / firstPace) * 100))% < 5%")
        }

        // 첫 km(몸 풀기·신호 대기)·마지막 km(스퍼트)는 추세에서 뺀다 — 이 둘만으로 평탄한 러닝이 빌드업이 됐다
        let paces = all.count >= 6 ? Array(all.dropFirst().dropLast()) : all
        // 3등분은 고르게(8개 → 3/2/3). n/3씩 자르면 8개가 2/2/4로 나뉘어, 가운데의 가장 빠른 km가 마지막 묶음에
        // 들어가 "몸 풀고 평탄"한 러닝이 빌드업이 됐다(2026-10-01 10km: 6'54"→…→5'53"→6'01"~6'12").
        let n = paces.count
        let i1 = max(1, Int((Double(n) / 3).rounded()))
        let i2 = max(i1 + 1, Int((Double(n) * 2 / 3).rounded()))
        let avgOf: (ArraySlice<Double>) -> Double = { s in s.reduce(0, +) / Double(s.count) }
        let a1 = avgOf(paces[0..<i1])
        let a2 = avgOf(paces[i1..<i2])
        let a3 = avgOf(paces[i2...])

        // (a) 3등분 단계 상승 — 단계마다 1.5% 이상(6'20" 기준 약 6초) 빨라짐
        if (a1 - a2) / a1 >= 0.015 && (a2 - a3) / a2 >= 0.015 {
            return (true, "빌드업(단계3분구 \(pf(a1))→\(pf(a2))→\(pf(a3)))")
        }

        // (b) 선형 추세 — R² ≥ 0.40이고 추세선상 처음→끝 4% 이상 빨라짐
        let xMean = Double(n - 1) / 2.0
        let yMean = paces.reduce(0, +) / Double(n)
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for (i, y) in paces.enumerated() {
            let dx = Double(i) - xMean; let dy = y - yMean
            sxy += dx * dy; sxx += dx * dx; syy += dy * dy
        }
        guard sxx > 0, syy > 0 else { return (false, "빌드업탈락: 단계✗ 평탄") }
        let r2 = (sxy * sxy) / (sxx * syy)
        let gain = -(sxy / sxx) * Double(n - 1) / yMean
        // 마지막 1/3이 가운데보다 1% 이상 빨라야 — 몸 풀기 3km가 추세선을 기울여 '몸 풀기 + 평탄 + 스퍼트'가
        // 빌드업이 됐다(2026-10-21: 6'45"·6'40"·6'33" → 5'49"~6'00" 평탄 → 5'17", R² 0.68·추세 12%, 마지막 단계 0.6%)
        let lateGain = (a2 - a3) / a2
        let tag = "R²=\(String(format: "%.2f", r2)) 추세\(String(format: "%.1f", gain * 100))% 끝단계\(String(format: "%.1f", lateGain * 100))%"
        if r2 >= 0.40 && gain >= 0.04 && lateGain >= buildUpLateStageMinGain {
            return (true, "빌드업(\(tag)) \(pf(firstPace))→\(pf(lastPace))")
        }
        return (false, "빌드업탈락: 단계✗ \(tag) (R²≥0.40·추세≥4%·끝단계≥1% 필요)")
    }

    // MARK: 후반 페이스 롱런 — 편하게 달리다 마지막 구간을 목표 페이스 근처로 (영상: 후반 M 페이스 삽입)

    /// 마지막 구간이 몸통보다 이만큼 빨라야 "후반 페이스"(임의로 정함 — 6'15 기준 15초/km)
    static let fastFinishGainFrac = 0.04
    /// 마지막 구간의 각 km가 몸통보다 최소 이만큼은 빨라야 연속 구간으로 센다(임의로 정함)
    static let fastFinishSplitFrac = 0.03

    /// 편한 몸통 + 지속된 빠른 마무리인가 — 순수 함수. 저장 유형은 바꾸지 않고 화면 이름("롱런 · 후반 페이스")에만 쓴다.
    /// - 풀 스플릿(900m↑) 8개↑. 몸통 기준 = km1 제외 앞 60% 중앙값.
    /// - 끝에서부터 몸통보다 3%↑ 빠른 km가 이어지는 구간: 2km↑ · 전체 거리의 10~50% · 평균 4%↑ 빠름.
    ///   마지막 1km 스퍼트는 2km 조건에 걸리지 않고, 점진 가속은 빌드업 판정이 먼저 가져간다.
    static func isFastFinish(splits: [SplitData]) -> Bool {
        let full = splits.filter { $0.distanceM >= 900 }.sorted { $0.id < $1.id }
        let n = full.count
        guard n >= 8 else { return false }
        let bodyEnd = max(2, Int((Double(n) * 0.6).rounded(.down)))
        let body = full[1..<bodyEnd].map(\.paceSecPerKm).sorted()
        guard !body.isEmpty else { return false }
        let ref = body[body.count / 2]
        guard ref > 0 else { return false }

        var k = 0
        for sp in full.reversed() {
            guard sp.paceSecPerKm <= ref * (1 - fastFinishSplitFrac) else { break }
            k += 1
        }
        guard k >= 2 else { return false }
        let finish = full.suffix(k)
        let totalM = full.map(\.distanceM).reduce(0, +)
        let finishM = finish.map(\.distanceM).reduce(0, +)
        guard totalM > 0, finishM / totalM >= 0.10, finishM / totalM <= 0.50 else { return false }
        let finishPace = finish.map(\.duration).reduce(0, +) / (finishM / 1000)
        return finishPace <= ref * (1 - fastFinishGainFrac)
    }

    /// 롱런 거리인가 — 분류기의 롱런 조건(8km 이상 + 직전 4주 거리 중앙값 × 1.20, 기록 부족 시 12km)과 같은 계산.
    /// 빌드업이 롱런 거리이기도 하면 화면에 "롱런 · 빌드업"으로 함께 보여주는 데 쓴다.
    static func isLongDistance(activity: Activity, history: [Activity]) -> Bool {
        guard activity.distance >= 8000 else { return false }
        let recentRuns = history.filter { $0.type == .running && $0.id != activity.id && $0.date < activity.date }
        guard let med = baselineDistance(activity: activity, recentRuns: recentRuns) else { return activity.distance >= 12000 }
        return activity.distance > med * 1.20
    }

    /// 거리주 = 롱런 거리 + 평소 페이스(4주 중앙값) 이상으로 빠름(대회 의도). 예전 문턱 1.10배는 평소보다 10% 느려도
    /// 거리주라, 이지 페이스(6'31")와 같은 6'29" 13.6km가 "거리주 · 기록을 쓴 거리주"가 됐다(2026-10-30, 사용자 결정).
    static let distanceRunPaceFrac = 1.00
    private static func isDistanceRun(activity: Activity, base: Baseline) -> Bool {
        // 거리주는 거리·페이스로만 — '그 주 가장 긴 러닝' 조건은 롱런·LSD에만(롱런 = 주에 한 번)
        guard isLongDistance(activity: activity, base: base) else { return false }
        guard let pace = base.todayPace, let med = base.pace else { return false }
        return pace <= med * distanceRunPaceFrac
    }

    /// Long distance + very slow pace (≥20% slower than baseline) + very even effort (CV ≤ 8%).
    private static func isLSD(activity: Activity, base: Baseline, splits: [SplitData]) -> Bool {
        guard isLongRun(activity: activity, base: base) else { return false }
        guard let pace = base.todayPace, let med = base.pace else { return false }
        guard pace > med * 1.20 else { return false }
        let full = splits.filter { $0.distanceM >= 900 }
        guard full.count >= 3 else { return false }  // 스플릿 부족 → 일반 러닝으로 폴백
        let paces = full.map(\.paceSecPerKm)
        let mean = paces.reduce(0, +) / Double(paces.count)
        guard mean > 0 else { return false }
        let sd = sqrt(paces.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(paces.count))
        return sd / mean <= 0.08
    }

    /// ≥ 8 km AND > 120% of 4-week median distance (or ≥ 12 km with no history)
    private static func isLongRun(activity: Activity, base: Baseline) -> Bool {
        // 롱런은 그 주 가장 긴 러닝 — 같은 주에 이미 더 길게 뛰었으면 아니다(2026-11-29: 14.03km 롱런 뒤 9.01km가 또 롱런)
        !base.longerEarlierThisWeek && isLongDistance(activity: activity, base: base)
    }

    /// 거리만 — 8km 이상이고 4주 중앙값의 1.2배 초과(기록이 없으면 12km 이상)
    private static func isLongDistance(activity: Activity, base: Baseline) -> Bool {
        guard activity.distance >= 8000 else { return false }
        guard let med = base.distance else { return activity.distance >= 12000 }
        return activity.distance > med * 1.20
    }

    /// Easy / recovery run.
    /// Primary: Zone 1+2 time fraction ≥ 65% (from hrZones) — 심박이 우선, 페이스는 보지 않는다.
    /// ⚠ 예전에는 "기준선보다 빠르면 이지런 아님" 보조 조건이 있었다. 체력이 올라 같은 쉬운 심박으로
    ///   더 빨리 뛴 날(존1~2 77%·강도 입력 '쉬움')이 템포런이 됐다 — 좋아진 몸을 "세게 뛰었다"로 읽은 것(2026-09-24).
    /// Fallback (no hrZones): pace ≥ 15% slower than baseline.
    /// 이지 상한(LT1) — 엔진이 계산해 저장한 값(아침 "이지는 심박 N 아래"와 같은 수). 없으면 nil.
    static let easyCapKey = "mimo.easyCapHR.v1"
    static var storedEasyCapHR: Int? {
        let v = UserDefaults.standard.integer(forKey: easyCapKey)
        return v > 0 ? v : nil
    }

    static func isEasyByCap(_ activity: Activity) -> Bool {
        guard let cap = storedEasyCapHR, let hr = activity.avgHeartRate else { return false }
        return hr < cap
    }

    private static func isEasy(activity: Activity, base: Baseline, hrZones: [HRZoneData]?) -> Bool {
        if let zones = hrZones, !zones.isEmpty {
            let zone12 = zones.filter { $0.id <= 2 }.map(\.fraction).reduce(0, +)
            return zone12 >= 0.65
        }

        // hrZones 없을 때: 페이스 기반 폴백
        guard let pace = base.todayPace, let med = base.pace else { return false }
        return pace > med * 1.15
    }

    /// Faster than baseline + CV ≤ 7% across splits (uniform effort) + ≥ 4 km
    /// 몸 풀기 → 빠른 본 구간 → 마무리(`MRStructuredSession`)이고 본 구간이 평소 페이스보다 2% 넘게 빠르면 템포런 —
    /// 평균 페이스·편차로만 보면 '일반 러닝'이 됐다(2026-11-11 몸 풀기 2km · 하프 대회 페이스 2km · 마무리 1km). 이지 판정보다 먼저.
    /// 단, 본 구간 평균 심박이 이지 상한(LT1) 이하면 템포가 아니다 — 페이스 모양만 보면 이지런 안의 조금 빠른 3km
    /// (6'34" → 6'02"·6'17"·6'12" → 6'31", 본 구간 심박 136~138·Zone 2 43분)가 템포런이 됐다(2026-12-22 8.90km).
    /// 심박이나 상한을 모르면 지금처럼 페이스로만 본다.
    static func isStructuredTempo(splits: [SplitData], base: Baseline, easyCap: Int? = storedEasyCapHR) -> Bool {
        guard let s = MRStructuredSession.detect(splits), let med = base.pace else { return false }
        if let cap = easyCap, let hr = s.mainHR, hr <= cap { return false }
        return s.mainPace < med * 0.98
    }

    /// 템포 페이스 상한(초/km) — 본인 역치 페이스 + 템포 띠 폭(`MRTempoEfficiency.bandHiSec`, 성장 탭 템포 띠와 같은 값).
    /// 엔진이 계산해 저장한다. 없으면 nil(역치를 추정할 수 없는 사용자).
    static let tempoCeilKey = "mimo.tempoCeilPace.v1"
    static var storedTempoCeilPace: Double? {
        let v = UserDefaults.standard.integer(forKey: tempoCeilKey)
        return v > 0 ? Double(v) : nil
    }

    /// 역치 페이스를 알면 평균 페이스가 템포 띠(역치 + 25초/km) 안이거나 더 빠를 때만 템포런 — '평소보다 2% 빠름'만으로는
    /// 자주 뛰는 페이스(6'13", 계획 템포 5'17")가 심박 높은 날 템포런이 됐다(2026-12-31 10.15km, 4주 17회 중 4회가 템포런).
    /// 역치를 모르면 지금처럼 평소 대비 2%만 본다.
    static func isTempo(activity: Activity, base: Baseline, splits: [SplitData],
                        tempoCeil: Double? = storedTempoCeilPace) -> Bool {
        guard activity.distance >= 4000, let pace = base.todayPace, let med = base.pace else { return false }
        guard pace < med * 0.98 else { return false }
        if let ceil = tempoCeil, pace > ceil { return false }

        let full = splits.filter { $0.distanceM >= 900 }
        guard full.count >= 3 else { return false }  // 스플릿 부족 → 일반 러닝으로 폴백
        let paces = full.map(\.paceSecPerKm)
        let mean = paces.reduce(0, +) / Double(paces.count)
        guard mean > 0 else { return false }
        let sd = sqrt(paces.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(paces.count))
        return sd / mean <= 0.07
    }

    // MARK: - Debug Trace (임시 — 경계 케이스 검증 후 제거)
#if DEBUG
    /// classify와 동일한 로직으로 분류하되, 각 단계의 탈락 근거를 문자열로 함께 반환.
    static func classifyWithTrace(
        activity: Activity,
        history: [Activity],
        splits: [SplitData],
        intervalSegments: [IntervalSegment] = [],
        hrZones: [HRZoneData]? = nil,
        existingType: WorkoutType? = nil,
        typeOf: ((UUID) -> WorkoutType?)? = nil,
        heat: MRHeatModel? = nil
    ) -> (type: WorkoutType, trace: String) {
        func pf(_ s: Double) -> String { String(format: "%d'%02d\"", Int(s) / 60, Int(s) % 60) }
        func cv(_ arr: [Double]) -> Double {
            guard arr.count >= 2 else { return 0 }
            let mean = arr.reduce(0, +) / Double(arr.count)
            guard mean > 0 else { return 0 }
            let sd = sqrt(arr.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(arr.count))
            return sd / mean * 100
        }

        guard activity.type == .running, activity.distance >= 1000 else {
            return (.general, "비러닝 또는 1km 미만")
        }
        if existingType == .race { return (.race, "대회 (확정 대회)") }

        let recentRuns = history
            .filter { $0.type == .running && $0.id != activity.id && $0.date < activity.date }
            .sorted { $0.date > $1.date }
        let base = Baseline(activity: activity, recentRuns: recentRuns, typeOf: typeOf, heat: heat)

        // 1. 인터벌 — classify와 같은 순서로 구성 템포보다 먼저. 템포 검사가 앞에 있어 디버그 빌드에서만
        //    몸 풀기 2km → 800m×N(회복 포함 km 평균 5'4x") → 마무리 2km 인터벌이 템포런이 됐다(2026-12-02, 릴리스는 인터벌)
        let workCount = intervalSegments.filter { $0.stepLabel == "운동" }.count
        let hasRecov  = intervalSegments.contains { $0.stepLabel == "회복" }
        if workCount >= 2 && hasRecov {
            return (.interval, "플랜 인터벌 \(workCount)회")
        }

        if !isLongRun(activity: activity, base: base), isStructuredTempo(splits: splits, base: base),
           let s = MRStructuredSession.detect(splits) {
            return (.tempo, "템포(구성): 몸 풀기 \(String(format: "%.1f", s.warmupKm))km · 본 \(String(format: "%.1f", s.mainKm))km \(pf(s.mainPace)) · 마무리 \(String(format: "%.1f", s.cooldownKm))km")
        }
        var notes: [String] = []
        let full = splits.filter { $0.distanceM >= 900 }
        let distKm = activity.distance / 1000
        let myPace = base.todayPace          // 15°C 환산 — 기준선과 같은 잣대
        let med = base.pace
        let baseStr = med.map { "기준 \(pf($0))(\(base.paceWindowLabel) 중앙값·\(base.paceSampleCount)회)" }
            ?? "기준없음(\(base.paceWindowLabel) \(base.paceSampleCount)회)"
        notes.append(baseStr)
        if base.heatApplied, let raw = activity.paceSecPerKm, let ref = myPace, let t = activity.temperatureC {
            notes.append("더위환산: \(Int(t.rounded()))°C \(pf(raw)) → 15°C \(pf(ref))")
        }

        // 2. 이지런 — 이지 상한(LT1) 0차, 심박 존 1차, 페이스 폴백
        if isEasyByCap(activity), let cap = storedEasyCapHR, let hr = activity.avgHeartRate {
            if isLongRun(activity: activity, base: base) {
                return (.lsd, "LSD(이지 상한): 평균 \(hr) < \(cap) + 롱런 거리 · \(baseStr)")
            }
            return (.easy, "이지(이지 상한): 평균 \(hr) < \(cap) · \(baseStr)")
        }
        if let zones = hrZones, !zones.isEmpty {
            let zone12 = zones.filter { $0.id <= 2 }.map(\.fraction).reduce(0, +)
            let pct = Int((zone12 * 100).rounded())
            if zone12 >= 0.65 {
                // 심박 우선 — 기준선보다 빨라도 이지런(isEasy와 같은 규칙)
                if isLongRun(activity: activity, base: base) {
                    return (.lsd, "LSD(심박): Zone2 \(pct)% ≥ 65% + 롱런 거리 · \(baseStr)")
                }
                return (.easy, "이지: Zone2 \(pct)% ≥ 65% · \(baseStr)")
            } else {
                notes.append("이지탈락: Zone2 \(pct)% < 65%")
            }
        } else if let pace = myPace, let m = med {
            let thr = m * 1.15
            if pace > thr {
                if isLongRun(activity: activity, base: base) {
                    return (.lsd, "LSD(페이스폴백): \(pf(pace)) > 기준\(pf(m))×1.15 + 롱런 거리 · \(baseStr)")
                }
                return (.easy, "이지(페이스폴백): \(pf(pace)) > 기준\(pf(m))×1.15=\(pf(thr)) · \(baseStr)")
            }
            notes.append("이지탈락: Zone2없음·페이스 \(pf(pace)) ≤ \(pf(thr))(기준\(pf(m))×1.15)")
        } else {
            notes.append("이지탈락: Zone2없음·기준선 없음")
        }

        // 3. 빌드업 — 양 끝 km 뺀 3등분 단계 상승(각 1.5%) or 추세선 4%·R²≥0.40
        let bu = buildUpVerdict(splits: splits, referencePace: buildUpReference(activity: activity, base: base))
        if bu.isBuildUp { return (.buildUp, bu.note) }
        notes.append(bu.note)

        // 롱런 여부 (4·5·6 공용) — 4주 거리 중앙값 × 1.20
        let medKm = base.distance.map { $0 / 1000 }
        let isLong: Bool = {
            guard activity.distance >= 8000, !base.longerEarlierThisWeek else { return false }
            if let m = base.distance { return activity.distance > m * 1.20 }
            return activity.distance >= 12000
        }()
        if !isLong {
            if base.longerEarlierThisWeek, activity.distance >= 8000 {
                notes.append("롱런탈락: 같은 주에 더 긴 러닝 있음")
            } else if activity.distance < 8000 {
                notes.append("롱런탈락: \(String(format: "%.1f", distKm))km < 8km")
            } else if let m = medKm {
                notes.append("롱런탈락: \(String(format: "%.1f", distKm))km ≤ 4주중앙 \(String(format: "%.1f", m))km × 1.20 = \(String(format: "%.1f", m * 1.20))km")
            } else {
                notes.append("롱런탈락: \(String(format: "%.1f", distKm))km < 12km(히스토리없음)")
            }
        }

        // 4. 거리주 — 거리만(그 주 가장 긴 러닝 조건 없음)
        let isLongDist = isLongDistance(activity: activity, base: base)
        if isLongDist, let pace = myPace, let m = med {
            let thr = m * distanceRunPaceFrac
            if pace <= thr {
                return (.distanceRun, "거리주: \(pf(pace)) ≤ 기준\(pf(m))=\(pf(thr)) · \(baseStr)")
            }
            notes.append("거리주탈락: \(pf(pace)) > 기준\(pf(m))")
        } else if isLongDist {
            notes.append("거리주탈락: 기준선 없음")
        }

        // 5. LSD
        if isLong, let pace = myPace, let m = med {
            let thr = m * 1.20
            if pace > thr {
                if full.count >= 3 {
                    let c = cv(full.map(\.paceSecPerKm))
                    if c <= 8 {
                        return (.lsd, "LSD: \(pf(pace)) > 기준\(pf(m))×1.20=\(pf(thr)), CV\(String(format: "%.1f", c))%")
                    }
                    notes.append("LSD탈락: pace✓ / CV \(String(format: "%.1f", c))% > 8%")
                } else {
                    notes.append("LSD탈락: splits \(full.count) < 3(CV불가)")
                }
            } else {
                notes.append("LSD탈락: \(pf(pace)) ≤ \(pf(thr))(기준\(pf(m))×1.20)")
            }
        }

        // 6. 롱런
        if isLong {
            let pctStr = medKm.map { String(format: "%.0f%%", distKm / $0 * 100) } ?? "히스토리없음"
            return (.longRun, "롱런: \(String(format: "%.1f", distKm))km \(pctStr) vs 4주중앙")
        }

        // 7. 템포런
        if activity.distance >= 4000, let pace = myPace, let m = med {
            let thr = m * 0.98
            if pace < thr, let ceil = storedTempoCeilPace, pace > ceil {
                notes.append("템포탈락: \(pf(pace)) > 템포 상한\(pf(ceil))(역치+\(Int(MRTempoEfficiency.bandHiSec))초)")
            } else if pace < thr {
                if full.count >= 3 {
                    let c = cv(full.map(\.paceSecPerKm))
                    if c <= 7 {
                        return (.tempo, "템포: \(pf(pace)) < 기준\(pf(m))×0.98=\(pf(thr)), CV\(String(format: "%.1f", c))% · \(baseStr)")
                    }
                    notes.append("템포탈락: pace✓\(pf(pace))<\(pf(thr)) / CV \(String(format: "%.1f", c))% > 7%")
                } else {
                    notes.append("템포탈락: pace✓ / splits \(full.count) < 3(CV불가)")
                }
            } else {
                notes.append("템포탈락: \(pf(pace)) ≥ 임계\(pf(thr))(기준\(pf(m))×0.98)")
            }
        } else if activity.distance < 4000 {
            notes.append("템포탈락: \(String(format: "%.1f", distKm))km < 4km")
        } else {
            notes.append("템포탈락: 기준선 없음")
        }

        return (.general, notes.joined(separator: " | "))
    }
#endif
}
