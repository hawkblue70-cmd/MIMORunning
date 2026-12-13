import Testing
import Foundation
@testable import MIMORunning

/// 이지런 후반 — 심박 상한을 지키려 늦춘 감속을 "무거워짐"·"페이스 무너짐"으로 읽지 않는다(2026-12-13 사용자).
/// 상한 136~137을 지키려 40~50분 뒤 페이스를 늦추면 같은 페이스에도 심박이 오르는 드리프트 때문이고,
/// 느려진 만큼의 지면접촉↑·케이던스↓는 폼이 무거워진 게 아니다. 느려진 몫을 빼고도 나빠졌으면 피로로 남긴다.
@Suite("FormPhase 이지런 후반 심박 지키기", .korean)
@MainActor
struct FormPhaseHRPacedTests {

    private func split(_ id: Int, pace: Double, hr: Int?, cad: Int? = 175, sl: Double? = 0.92,
                       gct: Double? = 255, vo: Double? = 8.4) -> SplitData {
        SplitData(id: id, distanceM: 1000, duration: pace,
                  avgHeartRate: hr, avgCadence: cad, avgPower: nil,
                  avgGroundContactTime: gct, avgStrideLength: sl, avgVerticalOscillation: vo)
    }

    private func stat(_ median: Double, sd: Double) -> FormStat {
        FormStat(median: median, sd: sd, count: 30, p10: nil, p90: nil)
    }

    /// 평소 범위(±1.2SD): 케이던스 171~179 · 보폭 0.88~0.96 · 접지 245~265 — 페이스와 무관한 고정 범위
    private var band: FormPhase.BandStats {
        FormPhase.BandStats(cadence: stat(175, sd: 3), stride: stat(0.92, sd: 0.03), groundContact: stat(255, sd: 8))
    }

    /// 10km — 1~7km 6'30" · 심박 135, 8~10km 6'50" · 심박 `lateHR`(접지 272·케이던스 170 = 느려진 만큼의 변화)
    private func run(lateHR: Int = 136, lateStride: Double = 0.92) -> [SplitData] {
        (1...7).map { split($0, pace: 390, hr: 135) }
            + (8...10).map { split($0, pace: 410, hr: lateHR, cad: 170, sl: lateStride, gct: 272) }
    }

    /// `FormPhase.result`의 후처리와 같은 순서 — 기준선이 없어(추세 없음) 접지·케이던스는 느려진 몫으로 본다
    private func judge(_ splits: [SplitData], type: WorkoutType = .easy, cap: Int? = 137) -> FormPhase.Result? {
        guard let r = FormPhase.classify(splits: splits, easyFrame: type == .easy, bandFor: { _ in band }) else { return nil }
        guard let hp = FormPhase.hrPacedSlowdown(mid: r.phases.mid, late: r.phases.late, workoutType: type, easyCap: cap,
                                                 baseline: nil, midGAP: r.phases.mid.paceSecPerKm,
                                                 lateGAP: r.phases.late.paceSecPerKm, fatigue: FormPhase.lateFatigueSet(r))
        else { return r }
        return FormPhase.applyHRPaced(r, hp)
    }

    @Test func hrHeldUnderCapIsNotFade() {
        // 고치기 전: 20초 느려졌는데 심박 그대로 → "페이스 무너짐"
        #expect(FormPhase.classify(splits: run(), easyFrame: true, bandFor: { _ in band })?.late == .faded(paceDropSec: 20))
        let r = judge(run())
        #expect(r?.late == .hrPaced(paceDropSec: 20))
        #expect(r?.hrPaced?.explained == [.cadence, .groundContact])
        #expect(FormPhase.shortState(r!) == "이지 상한 지키며 후반 감속")
        #expect(FormPhase.sentence(r!, isLongDistance: true) ==
                "마지막 3km엔 이지 상한(137) 아래로 심박을 지키며 페이스를 20초/km 늦췄습니다. "
                + "오래 달리면 같은 페이스에도 심박이 오릅니다(심박 드리프트). 케이던스·지면접촉 변화는 느려진 만큼입니다.")
    }

    @Test func withoutCapSaysHRValue() {
        let r = judge(run(), cap: nil)
        #expect(FormPhase.shortState(r!) == "심박 지키며 후반 감속")
        #expect(FormPhase.sentence(r!, isLongDistance: false).hasPrefix("마지막 3km엔 심박을 136 안팎으로 지키며 페이스를 20초/km 늦췄습니다."))
    }

    @Test func strideBeyondPaceStaysHeavier() {
        // 보폭이 느려진 몫(0.92×390/410≈0.875)보다 더 줄었다 — 힘들어서 늦춘 날
        let r = judge(run(lateStride: 0.84))
        #expect(r?.late == .heavier([.stride]))
        #expect(FormPhase.shortState(r!) == "마지막 3km 살짝 무거워짐")
        #expect(FormPhase.sentence(r!, isLongDistance: false) ==
                "마지막 3km엔 이지 상한(137) 아래로 심박을 지키며 페이스를 20초/km 늦췄는데, 느려진 만큼보다 보폭이 줄었습니다.")
    }

    @Test func notEasyTypeUnchanged() {
        #expect(judge(run(), type: .general)?.late == .faded(paceDropSec: 20))
        #expect(judge(run(), type: .longRun)?.late == .faded(paceDropSec: 20))
    }

    @Test func lsdCounts() {
        #expect(judge(run(), type: .lsd)?.late == .hrPaced(paceDropSec: 20))
    }

    @Test func hrRoseIsNotHeld() {
        // 느려졌는데도 심박이 +6 — 상한을 지킨 게 아니라 드리프트를 못 막은 것
        #expect(judge(run(lateHR: 141), cap: 150)?.late == .faded(paceDropSec: 20))
    }

    @Test func overCapIsNotHeld() {
        // 중반부터 상한(130) 위 — 상한을 지킨 러닝이 아니다
        #expect(judge(run(), cap: 130)?.late == .faded(paceDropSec: 20))
    }

    @Test func heldStaysHeld() {
        // 느려졌어도 폼 지표가 범위 안이면 원래대로 "끝까지 유지"
        let splits = (1...7).map { split($0, pace: 390, hr: 135) } + (8...10).map { split($0, pace: 402, hr: 136) }
        let r = judge(splits)
        #expect(r?.late == .held)
        #expect(r?.hrPaced == nil)
    }
}
