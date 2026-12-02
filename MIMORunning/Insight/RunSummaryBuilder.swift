import Foundation

/// 총평 5줄의 입력 조립 — 리듬 카드와 공유 카드가 **이 함수 하나만** 쓴다(§5.8: 같은 러닝은 어디서나 같은 문장).
enum RunSummaryBuilder {
    struct Context {
        let activity: Activity
        let detail: ActivityDetail?
        let history: [Activity]
        let hrZones: [HRZoneData]
        let hrSamples: [(offset: TimeInterval, bpm: Int)]
        let formBaseline: RunningFormBaseline?
        let formShifts: [MRFormShift]
        let workoutType: WorkoutType
        let workoutTypeFn: ((UUID) -> WorkoutType?)?
        let effortIndex: EffortIndex?
        let heatHRModel: MRHeatHRModel?
        let age: Int?
        let isMale: Bool?
        let easyPaceLookup: MRHRPaceLookup?
        let planPhase: String?
        let raceDetailFn: ((UUID) -> ActivityDetail?)?
        let hrZonesFn: ((UUID) -> [HRZoneData]?)?
        /// 수면 HRV 밤별 중앙값(엔진 스토어 `hrvNights`). 비어 있으면 HRV 문장·근거 모두 빠진다.
        var hrvNights: [(date: Date, value: Double)] = []
        /// 관측 최대심박(엔진 산출) — 리듬 심박 캡션(`TabDigestRhythm.hrVerdict`)의 "최고 강도" 판정용. nil이면 나이(Tanaka)로.
        var hrMax: Double? = nil
        /// 대회 계획 이번 주 목표 거리(km) — 계획된 증량 주는 지난 4주 대신 계획과 비교한다(2026-10-19)
        var planWeekKm: Double? = nil
        /// 그날 아침 제안이 포인트 훈련이었나(InsightMorning.plannedPoint) — 총평 "의도한"은 이때만
        var plannedPointToday: Bool = false
        /// 이번 주 계획에 강도 훈련이 있나(MRPlanWeek.point)
        var planWeekHasPoint: Bool = false
    }

    /// 총평 줄 — 각 축의 결론은 해당 엔진에서 그대로 받는다. 2줄 미만일 때의 한 줄 칩 폴백은 호출부(카드) 몫.
    static func lines(_ c: Context) -> [RunSummaryLine] {
        RunSummary.lines(input(c))
    }

    /// 테이퍼 주에 대회를 이미 뛰었으면(대회 다음 날부터 그 주 끝까지) "대회를 마친 주"로 본다 — 테이퍼는 대회 전까지의 말이다.
    static func postRacePhase(_ c: Context) -> String? {
        guard c.planPhase == "테이퍼", let typeOf = c.workoutTypeFn else { return nil }
        let cal = Calendar.current
        let monday = MRPlanGovernance.weekMonday(of: c.activity.date, calendar: cal)
        let today = cal.startOfDay(for: c.activity.date)
        let racedEarlier = c.history.contains {
            $0.type == .running && $0.id != c.activity.id &&
            $0.date >= monday && cal.startOfDay(for: $0.date) < today &&
            typeOf($0.id) == .race
        }
        return racedEarlier ? RunSummary.postRacePhase : nil
    }

    /// 직전 4주간 러닝 1회 평균 거리(km). 거리 문맥 판단(장거리 여부·거리 적응 근거)에 쓴다.
    /// 리듬 카드 body·oneLiner도 이 헬퍼 하나만 쓴다.
    static func typicalRunDistanceKm(activity: Activity, history: [Activity]) -> Double? {
        let fourWeeksAgo = Calendar.current.date(byAdding: .day, value: -28, to: activity.date) ?? .distantPast
        let recent = history.filter {
            $0.type == .running && $0.id != activity.id &&
            $0.date >= fourWeeksAgo && $0.date < activity.date
        }
        guard !recent.isEmpty else { return nil }
        return recent.reduce(0.0) { $0 + $1.distance } / Double(recent.count) / 1000.0
    }

    /// 최근 N회 중 이 거리의 순위 — 거리 문맥 원라이너·총평 거리 적응 근거가 공유.
    static func distanceRankInfo(activity: Activity, history: [Activity]) -> (rank: Int, sampleCount: Int)? {
        let recent = history
            .filter { $0.type == .running && $0.id != activity.id && $0.date < activity.date }
            .sorted { $0.date > $1.date }
        let sample = (Array(recent.prefix(9)) + [activity]).sorted { $0.distance > $1.distance }
        guard sample.count >= 5 else { return nil }
        guard let rank = sample.firstIndex(where: { $0.id == activity.id }).map({ $0 + 1 }) else { return nil }
        return (rank, sample.count)
    }

    private static func vo2Info(detail: ActivityDetail?, age: Int?, isMale: Bool?) -> RunInsightEngine.VO2FitnessInfo? {
        guard let vo2 = detail?.vo2Max, let a = age else { return nil }
        return RunInsightEngine.vo2FitnessInfo(vo2: vo2, age: a, isMale: isMale)
    }

    /// 고강도 러닝인가 — 체감 강도 7 이상 · 계획된 고강도 유형 · 존 4+5 비율 50% 이상 중 하나.
    /// 싼 검사부터: 체감 강도(딕셔너리) → 계획 유형(UserDefaults) → 존 분포(디스크 조회 가능) 순으로 단락평가.
    static func isHardRun(_ run: Activity, effortIndex: EffortIndex?,
                          workoutTypeFn: ((UUID) -> WorkoutType?)?,
                          hrZonesFn: ((UUID) -> [HRZoneData]?)?) -> Bool {
        if (effortIndex?.resolve(run.id)?.value ?? 0) >= 7 { return true }
        if workoutTypeFn?(run.id).map(FormNarrative.isPlannedHighIntensity) == true { return true }
        guard let zones = hrZonesFn?(run.id) else { return false }
        let total = zones.map(\.fraction).reduce(0, +)
        guard total > 0 else { return false }
        let highFrac = zones.filter { $0.id >= 4 }.map(\.fraction).reduce(0, +) / total
        return highFrac >= 0.5
    }

    /// asOf 기준 최근 `days`일 러닝 중 `isHardRun`인 것의 시작 시각(`Activity.date` = 엔진 `MRWorkout.start`).
    /// 홈(`pushHardRunStarts`, asOf = 지금)과 인사이트 내보내기의 아침 제안 재계산이 같은 판정을 쓴다.
    /// `effortIndex`는 고른 러닝만 받아 만든다 — 전체 스토리를 읽으면 SwiftData 폴트가 메인에서 난다.
    static func hardRunStarts(activities: [Activity], asOf: Date, days: Int = 15,
                              effortIndex: ([Activity]) -> EffortIndex?,
                              workoutTypeFn: ((UUID) -> WorkoutType?)?,
                              hrZonesFn: ((UUID) -> [HRZoneData]?)?) -> Set<Date> {
        let since = Calendar.current.date(byAdding: .day, value: -days, to: asOf) ?? .distantPast
        let recent = activities.filter { $0.type == .running && $0.date >= since && $0.date < asOf }
        let idx = effortIndex(recent)
        return Set(recent
            .filter { isHardRun($0, effortIndex: idx, workoutTypeFn: workoutTypeFn, hrZonesFn: hrZonesFn) }
            .map(\.date))
    }

    /// 이 러닝 전 마지막 대회(유형 '대회')로부터 지난 일수와 그 대회의 회복 기간 — 회복 기간(거리별) 안일 때만, 아니면 nil.
    static func daysSinceRace(activity: Activity, history: [Activity],
                              workoutTypeFn: ((UUID) -> WorkoutType?)?) -> (days: Int, easyDays: Int)? {
        guard let typeOf = workoutTypeFn else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: activity.date)
        let since = cal.date(byAdding: .day, value: -MRRhythmContext.maxPostRaceEasyDays, to: today) ?? .distantPast
        let last = history
            .filter { $0.type == .running && $0.id != activity.id && $0.date >= since && cal.startOfDay(for: $0.date) < today }
            .filter { typeOf($0.id) == .race }
            .max { $0.date < $1.date }
        guard let r = last,
              let d = cal.dateComponents([.day], from: cal.startOfDay(for: r.date), to: today).day else { return nil }
        let easy = MRRhythmContext.postRaceEasyDays(distanceM: r.distance)
        return (1..<easy).contains(d) ? (d, easy) : nil
    }

    /// 마지막 고강도 러닝까지의 일수. 28일 안에 없으면 nil — 총평 훈련부하 줄이 그 근거를 생략한다.
    private static func daysSinceHardRun(activity: Activity, history: [Activity],
                                        effortIndex: EffortIndex?,
                                        workoutTypeFn: ((UUID) -> WorkoutType?)?,
                                        hrZonesFn: ((UUID) -> [HRZoneData]?)?) -> Int? {
        let cal = Calendar.current
        let since = cal.date(byAdding: .day, value: -28, to: activity.date) ?? .distantPast
        let priorRuns = history
            .filter { $0.type == .running && $0.date < activity.date && $0.date >= since }
            .sorted { $0.date > $1.date }
        for run in priorRuns where isHardRun(run, effortIndex: effortIndex, workoutTypeFn: workoutTypeFn, hrZonesFn: hrZonesFn) {
            return cal.dateComponents([.day], from: cal.startOfDay(for: run.date), to: cal.startOfDay(for: activity.date)).day
        }
        return nil
    }

    /// 이 러닝 직전 14일(이 러닝 제외) 고강도 러닝 수 / 러닝 수 — 총평 HRV 결합 문장의 이지 블록 판정.
    static func hardRunsLast14(activity: Activity, history: [Activity],
                               effortIndex: EffortIndex?,
                               workoutTypeFn: ((UUID) -> WorkoutType?)?,
                               hrZonesFn: ((UUID) -> [HRZoneData]?)?) -> (hard: Int, total: Int) {
        let cal = Calendar.current
        let since = cal.date(byAdding: .day, value: -14, to: cal.startOfDay(for: activity.date)) ?? .distantPast
        let runs = history.filter { $0.type == .running && $0.id != activity.id && $0.date < activity.date && $0.date >= since }
        let hard = runs.filter { isHardRun($0, effortIndex: effortIndex, workoutTypeFn: workoutTypeFn, hrZonesFn: hrZonesFn) }.count
        return (hard, runs.count)
    }

    /// 8주 전(±1주) 러닝들의 VO2max 중앙값 — 총평 유산소 줄의 "8주 전 대비" 근거.
    private static func vo2EightWeeksAgo(activity: Activity, history: [Activity],
                                         raceDetailFn: ((UUID) -> ActivityDetail?)?) -> Double? {
        guard let raceDetailFn else { return nil }
        let cal = Calendar.current
        guard let lower = cal.date(byAdding: .day, value: -63, to: activity.date),
              let upper = cal.date(byAdding: .day, value: -49, to: activity.date) else { return nil }
        let values = history
            .filter { $0.type == .running && $0.date >= lower && $0.date <= upper }
            .compactMap { raceDetailFn($0.id)?.vo2Max }
            .sorted()
        guard !values.isEmpty else { return nil }
        let mid = values.count / 2
        if values.count % 2 == 0 { return (values[mid - 1] + values[mid]) / 2 }
        return values[mid]
    }

    /// 피로 맥락 — 연속 4일↑이거나 7일 강도 부하가 4주 평균보다 높을 때만 "5일 연속 · 7일 강도 부하 +134%".
    /// 폼 카드 "다리가 무거운 날의 패턴" 문장의 근거로 붙인다(총평 훈련부하 줄과 같은 계산). 해당 없으면 nil.
    static func fatigueContext(activity: Activity, history: [Activity], effortIndex: EffortIndex?) -> String? {
        let L = AppLanguage.shared
        let streak = computeRunningStreak(activity: activity, history: history)
        var label: EffortLoad.RatioLabel? = nil
        var au: (current: Double, previous: Double)? = nil
        if let idx = effortIndex {
            let runs = effortLoadRuns(activity: activity, history: history, index: idx).runs
            label = EffortLoad.loadRatio(runs: runs, asOf: activity.date)?.label
            au = sevenDayAU(runs: runs, asOf: activity.date)
        }
        let loadHigh = label == .high || label == .veryHigh
        guard streak >= 4 || loadHigh else { return nil }
        var parts: [String] = []
        if streak >= 4 { parts.append(L.s("\(streak)일 연속", "\(streak) days in a row", ja: "\(streak)日連続")) }
        if loadHigh, let a = au, a.previous > 0 {
            let pct = Int(((a.current / a.previous - 1) * 100).rounded())
            parts.append(L.s("7일 강도 부하 \(pct >= 0 ? "+" : "")\(pct)%", "7-day training load \(pct >= 0 ? "+" : "")\(pct)%", ja: "7日間の強度負荷 \(pct >= 0 ? "+" : "")\(pct)%"))
        } else if loadHigh {
            parts.append(L.s("강도 부하 지난 4주보다 늘어남", "training load up on the last 4 weeks", ja: "強度負荷が直近4週より増加"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 총평 "후반" 줄과 같은 후반 진단 — 심박 차트 캡션·디커플링 문장이 총평과 같은 판정을 쓰게 공개한다.
    static func lateRun(activity: Activity, detail: ActivityDetail?, workoutType: WorkoutType, history: [Activity],
                        form: FormPhase.Result? = nil, baseline: RunningFormBaseline? = nil) -> LateRunDiagnosis.Result? {
        guard let det = detail,
              LateRunDiagnosis.applies(to: workoutType, durationMin: activity.duration / 60,
                                       splits: det.splits, pausedSpans: det.pausedSpans,
                                       isLongDistance: workoutType == .buildUp
                                           && WorkoutTypeClassifier.isLongDistance(activity: activity, history: history))
        else { return nil }
        return LateRunDiagnosis.diagnose(splits: det.splits, durationMin: activity.duration / 60,
                                         form: form, baseline: baseline,
                                         plannedFastFinish: workoutType == .buildUp,
                                         temperatureC: activity.temperatureC, drift: LateRunDiagnosis.cachedDrift,
                                         altitudeProfile: det.altitudeProfile)
    }

    /// 총평 "후반"이 "심박이 먼저 오름"(또는 다리·심박 함께)인가 — 심박 신호는 폼 기준선 없이도 같은 값이 나온다.
    static func lateHRRoseFirst(activity: Activity, detail: ActivityDetail?, workoutType: WorkoutType, history: [Activity]) -> Bool {
        guard let r = lateRun(activity: activity, detail: detail, workoutType: workoutType, history: history) else { return false }
        return r.kind == .cardio || r.kind == .combined
    }

    /// 총평 입력 조립 — 테스트·디버그용으로도 공개.
    static func input(_ c: Context) -> RunSummaryInput {
        var input = RunSummaryInput()
        input.form = {
            guard let det = c.detail else { return nil }
            return FormPhase.result(splits: det.splits, altitudeProfile: det.altitudeProfile,
                                    baseline: c.formBaseline, formShifts: c.formShifts, workoutType: c.workoutType)
        }()
        // 폼 탭과 같은 재료로 다리 무거움 판정(존 비율까지 같게) — 총평 러닝폼 줄이 폼 탭과 같은 말을 하게
        if let det = c.detail, det.avgCadence != nil {
            let x = TabDigestForm.Inputs(
                activity: c.activity, detail: det, baseline: c.formBaseline, formShifts: c.formShifts,
                workoutType: c.workoutType,
                typicalKm: typicalRunDistanceKm(activity: c.activity, history: c.history), fatigueContext: nil)
                .withEasyZone(TabDigestRhythm.easyLowZoneFraction(zones: c.hrZones))
            input.heavyLegs = TabDigestForm.heavyLegs(x)
        }
        input.lateRun = lateRun(activity: c.activity, detail: c.detail, workoutType: c.workoutType,
                                history: c.history, form: input.form, baseline: c.formBaseline)
        input.distKm = c.activity.distance / 1000
        let typicalKm = typicalRunDistanceKm(activity: c.activity, history: c.history)
        input.typicalKm = typicalKm
        input.workoutType = c.workoutType
        input.isLongDistanceContext = isLongDistanceRunContext(activity: c.activity, workoutType: c.workoutType,
                                                                recentAvgDistanceKm: typicalKm)
        input.zoneFractions = Dictionary(c.hrZones.map { ($0.id, $0.fraction) }, uniquingKeysWith: { a, _ in a })
        let hrTotalFrac = c.hrZones.map(\.fraction).reduce(0, +)
        let highZoneFrac = hrTotalFrac > 0 ? c.hrZones.filter { $0.id >= 4 }.map(\.fraction).reduce(0, +) / hrTotalFrac : 0
        input.todayIsHard = FormNarrative.isPlannedHighIntensity(c.workoutType)
            || highZoneFrac >= 0.5
            || (c.effortIndex?.resolve(c.activity.id)?.value ?? 0) >= 7
        if let idx = c.effortIndex {
            let runs = effortLoadRuns(activity: c.activity, history: c.history, index: idx).runs
            input.weekOverWeek = EffortLoad.rollingWeekOverWeek(runs: runs, asOf: c.activity.date)
            // 지수 가중 비율(EffortLoad.loadRatio) — 큰 하루가 7일 창에 있는 내내 같은 경고가 반복되던 롤링 창 대신(2026-10-19)
            let ac = EffortLoad.loadRatio(runs: runs, asOf: c.activity.date)
            input.acuteChronic = ac?.label
            input.recentWeeklyAU = ac?.acuteWeeklyAU
            input.fourWeekAvgAU = ac?.chronicWeeklyAU
            // 같은 러닝 목록으로 하루 전 라벨 — 90일 창이 어제 기준 계산을 덮는다
            input.acuteChronicYesterday = EffortLoad.loadRatioYesterday(runs: runs, asOf: c.activity.date)?.label
            input.loadSentence = EffortLoad.rollingSentenceKind(runs: runs, asOf: c.activity.date)
            if let au = sevenDayAU(runs: runs, asOf: c.activity.date) {
                input.sevenDayAU = au.current
                input.previousSevenAU = au.previous
            }
            // 이 러닝의 강도가 아직 없으면 위 합계에 오늘이 0으로 들어가 있다 — 상태어가 그 사실을 말하게 한다
            input.todayEffortMissing = idx.resolve(c.activity.id) == nil

            // 부하 급증의 원인이 된 날 — 최근 7일(오늘 포함) 중 AU가 가장 큰 러닝. 그 뒤 러닝이 모두 쉬웠는지(체감 4 이하).
            let cal = Calendar.current
            let today = cal.startOfDay(for: c.activity.date)
            let weekAgo = cal.date(byAdding: .day, value: -6, to: today) ?? today
            var acts = c.history.filter { $0.type == .running && $0.date >= weekAgo && $0.date <= c.activity.date }
            if !acts.contains(where: { $0.id == c.activity.id }) { acts.append(c.activity) }
            let scored: [(a: Activity, au: Double, effort: Int)] = acts.compactMap { a in
                guard let e = idx.resolve(a.id)?.value else { return nil }
                return (a, EffortLoad.sessionAU(effort: e, durationMin: a.duration / 60), e)
            }
            if let spike = scored.max(by: { $0.au < $1.au }) {
                input.spikeRunDate = spike.a.date
                input.spikeRunKm = spike.a.distance / 1000
                input.spikeDaysAgo = cal.dateComponents([.day], from: cal.startOfDay(for: spike.a.date), to: today).day
                let after = scored.filter { $0.a.date > spike.a.date }
                input.easySinceSpike = !after.isEmpty && after.allSatisfy { $0.effort <= 4 }
            }
        }
        // 그날 아침 활력 징후 이상 — 아침 제안과 같은 저장값(MREngineStore.persistedVitalSignal)
        input.vitalSignal = MREngineStore.persistedVitalSignal(asOf: c.activity.date)
        input.lastNightSleepHours = MREngineStore.persistedSleepHours(asOf: c.activity.date)
        // 이지 상한 = 엔진 LT1과 같은 식(관측 최대심박 × 여 0.800 · 남 0.785, Nuuttila 2025) — 아침 "이지는 심박 N 아래"와 같은 값
        input.easyCapHR = TabDigestRhythm.easyCap(hrMax: c.hrMax, isMale: c.isMale)
        // 이번 주(월요일 시작) 지금까지 거리 — 계획된 증량 주 비교용
        input.planWeekKm = c.planWeekKm
        if c.planWeekKm != nil {
            let monday = EffortLoad.mondayStart(of: c.activity.date)
            var weekActs = c.history.filter { $0.type == .running && $0.date >= monday && $0.date <= c.activity.date }
            if !weekActs.contains(where: { $0.id == c.activity.id }) { weekActs.append(c.activity) }
            input.weekKmSoFar = weekActs.map(\.distance).reduce(0, +) / 1000
        }
        input.streakDays = computeRunningStreak(activity: c.activity, history: c.history)
        if let fi = vo2Info(detail: c.detail, age: c.age, isMale: c.isMale), let v = c.detail?.vo2Max {
            input.vo2 = v
            input.vo2AgeDecade = fi.ageDecade
            input.vo2GenderLabel = fi.genderLabel
            input.vo2EightWeeksAgo = vo2EightWeeksAgo(activity: c.activity, history: c.history, raceDetailFn: c.raceDetailFn)
        }
        input.heatDeltaBpm = c.heatHRModel?.delta(c.activity.temperatureC)

        if let info = distanceRankInfo(activity: c.activity, history: c.history) {
            input.distanceRank = info.rank
            input.distanceSampleCount = info.sampleCount
        }
        input.avgHeartRate = c.activity.avgHeartRate
        input.hrSparse = hrRecordIsSparse(splits: c.detail?.splits ?? [], samples: c.hrSamples)
        // 드문드문한 심박이면 후반 진단의 심박 쪽 결론(심박 먼저·함께)도 내지 않는다
        if input.hrSparse, let r = input.lateRun, r.kind == .cardio || r.kind == .combined { input.lateRun = nil }
        // 차트 축 라벨(평활화 최고)과 같은 값 — 원본 최고를 쓰면 카드 안에서 157 vs 159처럼 어긋난다
        input.peakHeartRate = c.hrSamples.count >= 5 ? hrChartSmoothed(c.hrSamples.map(\.bpm)).max().map { Int($0.rounded()) } : nil
        input.temperatureC = c.activity.temperatureC
        // 대회 날은 계획의 끝이다 — 그 주가 테이퍼·회복 주여도 "테이퍼 주인데 고강도"·"이지런 위주로"를 말하지 않는다
        input.planPhase = c.workoutType == .race ? nil : postRacePhase(c) ?? c.planPhase
        input.easyPace = c.easyPaceLookup
        input.plannedPointToday = c.plannedPointToday
        // 이 러닝이 이번 주 계획 강도 훈련으로 세어지는가 — 강도 유형이고, 이번 주(월요일부터) 이 러닝 앞에 강도 유형 러닝이 없다
        // (주차표 "강도 훈련 ✓"와 같은 기준: 가장 이른 강도 유형 러닝)
        if c.planWeekHasPoint, MRPlanPoint.pointWorkoutTypes.contains(c.workoutType) {
            let monday = MRPlanGovernance.weekMonday(of: c.activity.date)
            let earlier = c.history.contains { a in
                a.type == .running && a.id != c.activity.id && a.date >= monday && a.date < c.activity.date
                    && (c.workoutTypeFn?(a.id)).map { MRPlanPoint.pointWorkoutTypes.contains($0) } == true
            }
            input.isPlanWeekPoint = !earlier
        }
        if let r = daysSinceRace(activity: c.activity, history: c.history, workoutTypeFn: c.workoutTypeFn) {
            input.daysSinceRace = r.days
            input.postRaceEasyDays = r.easyDays
        }
        // daysSinceHardRun 계산(과거 최대 28일 스캔)은 loadNext가 실제로 쓸 수 있을 때만 —
        // 회복/테이퍼 주거나 이미 4주 평균 대비 높음·단조·4일+ 연속으로 다음 행동이 정해지면 "충분히 회복" 분기에 도달하지 않는다.
        // (급증 판정은 RunSummary.loadLine과 같이 acuteChronic만 본다 — 최근 7일 증감은 근거 숫자일 뿐)
        let jumped = input.acuteChronic == .high || input.acuteChronic == .veryHigh
        if (input.acuteChronic != nil || input.sevenDayAU != nil),
           !(input.planPhase.map { RunSummary.planEasyPhases.contains($0) } ?? false),
           !jumped, input.loadSentence != .monotony, input.streakDays < 4 {
            input.daysSinceHardRun = daysSinceHardRun(activity: c.activity, history: c.history,
                                                       effortIndex: c.effortIndex,
                                                       workoutTypeFn: c.workoutTypeFn,
                                                       hrZonesFn: c.hrZonesFn)
        }
        // 수면 HRV 추세는 러닝 날짜 기준(오래된 러닝을 열어도 당시 상태). 추세가 있을 때만 14일 고강도를 센다(존 분포 조회 비용).
        if !c.hrvNights.isEmpty, let t = mrHRVTrend(nights: c.hrvNights, asOf: c.activity.date) {
            input.hrvTrend = t
            // 아침 제안과 같은 밤 — 러닝 날짜 키(전날 15시~당일 12시 창)
            input.lastNightHRV = c.hrvNights.last(where: { Calendar.current.isDate($0.date, inSameDayAs: c.activity.date) })?.value
            let h = hardRunsLast14(activity: c.activity, history: c.history,
                                   effortIndex: c.effortIndex, workoutTypeFn: c.workoutTypeFn, hrZonesFn: c.hrZonesFn)
            input.hardRunsLast14 = h.hard
            input.runsLast14 = h.total
        }
        return input
    }
}

/// 부하 계산용 러닝 목록 — 이 러닝 날짜로 끝나는 36일 창(이 러닝 포함). 리듬·퍼포먼스 카드가 **이 함수 하나만** 쓴다.
func effortLoadRuns(activity: Activity, history: [Activity], index: EffortIndex)
    -> (runs: [EffortLoad.Run], acts: [Activity], dayEnd: Date) {
    let cal = Calendar.current
    let dayEnd = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: activity.date)) ?? activity.date
    // 지수 가중 4주 흐름은 84일까지 거슬러 굴린다(EffortLoad.loadRatio) — 90일
    let since = cal.date(byAdding: .day, value: -90, to: activity.date) ?? .distantPast
    var acts = history.filter { $0.date >= since && $0.date < dayEnd }
    // history가 이 러닝을 포함하지 않는 호출부에서도 이 러닝이 창에 들어가야 한다.
    if !acts.contains(where: { $0.id == activity.id }) { acts.append(activity) }
    return (EffortLoad.runs(from: acts, index: index), acts, dayEnd)
}

/// 최근 7일 AU 합계와 그 직전 7일 합계 — 리듬 카드 총평·퍼포먼스 카드 강도 부하가 공유.
/// 강도 기록이 없으면(이 창에 커버된 러닝이 하나도 없으면) nil.
/// `runs`를 이미 만든 호출부는 이 오버로드로 재계산을 피한다.
func sevenDayAU(runs: [EffortLoad.Run], asOf: Date) -> (current: Double, previous: Double)? {
    let w = EffortLoad.lastSevenDays(runs: runs, asOf: asOf)
    guard w.coveredCount > 0 else { return nil }
    let previous = EffortLoad.previousSevenDays(runs: runs, asOf: asOf).total
    return (w.total, previous)
}

func sevenDayAU(activity: Activity, history: [Activity], index: EffortIndex) -> (current: Double, previous: Double)? {
    let runs = effortLoadRuns(activity: activity, history: history, index: index).runs
    return sevenDayAU(runs: runs, asOf: activity.date)
}
