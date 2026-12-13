import Foundation

/// 총평 한 줄 — 색점(톤) + 축 이름 + 짧은 상태어(관찰 사실, 등급어 아님).
/// `evidence`/`next`는 탭하면 펼쳐지는 근거·다음 행동 — 없으면 nil(펼칠 것 없음).
struct RunSummaryLine: Equatable {
    enum Tone: Equatable { case good, neutral }
    let axis: String
    let state: String
    let tone: Tone
    var evidence: String? = nil
    var next: String? = nil
}

/// 총평 입력 — 각 카드가 이미 계산한 결론만 받는다. 없는 축은 nil/빈값 → 줄 생략.
struct RunSummaryInput {
    var form: FormPhase.Result? = nil
    /// 폼 탭과 같은 다리 무거움 판정(TabDigestForm.heavyLegs) — 있으면 러닝폼 줄이 그 사실을 먼저 말한다
    var heavyLegs: (gct: String, cad: String)? = nil
    var distKm: Double = 0
    var typicalKm: Double? = nil
    var workoutType: WorkoutType = .general
    /// 존 id(1~5) → 비율. 합이 1이 아니어도 된다(내부에서 보이는 존만 정규화).
    var zoneFractions: [Int: Double] = [:]
    /// 지난주 대비 증감률 (0.55 = +55%)
    var weekOverWeek: Double? = nil
    var acuteChronic: EffortLoad.RatioLabel? = nil
    /// 어제 기준(asOf −1일) 4주 평균 대비 라벨 — 저장 없는 히스테리시스. 어제 높음이었으면 오늘 유지로 내려와도
    /// "충분히 회복" 대신 "부하가 내려오는 중"을 말한다(창 경계 하루 차이로 결론이 뒤집히는 것 방지).
    var acuteChronicYesterday: EffortLoad.RatioLabel? = nil
    var streakDays: Int = 0
    var vo2: Double? = nil
    var vo2AgeDecade: String = ""
    var vo2GenderLabel: String = ""
    /// 이 러닝의 기온 보정량(bpm). 총평 줄 상태어에는 붙이지 않는다 — 더위는 존 캡션과 근거 줄이 말한다.
    var heatDeltaBpm: Double? = nil
    /// 롱런/LSD 같은 장거리 문맥인가 — 폼 다음 행동 문구가 "다음 롱런은"/"다음 러닝은"을 고를 때 쓴다.
    var isLongDistanceContext: Bool = false
    /// 오늘 강도를 냈는가(계획된 고강도 유형 · Zone 4+ 절반 이상 · 체감강도 7+) — 훈련부하 다음 행동에서
    /// "내일은 이지런이나 휴식" 제안에 쓴다. 급증/단조/4일+연속 경고가 있으면 그쪽이 우선.
    var todayIsHard: Bool = false
    /// 후반 진단(`LateRunDiagnosis`) — 60분 이상 롱런 문맥에서만 채운다. nil이면 '후반' 줄 생략.
    var lateRun: LateRunDiagnosis.Result? = nil

    // MARK: 근거·다음용 — 모두 옵셔널, 없으면 해당 근거·다음 절만 생략

    /// 최근 N회 중 이 거리의 순위(1 = 가장 김)
    var distanceRank: Int? = nil
    var distanceSampleCount: Int? = nil
    var avgHeartRate: Int? = nil
    /// 심박이 드문드문 기록됨(hrRecordIsSparse) — 심박 줄은 판정 없이 그 사실만
    var hrSparse: Bool = false
    /// 이지 상한(LT1, 엔진 관측 최대심박 × 0.785/0.80) — 아침 제안 "이지는 심박 N 아래"와 같은 값. 이지여야 하는 날의 판정이
    /// 존(공식 최대심박) 대신 이 값을 본다 — 평균 138로 이지 상한 139 안이었는데 Zone 3 78%라 "회복 주인데 고강도"가 나왔다(2026-10-28)
    var easyCapHR: Int? = nil
    var peakHeartRate: Int? = nil
    var temperatureC: Double? = nil
    var sevenDayAU: Double? = nil
    /// 지난 4주 흐름(28일 지수 가중 평균, AU/주) — 상태어 "지난 4주 대비"의 기준값. 근거에 숫자로 적는다.
    var fourWeekAvgAU: Double? = nil
    /// 최근 흐름(7일 지수 가중 평균, AU/주) — 상태어 비율의 분자
    var recentWeeklyAU: Double? = nil
    /// 최근 7일 중 부하(AU)가 가장 큰 러닝 — 부하 급증의 원인이 된 날(2026-10-19)
    var spikeRunDate: Date? = nil
    var spikeRunKm: Double? = nil
    /// 그 러닝이 며칠 전인가(오늘 = 0)
    var spikeDaysAgo: Int? = nil
    /// 그 뒤 러닝(오늘 포함)이 모두 쉬운 러닝(체감 강도 4 이하)이었나
    var easySinceSpike: Bool = false
    /// 대회 계획의 이번 주 목표 거리(km)와 이번 주(월요일 시작) 지금까지 거리 — 계획된 증량 주는 계획과 비교한다
    var planWeekKm: Double? = nil
    var weekKmSoFar: Double? = nil
    /// 그날 아침 밤 활력 징후 이상(손목 온도·호흡수) — 있으면 "강도 넣기 좋은 시점"을 말하지 않는다(아침 제안과 같은 사실, 2026-10-20)
    var vitalSignal: MRVitalSignal? = nil
    /// 러닝한 날 아침까지의 밤 잠든 시간(본 수면 세션) — 5시간 미만이면 강도 권유를 막는다(MRIntensityGate.shortSleep)
    var lastNightSleepHours: Double? = nil
    var previousSevenAU: Double? = nil
    var loadSentence: EffortLoad.SentenceKind? = nil
    /// 이 러닝의 체감 강도가 아직 없음 — 7일 합에 오늘이 0으로 들어가 있으므로 높다/가볍다를 말하지 않는다
    var todayEffortMissing: Bool = false
    /// 마지막 고강도(계획된 고강도 유형 또는 체감 강도 7 이상) 러닝으로부터 지난 일수
    var daysSinceHardRun: Int? = nil
    /// 이 러닝 전 마지막 대회로부터 지난 일수 — 거리별 회복 기간 안일 때만(MRRhythmContext.postRaceEasyDays). 그 기간엔 강도 훈련을 권하지 않는다
    var daysSinceRace: Int? = nil
    /// 그 대회의 회복 기간(일) — 10K 7 · 하프 14 · 풀 21
    var postRaceEasyDays: Int? = nil
    /// 이번 주 플랜 단계 원문("회복"/"테이퍼"/…) — 대회 플랜이 있을 때만
    var planPhase: String? = nil
    /// 그날 아침 제안이 포인트 훈련(강도 OK · 빌드업/템포/인터벌/대회 페이스)이었나 — 빌드업·템포·거리주의 "의도한"은 이때만
    var plannedPointToday: Bool = false
    /// 이 러닝이 이번 주 계획 강도 훈련으로 세어진다(주차표 "강도 훈련 ✓") — 테이퍼 주라도 "상한 위·고강도"로 꾸짖지 않는다
    var isPlanWeekPoint: Bool = false
    /// 이지 페이스 조회값 — 있을 때만 다음 이지런 페이스를 숫자로 제안
    var easyPace: MRHRPaceLookup? = nil
    var vo2EightWeeksAgo: Double? = nil
    /// 수면 HRV 7일 vs 4주 추세(러닝 날짜 기준). 없으면 HRV 문장·근거 모두 생략.
    var hrvTrend: MRHRVTrend? = nil
    /// 이 러닝 날의 밤(전날 15시~당일 12시) HRV 중앙값 — 아침 제안이 본 "어젯밤" 값. 근거에 같이 적어 아침·저녁 숫자를 맞춘다.
    var lastNightHRV: Double? = nil
    /// 이 러닝 직전 14일(이 러닝 제외) 고강도 러닝 수 / 러닝 수 — `hrvTrend`가 있을 때만 채운다.
    var hardRunsLast14: Int? = nil
    var runsLast14: Int = 0
    /// 2주 이지 블록 — 고강도 1회 이하이고 러닝 4회 이상
    var isEasyBlock: Bool {
        guard let hard = hardRunsLast14 else { return false }
        return hard <= RunSummary.easyBlockMaxHard && runsLast14 >= RunSummary.easyBlockMinRuns
    }
}

/// 총평 규칙. 축 순서 고정: 러닝폼 → 거리 적응 → 심박 → 후반 → 훈련부하 → 유산소.
/// 상태어는 관찰 사실만. 톤은 초록(good)·노랑(neutral) 둘.
/// 각 줄의 `evidence`(왜 이 말이 나왔나)·`next`(그래서 뭘 하나)도 여기서 함께 채운다.
enum RunSummary {
    static let distanceRatioMin = 1.30
    /// 이지 의도 유형에서 Zone 3 이상 비율이 이 이상이면 "기준 높음"
    static let easyHighZoneFrac = 0.50
    /// 유지(.steady)일 때 "충분히 회복" 문장을 허용하는 최근 7일 증감 상한 — 이 이상 늘었으면 아직 회복 국면이 아니다.
    static let restedWeekOverWeekMax = 0.15
    /// 존 캡션 더위 보정 표기 임계값(bpm) — 존 캡션·근거 줄이 공유해서 쓴다. 총평 상태어에는 붙이지 않는다.
    static let heatNoteMinBpm = 5.0
    /// 심박 근거 줄에서 "(더위 +N)"을 붙이는 문턱(bpm) — 문장 단위 "기온 감안" 임계값과 같다.
    static let heatEvidenceMinBpm = MRHeatHRModel.explainThresholdBpm
    static let vo2Bounds: [Double] = [15, 26, 33, 41, 57]
    /// VO2max 8주 전 대비 근거 절을 붙이는 최소 변화폭 — 이보다 작으면 잡음으로 보고 생략
    static let vo2DeltaEvidenceMin = 0.05
    /// 2주 이지 블록 판정 — 14일 고강도 최대 1회 · 러닝 최소 4회
    static let easyBlockMaxHard = 1
    static let easyBlockMinRuns = 4
    // 거리주(레이스페이스 장거리)는 빠른 게 정의라 이지 의도로 판정하지 않는다
    static let easyIntentTypes: Set<WorkoutType> = [.easy, .longRun, .lsd]
    /// 오늘 거리가 계획의 일부인 유형 — 거리 적응 줄이 증량 규칙을 말하지 않는다.
    static let plannedLongRunTypes: Set<WorkoutType> = [.longRun, .lsd, .distanceRun, .race]
    /// 대회 훈련 계획상 강도를 낮추는 주 — 이 주에는 계획된 고강도 유형이라도 고강도가 계획 이탈이다.
    /// 테이퍼 주에 대회를 이미 뛴 뒤(`RunSummaryBuilder.postRacePhase`) — 계획표에는 없는 내부 단계. 문구는 "대회를 마친 주".
    static let postRacePhase = "대회 후"
    static let planEasyPhases: Set<String> = ["회복", "테이퍼", postRacePhase]

    /// VO2max 등급 — 리듬 카드 게이지 캡션과 같은 경계.
    static func vo2Level(_ vo2: Double) -> (index: Int, name: String) {
        let L = AppLanguage.shared
        let names = [L.s("낮음", "Low", ja: "低い"), L.s("평균 이하", "Below avg", ja: "平均以下"), L.s("평균 이상", "Above avg", ja: "平均以上"), L.s("높음", "High", ja: "高い")]
        var idx = vo2Bounds.count - 2
        for i in 0..<(vo2Bounds.count - 1) where vo2 < vo2Bounds[i + 1] { idx = i; break }
        return (idx, names[idx])
    }

    static func lines(_ i: RunSummaryInput) -> [RunSummaryLine] {
        [formLine(i), distanceLine(i), heartRateLine(i), lateLine(i), loadLine(i), aerobicLine(i)].compactMap { $0 }
    }

    /// '후반' 줄 축 이름 — 요약(TabDigestRhythm)이 이 줄을 찾을 때도 쓴다
    static var lateAxisLabel: String { AppLanguage.shared.s("후반", "Late run", ja: "後半") }

    /// 후반 — 무엇이 먼저 무너졌나(다리·심박·에너지·둘 다) 또는 끝까지 유지. 유지만 초록.
    private static func lateLine(_ i: RunSummaryInput) -> RunSummaryLine? {
        guard let r = i.lateRun else { return nil }
        var line = RunSummaryLine(axis: lateAxisLabel,
                                  state: LateRunDiagnosis.state(r),
                                  tone: r.kind == .held ? .good : .neutral)
        line.evidence = LateRunDiagnosis.evidence(r, heatDeltaBpm: i.heatDeltaBpm)
        // 피로가 쌓인 날(4주 평균 대비 높음·4일↑ 연속·회복/테이퍼 주) — 영상 요지대로 피로 누적이면 후반이 무거운 게 자연스럽다.
        // 무너졌으면 원인 처방 대신 "회복 뒤 롱런에서 다시", 유지였으면 가속 권유를 하지 않는다(훈련부하 줄의 회복 권유와 충돌).
        // 거리주는 이미 목표 페이스 근처로 달린 날이라 유지여도 가속 권유를 하지 않는다.
        // 롱런 거리가 아니면 "다음 롱런은" 대신 "다음 러닝은" — 폼 줄과 같은 판정
        let isLong = i.isLongDistanceContext || distanceLineApplies(i)
        // 초반이 중반보다 10초/km↑ 느렸으면 이미 편하게 시작한 러닝 — "초반을 더 편하게"를 권하지 않는다(2026-11-11: 6'55" 출발)
        let startedEasy: Bool = i.form.map { $0.phases.early.paceSecPerKm - $0.phases.mid.paceSecPerKm >= FormPhase.paceDeltaSec } ?? false
        let fatigued = i.acuteChronic == .high || i.acuteChronic == .veryHigh || i.streakDays >= 4
            || i.planPhase.map { planEasyPhases.contains($0) } == true
        if i.workoutType != .race, fatigued || i.workoutType == .distanceRun {
            line.next = r.kind == .held ? nil
                : (fatigued ? AppLanguage.shared.s("피로가 쌓인 상태에서 뛴 러닝입니다. 후반 판단은 회복한 뒤 롱런에서 다시 보세요.",
                                                    "This run came on accumulated fatigue — judge your late-run durability again on a long run after recovery.", ja: "疲労がたまった状態で走ったランです。後半の判断は回復した後のロング走で改めて見てください。")
                            : LateRunDiagnosis.next(r, heatDeltaBpm: i.heatDeltaBpm, isLongRun: isLong, startedEasy: startedEasy))
        } else {
            line.next = LateRunDiagnosis.next(r, heatDeltaBpm: i.heatDeltaBpm, isRace: i.workoutType == .race, isLongRun: isLong,
                                              startedEasy: startedEasy)
        }
        return line
    }

    // MARK: 축별 규칙

    private static func formLine(_ i: RunSummaryInput) -> RunSummaryLine? {
        let L = AppLanguage.shared
        // 초·중·말 단계를 못 나눈 짧은 러닝(4km 이지런 등)이어도 다리 무거움 판정은 있다 — 폼 탭이 주황인데 총평에서
        // 러닝폼 줄이 통째로 빠졌다(2026-11-13)
        guard let f = i.form else {
            guard let h = i.heavyLegs else { return nil }
            var line = RunSummaryLine(axis: L.s("러닝폼", "Form", ja: "ランニングフォーム"),
                                      state: L.s("다리 무거운 날 패턴", "Heavy-legs pattern", ja: "脚が重い日のパターン"), tone: .neutral)
            line.evidence = L.s("같은 페이스 평소보다 지면접촉 \(h.gct)ms로 길고 케이던스 \(h.cad)spm으로 낮음",
                                "contact \(h.gct) ms (longer) and cadence \(h.cad) spm (lower) than usual at this pace",
                                ja: "同じペースの普段より接地\(h.gct)msと長く、ケイデンス\(h.cad)spmと低い")
            return line
        }
        // 러닝 전체가 평소 폼과 달랐으면(다리 무거움) 그게 먼저 — 후반 변화만 말하면 폼 탭과 색·말이 갈린다(2026-11-10)
        let heavy = i.heavyLegs
        var line = RunSummaryLine(axis: L.s("러닝폼", "Form", ja: "ランニングフォーム"),
                                  state: heavy == nil ? FormPhase.shortState(f) : L.s("다리 무거운 날 패턴", "Heavy-legs pattern", ja: "脚が重い日のパターン"),
                                  tone: heavy == nil && (f.isHeld || f.isSoftCadenceOnly || f.isHRPaced) ? .good : .neutral)
        line.evidence = formEvidence(f)
        if let h = heavy {
            // 폼 탭 문장과 같은 표현("지면접촉이 281ms로 길고 케이던스가 172spm으로 낮았습니다") — 281은 값이지 차이가 아니다
            let whole = L.s("같은 페이스 평소보다 지면접촉 \(h.gct)ms로 길고 케이던스 \(h.cad)spm으로 낮음",
                            "contact \(h.gct) ms (longer) and cadence \(h.cad) spm (lower) than usual at this pace",
                            ja: "同じペースの普段より接地\(h.gct)msと長く、ケイデンス\(h.cad)spmと低い")
            line.evidence = [whole, line.evidence].compactMap { $0 }.joined(separator: " · ")
        }
        // 거리 적응 줄이 뜨는 러닝(평소 1.3배↑)도 롱런으로 부른다 — 두 줄의 호칭이 어긋나지 않게
        line.next = formNext(f, isLongDistanceContext: i.isLongDistanceContext || distanceLineApplies(i))
        return line
    }

    /// 모르는 지표는 말하지 않는다 — 값이 있어도 판정 신호가 `.unknown`(기준선 없음)이면 그 절은 생략.
    private static func formEvidence(_ f: FormPhase.Result) -> String? {
        let L = AppLanguage.shared
        let late = f.phases.late
        let sig = f.signals.late
        let lateKm = Int((f.totalKm - f.lateStartKm).rounded())
        var pieces: [String] = []

        // 이지런 후반 심박을 지키며 늦춤 — 페이스·심박 두 숫자가 근거(2026-12-13)
        if let hp = f.hrPaced, f.isHRPaced {
            let mid = f.phases.mid
            return L.s("페이스 \(mrFormatPace(mid.paceSecPerKm))→\(mrFormatPace(late.paceSecPerKm)) · 심박 \(hp.midHR)→\(hp.lateHR)",
                       "pace \(mrFormatPace(mid.paceSecPerKm))→\(mrFormatPace(late.paceSecPerKm)) · HR \(hp.midHR)→\(hp.lateHR)",
                       ja: "ペース \(mrFormatPace(mid.paceSecPerKm))→\(mrFormatPace(late.paceSecPerKm)) · 心拍 \(hp.midHR)→\(hp.lateHR)")
        }
        if f.isFaded {
            let mid = f.phases.mid
            pieces.append(L.s("페이스 \(mrFormatPace(mid.paceSecPerKm))→\(mrFormatPace(late.paceSecPerKm))",
                              "pace \(mrFormatPace(mid.paceSecPerKm))→\(mrFormatPace(late.paceSecPerKm))", ja: "ペース \(mrFormatPace(mid.paceSecPerKm))→\(mrFormatPace(late.paceSecPerKm))"))
            pieces += FormPhase.fadedWorsenedPieces(f).map { L.s($0.ko, $0.en) }
            return pieces.joined(separator: " · ")
        }

        if let cad = late.cadence, sig.cadence != .unknown {
            let held: Bool
            switch sig.cadence {
            case .inRange, .above: held = true
            default: held = false   // .below
            }
            let n = Int(cad.rounded())
            pieces.append(L.s(held ? "케이던스 \(n) 유지" : "케이던스 \(n) 내려감",
                              held ? "cadence held at \(n)" : "cadence dropped to \(n)",
                              ja: held ? "ケイデンス\(n)を維持" : "ケイデンス\(n)に低下"))
        }
        // 범위 밖이면 비교한 범위를 숫자로 — 말기 페이스 기준 **평소** 범위라 상세 타일(이번 러닝 최저~최고)과 다르다
        if let sl = late.stride, sig.stride != .unknown {
            let s = String(format: "%.2f", sl)
            switch sig.stride {
            case .inRange:
                pieces.append(L.s("보폭 \(s) 평소 범위 안", "stride \(s) within usual range", ja: "ストライド\(s) 普段の範囲内"))
            case .above:
                let r = f.lateStrideRange.map { String(format: "(%.2f~%.2f)", $0.lowerBound, $0.upperBound) } ?? ""
                pieces.append(L.s("보폭 \(s) 평소 범위\(r) 위", "stride \(s) above usual range\(r.isEmpty ? "" : " " + r)", ja: "ストライド\(s) 普段の範囲\(r)より上"))
            case .below:
                let r = f.lateStrideRange.map { String(format: "(%.2f~%.2f)", $0.lowerBound, $0.upperBound) } ?? ""
                pieces.append(L.s("보폭 \(s) 평소 범위\(r) 아래", "stride \(s) below usual range\(r.isEmpty ? "" : " " + r)", ja: "ストライド\(s) 普段の範囲\(r)より下"))
            case .unknown:
                break
            }
        }
        if let gct = late.groundContact, sig.groundContact != .unknown {
            let inRange = sig.groundContact != .above
            let n = Int(gct.rounded())
            let r = inRange ? "" : (f.lateGroundContactRange.map { "(\(Int($0.lowerBound))~\(Int($0.upperBound)))" } ?? "")
            pieces.append(L.s(inRange ? "지면접촉 \(n) 평소 범위 안" : "지면접촉 \(n) 평소 범위\(r) 위",
                              inRange ? "ground contact \(n) within usual range" : "ground contact \(n) above usual range\(r.isEmpty ? "" : " " + r)",
                              ja: inRange ? "接地時間\(n) 普段の範囲内" : "接地時間\(n) 普段の範囲\(r)より上"))
        }
        guard !pieces.isEmpty else { return nil }
        // 값은 모두 마지막 구간 것이다 — 상세 타일(러닝 전체 평균)과 숫자가 다른 까닭을 맨 앞에 한 번 밝힌다.
        // 예전엔 보폭에만 "마지막 2km"가 붙어 케이던스·지면접촉이 전체 평균처럼 읽혔다(173 vs 175).
        let joined = pieces.joined(separator: " · ")
        // "(오르막)"은 붙이지 않는다 — 사용자가 체감과 맞다고 한 "마지막 2km 살짝 무거워짐"을 지형 탓으로 흐리게 읽혀서(2026-10-17 사용자 결정)
        return L.s("마지막 \(lateKm)km \(joined)", "Last \(lateKm) km: \(joined)", ja: "最後の\(lateKm)km \(joined)")
    }

    /// `.heavier`는 피로 방향으로 처음 벗어난 지표(순서 고정: 케이던스 → 보폭 → 접지)만 짚어 다음 행동을 준다 —
    /// 안 무너진 지표까지 지켜보라고 하면 산만해진다.
    private static func formNext(_ f: FormPhase.Result, isLongDistanceContext: Bool) -> String? {
        let L = AppLanguage.shared
        let prefixKo = isLongDistanceContext ? "다음 롱런은 같은 거리에서 " : "다음 러닝은 같은 거리에서 "
        let prefixEn = isLongDistanceContext
            ? "Keep the distance the same on your next long run and "
            : "Keep the distance the same on your next run and "
        let prefixJa = isLongDistanceContext ? "次のロング走は同じ距離で" : "次のランは同じ距離で"
        switch f.late {
        case .held:
            return nil
        case .heavier(let metrics):
            if f.isSoftCadenceOnly { return nil }
            switch metrics.first {
            case .cadence:
                return L.s(prefixKo + "후반 케이던스만 지켜보세요.", prefixEn + "watch your late-run cadence.", ja: prefixJa + "後半のケイデンスだけ見てください。")
            case .groundContact:
                return L.s(prefixKo + "후반 지면접촉만 지켜보세요.", prefixEn + "watch your late-run ground contact.", ja: prefixJa + "後半の接地時間だけ見てください。")
            default: // .stride, .verticalOsc, 또는 비어 있을 때(이론상 없음)의 안전한 기본값
                return L.s(prefixKo + "후반 보폭만 지켜보세요.", prefixEn + "watch your late-run stride.", ja: prefixJa + "後半のストライドだけ見てください。")
            }
        case .cadenceDefended:
            return L.s(prefixKo + "후반 보폭만 지켜보세요.", prefixEn + "watch your late-run stride.", ja: prefixJa + "後半のストライドだけ見てください。")
        case .bouncier:
            return L.s(prefixKo + "후반 위아래 움직임만 지켜보세요.", prefixEn + "watch your late-run vertical motion.", ja: prefixJa + "後半の上下動だけ見てください。")
        case .hrPaced:
            return nil
        case .faded:
            // 붕괴는 후반이 아니라 중반 페이싱이 원인 — 거리·유형과 무관하게 같은 조언
            return L.s("다음엔 중반을 \(FormPhase.fadeMidStartEaseSec)초/km 늦게 시작해 보세요.",
                      "Next time, start the middle stretch about \(FormPhase.fadeMidStartEaseSec) s/km slower.", ja: "次は中盤を\(FormPhase.fadeMidStartEaseSec)秒/km遅く始めてみてください。")
        }
    }

    /// 거리 적응 줄이 뜨는 조건 — 심박 줄의 "장거리라 그렇다" 다음 문구를 생략할지 판단할 때도 같이 쓴다
    /// (거리 줄이 이미 그 말을 했으면 심박 줄이 중복해서 말하지 않는다).
    private static func distanceLineApplies(_ i: RunSummaryInput) -> Bool {
        guard let t = i.typicalKm, t > 0 else { return false }
        return i.distKm >= t * distanceRatioMin
    }

    private static func distanceLine(_ i: RunSummaryInput) -> RunSummaryLine? {
        guard distanceLineApplies(i), let t = i.typicalKm, t > 0 else { return nil }
        let L = AppLanguage.shared
        let ratio = String(format: "%.1f", i.distKm / t)
        let axis = L.s("거리 적응", "Distance", ja: "距離への適応")

        let typicalStr = String(format: "%.1f", t)
        var evidence = L.s("평소 \(typicalStr)km", "usual \(typicalStr) km", ja: "普段 \(typicalStr)km")
        if let rank = i.distanceRank, let n = i.distanceSampleCount {
            if rank == 1 {
                evidence += L.s(" · 최근 \(n)회 중 가장 긴 거리", " · longest of the last \(n)", ja: " · 直近\(n)回で最長の距離")
            } else if rank <= 3 {
                evidence += L.s(" · 최근 \(n)회 중 \(rank)번째로 긴 거리", " · #\(rank) longest of the last \(n)", ja: " · 直近\(n)回で\(rank)番目に長い距離")
            }
        }
        // 다음 롱런 거리를 정하는 주체가 둘이면 지시가 충돌한다.
        // 대회 플랜 > 계획된 롱런 유형 > (둘 다 없을 때만) 일반 증량 규칙 순으로 고른다.
        let next: String
        if i.planPhase == postRacePhase {
            next = L.s("대회를 마친 주입니다. 거리를 더 늘리지 말고 회복하세요.",
                      "Your race is done this week — hold the distance and recover.", ja: "レースを終えた週です。距離をこれ以上伸ばさず、回復してください。")
        } else if let phase = i.planPhase {
            next = planEasyPhases.contains(phase)
                ? L.s("대회 훈련 계획상 \(phase) 주입니다. 거리를 더 늘리지 말고 계획대로 가세요.",
                      "Your race plan has this as an easy week — hold the distance and stick to the plan.", ja: "レース計画では軽めの週です。距離をこれ以上伸ばさず、計画どおりに進めてください。")
                : L.s("대회 훈련 계획상 \(phase) 주의 러닝입니다. 다음 롱런 거리는 계획을 따르세요.",
                      "This run is part of your race plan — follow the plan for your next long run.", ja: "レース計画の中のランです。次のロング走の距離は計画に従ってください。")
        } else if plannedLongRunTypes.contains(i.workoutType) {
            // 오늘 거리는 의도한 것이라 증량 경고가 아니라 회복이 다음 행동이다
            next = L.s("계획한 거리를 채운 러닝입니다. 다음 1~2일은 이지런이나 휴식으로 회복하세요.",
                      "You covered the distance you set out to — take the next day or two easy, or rest.", ja: "予定した距離を走りきったランです。次の1~2日はイージーランか休養で回復してください。")
        } else {
            next = L.s("이 거리는 2~3주 유지한 뒤 늘리세요. 롱런은 한 번에 평소의 1.3배 안에서.",
                      "Hold this distance for 2–3 weeks before increasing. Keep long runs within 1.3× your usual, one step at a time.", ja: "この距離は2~3週間維持してから伸ばしてください。ロング走は一度に普段の1.3倍以内で。")
        }

        var line: RunSummaryLine
        if let f = i.form {
            line = f.isHeld
                ? RunSummaryLine(axis: axis, state: L.s("평소 \(ratio)배, 범위 안", "\(ratio)× usual, form in range", ja: "普段の\(ratio)倍、範囲内"), tone: .good)
                : RunSummaryLine(axis: axis, state: L.s("평소 \(ratio)배", "\(ratio)× usual", ja: "普段の\(ratio)倍"), tone: .neutral)
        } else {
            line = RunSummaryLine(axis: axis, state: L.s("평소 \(ratio)배", "\(ratio)× usual", ja: "普段の\(ratio)倍"), tone: .good)
        }
        line.evidence = evidence
        line.next = next
        return line
    }

    private static func heartRateLine(_ i: RunSummaryInput) -> RunSummaryLine? {
        let visible = i.zoneFractions.filter { $0.value > 0.01 }
        let total = visible.values.reduce(0, +)
        guard total > 0 else { return nil }
        let L = AppLanguage.shared
        // 드문드문한 심박 기록 — 존 비율·전후반이 몇 개 값으로 정해진다. 판정 없이 사실만(2026-12-02)
        if i.hrSparse {
            var line = RunSummaryLine(axis: L.s("심박", "Heart rate", ja: "心拍"),
                                      state: L.s("기록이 드문드문해 판정 안 함", "Sparse record · no verdict", ja: "記録がまばらで判定なし"),
                                      tone: .neutral)
            line.evidence = L.s("기록 간격이 길어 구간별 심박이 비어 있습니다", "Long gaps between readings left some splits without heart rate",
                                ja: "記録間隔が長く、区間ごとの心拍が抜けています")
            return line
        }
        func frac(_ z: Int) -> Double { (visible[z] ?? 0) / total }
        let axis = L.s("심박", "Heart rate", ja: "心拍")

        // 동률이면 높은 존이 이긴다(결정적 타이브레이크) — 근거 줄의 "Zone N"과 상태어 판정이 같은 규칙을 쓴다.
        // Zone 4+5 합이 가장 큰 존 이상(35%↑)이면 고강도로 본다 — 도넛 캡션과 같은 FormNarrative.verdictZone
        guard let verdict = FormNarrative.verdictZone(fractions: visible) else { return nil }
        let dom = verdict.zone
        let domPct = Int((verdict.frac * 100).rounded())

        // "Zone N X%"·"· T°C"는 로케일과 무관 — L.s 없이 그대로 쓴다(no-op 래핑 금지)
        var evidence = verdict.isHighCombined ? "Zone 4·5 \(domPct)%" : "Zone \(dom) \(domPct)%"
        if let avg = i.avgHeartRate {
            evidence += L.s(" · 평균 \(avg)", " · avg \(avg)", ja: " · 平均 \(avg)")
            // 러닝 전체 최고 심박 — "후반"이 아니라 실측 최고치 그 자체를 말한다
            if let peak = i.peakHeartRate, peak > avg {
                evidence += L.s(" · 최고 \(peak)", " · peak \(peak)", ja: " · 最高 \(peak)")
            }
        }
        if let t = i.temperatureC {
            let tInt = Int(t.rounded())
            var piece = " · \(tInt)°C"
            if let heat = i.heatDeltaBpm, heat >= heatEvidenceMinBpm {
                let n = Int(heat.rounded())
                piece += L.s("(더위 +\(n))", " (heat +\(n))", ja: "(暑さ +\(n))")
            }
            evidence += piece
        }

        var isEasyHighBranch = false
        /// 대회 훈련 계획상 강도를 낮추는 주인데 고강도로 뛴 경우 — 그 단계 이름
        var planDeviationPhase: String? = nil
        /// 이번 주 계획 강도 훈련을 한 러닝(테이퍼 주 등) — 다음 행동만 따로
        var planPointDone = false
        var line: RunSummaryLine

        if frac(2) >= 0.60 {
            line = RunSummaryLine(axis: axis, state: L.s("Zone 2 중심", "Mostly Zone 2", ja: "ゾーン2中心"), tone: .good)
        } else {
            let high3 = frac(3) + frac(4) + frac(5)
            let pct = Int((high3 * 100).rounded())
            // 이지 상한 안이면(아침 제안과 같은 기준) 존 비율이 높아도 고강도가 아니다
            let underCap: (hr: Int, cap: Int)? = {
                guard let hr = i.avgHeartRate, let cap = i.easyCapHR, hr <= cap else { return nil }
                return (hr, cap)
            }()
            if i.workoutType != .race, let phase = i.planPhase, planEasyPhases.contains(phase), high3 >= easyHighZoneFrac,
               i.isPlanWeekPoint {
                // 계획에 있던 강도 훈련을 한 러닝 — 주차표는 "강도 훈련 ✓"인데 총평이 "테이퍼 주인데 이지 상한 위 · 돌아가세요"로
                // 계획을 어긴 것처럼 말했다(2026-11-02). 사실만: 그 주 강도 훈련 · 평균 심박
                planPointDone = true
                let hrPart = i.avgHeartRate.map { L.s(" · 평균 \($0)", " · avg \($0)", ja: " · 平均\($0)") } ?? ""
                line = RunSummaryLine(axis: axis,
                                      state: L.s("\(phase) 주 강도 훈련", "This week's planned hard session", ja: "\(phase)週の強度練習") + hrPart,
                                      tone: .good)
            } else if i.workoutType != .race, let phase = i.planPhase, planEasyPhases.contains(phase), high3 >= easyHighZoneFrac,
               let u = underCap {
                line = RunSummaryLine(axis: axis,
                                      state: L.s("\(phase == postRacePhase ? "대회를 마친" : phase) 주 · 평균 심박 \(u.hr)로 이지 상한(\(u.cap)) \(u.hr < u.cap ? "아래" : "안")",
                                                 "Easy week · avg HR \(u.hr), under your easy cap (\(u.cap))", ja: "軽めの週 · 平均心拍\(u.hr)でイージー上限(\(u.cap))未満"),
                                      tone: .good)
            } else if easyIntentTypes.contains(i.workoutType), high3 >= easyHighZoneFrac, let u = underCap {
                let label = i.workoutType.koreanLabel
                line = RunSummaryLine(axis: axis,
                                      state: L.s("\(label) · 평균 심박 \(u.hr)로 이지 상한(\(u.cap)) \(u.hr < u.cap ? "아래" : "안")", "\(label) · avg HR \(u.hr), under your easy cap (\(u.cap))",
                                                 ja: "\(label) · 平均心拍\(u.hr)でイージー上限(\(u.cap))未満"),
                                      tone: .good)
            } else if i.workoutType != .race, let phase = i.planPhase, planEasyPhases.contains(phase), high3 >= easyHighZoneFrac {
                // 유형이 '계획된 고강도'여도 플랜이 우선한다 — 회복·테이퍼 주의 고강도는 계획대로가 아니다
                planDeviationPhase = phase
                let ph = phase == postRacePhase ? "대회를 마친" : phase
                // 이지 상한을 알면 존 비율 대신 상한과의 차이 — 상한을 2bpm 넘은 러닝을 "고강도 · Zone 3 이상 91%"라 부르면
                // 같은 화면 도넛 "유산소 구간"과 부딪히고 아침 숫자(139 아래)와도 갈렸다(2026-10-30)
                if let hr = i.avgHeartRate, let cap = i.easyCapHR {
                    line = RunSummaryLine(axis: axis,
                                          state: L.s("\(ph) 주인데 이지 상한 위 · 평균 \(hr)(상한 \(cap))",
                                                     "Above your easy cap in an easy week · avg \(hr) (cap \(cap))", ja: "軽めの週なのにイージー上限超え · 平均\(hr)(上限\(cap))"),
                                          tone: .neutral)
                } else {
                    line = RunSummaryLine(axis: axis,
                                          state: L.s("\(ph) 주인데 고강도 · Zone 3 이상 \(pct)%",
                                                     "High intensity in an easy week · \(pct)% in Zone 3+", ja: "軽めの週なのに高強度 · ゾーン3以上\(pct)%"),
                                          tone: .neutral)
                }
            } else if easyIntentTypes.contains(i.workoutType), high3 >= easyHighZoneFrac {
                isEasyHighBranch = true
                let label = i.workoutType.koreanLabel
                if let hr = i.avgHeartRate, let cap = i.easyCapHR {
                    line = RunSummaryLine(axis: axis,
                                          state: L.s("\(label) 기준 높음 · 평균 \(hr)(이지 상한 \(cap))", "High for \(label) · avg \(hr) (easy cap \(cap))",
                                                     ja: "\(label)としては高い · 平均\(hr)(イージー上限\(cap))"),
                                          tone: .neutral)
                } else {
                    line = RunSummaryLine(axis: axis,
                                          state: L.s("\(label) 기준 높음 · Zone 3 이상 \(pct)%", "High for \(label) · \(pct)% in Zone 3+", ja: "\(label)としては高い · ゾーン3以上\(pct)%"),
                                          tone: .neutral)
                }
            } else {
                switch dom {
                case 1: line = RunSummaryLine(axis: axis, state: L.s("가벼운 회복 강도", "Light recovery", ja: "軽い回復強度"), tone: .good)
                case 2: line = RunSummaryLine(axis: axis, state: L.s("Zone 2 중심", "Mostly Zone 2", ja: "ゾーン2中心"), tone: .good)
                case 3:
                    if i.workoutType == .interval {
                        // 인터벌은 평균 존이 회복 구간에 깎여 나가므로 Zone 3 우세만으로도 의도한 고강도로 본다
                        line = RunSummaryLine(axis: axis, state: L.s("의도한 고강도", "Intended high intensity", ja: "意図した高強度"), tone: .good)
                    } else if FormNarrative.isPlannedHighIntensity(i.workoutType) {
                        // 빌드업·템포·거리주는 페이스 모양으로 붙인 분류라 의도까지는 모른다 — "천천히 뛰었는데" 빌드업으로
                        // 분류된 날 "의도한"이 사용자 체감과 정면으로 부딪혔다(2026-10-20). 아침에 포인트를 제안받은 날만 "의도한".
                        let z3 = Int((frac(3) * 100).rounded())
                        line = RunSummaryLine(axis: axis, state: (i.workoutType == .race || i.plannedPointToday)
                                              ? L.s("의도한 강도 · Zone 3 \(z3)%", "Intended effort · \(z3)% in Zone 3", ja: "意図した強度 · ゾーン3 \(z3)%")
                                              : L.s("유산소 구간 · Zone 3 \(z3)%", "Aerobic zone · \(z3)% in Zone 3", ja: "有酸素域 · ゾーン3 \(z3)%"),
                                              tone: .good)
                    } else {
                        line = RunSummaryLine(axis: axis, state: L.s("유산소 구간에 머묾", "Stayed in aerobic zone", ja: "有酸素域にとどまった"), tone: .neutral)
                    }
                default:
                    // 고강도 판정 근거는 리듬 탭·도넛과 같은 Zone 4~5 합(verdictZone) — "Zone 3 이상 83%"는 같은 러닝의
                    // 리듬 탭 "Zone 4~5 56%"와 숫자가 갈렸다(2026-11-11)
                    let z45 = Int(((frac(4) + frac(5)) * 100).rounded())
                    // "의도한"은 의도가 분명한 인터벌·대회, 아침에 포인트를 제안받은 날만 — 그 밖 빌드업·템포·거리주는 존 사실만(2026-10-20)
                    line = (i.workoutType == .interval || i.workoutType == .race
                            || (i.plannedPointToday && FormNarrative.isPlannedHighIntensity(i.workoutType)))
                        ? RunSummaryLine(axis: axis, state: L.s("의도한 고강도", "Intended high intensity", ja: "意図した高強度"), tone: .good)
                        : FormNarrative.isPlannedHighIntensity(i.workoutType)
                        ? RunSummaryLine(axis: axis,
                                         state: L.s("고강도 구간 · Zone 4~5 \(z45)%", "High intensity · \(z45)% in Zone 4–5", ja: "高強度域 · ゾーン4~5 \(z45)%"),
                                         tone: .good)
                        : RunSummaryLine(axis: axis,
                                         state: L.s("고강도 구간이 많음 · Zone 4~5 \(z45)%", "Mostly high intensity · \(z45)% in Zone 4–5", ja: "高強度域が多い · ゾーン4~5 \(z45)%"),
                                         tone: .neutral)
                }
            }
        }

        var next: String? = nil
        if planPointDone {
            next = L.s("이번 주 강도 훈련은 했습니다. 남은 날은 이지런과 롱런으로 가세요.",
                       "This week's hard session is done. Keep the rest of the week to easy runs and the long run.",
                       ja: "今週の強度練習は済みました。残りの日はイージーランとロング走にしてください。")
        } else if planDeviationPhase == postRacePhase {
            next = L.s("대회를 마친 주는 회복하는 기간입니다. 다음 러닝은 이지런으로 돌아가세요.",
                      "The week after a race is for recovery — make your next run an easy one.", ja: "レースを終えた週は回復の期間です。次のランはイージーランに戻してください。")
        } else if let phase = planDeviationPhase {
            next = L.s("\(phase) 주는 다음 고강도를 받아낼 몸을 만드는 기간입니다. 다음 러닝은 이지런으로 돌아가세요.",
                      "An easy week is what makes the next hard block land — make your next run an easy one.", ja: "軽めの週は次の高強度を受け止める体をつくる期間です。次のランはイージーランに戻してください。")
        } else if isEasyHighBranch {
            if let pace = i.easyPace {
                next = L.s("다음 이지런은 Zone 2 상단, \(mrFormatPace(pace.paceSec)) 정도로 가 보세요.",
                          "On your next easy run, aim for the top of Zone 2 — around \(mrFormatPace(pace.paceSec)).", ja: "次のイージーランはゾーン2の上限、\(mrFormatPace(pace.paceSec))ほどで走ってみてください。")
            } else {
                next = L.s("다음 이지런은 Zone 2 상단으로 가 보세요.", "On your next easy run, aim for the top of Zone 2.", ja: "次のイージーランはゾーン2の上限で走ってみてください。")
            }
        }

        // 이 줄이 뜬 까닭(대회 훈련 계획 단계)은 상태어가 아니라 근거 맨 앞에서 말한다 — 상태어는 짧게 유지
        if planDeviationPhase == postRacePhase {
            evidence = L.s("대회를 마친 주 · \(evidence)", "Race done this week · \(evidence)", ja: "レースを終えた週 · \(evidence)")
        } else if let phase = planDeviationPhase {
            evidence = L.s("대회 훈련 계획상 \(phase) 주 · \(evidence)",
                          "Race-plan easy week · \(evidence)", ja: "レース計画で軽めの週 · \(evidence)")
        }
        line.evidence = evidence
        line.next = next
        return line
    }

    private static func loadLine(_ i: RunSummaryInput) -> RunSummaryLine? {
        let L = AppLanguage.shared
        let axis = L.s("훈련부하", "Training load", ja: "練習負荷")
        let evidence = loadEvidence(i)

        guard i.weekOverWeek != nil || i.acuteChronic != nil else {
            // 부하 데이터가 없어도 연속일 자체는 보여준다
            guard i.streakDays >= 3 else { return nil }
            // 연속 4일 이상이면 회복을 권하는 next와 어긋나지 않도록 tone을 중립으로 낮춘다(계획상 회복·테이퍼 주는 제외)
            let tone: RunSummaryLine.Tone = (i.streakDays >= 4 && !planEasyWeek(i)) ? .neutral : .good
            var line = RunSummaryLine(axis: axis, state: L.s("\(i.streakDays)일 연속", "\(i.streakDays) days in a row", ja: "\(i.streakDays)日連続"), tone: tone)
            line.evidence = evidence
            line.next = loadNext(i, jumped: false)
            return line
        }
        // 상태어는 4주 평균 대비(acuteChronic)로만 정한다. 최근 7일 대 직전 7일 증감(weekOverWeek)은 창 경계에 걸린
        // 고강도 하루가 빠지는 것만으로 하루 사이 +62% → +23%로 뒤집히므로 결론에 쓰지 않고 근거 줄에 숫자로만 적는다.
        let jumped = i.acuteChronic == .high || i.acuteChronic == .veryHigh

        var state: String
        var tone: RunSummaryLine.Tone
        switch i.acuteChronic {
        case .veryHigh:
            state = L.s("지난 4주 대비 크게 높음", "Well above last 4 wks", ja: "直近4週より大きく高い")
            tone = .neutral
        case .high:
            state = L.s("지난 4주 대비 높음", "Above last 4 wks", ja: "直近4週より高い")
            tone = .neutral
        case .low:
            state = L.s("평소보다 가볍게", "Lighter than usual", ja: "普段より軽め")
            tone = .good
        case .steady:
            state = L.s("지난 4주 수준", "In line with last 4 wks", ja: "直近4週並み")
            tone = .good
        case nil:
            // 4주 비교가 아직 안 되는 기간(유효 창 3개 미만) — 증감 %만으로 높다/가볍다를 말하지 않고 7일 합만 적는다
            if let au = i.sevenDayAU {
                state = L.s("7일 \(groupedInt(au)) AU 기준", "7-day \(groupedInt(au)) AU", ja: "7日 \(groupedInt(au)) AU基準")
            } else {
                state = L.s("4주 비교 전", "No 4-wk baseline yet", ja: "4週比較の前")
            }
            tone = .good
        }
        if i.streakDays >= 4 && !planEasyWeek(i) {
            // next가 회복/휴식을 권할 만큼 연속이 길어지면(loadNext ≥4일 규칙) state의 초록 tone과 어긋난다 — 중립으로 맞춘다.
            // 계획상 회복·테이퍼 주는 다음 행동이 "이지런 위주로"라 경고가 아니다 — 연속 일수는 상태어에 그대로 두고 초록.
            tone = .neutral
        }
        if i.todayEffortMissing {
            // 오늘 러닝이 0 AU로 들어간 합계로 "가볍게"라고 말하면 고강도 직후에 뒤집힌다 — 입력 전이라는 사실만 말한다
            state = L.s("오늘 강도 입력 전", "Today's effort not rated yet", ja: "今日の強度は未入力")
            tone = .neutral
        }
        if i.streakDays >= 3 {
            state += L.s(" · \(i.streakDays)일 연속", " · \(i.streakDays) days in a row", ja: " · \(i.streakDays)日連続")
        }
        var line = RunSummaryLine(axis: axis, state: state, tone: tone)
        line.evidence = evidence
        line.next = loadNext(i, jumped: jumped)
        return line
    }

    /// 근거: "7일 N AU · 이전 7일 N · 최근 7일 +N%" — 있는 것만, 이 순서로.
    /// 연속일은 **상태어에만** 쓴다(loadLine) — 두 줄에 같은 "N일 연속"이 겹쳐 보이지 않게.
    /// 대회 훈련 계획상 회복·테이퍼 주 — 부하 줄의 다음 행동이 계획 문장이 되는 주
    private static func planEasyWeek(_ i: RunSummaryInput) -> Bool {
        i.planPhase.map { planEasyPhases.contains($0) } == true
    }

    private static func loadEvidence(_ i: RunSummaryInput) -> String? {
        let L = AppLanguage.shared
        var parts: [String] = []
        if let au = i.sevenDayAU {
            parts.append(L.s("7일 \(groupedInt(au)) AU", "7-day \(groupedInt(au)) AU", ja: "7日 \(groupedInt(au)) AU"))
            if let prev = i.previousSevenAU {
                parts.append(L.s("이전 7일 \(groupedInt(prev))", "previous 7 days \(groupedInt(prev)) AU", ja: "前の7日 \(groupedInt(prev))"))
            }
            // 상태어는 지난 4주 대비인데 근거엔 이전 7일만 있어 "+5%인데 왜 높음?"으로 읽혔다(2026-10-17) — 비교한 두 흐름을 함께 적는다.
            // 2026-10-19부터 비율은 지수 가중 평균(최근 7일 흐름 ÷ 4주 흐름, AU/주 환산)
            if let avg = i.fourWeekAvgAU, avg > 0 {
                let recent = i.recentWeeklyAU.map { L.s("최근 흐름 \(groupedInt($0)) · ", "recent \(groupedInt($0)) · ", ja: "最近の流れ \(groupedInt($0)) · ") } ?? ""
                parts.append(recent + L.s("4주 흐름 \(groupedInt(avg))", "4-wk trend \(groupedInt(avg)) AU/wk", ja: "4週の流れ \(groupedInt(avg))"))
            }
        }
        if let w = i.weekOverWeek {
            // 증감은 상태어가 아니라 근거의 숫자 — 부호를 붙여 그대로 적는다
            let pct = Int((abs(w) * 100).rounded())
            let signed = (w < 0 ? "-" : "+") + "\(pct)%"
            parts.append(L.s("최근 7일 \(signed)", "Last 7 days \(signed)", ja: "直近7日 \(signed)"))
        }
        if i.todayEffortMissing, !parts.isEmpty {
            parts.append(L.s("오늘 러닝 미포함", "today's run not included", ja: "今日のランは含まず"))
        }
        // 라벨은 뜻이 바로 읽히게: 7일 평균 → "이번 주", 4주 중앙값 → "평소"(사용자 결정 2026-09-22)
        // HRV는 부하(AU) 줄과 다른 자료라 다음 줄 첫 칸에서 시작한다 — 한 줄에 이어 붙이면 "HRV" 뒤에서 접혀 읽기 어렵다.
        var lines: [String] = []
        if !parts.isEmpty { lines.append(parts.joined(separator: " · ")) }
        if let t = i.hrvTrend {
            let seven = Int(t.sevenDayMean.rounded()), base = Int(t.baseline.rounded())
            // 상태어는 본인 4주 기준선 대비다 — 절대 등급이 아니다. 좋음(위·안정) / 불안정 / 낮음(아래) / 보통(범위 안)
            let grade = hrvGradeLabel(t)
            if let n = i.lastNightHRV {
                let night = Int(n.rounded())
                // 어젯밤이 기준선 범위를 벗어나면 그 자리에 표시 — 추세 상태어(보통)만 보면 어젯밤도 보통인 줄 안다.
                // 아침 제안과 같은 문턱(MRReadiness.lastNightDeviation).
                let dev = MRReadiness.lastNightDeviation(n, trend: t)
                let nightNote = dev < 0 ? L.s("(평소보다 낮음)", " (below usual)", ja: "(普段より低い)")
                              : dev > 0 ? L.s("(평소보다 높음)", " (above usual)", ja: "(普段より高い)") : L.s("(평소 범위)", " (usual range)", ja: "(普段の範囲)")
                // 상태어는 이번 주(7일 평균) 판정 — 이번 주 숫자 바로 뒤 괄호로. 어젯밤 괄호와 같은 자리라 무엇을 두고 하는 말인지 헷갈리지 않는다.
                lines.append(L.s("HRV 어젯밤 \(night)\(nightNote) · 7일 평균 \(seven)(\(grade)) · 4주 평균 \(base)ms",
                               "HRV last night \(night)\(nightNote) · 7-day avg \(seven) (\(grade)) · 4-wk avg \(base)ms", ja: "HRV 昨夜 \(night)\(nightNote) · 7日平均 \(seven)(\(grade)) · 4週平均 \(base)ms"))
            } else {
                lines.append(L.s("HRV 7일 평균 \(seven)(\(grade)) · 4주 평균 \(base)ms", "HRV 7-day avg \(seven) (\(grade)) · 4-wk avg \(base)ms", ja: "HRV 7日平均 \(seven)(\(grade)) · 4週平均 \(base)ms"))
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// HRV 근거 상태어 — 본인 4주 기준선 대비 관찰어. 억제(아래·불안정)가 좋음보다 먼저다.
    static func hrvGradeLabel(_ t: MRHRVTrend) -> String { t.gradeLabel }

    /// 대회 > 계획상 회복/테이퍼 주 > 급증/단조/장기 연속 > 충분한 회복 순으로 다음 행동을 고른다.
    /// 어젯밤 한 밤이 평소(4주)보다 15% 넘게 낮았나 — 근거 줄의 "(평소보다 낮음)"과 같은 판정. 추세가 보통이어도 다음 행동에 반영한다.
    private static func lastNightLow(_ i: RunSummaryInput) -> Bool {
        guard let t = i.hrvTrend, let n = i.lastNightHRV else { return false }
        return MRReadiness.lastNightDeviation(n, trend: t) < 0
    }

    private static func loadNext(_ i: RunSummaryInput, jumped: Bool) -> String? {
        let L = AppLanguage.shared
        if i.todayEffortMissing {
            return L.s("강도를 입력하면 오늘 러닝이 부하에 반영됩니다.", "Rate today's effort and it will count toward your load.", ja: "強度を入力すると今日のランが負荷に反映されます。")
        }
        if i.workoutType == .race {
            return L.s("대회를 마쳤습니다. 며칠은 휴식이나 짧은 이지런으로 회복하세요.",
                      "Race done — give it a few days of rest or short easy runs.", ja: "レースを終えました。数日は休養か短いイージーランで回復してください。")
        }
        if let phase = i.planPhase {
            if phase == postRacePhase {
                return L.s("대회를 마친 주입니다. 이지런 위주로 회복하세요.", "Your race is done this week — keep to easy runs and recover.", ja: "レースを終えた週です。イージーラン中心で回復してください。")
            }
            if phase == "회복" {
                return L.s("대회 훈련 계획상 회복 주입니다. 이지런 위주로 가세요.", "Your race plan has this as a recovery week — stick to easy runs.", ja: "レース計画では回復週です。イージーラン中心にしてください。")
            }
            if phase == "테이퍼" {
                // 계획 강도 훈련을 한 날은 남은 할 일(이지·롱런)까지 — 심박 줄과 같은 문장(맨 위 요약에 이게 나오게, 2026-11-02)
                if i.isPlanWeekPoint {
                    return L.s("이번 주 강도 훈련은 했습니다. 남은 날은 이지런과 롱런으로 가세요.",
                               "This week's hard session is done. Keep the rest of the week to easy runs and the long run.",
                               ja: "今週の強度練習は済みました。残りの日はイージーランとロング走にしてください。")
                }
                return L.s("대회 훈련 계획상 테이퍼 주입니다. 이지런 위주로 가세요.", "Your race plan has this as a taper week — keep it easy.", ja: "レース計画ではテーパー週です。イージーラン中心にしてください。")
            }
        }
        // 대회 계획의 증량 주 — 지난 4주 대신 계획과 비교한다. 의도한 증량을 "쉬세요"로 막지 않게(2026-10-19).
        // (회복·테이퍼·대회 뒤 주는 위에서 이미 계획 문장으로 끝났다)
        if jumped, let target = i.planWeekKm, target > 0, let wk = i.weekKmSoFar, i.planPhase != nil {
            let wkStr = String(format: "%.1f", wk), tStr = String(format: "%.0f", target)
            if wk <= target * 1.1 {
                // 계획 안이라는 설명만으로 끝나면 21km 거리주 다음 날 할 일이 빠졌다(2026-10-26) — 오늘이 고강도면 내일, HRV가 낮았으면 그 사실
                var s = L.s("계획 안의 증량입니다(이번 주 \(wkStr)km · 계획 \(tStr)km).",
                            "This is the planned build (\(wkStr) km this week · \(tStr) km planned).",
                            ja: "計画内の増量です(今週\(wkStr)km · 計画\(tStr)km)。")
                if i.todayIsHard {
                    s += L.s(" 오늘 강도를 냈으니 내일은 이지런이나 휴식이 좋습니다.", " You went hard today — make tomorrow an easy run or a rest day.",
                             ja: " 今日は強度を出したので、明日はイージーランか休養がよいです。")
                    if i.hrvTrend?.isSuppressed == true {
                        s += L.s(" HRV도 기준선 아래로 흔들리고 있습니다.", " Your HRV is also wobbling below baseline.", ja: " HRVも基準線の下で揺れています。")
                    } else if lastNightLow(i) {
                        s += L.s(" 어젯밤 HRV도 평소보다 낮았습니다.", " Last night's HRV was also below usual.", ja: " 昨夜のHRVも普段より低かったです。")
                    }
                }
                return s
            }
            return L.s("이번 주 \(wkStr)km로 계획 \(tStr)km보다 많습니다. 남은 날은 이지런으로 가세요.",
                       "\(wkStr) km this week is above the \(tStr) km planned — keep the rest of the week easy.",
                       ja: "今週\(wkStr)kmで計画の\(tStr)kmより多いです。残りの日はイージーランにしてください。")
        }
        if jumped || i.loadSentence == .monotony || i.streakDays >= 4 {
            // 이유를 앞에 — 맨 위 요약엔 이 문장만 나와 이지런 다음 날에도 "또 이지런?"으로 읽혔다(2026-10-19).
            // 우선순위: 부하 급증 > 연속일 > 편차 적음.
            let reason: String = {
                if i.acuteChronic == .veryHigh {
                    return L.s("최근 부하가 지난 4주보다 크게 늘었습니다. ", "Your recent load has risen well above the last 4 weeks. ", ja: "最近の負荷が直近4週より大きく増えました。")
                }
                if jumped {
                    return L.s("최근 부하가 지난 4주보다 늘었습니다. ", "Your recent load has risen above the last 4 weeks. ", ja: "最近の負荷が直近4週より増えました。")
                }
                if i.streakDays >= 4 {
                    return L.s("\(i.streakDays)일 연속 달렸습니다. ", "\(i.streakDays) days in a row. ", ja: "\(i.streakDays)日連続で走りました。")
                }
                return L.s("매일 비슷한 강도로 달렸습니다. ", "Every day has been at a similar effort. ", ja: "毎日同じくらいの強度で走りました。")
            }()
            // 오늘이 이미 쉬운 러닝이면 그걸 인정한다 — "회복 이지런"을 다시 권하면 오늘이 부족했다는 뜻으로 읽힌다
            let z12 = (i.zoneFractions[1] ?? 0) + (i.zoneFractions[2] ?? 0)
            let zTotal = i.zoneFractions.values.reduce(0, +)
            let todayEasy = i.workoutType == .easy || i.workoutType == .lsd || (zTotal > 0 && z12 / zTotal >= 0.65)
            // 원인이 된 큰 날이 3일 이상 지났고 그 뒤로 쉬운 러닝만 했으면 — 매일 같은 "쉬세요"를 반복하지 않고 오늘을 인정한다(2026-10-19)
            if jumped, todayEasy, i.easySinceSpike, let d = i.spikeDaysAgo, d >= 3, let date = i.spikeRunDate,
               i.hrvTrend?.isSuppressed != true, !lastNightLow(i) {   // HRV가 낮으면 누그러뜨리지 않는다
                let df = DateFormatter(); df.dateFormat = "M/d"
                let km = i.spikeRunKm.map { " " + mrRunKmInText($0) + "km" } ?? ""
                return L.s("큰 부하 날(\(df.string(from: date))\(km))의 영향이 아직 남아 있습니다. 오늘 같은 쉬운 러닝은 괜찮습니다.",
                           "The big day (\(df.string(from: date))\(km)) is still showing in your load. Easy runs like today's are fine.",
                           ja: "負荷の大きかった日(\(df.string(from: date))\(km))の影響がまだ残っています。今日のような楽なランは大丈夫です。")
            }
            var s = reason + (todayEasy
                ? L.s("오늘처럼 1~2일 더 이지런으로 가거나 쉬세요.", "Keep it easy like today for another day or two, or rest.", ja: "今日のようにもう1~2日イージーランにするか休んでください。")
                : L.s("다음 1~2일은 30~40분 회복 이지런이나 휴식이 좋습니다.",
                      "Take a 30–40 min recovery run or rest for the next day or two.", ja: "次の1~2日は30~40分の回復イージーランか休養がよいです。"))
            if i.hrvTrend?.isSuppressed == true {
                s += L.s(" HRV도 기준선 아래로 흔들리고 있습니다.", " Your HRV is also wobbling below baseline.", ja: " HRVも基準線の下で揺れています。")
            } else if lastNightLow(i) {
                // 추세는 보통이어도 어젯밤이 낮았으면 그 사실을 다음 행동에 붙인다 — 근거 줄의 "(평소보다 낮음)"과 짝
                s += L.s(" 어젯밤 HRV도 평소보다 낮았습니다.", " Last night's HRV was also below usual.", ja: " 昨夜のHRVも普段より低かったです。")
            }
            return s
        }
        if i.todayIsHard {
            return L.s("오늘 강도를 냈으니 내일은 이지런이나 휴식이 좋습니다.",
                      "You went hard today — make tomorrow an easy run or a rest day.", ja: "今日は強度を出したので、明日はイージーランか休養がよいです。")
        }
        // 히스테리시스: 어제(창 하루 전)까지 4주 평균 대비 높음이었다가 오늘 유지/가볍게로 내려온 날은
        // "충분히 회복"이 아니라 "내려오는 중" — 창 경계로 고강도 하루가 빠진 것뿐일 수 있다.
        let yesterdayHigh = i.acuteChronicYesterday == .high || i.acuteChronicYesterday == .veryHigh
        let todayCalm = i.acuteChronic == .steady || i.acuteChronic == .low
        if yesterdayHigh && todayCalm {
            return L.s("부하가 내려오는 중입니다. 하루 더 편하게 가면 좋습니다.",
                      "Load is coming down — one more easy day is a good idea.", ja: "負荷が下がってきています。もう1日楽にするとよいです。")
        }
        // 결정 2: 4주 평균 대비 자료 없이는 "충분히 회복됐다"고 말하지 않는다 — 마지막 고강도 이후 며칠 지났는지만으로는
        // 근거가 얕다. 유지(.steady)라도 최근 7일이 직전 7일보다 15% 이상 늘었으면 아직 회복 국면이 아니다.
        let rested: Bool = {
            guard let days = i.daysSinceHardRun, days >= 2 else { return false }
            guard i.loadSentence != .monotony, !yesterdayHigh else { return false }
            switch i.acuteChronic {
            case .low: return true
            case .steady: return (i.weekOverWeek ?? 0) < restedWeekOverWeekMax
            default: return false
            }
        }()
        if rested {
            // 대회 뒤 2주 안 — 부하·HRV가 회복으로 보여도 강도 세션(빌드업·템포)을 권하지 않는다.
            // 계획(포인트 없음)·아침 리듬(대회 뒤 이지)과 같은 규칙. 10K 사흘 뒤 "템포런을 넣기 좋은 시점"이 나왔다(2026-10-07).
            if let d = i.daysSinceRace {
                let total = i.postRaceEasyDays ?? MRRhythmContext.postRaceEasyDays(distanceM: nil)
                let left = total - d
                return L.s("대회 \(d)일 뒤입니다. 부하는 회복됐지만 대회 뒤 \(total)일은 강도 없이 이지런으로 가세요(\(left)일 남음).",
                           "\(d) days after your race. Load has recovered, but keep the \(total) days after a race easy — no intensity (\(left) days left).",
                           ja: "レースから\(d)日後です。負荷は回復しましたが、レース後\(total)日間は強度なしでイージーランにしてください(残り\(left)日)。")
            }
            // 아침 제안이 손목 온도·호흡수 이상으로 이지런을 권한 날 — 부하가 내려왔어도 "강도 넣기 좋은 시점"은 아침과 반대다(2026-10-20)
            if let v = i.vitalSignal {
                return L.s("부하는 내려왔지만 ", "Load has come down, but ", ja: "負荷は下がりましたが、") + v.postRunCause + " "
                    + L.s("강도는 몸 상태가 평소로 돌아온 뒤에 넣으세요.", "Add intensity once your body is back to normal.", ja: "強度は体調が普段に戻ってから入れてください。")
            }
            // 어젯밤 수면이 짧았던 날 — 아침 제안과 같은 관문(2026-10-28)
            if case .shortSleep? = MRIntensityGate.closedReason(vital: nil, hrvTrend: nil, lastNightHRV: nil,
                                                                lastNightSleepHours: i.lastNightSleepHours),
               let h = i.lastNightSleepHours {
                return L.s("부하는 내려왔지만 ", "Load has come down, but ", ja: "負荷は下がりましたが、")
                    + MRIntensityGate.fact(.shortSleep(hours: h)) + " "
                    + L.s("강도는 잠을 충분히 잔 날 넣으세요.", "Add intensity on a day after a full night's sleep.", ja: "強度はしっかり眠れた日に入れてください。")
            }
            // HRV가 있으면 회복 판정을 한 번 더 거른다 — 부하는 내려왔어도 HRV가 아래·불안정이면 "충분히"라고 하지 않는다.
            // 위·안정이면 2주 이지 블록(회복이 쌓임)과 고강도 있음(잘 흡수함)을 나눠 말한다. 범위 안이면 기존 문장.
            if let t = i.hrvTrend {
                if t.isVolatile && t.state != .below {
                    return L.s("부하는 내려왔지만 이번 주 HRV가 크게 흔들립니다. 강도는 빼고 이지런으로 가세요.",
                               "Load has come down, but your HRV is swinging a lot this week — skip the intensity and keep it easy.", ja: "負荷は下がりましたが、今週はHRVが大きく揺れています。強度は抜いてイージーランにしてください。")
                }
                if t.isSuppressed {
                    return L.s("부하는 내려왔지만 HRV가 기준선 아래입니다. 수면이나 생활 피로 쪽일 수 있으니 하루 더 편하게 가세요.",
                               "Load has come down, but your HRV is below baseline. It may be sleep or life stress — take one more easy day.", ja: "負荷は下がりましたが、HRVが基準線を下回っています。睡眠や生活の疲れかもしれないので、もう1日楽にしてください。")
                }
                if lastNightLow(i) {
                    // 추세는 보통인데 어젯밤만 낮음 — "충분히 회복"이라 하지 않고 하루만 미룬다
                    return L.s("부하는 내려왔지만 어젯밤 HRV가 평소보다 낮았습니다. 하루 더 편하게 가세요.",
                               "Load has come down, but last night's HRV was below usual — take one more easy day.", ja: "負荷は下がりましたが、昨夜のHRVが普段より低かったです。もう1日楽にしてください。")
                }
                if t.isReadyHigh {
                    return i.isEasyBlock
                        ? L.s("2주 이지런으로 회복이 쌓였습니다. HRV가 4주 기준선 위로 안정적이라 이번 주 강도 세션 넣기 좋습니다.",
                              "Two weeks of easy running have built up recovery. Your HRV is steadily above its 4-week baseline — a good week for a quality session.", ja: "2週間のイージーランで回復が進みました。HRVが4週の基準線より上で安定しているので、今週は強度練習を入れるのに適しています。")
                        : L.s("충분히 회복됐습니다. 고강도 뒤에도 HRV가 기준선 위라 부하를 잘 흡수하고 있습니다. 빌드업이나 템포런을 넣기 좋은 시점입니다.",
                              "You're well recovered. Your HRV stayed above baseline even after hard runs, so you're absorbing the load — a good time for a build-up or tempo run.", ja: "十分に回復しています。高強度の後もHRVが基準線より上で、負荷をよく吸収しています。ビルドアップやテンポ走を入れるのに適した時期です。")
                }
            }
            return L.s("충분히 회복됐습니다. 빌드업이나 템포런을 넣기 좋은 시점입니다.",
                      "You're well recovered — a good time for a build-up or tempo run.", ja: "十分に回復しています。ビルドアップやテンポ走を入れるのに適した時期です。")
        }
        // 유지(.steady)인데 회복 판정에는 못 미치는 날(최근 7일이 직전보다 15% 이상 늘었거나 고강도가 최근) —
        // 다음 줄이 비어 보이지 않게 중립 한 줄. 부하가 오르는 중이면 고강도 사이에 쉬운 날을 두라는 말만 붙인다.
        // 증감 폭은 말하지 않는다("조금/크게") — 근거 줄의 숫자(+81% 같은)와 싸운다. "하루 간격"은 이틀 연속 고강도를 피하라는 뜻.
        if i.acuteChronic == .steady {
            let rising = (i.weekOverWeek ?? 0) >= restedWeekOverWeekMax
            guard rising else { return L.s("지금 리듬을 유지하면 좋습니다.", "Keep this rhythm.", ja: "今のリズムを維持するとよいです。") }
            // "고강도 사이에 쉬운 날"은 강도를 넣어도 된다는 뜻 — 공용 판정이 막으면 강도 없이(아침 제안과 같은 조건, 2026-10-20)
            if let g = MRIntensityGate.closedReason(vital: i.vitalSignal, hrvTrend: i.hrvTrend, lastNightHRV: i.lastNightHRV,
                                                    lastNightSleepHours: i.lastNightSleepHours) {
                return L.s("지금 리듬을 유지하되 강도는 빼세요. ", "Keep this rhythm but skip the intensity. ", ja: "今のリズムは保ちつつ、強度は抜いてください。") + MRIntensityGate.fact(g)
            }
            if i.hrvTrend?.isReadyHigh == true {
                return L.s("지금 리듬을 유지하면 좋습니다. HRV는 좋고 직전 7일보다 부하가 늘었으니, 고강도 사이에는 쉬운 날 하루를 두세요.",
                           "Keep this rhythm. HRV looks good and load is up on the previous 7 days, so leave an easy day between hard sessions.", ja: "今のリズムを維持するとよいです。HRVは良好で直前の7日より負荷が増えているので、高強度の間には楽な日を1日入れてください。")
            }
            return L.s("지금 리듬을 유지하면 좋습니다. 직전 7일보다 부하가 늘었으니 고강도 사이에는 쉬운 날 하루를 두세요.",
                       "Keep this rhythm. Load is up on the previous 7 days, so leave an easy day between hard sessions.", ja: "今のリズムを維持するとよいです。直前の7日より負荷が増えているので、高強度の間には楽な日を1日入れてください。")
        }
        return nil
    }

    private static func aerobicLine(_ i: RunSummaryInput) -> RunSummaryLine? {
        guard let v = i.vo2 else { return nil }
        let L = AppLanguage.shared
        let level = vo2Level(v)
        let g = i.vo2GenderLabel.isEmpty ? "" : " \(i.vo2GenderLabel)"
        var line = RunSummaryLine(axis: L.s("유산소", "Aerobic", ja: "有酸素"),
                              state: L.s("\(i.vo2AgeDecade)\(g) 기준 \(level.name)", "\(level.name) for \(i.vo2AgeDecade)\(g)", ja: "\(i.vo2AgeDecade)\(g)基準で\(level.name)"),
                              tone: level.index >= 2 ? .good : .neutral)
        // "VO2max N.N"은 로케일과 무관 — L.s 없이 그대로 쓴다(no-op 래핑 금지)
        var evidence = "VO2max \(String(format: "%.1f", v))"
        if let prev = i.vo2EightWeeksAgo {
            let diff = v - prev
            if abs(diff) >= vo2DeltaEvidenceMin {
                let sign = diff >= 0 ? "+" : "-"
                let diffStr = String(format: "%.1f", abs(diff))
                evidence += L.s(" · 8주 전 대비 \(sign)\(diffStr)", " · vs. 8 weeks ago \(sign)\(diffStr)", ja: " · 8週前比 \(sign)\(diffStr)")
            }
        }
        line.evidence = evidence
        return line
    }

    /// 천단위 콤마 정수 문자열("1,783") — 로케일 고정(en_US_POSIX): 기기 로케일이 바뀌어도 구분자가 안 흔들린다.
    /// ⚠ en_US_POSIX는 그룹 구분자를 스스로 정의하지 않는다(POSIX/C 로케일 특성) — 명시적으로 켜 줘야 "1,783"이 된다.
    private static let groupedIntFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = 0
        nf.locale = Locale(identifier: "en_US_POSIX")
        nf.usesGroupingSeparator = true
        nf.groupingSeparator = ","
        nf.groupingSize = 3
        return nf
    }()

    private static func groupedInt(_ v: Double) -> String {
        groupedIntFormatter.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v.rounded()))"
    }
}
