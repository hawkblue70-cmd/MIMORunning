import Foundation

/// 후반 진단 — 롱런 후반에 **무엇이 먼저 무너졌나**(다리 · 심박 · 에너지 · 둘 다) 또는 끝까지 유지했나.
///
/// 총평 '후반' 줄 · 대회 카드 제한 요인 · 조언 큐(롱런 후반 패턴)가 **이 함수 하나만** 쓴다 —
/// 같은 러닝을 세 곳이 다르게 말하지 않게.
///
/// - 구간: 폼 3단계(`FormPhase.phases`)의 중반(30~70%) 대 후반(70~100%). 초반은 워밍업이 섞여 쓰지 않는다.
/// - 다리: 폼 3단계의 후반 피로(`FormPhase.lateFatigue` — 그 페이스의 평소 범위 밖 + 중반보다 나빠짐).
///   기준선이 없으면(form == nil) 페이스가 5% 안일 때만 원값으로 본다(`MRDurabilityCheck`와 같은 게이트).
/// - 심박: 유산소 디커플링 — 중반 대비 후반 효율(GAP 속도 ÷ 심박) 하락률 5% 이상.
///   5%는 Friel의 코칭 관례(aerobic decoupling < 5% = 유산소 기반 충분). Maunder 2021(내구성 리뷰)이
///   같은 개념(장시간 운동 중 생리 지표의 표류)을 내구성으로 정리한다.
/// - 에너지: 다리·심박 신호 없이 페이스와 심박이 **함께** 떨어짐(20초/km↑ · 3bpm↓), 90분 이상에서만.
///   보급 기록이 없으므로 "가능성"으로만 말한다. 90분은 글리코겐 고갈이 문제 되기 시작하는 시간대(관행).
/// - 후반 가속(10초/km↑ 빨라짐)은 계획된 마무리 — 빨라지면 심박이 비선형으로 올라 디커플링이 과장되므로 심박 신호로 보지 않는다.
enum LateRunDiagnosis {
    enum Kind: String, Codable, Sendable {
        case held       // 끝까지 유지
        case legs       // 다리가 먼저
        case cardio     // 심박이 먼저
        case energy     // 후반 힘 빠짐(에너지 고갈 가능성)
        case combined   // 다리·심박 함께
    }

    struct Result: Equatable {
        let kind: Kind
        let mid: FormPhase.PhaseStats
        let late: FormPhase.PhaseStats
        /// 중반 대비 후반 효율 하락률(%). 양수 = 같은 속도에 심박이 더 듦. 심박이 없으면 nil.
        let decouplingPct: Double?
        /// 다리 신호가 된 지표(피로 방향, 순서 고정: 케이던스 → 보폭 → 접지). 없으면 빈 배열.
        let legMetrics: [FormNarrative.Metric]
        /// 다리 신호를 본 방법 — nil = 판정 불가(신호 없음으로 취급)
        var legMethod: LegMethod? = nil
        let durationMin: Double
        /// 심박 효율이 떨어지기 시작한 지점(km) — "벽은 갑자기 오지 않는다". 없으면 nil.
        var efficiencyOnsetKm: Double? = nil
        /// 페이스가 떨어지기 시작한 지점(km). 없으면 nil.
        var paceOnsetKm: Double? = nil
        /// 후반 − 중반 페이스(초/km, 실측). 양수 = 느려짐.
        var paceChangeSec: Double { late.paceSecPerKm - mid.paceSecPerKm }
        /// 후반 − 중반 평균 심박. 한쪽이라도 없으면 nil.
        var hrChange: Double? {
            guard let a = mid.avgHR, let b = late.avgHR else { return nil }
            return b - a
        }
        /// 빌드업처럼 후반 가속이 계획인 러닝 — 조금이라도 빨라졌으면 가속으로 본다
        var plannedFastFinish: Bool = false
        /// 효율 계산에서 뺀 더위 몫(bpm) — 기온이 15°C보다 높아 중반→후반 사이 더 오른 심박. 0이면 보정 없음.
        var heatAdjustBpm: Double = 0
        /// 효율 계산에 쓴 평지 환산 페이스(초/km). 실측과 1초 이상 다르면 근거 줄도 이 값으로 적는다 —
        /// 실측 페이스를 보여주고 %는 평지 환산으로 내면 숫자가 서로 안 맞아 보였다(2026-10-08).
        var midGAPSecPerKm: Double? = nil
        var lateGAPSecPerKm: Double? = nil
        var usesFlatEquivalent: Bool {
            guard let m = midGAPSecPerKm, let l = lateGAPSecPerKm else { return false }
            return abs(m - mid.paceSecPerKm) >= 1 || abs(l - late.paceSecPerKm) >= 1
        }
        var isFastFinish: Bool {
            paceChangeSec <= -LateRunDiagnosis.fastFinishSec || (plannedFastFinish && paceChangeSec < 0)
        }
    }

    /// 총평·조언이 진단하는 최소 시간 — 영상의 "후반 벽"은 장시간 러닝의 이야기다.
    static let minDurationMin = 60.0
    /// 에너지 고갈 가능성을 말하는 최소 시간(관행 — 글리코겐이 문제 되기 시작하는 시간대)
    static let energyMinDurationMin = 90.0
    /// 유산소 디커플링 문턱(%) — Friel 코칭 관례
    static let decouplingThresholdPct = 5.0
    /// "느려졌다" 문턱 — 폼 3단계의 페이스 무너짐과 같은 값
    static let slowdownSec = FormPhase.fadePaceDropSec
    /// "후반 가속" 문턱 — 폼 3단계의 단계 간 페이스 차이와 같은 값
    static let fastFinishSec = FormPhase.paceDeltaSec
    /// 에너지 신호 — 페이스와 함께 심박도 이만큼 내려감
    static let energyHRDropBpm = 3.0
    // 기준선 없을 때의 다리 원값 판정 — MRDurabilityCheck와 같은 페이스 게이트·케이던스 문턱
    static let rawPaceGateFrac = MRDurabilityCheck.paceGateFrac
    static let rawCadenceDropFrac = MRDurabilityCheck.cadenceDropFrac
    static let rawStrideDropFrac = 0.03   // 임의로 정함 — 케이던스와 같은 폭
    static let rawGCTRiseFrac = 0.04      // 임의로 정함 — 250ms 기준 10ms, 폼 카드 유지 알약(+10ms)과 같은 폭

    /// 총평·조언·성장 카드가 진단하는 러닝인가 — 60분 이상 + 후반 속도 변화가 계획인 유형(인터벌·빌드업·템포) 제외.
    /// **대회는 항상, 연습 러닝은 끊김이 없을 때만**(사용자 결정 2026-09-28): 연습 장거리는 신호 대기·급수·걷기로
    /// 중간에 끊기는 일이 많고, 끊긴 뒤엔 심박이 떨어졌다 다시 오르고 페이스가 흔들려 중반 대 후반 비교가 피로를 말하지 않는다.
    /// 대회 카드는 이 게이트 없이 `diagnose`를 직접 부른다(짧은 대회는 카드가 자체 규칙).
    /// - isLongDistance: 롱런 거리인가(`WorkoutTypeClassifier.isLongDistance`) — **롱런 빌드업은 포함**(사용자 결정 2026-09-28:
    ///   영상이 권하는 후반 대비 훈련이라 "지쳐서 속도를 올려도 폼이 버티나"를 본다). 짧은 빌드업은 제외.
    ///   빌드업은 `diagnose(plannedFastFinish: true)`로 불러 후반 가속을 심박 신호로 읽지 않게 한다.
    static func applies(to type: WorkoutType, durationMin: Double,
                        splits: [SplitData], pausedSpans: [PausedSpan], isLongDistance: Bool = false) -> Bool {
        guard durationMin >= minDurationMin else { return false }
        switch type {
        case .interval, .tempo: return false
        case .buildUp: return isLongDistance && isContinuous(splits: splits, pausedSpans: pausedSpans)
        case .race: return true
        default: return isContinuous(splits: splits, pausedSpans: pausedSpans)
        }
    }

    // MARK: 끊김 — 연습 러닝 진단 자격

    /// 멈춤 허용 — 멈춘 길이가 아니라 **걸었나·다시 같은 페이스로 이어 뛰었나**로 본다(사용자 결정 2026-09-28).
    /// 실데이터: 끊김 5회 모두 화장실 정지 3~7분, 걷기 없음. 멈춘 동안엔 심박·페이스·지면접촉·케이던스가 유지되다
    /// 뚝 끊기고 다시 뛰면 원래대로 돌아온다 — 걷기(계속 하강)와 다르다.
    /// 10분 넘게 쉬면 제외(사용자 결정 2026-09-28 — 화장실 3~7분은 들어오고 그보다 긴 휴식은 흐름이 끊긴 것).
    static let maxStopSec = 600.0
    /// 이 이하의 멈춤은 다시 뛴 뒤 페이스를 따지지 않는다(신호 대기·급수)
    static let shortStopSec = 60.0
    /// 다시 뛴 뒤 2km 평균이 멈추기 전 2km보다 이만큼 이상 느리면 흐름이 끊긴 것(임의로 정함)
    static let resumePaceFactor = 1.10
    /// 워치를 멈추지 않고 선 km — 달린 부분의 케이던스가 러닝 중앙값의 −3% 안이면 "서 있었음", 더 내려갔으면 걷기
    static let stopCadenceHoldFrac = 0.03
    /// 일시정지 없이 서거나 걸은 km — 러닝 전체 km 중앙값보다 이만큼 느리면 끊김 후보(임의로 정함)
    static let breakSplitFactor = 1.30

    /// 끊김 없는 러닝인가 — 10분 넘게 멈추거나, 1분 넘게 멈춘 뒤 페이스가 이어지지 않거나, 걸은 km가 있으면 false.
    /// 일시정지 기록이 없는 옛 캐시는 km 규칙만 본다.
    static func isContinuous(splits: [SplitData], pausedSpans: [PausedSpan]) -> Bool {
        interruptionReason(splits: splits, pausedSpans: pausedSpans) == nil
    }

    /// 끊김 이유 — 끊김 없으면 nil. 예: "정지 6분 10초(38분)" · "정지 3분 뒤 페이스 회복 안 됨(52분)" · "8km 걷기(7'10 · 150spm · 138bpm)"
    static func interruptionReason(splits: [SplitData], pausedSpans: [PausedSpan]) -> String? {
        let full = splits.filter { $0.distanceM >= 900 }.sorted { $0.id < $1.id }
        for p in pausedSpans.sorted(by: { $0.start < $1.start }) {
            let d = p.end - p.start
            guard d > shortStopSec else { continue }
            let label = "\(Int(d) / 60)분 \(Int(d) % 60)초(\(Int(p.start / 60))분)"
            if d > maxStopSec { return "정지 " + label }
            // 멈춘 지점의 km — 스플릿 시간은 일시정지를 뺀 달린 시간이라 달린 시간으로 찾는다
            let active = pausedSpans.activeElapsed(atWallOffset: p.start)
            var cum = 0.0
            let idx = full.firstIndex { cum += $0.duration; return cum >= active } ?? (full.count - 1)
            if !resumedSteady(full, stopIndex: idx, includeStopKm: true) { return "정지 \(label) 뒤 페이스 회복 안 됨" }
        }
        guard let km = slowBreakKm(splits), let sp = splits.first(where: { $0.id == km }) else { return nil }
        let cad = sp.avgCadence.map { "\($0)spm" } ?? "—"
        let hr = sp.avgHeartRate.map { "\($0)bpm" } ?? "—"
        return "\(km)km 걷기·정지(\(mrFormatPace(sp.paceSecPerKm)) · \(cad) · \(hr))"
    }

    /// 멈춘 km 전후 2km 평균 페이스 비교 — 뒤가 앞보다 10% 넘게 느리면 흐름이 끊긴 것. 한쪽이 없으면(처음·끝) 통과.
    /// - includeStopKm: 일시정지 멈춤은 그 km 시간에 멈춘 시간이 안 들어가 그 km도 "뒤"로 센다. 워치를 안 멈춘 km는 제외.
    static func resumedSteady(_ full: [SplitData], stopIndex i: Int, includeStopKm: Bool) -> Bool {
        // 1km 스플릿이 없으면 멈춘 km 위치가 -1(`full.count - 1`)로 들어온다 — full[0..<-1]로 종료되던 것.
        // 비교할 수 없으니 통과(위 "한쪽이 없으면 통과"와 같은 규칙).
        guard i >= 0, i < full.count else { return true }
        let before = full[max(0, i - 2)..<i]
        let afterStart = includeStopKm ? i : i + 1
        guard afterStart < full.count, !before.isEmpty else { return true }
        let after = full[afterStart..<min(full.count, afterStart + 2)]
        func mean(_ a: ArraySlice<SplitData>) -> Double { a.map(\.paceSecPerKm).reduce(0, +) / Double(a.count) }
        return mean(after) <= mean(before) * resumePaceFactor
    }

    /// 걷기 km — 케이던스와 심박이 **함께** 떨어진 km(사용자 관찰 2026-09-28: 걷는 순간엔 둘이 같이 내려간다).
    /// 1~2분 걷고 다시 뛴 km는 페이스가 1.2배 안팎이라 1.3배 규칙을 빠져나가므로 따로 잡는다. 문턱은 임의로 정함:
    /// 케이던스 중앙값 −6%(170 기준 10spm) · 심박 중앙값 −5bpm · 페이스 중앙값 +10%.
    static let walkCadenceDropFrac = 0.06
    static let walkHRDropBpm = 5.0
    static let walkPaceFactor = 1.10

    /// 첫 km를 뺀 km 중 끊김 흔적이 있는 첫 km 번호. 없으면 nil.
    /// ① 중앙값의 1.3배보다 느림 — 단, 케이던스 유지(서 있었음)·10분 안·다시 뛴 뒤 페이스 이어짐이면 통과
    /// ② 케이던스·심박이 함께 떨어지고 10%↑ 느림(짧게 걸음)
    static func slowBreakKm(_ splits: [SplitData]) -> Int? {
        let full = splits.filter { $0.distanceM >= 900 }.sorted { $0.id < $1.id }
        guard full.count >= 3 else { return nil }
        func median(_ v: [Double]) -> Double? {
            guard !v.isEmpty else { return nil }
            let s = v.sorted(); return s[s.count / 2]
        }
        guard let med = median(full.map(\.paceSecPerKm)), med > 0 else { return nil }
        let medCad = median(full.compactMap { $0.avgCadence.map(Double.init) })
        let medHR = median(full.compactMap { $0.avgHeartRate.map(Double.init) })
        return full.dropFirst().first { sp in
            if sp.paceSecPerKm > med * breakSplitFactor {
                // 워치를 안 멈추고 선 km — 달린 부분 케이던스가 유지됐고, 선 시간(초과분)이 10분 안이고, 다시 뛴 뒤 페이스가 이어지면 통과
                if let c = sp.avgCadence, let mc = medCad, Double(c) >= mc * (1 - stopCadenceHoldFrac),
                   (sp.paceSecPerKm - med) * sp.distanceM / 1000 <= maxStopSec,
                   let i = full.firstIndex(where: { $0.id == sp.id }),
                   resumedSteady(full, stopIndex: i, includeStopKm: false) {
                    return false
                }
                return true
            }
            guard sp.paceSecPerKm > med * walkPaceFactor,
                  let c = sp.avgCadence, let mc = medCad, let h = sp.avgHeartRate, let mh = medHR else { return false }
            return Double(c) <= mc * (1 - walkCadenceDropFrac) && Double(h) <= mh - walkHRDropBpm
        }?.id
    }

    /// - Parameters:
    ///   - form: 같은 러닝의 폼 3단계 결과(`FormPhase.result`). 있으면 다리 신호를 평소 범위로 본다.
    ///   - altitudeProfile: 단계별 GAP 배율(`FormPhase.phasePaceScales`)로 디커플링 속도를 보정한다.
    /// - Returns: 단계를 나눌 수 없거나(풀 스플릿 5개 미만), 이유를 모르는 감속(다리·심박·에너지 신호 없이 느려짐 —
    ///   쿨다운·정지일 수 있음), 심박이 없어 유지를 말할 수 없으면 nil.
    ///   - baseline: 폼 기준선. 폼 3단계가 판정하지 못한 페이스(평소 범위 밖으로 느려진 대회 후반 등)에서
    ///     기준선 구간들의 페이스→폼 추세로 "느려진 속도로 설명되는 몫"을 빼고 다리 신호를 본다(`trendLegs`).
    ///   - plannedFastFinish: 빌드업 — 후반이 조금이라도 빨라졌으면 계획된 가속(심박 신호 제외)
    ///   - temperatureC · drift: 더위 보정 — 드리프트 모델(`MRDriftModel`, 기온 1°C당 10분 심박 증가)로 15°C보다 더운 만큼
    ///     중반→후반 사이 더 오른 심박을 빼고 효율을 계산한다(앱의 15°C 기준 원칙). 모델이 없거나 15°C 이하면 보정 없음.
    static func diagnose(splits: [SplitData], durationMin: Double, form: FormPhase.Result?,
                         baseline: RunningFormBaseline? = nil, plannedFastFinish: Bool = false,
                         temperatureC: Double? = nil, drift: MRDriftModel? = nil,
                         altitudeProfile: [(distanceKm: Double, altitude: Double)] = []) -> Result? {
        // 몸 풀기 → 본 구간 → 마무리로 나눈 러닝은 마무리를 뺀다(FormPhase와 같은 규칙, 2026-11-11)
        let full = MRStructuredSession.splitsWithoutCooldown(splits).filter { $0.distanceM >= 900 }
        guard let p = FormPhase.phases(full) else { return nil }
        let mid = p.mid, late = p.late
        guard mid.paceSecPerKm > 0, late.paceSecPerKm > 0 else { return nil }
        let scales = FormPhase.phasePaceScales(splits: full, altitudeProfile: altitudeProfile)
        let midGAP = mid.paceSecPerKm * (scales.mid > 0 ? scales.mid : 1)
        let lateGAP = late.paceSecPerKm * (scales.late > 0 ? scales.late : 1)

        // 더위 몫 — 15°C보다 더운 만큼 중반 가운데→후반 가운데 사이(달린 시간)에 더 오른 심박
        let heatAdjust: Double = {
            guard let t = temperatureC, let d = drift, d.ok, d.bpmPer10MinPerDegC > 0, t > MR_REF_TEMP else { return 0 }
            let midSec = mid.paceSecPerKm * (mid.endKm - mid.startKm)
            let lateSec = late.paceSecPerKm * (late.endKm - late.startKm)
            let gapMin = (midSec / 2 + lateSec / 2) / 60
            return d.bpmPer10MinPerDegC * (t - MR_REF_TEMP) * gapMin / 10
        }()
        // 심박 — GAP 속도 ÷ 심박 효율의 하락률(후반 심박은 더위 몫을 뺀 값)
        let decoupling: Double? = {
            guard let mh = mid.avgHR, let lh = late.avgHR, mh > 0, lh - heatAdjust > 0 else { return nil }
            let efMid = (1000 / midGAP) / mh
            let efLate = (1000 / lateGAP) / (lh - heatAdjust)
            return (efMid - efLate) / efMid * 100
        }()

        // 다리 — 판정 불가(nil)는 신호 없음으로 본다
        let legSig = legSignal(form: form, baseline: baseline, mid: mid, late: late, midGAP: midGAP, lateGAP: lateGAP)
        let legs = legSig?.metrics ?? []

        let paceChange = late.paceSecPerKm - mid.paceSecPerKm
        // 빌드업은 가속이 계획 — 10초 문턱 아래의 완만한 가속도 가속으로 봐 심박 신호를 막는다
        let fastFinish = paceChange <= -fastFinishSec || (plannedFastFinish && paceChange < 0)
        // 심박이 함께 내려갔으면(3bpm↓) 효율 하락은 심박 드리프트가 아니라 페이스 붕괴(벽) — 심박 신호로 보지 않는다.
        // 예: 풀코스 6'41→8'32 · 심박 155→147 → 효율 16% 하락이지만 "심박이 먼저"가 아니다.
        let hrFell: Bool = {
            guard let a = mid.avgHR, let b = late.avgHR else { return false }
            return b - a <= -energyHRDropBpm
        }()
        let cardio = !fastFinish && !hrFell && (decoupling ?? 0) >= decouplingThresholdPct
        let slowed = paceChange >= slowdownSec
        let hrDropped: Bool = {
            guard let a = mid.avgHR, let b = late.avgHR else { return false }
            return b - a <= -energyHRDropBpm
        }()

        let kind: Kind
        if !legs.isEmpty && cardio {
            kind = .combined
        } else if cardio {
            kind = .cardio
        } else if !legs.isEmpty {
            kind = .legs
        } else if slowed && hrDropped && durationMin >= energyMinDurationMin {
            kind = .energy
        } else if slowed || decoupling == nil {
            return nil
        } else {
            kind = .held
        }
        let on = onsets(full: full, altitudeProfile: altitudeProfile, temperatureC: temperatureC, drift: drift)
        return Result(kind: kind, mid: mid, late: late, decouplingPct: decoupling,
                      legMetrics: legs, legMethod: legSig?.method, durationMin: durationMin,
                      efficiencyOnsetKm: on.efficiencyKm, paceOnsetKm: on.paceKm,
                      plannedFastFinish: plannedFastFinish, heatAdjustBpm: heatAdjust,
                      midGAPSecPerKm: midGAP, lateGAPSecPerKm: lateGAP)
    }

    // MARK: - 시작 지점 — 페이스보다 심박이 먼저

    /// 효율 하락 시작 문턱 — 기준 대비 3%. 후반 전체 판정(5%)보다 낮은 "앞선 신호" 문턱(임의로 정함)
    static let onsetEfficiencyDropFrac = 0.03
    /// 페이스 하락 시작 문턱 — 기준보다 10초/km 느림(폼 3단계 단계 간 페이스 차이와 같은 값)
    static let onsetPaceDropSec = FormPhase.paceDeltaSec
    /// 3km 이동 중앙값이 연속 3번 문턱을 넘어야 시작으로 본다 — 언덕 하나·신호 대기 하나로 시점을 잡지 않게
    static let onsetWindow = 3
    static let onsetPersist = 3

    /// km별 효율(GAP 속도 ÷ 심박)과 페이스가 기준(15~45% 구간 중앙값 — 워밍업 뒤·후반 전)에서 벗어나기 시작한 지점.
    /// 창 전체가 기준 구간(45%) 뒤에 있을 때만 본다. 풀 스플릿 8개 미만·심박 없는 스플릿이 있으면 효율 시점은 nil.
    /// - temperatureC · drift: `diagnose`와 같은 더위 보정 — km마다 기준 구간 가운데로부터 달린 시간만큼 더위 몫을 뺀 심박으로
    ///   효율을 잰다. 빼지 않으면 더운 날 서서히 오른 심박이 "심박 효율 3km부터↓"로 읽혀, 보정 후 효율(5% 미만)과 같은 줄에서 어긋난다.
    static func onsets(full: [SplitData], altitudeProfile: [(distanceKm: Double, altitude: Double)],
                       temperatureC: Double? = nil, drift: MRDriftModel? = nil)
        -> (efficiencyKm: Double?, paceKm: Double?) {
        let splits = full.sorted { $0.id < $1.id }
        guard splits.count >= 8 else { return (nil, nil) }
        let totalM = splits.map(\.distanceM).reduce(0, +)
        guard totalM > 0 else { return (nil, nil) }
        let segments = GradeAdjustedPace.gradeSegments(from: altitudeProfile)

        var startM: [Double] = []
        var cum = 0.0
        for sp in splits { startM.append(cum); cum += sp.distanceM }

        func gapScale(_ i: Int) -> Double {
            let lo0 = startM[i], hi0 = startM[i] + splits[i].distanceM
            var w = 0.0, c = 0.0
            for seg in segments {
                let lo = max(seg.start, lo0), hi = min(seg.end, hi0)
                guard hi > lo else { continue }
                w += seg.factor * (hi - lo); c += hi - lo
            }
            return c > 0 ? min(max(w / c, 0.7), 1.3) : 1
        }
        let pace = splits.map(\.paceSecPerKm)
        func frac(_ i: Int) -> Double { (startM[i] + splits[i].distanceM / 2) / totalM }
        // 더위 몫 — 1분당 bpm(15°C보다 더운 만큼). km 가운데의 달린 시간 − 기준 구간(15~45%) 가운데 시간만큼 뺀다.
        let heatPerMin: Double = {
            guard let t = temperatureC, let d = drift, d.ok, d.bpmPer10MinPerDegC > 0, t > MR_REF_TEMP else { return 0 }
            return d.bpmPer10MinPerDegC * (t - MR_REF_TEMP) / 10
        }()
        var centerSec: [Double] = []
        var tcum = 0.0
        for sp in splits { centerSec.append(tcum + sp.duration / 2); tcum += sp.duration }
        let refCenters = splits.indices.filter { frac($0) >= 0.15 && frac($0) < 0.45 }.map { centerSec[$0] }
        let refSec = refCenters.isEmpty ? 0 : refCenters.reduce(0, +) / Double(refCenters.count)
        let ef: [Double?] = splits.indices.map { i in
            guard let hr = splits[i].avgHeartRate, hr > 0, pace[i] > 0 else { return nil }
            let adjHR = Double(hr) - heatPerMin * (centerSec[i] - refSec) / 60
            guard adjHR > 0 else { return nil }
            return (1000 / (pace[i] * gapScale(i))) / adjHR
        }
        func median(_ v: [Double]) -> Double? {
            guard !v.isEmpty else { return nil }
            let s = v.sorted(); let m = s.count / 2
            return s.count % 2 == 0 ? (s[m - 1] + s[m]) / 2 : s[m]
        }
        let refIdx = splits.indices.filter { frac($0) >= 0.15 && frac($0) < 0.45 }
        guard refIdx.count >= 2 else { return (nil, nil) }
        let refPace = median(refIdx.map { pace[$0] })
        let refEF = median(refIdx.compactMap { ef[$0] })

        /// i에서 끝나는 창부터 연속으로 문턱을 넘는 첫 지점(그 창 가운데 km의 시작)
        func onset(_ breached: (Int) -> Bool?) -> Double? {
            // 창 전체가 기준 구간(15~45%) 뒤에 있어야 한다 — 짧은 러닝(10km)에서 창이 기준과 겹쳐 4km 같은 이른 시점이 잡히지 않게
            let first = splits.indices.first { $0 >= onsetWindow - 1 && frac($0 - (onsetWindow - 1)) >= 0.45 } ?? splits.count
            var i = first
            while i < splits.count {
                var ok = true
                var j = i
                while j < min(i + onsetPersist, splits.count) {
                    guard let b = breached(j), b else { ok = false; break }
                    j += 1
                }
                // 남은 창이 연속 조건보다 적으면(끝 무렵) 있는 만큼만 — 단, 최소 2개
                if ok && j - i >= min(onsetPersist, 2) {
                    let mid = i - onsetWindow / 2
                    return startM[max(mid, 0)] / 1000
                }
                i += 1
            }
            return nil
        }
        /// 3km 이동 중앙값 — 평균이면 한 km의 이상치(신호 대기·언덕)가 창 3개를 연달아 끌어내린다
        func rolling(_ v: [Double?], _ i: Int) -> Double? {
            let w = v[(i - onsetWindow + 1)...i]
            guard w.allSatisfy({ $0 != nil }) else { return nil }
            return median(w.compactMap { $0 })
        }
        let effKm: Double? = refEF.flatMap { r in
            onset { i in rolling(ef, i).map { $0 < r * (1 - onsetEfficiencyDropFrac) } }
        }
        let paceKm: Double? = refPace.flatMap { r in
            onset { i in rolling(pace.map { Optional($0) }, i).map { $0 >= r + onsetPaceDropSec } }
        }
        return (effKm, paceKm)
    }

    /// 다리 신호만 — 대회 카드 '폼 유지력'·'거리별 폼 유지력' 표가 쓴다(시간 게이트 없음, 풀 스플릿 5개↑).
    /// - Returns: 단계를 못 나누면 nil. `metrics`: 피로 방향으로 무거워진 지표(빈 배열 = 유지),
    ///   nil = 판정 불가(폼 데이터 없음, 또는 기준선이 그 페이스를 덮지 못하고 페이스가 5% 넘게 변해 속도와 구분 불가).
    ///   둘은 `mid`/`late`의 케이던스·보폭 유무로 가른다.
    static func legSignal(splits: [SplitData], form: FormPhase.Result?, baseline: RunningFormBaseline? = nil,
                          altitudeProfile: [(distanceKm: Double, altitude: Double)] = [])
        -> (metrics: [FormNarrative.Metric]?, method: LegMethod?, mid: FormPhase.PhaseStats, late: FormPhase.PhaseStats)? {
        let full = splits.filter { $0.distanceM >= 900 }
        guard let p = FormPhase.phases(full) else { return nil }
        let scales = FormPhase.phasePaceScales(splits: full, altitudeProfile: altitudeProfile)
        let midGAP = p.mid.paceSecPerKm * (scales.mid > 0 ? scales.mid : 1)
        let lateGAP = p.late.paceSecPerKm * (scales.late > 0 ? scales.late : 1)
        let sig = legSignal(form: form, baseline: baseline, mid: p.mid, late: p.late, midGAP: midGAP, lateGAP: lateGAP)
        return (sig?.metrics, sig?.method, p.mid, p.late)
    }

    /// 다리 신호를 어떻게 봤나 — 문장이 근거를 다르게 말한다
    enum LegMethod: Equatable {
        case band        // 그 페이스의 평소 범위(폼 3단계)
        case raw         // 페이스가 비슷해 원값 변화 그대로
        case paceTrend   // 기준선 페이스→폼 추세로 속도 몫을 뺀 나머지
    }

    /// 순서: 폼 3단계(평소 범위) → 페이스 5% 안이면 원값 → 기준선 추세로 속도 몫 제거. 셋 다 못 하면 nil.
    private static func legSignal(form: FormPhase.Result?, baseline: RunningFormBaseline?,
                                  mid: FormPhase.PhaseStats, late: FormPhase.PhaseStats,
                                  midGAP: Double, lateGAP: Double) -> (metrics: [FormNarrative.Metric], method: LegMethod)? {
        if let f = form {
            // 이지런 후반 심박을 지키며 늦춤 — 느려진 몫을 빼고도 나빠진 지표만 다리 신호(폼 카드와 같은 판정, 2026-12-13)
            if let hp = f.hrPaced { return (hp.beyondPace.filter { $0 != .verticalOsc }, hp.byPaceTrend ? .paceTrend : .band) }
            let set = FormPhase.lateFatigue(late: f.signals.late, latePhase: f.phases.late, midPhase: f.phases.mid)
            // 이지 프레임에서 케이던스만 내려간 건 편한 날의 자연스러운 변화(폼 카드와 같은 해석)
            return ((f.isEasyFrame && set == [.cadence]) ? [] : set, .band)
        }
        if let m = rawLegs(mid: mid, late: late, midGAP: midGAP, lateGAP: lateGAP) { return (m, .raw) }
        if let bl = baseline, let m = trendLegs(bl, mid: mid, late: late, midGAP: midGAP, lateGAP: lateGAP) {
            return (m, .paceTrend)
        }
        return nil
    }

    // MARK: 기준선 페이스→폼 추세 — 느려진 속도로 설명되는 몫 빼기
    //
    // 느려지면 케이던스는 조금 줄고, 보폭은 줄고, 접지는 길어진다 — 피로가 없어도.
    // 기준선의 페이스 구간별 중앙값(본인 기록)으로 직선을 그려 "중반→후반 페이스 차이만큼 예상되는 변화"를 구하고,
    // 실제 변화가 그보다 케이던스 3%·보폭 3%·접지 4% 이상 더 나빠졌으면 다리 신호로 본다(원값 판정과 같은 문턱).
    // 외삽은 기준선 구간 중심 범위 밖 90초/km까지만(임의로 정함 — 한 구간 폭 정도).

    static let trendExtrapolateSec = 90.0

    struct PaceTrend: Equatable {
        let slope: Double        // 지표 변화 / 페이스 1초/km
        let loPace: Double
        let hiPace: Double
    }

    /// 판정 가능한 구간 2개↑, 구간 중심 페이스 폭 20초↑일 때 최소제곱 직선의 기울기.
    static func paceTrend(_ bl: RunningFormBaseline, _ metric: KeyPath<BandBaseline, FormStat?>) -> PaceTrend? {
        let pts: [(x: Double, y: Double)] = bl.bands.values
            .filter(\.isJudgeable)
            .compactMap { b in b[keyPath: metric].map { ((b.paceMin + b.paceMax) / 2, $0.median) } }
        guard pts.count >= 2, let lo = pts.map(\.x).min(), let hi = pts.map(\.x).max(), hi - lo >= 20 else { return nil }
        let mx = pts.map(\.x).reduce(0, +) / Double(pts.count)
        let my = pts.map(\.y).reduce(0, +) / Double(pts.count)
        let sxx = pts.map { ($0.x - mx) * ($0.x - mx) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        let sxy = pts.map { ($0.x - mx) * ($0.y - my) }.reduce(0, +)
        return PaceTrend(slope: sxy / sxx, loPace: lo, hiPace: hi)
    }

    static func trendLegs(_ bl: RunningFormBaseline, mid: FormPhase.PhaseStats, late: FormPhase.PhaseStats,
                                  midGAP: Double, lateGAP: Double) -> [FormNarrative.Metric]? {
        let dPace = lateGAP - midGAP
        func excess(_ key: KeyPath<BandBaseline, FormStat?>, _ a: Double?, _ b: Double?) -> Double? {
            guard let a, let b, let t = paceTrend(bl, key),
                  midGAP >= t.loPace - trendExtrapolateSec, midGAP <= t.hiPace + trendExtrapolateSec,
                  lateGAP >= t.loPace - trendExtrapolateSec, lateGAP <= t.hiPace + trendExtrapolateSec else { return nil }
            return (b - a) - t.slope * dPace
        }
        let cad = excess(\.cadence, mid.cadence, late.cadence)
        let sl = excess(\.strideLength, mid.stride, late.stride)
        let gct = excess(\.groundContact, mid.groundContact, late.groundContact)
        guard cad != nil || sl != nil || gct != nil else { return nil }
        var out: [FormNarrative.Metric] = []
        if let e = cad, let a = mid.cadence, e <= -a * rawCadenceDropFrac { out.append(.cadence) }
        if let e = sl, let a = mid.stride, e <= -a * rawStrideDropFrac { out.append(.stride) }
        if let e = gct, let a = mid.groundContact, e >= a * rawGCTRiseFrac { out.append(.groundContact) }
        return out
    }

    /// 기준선 없을 때 — 페이스가 비슷할 때(GAP 5% 안)만 원값 변화를 다리 신호로 본다.
    /// 느려졌으면 케이던스·보폭·접지 변화가 속도로 설명되므로 판정하지 않는다(nil).
    private static func rawLegs(mid: FormPhase.PhaseStats, late: FormPhase.PhaseStats,
                                midGAP: Double, lateGAP: Double) -> [FormNarrative.Metric]? {
        let hasData = (mid.cadence != nil && late.cadence != nil) || (mid.stride != nil && late.stride != nil)
            || (mid.groundContact != nil && late.groundContact != nil)
        guard hasData, midGAP > 0, abs(lateGAP - midGAP) / midGAP <= rawPaceGateFrac else { return nil }
        var out: [FormNarrative.Metric] = []
        if let a = mid.cadence, let b = late.cadence, a > 0, b < a * (1 - rawCadenceDropFrac) { out.append(.cadence) }
        if let a = mid.stride, let b = late.stride, a > 0, b < a * (1 - rawStrideDropFrac) { out.append(.stride) }
        if let a = mid.groundContact, let b = late.groundContact, a > 0, b > a * (1 + rawGCTRiseFrac) { out.append(.groundContact) }
        return out
    }

    // MARK: - 더위 보정 모델

    /// 드리프트 모델 캐시(`MRDriftCacheStore`) — 엔진이 계산해 둔 것. 앱 실행당 한 번 읽는다(파일 디코드).
    /// 총평·대회 카드·성장 탭 기록이 같은 모델로 보정하도록 한 곳에서 읽는다.
    private static var driftMemo: MRDriftModel?? = nil
    static var cachedDrift: MRDriftModel? {
        if let m = driftMemo { return m }
        let m = MRDriftCacheStore.load()?.drift.model
        driftMemo = .some(m)
        return m
    }

    // MARK: - 문장 (총평 줄·대회 카드 공용)

    /// 짧은 상태어 — 총평 줄
    static func state(_ r: Result) -> String {
        let L = AppLanguage.shared
        switch r.kind {
        case .held:
            return r.isFastFinish ? L.s("후반 가속까지 유지", "Held with a fast finish", ja: "後半の加速まで維持")
                                  : L.s("끝까지 유지", "Held to the end", ja: "最後まで維持")
        case .legs:     return L.s("다리가 먼저 지침", "Legs tired first", ja: "脚が先に疲れた")
        case .cardio:   return L.s("심박이 먼저 오름", "HR rose first", ja: "心拍が先に上がった")
        case .energy:   return L.s("후반 힘 빠짐", "Ran low late", ja: "後半の失速")
        case .combined: return L.s("다리·심박 함께", "Legs and HR together", ja: "脚と心拍の両方")
        }
    }

    /// 근거 — 중반→후반 페이스 · 심박 · 효율 · 무거워진 폼 지표. 모르는 값은 말하지 않는다.
    /// 더위는 효율 계산에서 이미 뺐다(`heatAdjustBpm`) — 1bpm 이상이면 "더위 몫 N bpm 빼고"로 적는다. `heatDeltaBpm`은 호환용(사용 안 함).
    static func evidence(_ r: Result, heatDeltaBpm: Double? = nil) -> String {
        let L = AppLanguage.shared
        var pieces: [String] = []
        if r.usesFlatEquivalent, let mg = r.midGAPSecPerKm, let lg = r.lateGAPSecPerKm {
            // 효율(%)이 평지 환산으로 계산되니 페이스도 같은 값으로 — 실측과 섞으면 숫자가 서로 안 맞는다
            pieces.append(L.s("중반→후반 평지 환산 페이스 \(mrFormatPace(mg))→\(mrFormatPace(lg))",
                              "mid→late flat-equivalent pace \(mrFormatPace(mg))→\(mrFormatPace(lg))", ja: "中盤→後半の平地換算ペース \(mrFormatPace(mg))→\(mrFormatPace(lg))"))
        } else {
            pieces.append(L.s("중반→후반 페이스 \(mrFormatPace(r.mid.paceSecPerKm))→\(mrFormatPace(r.late.paceSecPerKm))",
                              "mid→late pace \(mrFormatPace(r.mid.paceSecPerKm))→\(mrFormatPace(r.late.paceSecPerKm))", ja: "中盤→後半のペース \(mrFormatPace(r.mid.paceSecPerKm))→\(mrFormatPace(r.late.paceSecPerKm))"))
        }
        if let a = r.mid.avgHR, let b = r.late.avgHR {
            let ai = Int(a.rounded()), bi = Int(b.rounded())
            pieces.append(L.s("심박 \(ai)→\(bi)", "HR \(ai)→\(bi)", ja: "心拍 \(ai)→\(bi)"))
        }
        if let d = r.decouplingPct, !r.isFastFinish {
            // 10% 미만은 소수 한 자리 — 문턱(5%) 근처에서 "5%"로 반올림돼 판정과 어긋나 보이지 않게
            let n = abs(d) < 10 ? String(format: "%.1f", abs(d)) : String(format: "%.0f", abs(d))
            if r.heatAdjustBpm >= 1 {
                pieces.append(L.s("더위 몫 \(Int(r.heatAdjustBpm.rounded()))bpm 빼고", "after removing \(Int(r.heatAdjustBpm.rounded())) bpm of heat", ja: "暑さの分\(Int(r.heatAdjustBpm.rounded()))bpmを除いて"))
            }
            if d >= 0.5 {
                pieces.append(L.s("같은 속도에 심박 \(n)% 더 듦", "\(n)% more HR per speed", ja: "同じ速度で心拍が\(n)%多く必要"))
            } else if d <= -0.5 {
                pieces.append(L.s("같은 속도에 심박 \(n)% 덜 듦", "\(n)% less HR per speed", ja: "同じ速度で心拍が\(n)%少なく済む"))
            } else {
                pieces.append(L.s("심박 효율 그대로", "HR efficiency unchanged", ja: "心拍効率は変わらず"))
            }
        }
        if !r.legMetrics.isEmpty {
            let names = r.legMetrics.map { m -> String in
                switch m {
                case .cadence:       return L.s("케이던스↓", "cadence↓", ja: "ケイデンス↓")
                case .stride:        return L.s("보폭↓", "stride↓", ja: "ストライド↓")
                case .groundContact: return L.s("지면접촉↑", "ground contact↑", ja: "接地時間↑")
                case .verticalOsc:   return L.s("수직진폭↑", "vertical osc↑", ja: "上下動↑")
                }
            }
            let joined = names.joined(separator: " ")
            pieces.append(r.legMethod == .paceTrend
                ? L.s("느려진 속도 몫을 빼고도 \(joined)", "\(joined) beyond what the slowdown explains", ja: "遅くなった速度の分を除いても\(joined)")
                : joined)
            // 다리 신호 + 90분↑에서 페이스·심박이 함께 떨어졌으면 에너지 고갈이 겹쳤을 수 있다(보급 기록 없음)
            if r.durationMin >= energyMinDurationMin, r.paceChangeSec >= slowdownSec,
               let h = r.hrChange, h <= -energyHRDropBpm {
                pieces.append(L.s("심박도 함께 내려가 보급 부족이 겹쳤을 수 있습니다",
                                  "HR fell too — low fuel may have added to it", ja: "心拍も一緒に下がっており、補給不足が重なった可能性があります"))
            }
        }
        if let o = onsetPiece(r) { pieces.append(o) }
        if r.kind == .energy {
            pieces.append(L.s("보급 기록이 없어 추정입니다", "estimated — no fueling data", ja: "補給の記録がないため推定です"))
        }
        return pieces.joined(separator: " · ")
    }

    /// 시작 지점 절 — 유지 날에는 말하지 않는다. 효율이 페이스보다 먼저(또는 페이스는 끝까지 유지)일 때
    /// "심박 효율 22km부터↓ · 페이스 28km부터↓", 페이스만 떨어졌으면 "페이스 28km부터↓".
    /// 심박 효율 시점은 판정에 심박이 들어간 날(심박이 먼저·함께)에만 — 다리·에너지 판정에 "심박 효율 N km부터↓"가 붙으면
    /// 시점 문턱(3%)이 판정 문턱(5%)보다 낮아 심박이 원인인 것처럼 읽힌다(실례 6/30: 다리 · 효율 4.0% · "심박 효율 4km부터↓").
    static func onsetPiece(_ r: Result) -> String? {
        guard r.kind != .held else { return nil }
        let L = AppLanguage.shared
        func km(_ v: Double) -> String { String(format: "%.0f", v) }
        let hrInVerdict = r.kind == .cardio || r.kind == .combined
        switch (hrInVerdict ? r.efficiencyOnsetKm : nil, r.paceOnsetKm) {
        case let (e?, p?) where e < p:
            return L.s("심박 효율 \(km(e))km부터↓, 페이스는 \(km(p))km부터↓",
                       "HR efficiency slipped from \(km(e)) km, pace from \(km(p)) km", ja: "心拍効率は\(km(e))kmから↓、ペースは\(km(p))kmから↓")
        case let (e?, nil):
            return L.s("심박 효율 \(km(e))km부터↓, 페이스는 유지",
                       "HR efficiency slipped from \(km(e)) km while pace held", ja: "心拍効率は\(km(e))kmから↓、ペースは維持")
        case let (_, p?):
            return L.s("페이스 \(km(p))km부터↓", "pace slipped from \(km(p)) km", ja: "ペースは\(km(p))kmから↓")
        default:
            return nil
        }
    }

    /// 다음 행동 — 유형별 대책(영상 요지: 거리만 늘리지 말고 무너지는 원인에 맞춰 훈련을 나눈다).
    /// - isRace: 대회면 "다음 대회" 기준 문장.
    /// - isLongRun: 롱런 거리인가 — 아니면 "다음 롱런은" 대신 "다음 러닝은"(60분 넘는 평소 거리 러닝에도 진단이 붙는다)
    /// - startedEasy: 초반이 이미 중반보다 느렸나 — 그러면 "초반을 더 편하게 시작하고"를 뺀다
    static func next(_ r: Result, heatDeltaBpm: Double? = nil, isRace: Bool = false, isLongRun: Bool = true,
                     startedEasy: Bool = false) -> String? {
        let L = AppLanguage.shared
        let hot = (heatDeltaBpm ?? 0) >= RunSummary.heatNoteMinBpm
        switch r.kind {
        case .held:
            if r.isFastFinish { return nil }
            return isRace
                ? L.s("끝까지 달리기를 남겼습니다. 다음 대회는 목표 페이스를 조금 올려 봐도 좋습니다.",
                      "You kept your running to the end. You could aim a little faster next race.", ja: "最後まで走りを保ちました。次のレースは目標ペースを少し上げてもよさそうです。")
                : L.s("다음 롱런은 마지막 15분을 목표 대회 페이스로 올려 보세요 — 지친 상태에서 페이스를 지키는 연습입니다.",
                      "On your next long run, lift the last 15 minutes to goal race pace — practice holding pace while tired.", ja: "次のロング走は最後の15分を目標レースペースに上げてみてください — 疲れた状態でペースを守る練習です。")
        case .legs:
            return isRace
                ? L.s("30km 이상을 버티는 롱런을 늘리기보다, 편한 페이스 롱런을 꾸준히 쌓고 근력·점프 운동을 주 2회 넣어 보세요.",
                      "Rather than grinding out 30 km+ long runs, keep stacking easy-paced long runs and add strength and jump work twice a week.", ja: "30km以上耐えるロング走を増やすより、楽なペースのロング走を継続し、筋力・ジャンプ系トレーニングを週2回入れてみてください。")
                : L.s("거리를 무리하게 늘리기보다, 편한 페이스 롱런을 꾸준히 쌓고 근력·점프 운동을 주 2회 넣어 보세요.",
                      "Rather than forcing more distance, keep stacking easy-paced long runs and add strength and jump work twice a week.", ja: "距離を無理に伸ばすより、楽なペースのロング走を継続し、筋力・ジャンプ系トレーニングを週2回入れてみてください。")
        case .cardio:
            if hot {
                return L.s("더운 날은 수분·나트륨을 챙기고 페이스를 5~10초/km 늦추세요.",
                           "On hot days, keep up fluids and sodium and ease pace by 5–10 s/km.", ja: "暑い日は水分・ナトリウムを補給し、ペースを5~10秒/km落としてください。")
            }
            return isRace
                ? L.s("다음 대회는 초반을 5~10초/km 늦게 시작하고, 롱런 후반에 목표 페이스를 넣어 지친 상태의 페이스를 연습해 보세요.",
                      "Start your next race 5–10 s/km slower, and practice goal pace late in long runs.", ja: "次のレースは序盤を5~10秒/km遅く入り、ロング走の後半に目標ペースを入れて疲れた状態でのペースを練習してみてください。")
                : isLongRun
                    ? L.s("다음 롱런은 중반 페이스를 10초/km 늦춰 보세요. 주 1회 템포 20분이 같은 페이스의 심박을 낮춰 줍니다.",
                          "Ease mid-run pace by 10 s/km next long run. A weekly 20-minute tempo lowers HR at the same pace.", ja: "次のロング走は中盤のペースを10秒/km落としてみてください。週1回20分のテンポ走が同じペースでの心拍を下げてくれます。")
                    : L.s("다음 러닝은 중반 페이스를 10초/km 늦춰 보세요. 주 1회 템포 20분이 같은 페이스의 심박을 낮춰 줍니다.",
                          "Ease mid-run pace by 10 s/km next run. A weekly 20-minute tempo lowers HR at the same pace.", ja: "次のランは中盤のペースを10秒/km落としてみてください。週1回20分のテンポ走が同じペースでの心拍を下げてくれます。")
        case .energy:
            return isRace
                ? L.s("다음 대회는 30~40분부터 탄수화물을 나눠 먹고, 롱런에서 같은 보급을 미리 연습해 두세요.",
                      "Next race, start carbs at 30–40 minutes and rehearse the same fueling in long runs.", ja: "次のレースは30~40分から炭水化物を分けて摂り、ロング走で同じ補給を事前に練習しておいてください。")
                : L.s("90분 넘는 롱런은 30~40분부터 시간당 30~60g 탄수화물을 나눠 먹어 보세요. 초반 10분은 목표보다 느리게 달리세요.",
                      "On runs over 90 minutes, take 30–60 g of carbs per hour from 30–40 minutes in, and start the first 10 minutes easier.", ja: "90分を超えるロング走は、30~40分から1時間あたり30~60gの炭水化物を分けて摂ってみてください。最初の10分は目標より遅く走ってください。")
        case .combined:
            if startedEasy {
                return L.s("긴 롱런 한 번보다 주간 거리를 꾸준히 쌓아 기본 지구력을 올려 보세요.",
                           "Build base endurance with steady weekly volume rather than one big long run.", ja: "長いロング走1回より週間距離を継続して積んで基礎持久力を上げてみてください。")
            }
            return L.s("초반을 더 편하게 시작하고, 긴 롱런 한 번보다 주간 거리를 꾸준히 쌓아 기본 지구력을 올려 보세요.",
                       "Start easier, and build base endurance with steady weekly volume rather than one big long run.", ja: "序盤をもっと楽に入り、長いロング走1回より週間距離を継続して積んで基礎持久力を上げてみてください。")
        }
    }
}

// MARK: - 기록 한 점 — 성장 탭 '후반 내구성' 카드

struct LateRunPoint: Identifiable, Equatable {
    static let windowWeeks = 16
    /// 카드가 요약 문장·유형 줄에 쓰는 최근 러닝 수
    static let recentCount = 6
    /// 추세 문장 — 앞 절반 대 뒤 절반 평균 효율 하락률 차이가 이 이상(%p)이어야 "좋아짐/나빠짐"(임의로 정함)
    static let trendDeltaPct = 1.5

    let id: UUID
    let date: Date
    let distanceKm: Double
    let kind: LateRunDiagnosis.Kind
    /// 중반 대비 후반 효율 하락률(%). 후반 가속·심박 없음이면 nil(추세 차트에서 제외).
    let decouplingPct: Double?
    let efficiencyOnsetKm: Double?
    /// 후반 10초/km↑ 가속(계획된 마무리) — 카드 유형 줄에 '가속'으로 표시, 추세 차트에선 제외(decouplingPct nil)
    var isFastFinish: Bool = false

    /// 최근 러닝 요약 — 가장 많은 유형과 횟수. 동률이면 최근 쪽 유형.
    static func summary(_ pts: [LateRunPoint]) -> (kind: LateRunDiagnosis.Kind, count: Int, total: Int)? {
        let recent = Array(pts.suffix(recentCount))
        guard recent.count >= 2 else { return nil }
        var best: (LateRunDiagnosis.Kind, Int)? = nil
        for p in recent.reversed() {
            let c = recent.filter { $0.kind == p.kind }.count
            if best == nil || c > best!.1 { best = (p.kind, c) }
        }
        return best.map { ($0.0, $0.1, recent.count) }
    }

    /// 효율 하락률 추세 — 앞 절반 평균 − 뒤 절반 평균(양수 = 좋아짐). 점 4개 미만이면 nil.
    static func trendDelta(_ pts: [LateRunPoint]) -> Double? {
        let v = pts.compactMap(\.decouplingPct)
        guard v.count >= 4 else { return nil }
        let h = v.count / 2
        let early = v.prefix(h), late = v.suffix(v.count - h)
        return early.reduce(0, +) / Double(early.count) - late.reduce(0, +) / Double(late.count)
    }

    /// 카드 요약 문장 — 대상이 끊김 없는 60분 이상 러닝·대회라 "롱런"이 아니라 "끊김 없는 긴 러닝"으로 부른다(10km 이지런도 들어옴).
    /// 전부 같은 유형이면 "N번 모두", 아니면 "N번 중 M번".
    static func sentence(_ pts: [LateRunPoint]) -> String? {
        guard let s = summary(pts) else { return nil }
        let L = AppLanguage.shared
        let n = s.total, c = s.count
        let all = c == n
        let headKo = all ? "최근 끊김 없는 긴 러닝 \(n)번 모두" : "최근 끊김 없는 긴 러닝 \(n)번 중 \(c)번"
        let headEn = all ? "In all of your last \(n) unbroken long runs" : "In \(c) of your last \(n) unbroken long runs"
        let headJa = all ? "最近の途切れのない長いラン\(n)回すべてで" : "最近の途切れのない長いラン\(n)回中\(c)回で"
        switch s.kind {
        case .held:
            return L.s("\(headKo) 후반까지 달리기를 남겼습니다.", "\(headEn), you kept your running to the end.", ja: "\(headJa)、後半まで走りを保ちました。")
        case .cardio:
            return L.s("\(headKo) 심박이 먼저 올랐습니다. 다리보다 심폐가 먼저 한계에 닿는 편입니다.",
                       "\(headEn), HR rose first — your cardio tends to hit the limit before your legs.", ja: "\(headJa)、心拍が先に上がりました。脚より心肺が先に限界に達する傾向です。")
        case .legs:
            return L.s("\(headKo) 다리가 먼저 지쳤습니다. 심폐보다 근지구력이 먼저 한계에 닿는 편입니다.",
                       "\(headEn), legs tired first — muscular endurance tends to give out before cardio.", ja: "\(headJa)、脚が先に疲れました。心肺より筋持久力が先に限界に達する傾向です。")
        case .energy:
            return L.s("\(headKo) 후반에 힘이 빠졌습니다. 보급을 점검해 볼 만합니다.",
                       "\(headEn), you ran low late — worth checking your fueling.", ja: "\(headJa)、後半に失速しました。補給を見直してみる価値があります。")
        case .combined:
            return L.s("\(headKo) 다리와 심박이 함께 무너졌습니다.",
                       "\(headEn), legs and HR faded together.", ja: "\(headJa)、脚と心拍が一緒に崩れました。")
        }
    }

    /// 추세 문장 — 효율 하락률이 줄면 후반 내구성이 좋아지는 것
    static func trendSentence(_ pts: [LateRunPoint]) -> String? {
        guard let d = trendDelta(pts) else { return nil }
        let L = AppLanguage.shared
        let n = String(format: "%.1f", abs(d))
        if d >= trendDeltaPct {
            return L.s("후반 효율 하락이 이전보다 \(n)%p 줄었습니다 — 후반 내구성이 좋아지고 있습니다.",
                       "Late-run efficiency loss is down \(n) pts — your durability is improving.", ja: "後半の効率低下が以前より\(n)ポイント減りました — 後半の耐久力が上がっています。")
        }
        if d <= -trendDeltaPct {
            return L.s("후반 효율 하락이 이전보다 \(n)%p 늘었습니다. 최근 롱런 강도나 회복을 살펴보세요.",
                       "Late-run efficiency loss is up \(n) pts. Check recent long-run intensity or recovery.", ja: "後半の効率低下が以前より\(n)ポイント増えました。最近のロング走の強度や回復を見直してください。")
        }
        return L.s("후반 효율 하락은 이전과 비슷합니다.", "Late-run efficiency loss is about the same as before.", ja: "後半の効率低下は以前と同程度です。")
    }
}
