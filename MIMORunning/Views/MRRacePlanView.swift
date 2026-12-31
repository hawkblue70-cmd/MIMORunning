import SwiftUI
import SwiftData

/// H:MM 형식 — 범위 표시용 (mrFormatDisplay보다 짧게)
private func mrFormatHM(_ minutes: Double) -> String {
    let total = Int(minutes.rounded())
    return "\(total / 60):\(String(format: "%02d", total % 60))"
}

private let mrAccent = Color(red: 0.48, green: 0.36, blue: 0.98)
/// 어두운 바탕 위 보라 글자·아이콘용 — mrAccent는 글자로 쓰면 어둡다. mrAccent는 막대·점·칩 바탕에만 쓴다.
private let mrAccentText = Theme.violetText
private let mrCard   = Color(red: 0.11, green: 0.11, blue: 0.12)
private let mrGood   = Color(red: 0.30, green: 0.80, blue: 0.55)
private let mrWarn   = Color(red: 0.95, green: 0.68, blue: 0.25)

/// 플랜 빌드 시점에 한국어로 생성된 breakdown 문자열을 표시 시점에 번역.
/// 캐시된 플랜에도 적용되도록 view layer에서 처리한다.
/// 훈련일지 카드의 예정 주 문구도 같이 쓴다(2026-10-07).
func localizedBreakdown(_ raw: String) -> String {
    let s = mrBreakdownDisplay(raw)
    if AppLanguage.shared.isJapanese {
        // 긴 구절부터 — "롱런"·"대회"를 먼저 바꾸면 구절이 안 맞는다
        return s
            .replacingOccurrences(of: "(이번 주 롱런)", with: "(今週のロング走)")
            .replacingOccurrences(of: "(대회 이틀 뒤)", with: "(レースの2日後)")
            .replacingOccurrences(of: "대회 전 2~3일은 가볍게", with: "レース前の2~3日は軽めに")
            .replacingOccurrences(of: "앞 5~7일 볼륨 −30%", with: "前の5~7日は量を−30%")
            .replacingOccurrences(of: "대회는 가볍게", with: "レースは軽めに")
            .replacingOccurrences(of: "대회 전 주 — ", with: "レースの前の週 — ")
            .replacingOccurrences(of: " 계획을 따릅니다 · ", with: "の計画に従います · ")
            .replacingOccurrences(of: "하프 대회", with: "ハーフレース")
            .replacingOccurrences(of: " 대회", with: "レース")
            .replacingOccurrences(of: "강도는 그대로", with: "強度はそのまま")
            .replacingOccurrences(of: "롱런", with: "ロング走")
            .replacingOccurrences(of: "이지", with: "イージー")
            .replacingOccurrences(of: "짧게", with: "短め")
            .replacingOccurrences(of: "마지막 ", with: "最後の")
            .replacingOccurrences(of: "분은 ", with: "分は")
            .replacingOccurrences(of: "회", with: "回")
            .replacingOccurrences(of: "번", with: "回")
    }
    guard AppLanguage.shared.isEnglish else { return s }
    return s
        .replacingOccurrences(of: "롱런", with: "Long run")
        .replacingOccurrences(of: "이지", with: "Easy")
        .replacingOccurrences(of: "짧게", with: "Short")
        .replacingOccurrences(of: "강도는 그대로", with: "Keep the intensity")
        .replacingOccurrences(of: "마지막 ", with: "last ")
        .replacingOccurrences(of: "분은 ", with: " min at ")
        .replacingOccurrences(of: "(대회 이틀 뒤)", with: " (2 days after)")
        .replacingOccurrences(of: "대회 전 2~3일은 가볍게", with: "easy 2–3 days before")
        .replacingOccurrences(of: "(이번 주 롱런)", with: "(this week's long run)")
        .replacingOccurrences(of: "앞 5~7일 볼륨 −30%", with: "volume −30% for 5–7 days before")
        .replacingOccurrences(of: "대회는 가볍게", with: "race, take it easy")
        .replacingOccurrences(of: "대회 전 주 — ", with: "week before race — ")
        .replacingOccurrences(of: " 계획을 따릅니다 · ", with: " plan · ")
        .replacingOccurrences(of: "하프 대회", with: "Half race")
        .replacingOccurrences(of: " 대회", with: " race")
        .replacingOccurrences(of: "회", with: "x")
        .replacingOccurrences(of: "번", with: "x")
        .replacingOccurrences(of: "× ", with: "× ")   // keep spacing
}

/// 계획 단계 글자 색 — 주차표와 대회 준비 공유 카드가 같이 쓴다. 늘리기(기본)는 nil → 쓰는 쪽의 기본 글자색.
func mrPhaseColor(_ p: String) -> Color? {
    switch p {
    case "테이퍼":      return mrAccentText
    case "회복":        return Color(red: 0.35, green: 0.65, blue: 0.95)
    case "대회 페이스": return mrWarn
    case "대회 주":     return Color(red: 0.98, green: 0.55, blue: 0.40)
    case "유지":        return Color(red: 0.45, green: 0.80, blue: 0.55)
    default:
        // "10K 계획" — 다른 계획을 따르는 주는 대회 주와 같은 계열로
        if MRPlanGovernance.isFollowingPhase(p) { return Color(red: 0.98, green: 0.72, blue: 0.50) }
        return nil
    }
}

/// 계획 단계 이름 번역 — 대회 준비 공유 카드(MRRaceJourneyShareCard)도 같이 쓴다.
func localizedPhase(_ p: String) -> String {
    let L = AppLanguage.shared
    switch p {
    case "늘리기":       return L.s("늘리기", "Build", ja: "積み上げ")
    case "유지":         return L.s("유지", "Maintain", ja: "維持")
    case "회복":         return L.s("회복", "Recovery", ja: "回復")
    case "테이퍼":       return L.s("테이퍼", "Taper", ja: "テーパー")
    case "대회 페이스":  return L.s("대회 페이스", "Race pace", ja: "レースペース")
    case "대회 주":      return L.s("대회 주", "Race week", ja: "レース週")
    default:
        // "10K 계획" — 다른 계획을 따르는 주
        if MRPlanGovernance.isFollowingPhase(p) {
            let label = String(p.dropLast(" 계획".count))
            return L.s("\(label) 계획", "\(label) plan", ja: "\(label)の計画")
        }
        return p
    }
}

// MARK: - 대회 하나

struct MRRacePlanCard: View {
    let check: MRGoalCheck
    /// 현재 등록된 대회 목록 — 주차 표가 삭제된 튠업 대회 언급을 표시 시점에 걸러내는 데 쓴다.
    @EnvironmentObject private var engine: MREngineStore
    var isExpanded: Bool = true
    /// 실제 러닝 기록 — 이행 기호 계산용
    var runs: [MRWorkout] = []
    /// 계획 시작 시점 스냅샷 — 이행 비교 기준
    var snapshot: RacePlanSnapshot? = nil
    /// 회복·테이퍼 주 평균 강도 초과 문구 — 현재 주 행에만 표시
    var recoveryEffortNote: String? = nil
    /// 주차표 러닝 줄 → 러닝 상세. nil이면 줄은 누를 수 없다.
    var onTapRun: ((MRWorkout) -> Void)? = nil
    /// 러닝 종류 읽기 — 진행 중 훈련일지 막대 색(2026-10-07). nil이면 강도 훈련 유형만.
    var manager: HealthKitManager? = nil
    var onToggleCollapse: (() -> Void)? = nil   // trailing closure 를 위해 마지막에
    @State private var showWeeks = false
    @State private var shareJourney: MRRaceJourney?

    /// 진행 중 훈련일지 — 계획 스냅샷이 있고 이미 시작한 계획만(대회 전)
    private var progressJourney: MRRaceJourney? {
        guard let snap = snapshot, !snap.planWeeks.isEmpty else { return nil }
        let from = snap.planWeeks.map(\.monday).min() ?? Date()
        return MRRaceJourney.makeInProgress(
            raceName: race.name, raceDate: race.date, distanceM: race.distanceM,   // 공식 이름 그대로(연도 포함, 2026-11-21)
            planWeeks: snap.planWeeks, goalMin: check.goalMin, projectedMin: plan.projectedFinal,
            runs: runs,
            types: MRRaceJourney.runTypes(manager: manager, runs: runs, from: from,
                                          to: Date().addingTimeInterval(86_400), fallback: engine.pointRunTypes),
            hardStarts: engine.hardRunStarts.union(engine.intenseRuns.keys), pointTypes: engine.pointRunTypes)
    }

    private var plan: MRRacePlan { check.plan }
    private var race: MRTargetRace { check.race }

    /// 달력 날짜로 센다(오늘 자정 → 대회일 자정). 대회 날짜는 UTC 자정(한국 09:00)이라 시각 차로 세면
    /// 매일 오전 9시 이후 하루 적게 나와 D-day 카드·홈·준비 비교 블록과 어긋났다.
    private var daysLeft: Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()),
                                  to: cal.startOfDay(for: race.date)).day ?? 0
    }

    /// 목표와의 거리를 색으로. ⚠ 빨강을 쓰지 않는다.
    ///   빨강은 "틀렸다"로 읽힌다. 여기서 말하려는 건 거리감이지 판정이 아니다.
    private var gapColor: Color {
        guard let g = check.goalMin, let gap = check.gapMin else { return .white }
        let pct = gap / g * 100
        return pct <= 0 ? mrGood : (pct <= 3 ? mrAccentText : mrWarn)
    }

    private func bridgeTextColor(_ text: String) -> Color {
        if text.hasPrefix("회복") { return Color(red: 0.35, green: 0.65, blue: 0.95) }
        if text.hasPrefix("대회 주") { return Color(red: 0.98, green: 0.55, blue: 0.40) }
        if text.hasPrefix("유지") { return Color(red: 0.45, green: 0.80, blue: 0.55) }
        if text.hasPrefix("이 계획 시작") { return mrAccentText }
        return .white.opacity(0.82)
    }

    var body: some View {
        let L = AppLanguage.shared
        if !isExpanded {
            MRRaceCollapsedRow(name: race.name, date: race.date,
                               weekCount: plan.weeks.count, onTap: onToggleCollapse ?? {})
        } else {
        VStack(alignment: .leading, spacing: 0) {

            // 헤더
            HStack(alignment: .firstTextBaseline) {
                Text(race.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RaceBadge.color)   // 대회명 = 대회 뱃지와 같은 노랑
                Spacer(minLength: 8)
                Text(race.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(mrAccentText)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(mrAccent.opacity(0.15))
                    .clipShape(Capsule())
                if onToggleCollapse != nil {
                    Button(action: onToggleCollapse!) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.50))
                            .padding(.leading, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("D-\(daysLeft) · \(L.s("\(plan.weeks.count)주 계획", "\(plan.weeks.count)-week plan", ja: "\(plan.weeks.count)週間の計画"))")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.60))
                .padding(.top, 3)

            if !plan.startNote.isEmpty {
                Text(plan.startNote)
                    .font(.system(size: 12))
                    .foregroundStyle(mrAccentText.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }

            if !plan.bridgeRows.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(plan.bridgeRows.indices, id: \.self) { i in
                        HStack(alignment: .top, spacing: 8) {
                            Text(plan.bridgeRows[i].range)
                                .foregroundStyle(.white.opacity(0.48))
                                .frame(minWidth: 110, maxWidth: 110, alignment: .leading)
                                .monospacedDigit()
                            Text(plan.bridgeRows[i].text)
                                .foregroundStyle(bridgeTextColor(plan.bridgeRows[i].text))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.system(size: 11))
                .padding(.top, 10)
            }

            // 지금 → 계획후
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.s("지금 나가면", "If I start now", ja: "今走ると")).font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.60))
                    Text(mrFormatDisplay(plan.projectedNow))
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                }
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.top, 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.s("계획대로 쌓으면", "On plan", ja: "計画どおり積むと")).font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.60))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(mrFormatDisplay(plan.projectedFinal))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        // 목표 페이스 감각을 계획 기간 내내 — 주차 테이블 "대회 페이스" 문구와 같은 기준(예상 기록)
                        Text(mrFormatPace(plan.projectedFinal * 60 / (plan.distanceM / 1000)) + "/km")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    if plan.projectedFinalLo > 0 {
                        Text("(\(mrFormatHM(plan.projectedFinalLo)) ~ \(mrFormatHM(plan.projectedFinalHi)))")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                    } else if !plan.projectedFinalNote.isEmpty {
                        Text(plan.projectedFinalNote)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }
                Spacer()
            }
            .padding(.top, 16)

            // 목표 대비
            if let goal = check.goalMin, let gap = check.gapMin {
                HStack(spacing: 6) {
                    Text(L.s("목표 \(mrFormatDisplay(goal))", "Goal: \(mrFormatDisplay(goal))", ja: "目標 \(mrFormatDisplay(goal))"))
                        .foregroundStyle(.white.opacity(0.68))
                    Text(gap <= 0
                         ? String(format: L.s("%.0f분 여유", "%.0f min ahead", ja: "%.0f分の余裕"), -gap)
                         : String(format: L.s("%.0f분 %02d초 모자람", "%.0f min %02d sec short", ja: "%.0f分%02d秒不足"), floor(gap),
                                  Int((gap - floor(gap)) * 60)))
                        .foregroundStyle(gapColor)
                        .fontWeight(.semibold)
                }
                .font(.system(size: 13))
                .padding(.top, 12)

                Text(check.verdict)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 레버 — 판정이 아니라 선택지다
            if !check.levers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(check.levers, id: \.self) { lv in
                        HStack(alignment: .top, spacing: 7) {
                            Circle().fill(mrAccent.opacity(0.5))
                                .frame(width: 4, height: 4).padding(.top, 6)
                            Text(lv).font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.82))
                        }
                    }
                }
                .padding(.top, 12)
            }

            // 롱런 진행 막대
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L.s("롱런", "Long run", ja: "ロング走")).font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.60))
                    Spacer()
                    Text(String(format: "%.0f → %.0fkm",
                                plan.startingLongKm > 0 ? plan.startingLongKm : (plan.weeks.first?.longRunKm ?? 0),
                                plan.reachableLongKm))
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(mrAccent)
                            .frame(width: g.size.width
                                   * min(plan.reachableLongKm / plan.targetLongKm, 1))
                    }
                }
                .frame(height: 5)
                // ⚠ 이 줄은 **롱런 준비**에 대한 것이지 목표 달성 여부가 아니다.
                //   "기록 목표 가능"이 목표 미달 문구 옆에 붙으면 모순으로 읽힌다.
                //   부족한 것이 준비인지 기간인지를 구분해서 말한다.
                Text({
                    switch plan.verdict {
                    case "기록 목표 가능":
                        return L.s("롱런 준비는 충분합니다", "Long run prep is sufficient", ja: "ロング走の準備は十分です")
                    case "완주는 충분, 기록은 다음 대회에":
                        return L.s("완주에는 충분한 롱런입니다", "Long run is enough for finishing", ja: "完走には十分なロング走です")
                    default:
                        return L.s("이 기간에는 롱런을 여기까지 올릴 수 있습니다", "This is how far the long run can reach in this timeframe", ja: "この期間ではロング走をここまで伸ばせます")
                    }
                }())
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.60))
            }
            .padding(.top, 18)

            // 주차별 계획 (접힘) · 오른쪽에 진행 중 훈련일지 내보내기(접힌 채로도 보이게, 2026-10-07)
            HStack {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showWeeks.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(L.s(showWeeks ? "주차별 계획 접기" : "주차별 계획 보기", showWeeks ? "Collapse weekly plan" : "Show weekly plan", ja: showWeeks ? "週ごとの計画を閉じる" : "週ごとの計画を見る"))
                        Image(systemName: showWeeks ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    // 한 단계 크게(12→13) · 준비 비교 증가 표시(+37%)와 같은 색
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.positive)
                }
                Spacer(minLength: 8)
                if let j = progressJourney {
                    Button { shareJourney = j } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L.s("훈련일지 내보내기", "Export log", ja: "練習日誌を書き出す"))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(mrAccentText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 16)
            .sheet(item: $shareJourney) { j in MRRaceJourneyShareScreen(journey: j) }

            if showWeeks {
                MRWeekTable(weeks: plan.weeks, histMaxWeeklyKm: plan.histMaxWeeklyKm,
                            runs: runs, snapshotWeeks: snapshot?.planWeeks ?? [],
                            currentRaceLabels: Set(engine.userInput.races.map { mrLabelFor(distanceM: $0.distanceM) }),
                            recoveryEffortNote: recoveryEffortNote,
                            hardRunStarts: engine.hardRunStarts,
                            pointRunTypes: engine.pointRunTypes, runTypes: engine.runTypes,
                            onTapRun: onTapRun)
                    .padding(.top, 12)
            }

            // 젤 보급 제안(주차별 계획과 함께 접힘) — 10km 대는 출발 전만, 하프·풀은 예상 기록 기준 시간·km별
            if showWeeks, let gel = MRGelPlan.build(distanceM: race.distanceM, projectedMin: plan.projectedFinal) {
                MRGelPlanView(plan: gel)
                    .padding(.top, 16)
            }

            // 근거 — 숨기지 않는다
            ForEach(plan.notes, id: \.self) { n in
                Text(n).font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(mrCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } // end isExpanded
    }
}

// MARK: - 주차별 표

struct MRWeekTable: View {
    let weeks: [MRPlanWeek]
    var histMaxWeeklyKm: Double = 0
    /// 실제 러닝 기록 — 이행 기호 계산에 사용
    var runs: [MRWorkout] = []
    /// 스냅샷 주차 — 있으면 이 값이 단일 소스. 재계산 플랜 값을 무시하고 최초 계획을 표시한다.
    var snapshotWeeks: [MRPlanWeekSummary] = []
    /// 현재 등록된 대회 거리 라벨(5K·10K·하프·풀). 스냅샷 주가 이 목록에 없는 대회를 언급하면
    /// **표시할 때만** 라이브 값으로 바꿔 보여준다 — 스냅샷은 손대지 않으므로 대회를 복원하면 원문이 그대로 돌아온다.
    var currentRaceLabels: Set<String> = []
    /// 회복·테이퍼 주 평균 강도 초과 문구 — 현재 주 행에만 표시
    var recoveryEffortNote: String? = nil
    /// 포인트 완료 판정 입력 — 엔진이 홈에서 받은 값(고강도 15일 · 포인트 유형 180일)
    var hardRunStarts: Set<Date> = []
    var pointRunTypes: [Date: WorkoutType] = [:]
    /// 러닝 줄 이름 표시용 유형 전부(이지런·롱런 포함) — 판정에는 쓰지 않는다(2026-12-31 사용자: 이지런도 이름 표시)
    var runTypes: [Date: WorkoutType] = [:]
    /// 끝난 계획(대회 기록의 "계획") — 대회일을 '오늘'로 보고 대회 주까지 모두 끝난 주로 센다.
    /// 예상 칸은 빼고, 행을 펼치면 그 주에 달린 러닝 목록을 보인다. nil이면 진행 중인 계획.
    var finishedRaceDate: Date? = nil
    /// 끝난 계획의 러닝 줄을 눌렀을 때 — 러닝 상세로. nil이면 줄은 누를 수 없다.
    var onTapRun: ((MRWorkout) -> Void)? = nil
    /// '예상' 칸 — 월간 계획(MRMonthlyPlanCard)은 예상 기록이 없어 끈다. 대회 계획은 기본값 그대로.
    var showsProjection: Bool = true
    @State private var expanded: Set<Int> = []

    private var isFinished: Bool { finishedRaceDate != nil }
    /// 기준 '오늘' — 끝난 계획은 대회일(그날 러닝까지 포함), 진행 중이면 지금.
    private var refNow: Date { finishedRaceDate ?? Date() }

    private let dateFmt: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ko_KR")
        df.dateFormat = "M/d"
        return df
    }()

    // MARK: - 스냅샷 기반 헬퍼

    private func isCurrentSnap(_ snap: MRPlanWeekSummary) -> Bool {
        guard !isFinished else { return false }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: refNow)
        let weekStart  = cal.startOfDay(for: snap.monday)
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return false }
        return todayStart >= weekStart && todayStart < weekEnd
    }

    /// 과거·현재 주의 실제 달린 거리. 미래 주는 nil.
    private func actualDataForSnap(_ snap: MRPlanWeekSummary) -> (long: Double, weekly: Double)? {
        let cal = Calendar.current
        let today     = cal.startOfDay(for: refNow)
        let weekStart = cal.startOfDay(for: snap.monday)
        guard weekStart <= today else { return nil }
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return nil }
        let cutoff   = min(weekEnd, cal.date(byAdding: .day, value: 1, to: today) ?? weekEnd)
        let weekRuns = runs.filter { $0.start >= weekStart && $0.start < cutoff }
        let long   = mrKmFloor2(weekRuns.compactMap(\.distanceKm).max() ?? 0)
        let weekly = mrSumKmFloored(weekRuns.compactMap(\.distanceKm))
        return (long, weekly)
    }

    /// 지난 주 기호. 이번 주는 `includeCurrent`일 때 **롱런·주간을 다 채웠으면** 주가 끝나기 전에도 ●(10% 초과면 ▲) —
    /// 덜 채운 이번 주는 주중에 ○를 띄우지 않고 비운다(2026-10-02 사용자: "완료하면 시간에 관계없이 수행 표시"). 미래 주 nil.
    private func complianceSymbolForSnap(_ snap: MRPlanWeekSummary, includeCurrent: Bool = true) -> String? {
        let cal = Calendar.current
        let today     = cal.startOfDay(for: refNow)
        let weekStart = cal.startOfDay(for: snap.monday)
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart), weekStart <= today else { return nil }
        let isCurrent = !isFinished && weekEnd > today
        if isCurrent && !includeCurrent { return nil }
        let cutoff = min(weekEnd, cal.date(byAdding: .day, value: 1, to: today) ?? weekEnd)
        let weekRuns     = runs.filter { $0.start >= weekStart && $0.start < cutoff }
        let actualLong   = mrKmFloor2(weekRuns.compactMap(\.distanceKm).max() ?? 0)
        let actualWeekly = mrSumKmFloored(weekRuns.compactMap(\.distanceKm))
        let sym = weekSymbol(plan: snap, actualLong: actualLong, actualWeekly: actualWeekly)
        if isCurrent { return (sym == symbolBoth || sym == symbolOver) ? sym : nil }
        return sym
    }

    /// 스냅샷 주의 예측 시간 — 재계산 플랜 주에서 날짜 매칭으로 조회.
    private func projectedMinForSnap(_ snap: MRPlanWeekSummary) -> Double? {
        let cal = Calendar.current
        let snapStart = cal.startOfDay(for: snap.monday)
        return weeks.first { cal.startOfDay(for: $0.monday) == snapStart }?.projectedMin
    }

    /// 스냅샷 주의 실행 안내 — 구버전 스냅샷(breakdown=="")은 라이브 플랜 주에서 폴백.
    /// 스냅샷 주가 언급하는 튠업 대회가 삭제됐는가 (단계명 "10K 계획" 또는 문구 안의 거리 라벨).
    /// ⚠ 지난 주는 실제로 따른 기록이라 바꾸지 않는다 — 대회가 끝나면 나 탭이 예정 목록에서 지우므로(deletePastRaces)
    ///   10K 대회 다음 날 하프 계획의 "10K 계획" 주들이 하프 라이브 값(늘리기 17.7…)으로 바뀌고 이행 기호가 ○가 됐다(2026-10-05).
    private func mentionsMissingRace(_ snap: MRPlanWeekSummary) -> Bool {
        let thisMonday = MRPlanGovernance.weekMonday(of: refNow)
        guard Calendar.current.startOfDay(for: snap.monday) >= thisMonday else { return false }
        let text = snap.phase + " " + snap.breakdown
        guard text.contains("대회") || text.contains("계획") else { return false }
        for label in ["5K", "10K", "하프", "풀"] where text.contains(label) {
            if !currentRaceLabels.contains(label) { return true }
        }
        return false
    }

    /// 표시용 스냅샷 주 — 삭제된 대회를 언급하면 라이브 같은 주의 단계·문구로. 데이터는 그대로.
    private func displaySnap(_ snap: MRPlanWeekSummary) -> MRPlanWeekSummary {
        guard mentionsMissingRace(snap),
              let live = weeks.first(where: { Calendar.current.isDate($0.monday, inSameDayAs: snap.monday) })
        else { return snap }
        return MRPlanWeekSummary(idx: snap.idx, monday: snap.monday, phase: live.phase,
                                 longRunKm: live.longRunKm, weeklyKm: live.weeklyKm, breakdown: live.breakdown, point: live.point)
    }

    /// 주차표 구성 줄 — "러닝 5번 — 롱런 14km + 이지 4.5km 3번 + 강도 훈련 1번". 강도 훈련이 이지 한 번을 대신하는
    /// 별도 러닝이라 몇 번 뛰는지가 안 보였다(2026-11-02 사용자: "롱런 1회 이지 3회 강도 1회 이렇게 5회라는 말인가").
    private func compositionText(_ raw: String, point: MRPlanPoint?) -> String {
        let L = AppLanguage.shared
        let bd = localizedBreakdown(raw)
        guard !bd.isEmpty else { return bd }
        let pt = point == nil ? "" : L.s(" + 강도 훈련 1번", " + hard session × 1", ja: " + 強度練習1回")
        guard let easy = mrParsePlanBreakdown(raw).easyRuns else { return bd + pt }
        let n = 1 + easy + (point == nil ? 0 : 1)
        return L.s("러닝 \(n)번 — ", "\(n) runs — ", ja: "ラン\(n)回 — ") + bd + pt
    }

    private func breakdownForSnap(_ snap: MRPlanWeekSummary) -> String {
        // 옛 스냅샷(breakdown 없음)은 라이브 플랜 같은 주로 보완하되,
        // 단계가 다르면 새 문구(대회 페이스 등)가 확정 계획에 새어 들지 않도록 비운다.
        let raw: String
        if snap.breakdown.isEmpty {
            let live = weeks.first { Calendar.current.startOfDay(for: $0.monday) == Calendar.current.startOfDay(for: snap.monday) }
            raw = (live?.phase == snap.phase) ? (live?.breakdown ?? "") : ""
        } else {
            raw = snap.breakdown
        }
        return compositionText(raw, point: snap.point)
    }

    /// 그 주에 한 포인트 — 주차표와 아침 제안이 같은 판정(`mrPointRun`)을 쓴다. 미래 주는 nil.
    private func pointRunIn(week monday: Date, longRunKm: Double) -> MRWorkout? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: monday)
        let weekRuns = runsIn(week: monday)
        guard start <= cal.startOfDay(for: refNow) else { return nil }
        return mrPointRun(weekRuns: weekRuns, longRunKm: longRunKm, hardStarts: hardRunStarts, pointTypes: pointRunTypes)
    }

    /// 그 주(월~일)에 달린 러닝 — 기준 '오늘'(끝난 계획은 대회일)까지만.
    private func runsIn(week monday: Date) -> [MRWorkout] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: monday)
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: start),
              let dayAfter = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: refNow)) else { return [] }
        let end = min(weekEnd, dayAfter)
        return runs.filter { $0.start >= start && $0.start < end }.sorted { $0.start < $1.start }
    }

    private let runDayFmt: DateFormatter = {
        let df = DateFormatter()
        df.locale = AppLanguage.shared.locale
        df.dateFormat = "M/d (E)"
        return df
    }()

    /// 행을 펼치면 — 그 주 러닝 한 줄씩(날짜 · 거리 · 페이스 · 앱 유형). 노랑 = 실제로 한 것. 아직 안 온 주는 그리지 않는다.
    @ViewBuilder
    private func weekRunLines(_ monday: Date) -> some View {
        let L = AppLanguage.shared
        let list = runsIn(week: monday)
        let cal = Calendar.current
        if cal.startOfDay(for: monday) > cal.startOfDay(for: refNow) {
            EmptyView()
        } else if list.isEmpty {
            Text(L.s("이 주에는 러닝이 없습니다", "No runs this week", ja: "この週はランがありません"))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.60))
        } else {
            ForEach(list, id: \.start) { r in
                HStack(spacing: 8) {
                    Text(runDayFmt.string(from: r.start))
                        .frame(width: 64, alignment: .leading)
                        .foregroundStyle(.white.opacity(0.72))
                    Text(r.distanceKm.map { mrRunKm($0) + "km" } ?? "—")
                        .frame(width: 56, alignment: .trailing)
                        .foregroundStyle(Color.yellow)
                    Text(r.paceSecPerKm.map { mrFormatPace($0) + "/km" } ?? "")
                        .foregroundStyle(.white.opacity(0.72))
                    if let t = pointRunTypes[r.start] ?? runTypes[r.start] {
                        Text(t.koreanLabel).foregroundStyle(.white.opacity(0.60))
                    }
                    if onTapRun != nil {
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.45))
                            .accessibilityHidden(true)
                    }
                }
                .font(.system(size: 11, design: .rounded))
                .monospacedDigit()
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .onTapGesture { onTapRun?(r) }
                .accessibilityAddTraits(onTapRun != nil ? .isButton : [])
            }
        }
    }

    /// 강도 훈련 계획 회수와 한 회수 — 끝난 계획 요약 줄. 계획에 강도 훈련이 없으면 nil.
    private var pointSummary: String? {
        let planned = snapshotWeeks.filter { $0.point != nil }
        guard !planned.isEmpty else { return nil }
        let done = planned.filter { pointRunIn(week: $0.monday, longRunKm: $0.longRunKm) != nil }.count
        return AppLanguage.shared.s("강도 훈련 \(done)/\(planned.count)회", "Hard sessions \(done)/\(planned.count)", ja: "強度練習 \(done)/\(planned.count)回")
    }

    /// 포인트 두 줄 — 계획(흰색 0.72) · 한 뒤(노랑 = 실제로 한 것). 설계 7절.
    @ViewBuilder
    private func pointLines(_ pt: MRPlanPoint, monday: Date, longRunKm: Double) -> some View {
        let L = AppLanguage.shared
        // 포인트는 이지에 섞는 게 아니라 이지 한 번을 대신하는 별도 러닝 — 문구로 드러낸다
        Text(pt.dayText + L.s(" · 이지 한 번 대신", " · replaces one easy run", ja: " · イージー1回の代わり"))
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.72))
        if let done = pointRunIn(week: monday, longRunKm: longRunKm) {
            let type = pointRunTypes[done.start].map { " " + $0.koreanLabel } ?? ""
            Text(L.s("강도 훈련 ✓ \(dateFmt.string(from: done.start))\(type)", "Hard session ✓ \(dateFmt.string(from: done.start))\(type)", ja: "強度練習 ✓ \(dateFmt.string(from: done.start))\(type)"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.yellow)   // 노랑 = 실제로 한 것
        }
    }

    // MARK: - 라이브 플랜 헬퍼 (스냅샷 없을 때)

    private func isCurrent(_ w: MRPlanWeek) -> Bool {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: refNow)
        let weekStart  = cal.startOfDay(for: w.monday)
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return false }
        return todayStart >= weekStart && todayStart < weekEnd
    }

    private func complianceSymbol(for w: MRPlanWeek, includeCurrent: Bool = true) -> String? {
        let cal = Calendar.current
        guard let snap = snapshotWeeks.first(where: {
            cal.startOfDay(for: $0.monday) == cal.startOfDay(for: w.monday)
        }) else { return nil }
        return complianceSymbolForSnap(snap, includeCurrent: includeCurrent)
    }

    private func actualData(for w: MRPlanWeek) -> (long: Double, weekly: Double)? {
        let cal = Calendar.current
        let today     = cal.startOfDay(for: refNow)
        let weekStart = cal.startOfDay(for: w.monday)
        guard weekStart <= today else { return nil }
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return nil }
        let cutoff = min(weekEnd, cal.date(byAdding: .day, value: 1, to: today) ?? weekEnd)
        let weekRuns = runs.filter { $0.start >= weekStart && $0.start < cutoff }
        let long   = mrKmFloor2(weekRuns.compactMap(\.distanceKm).max() ?? 0)
        let weekly = mrSumKmFloored(weekRuns.compactMap(\.distanceKm))
        return (long, weekly)
    }

    // MARK: - 공통

    private var complianceSummary: String? {
        let L = AppLanguage.shared
        let syms: [String]
        if !snapshotWeeks.isEmpty {
            // 요약 줄은 "지난 N주" — 끝난 주만 센다
            syms = snapshotWeeks.compactMap { complianceSymbolForSnap($0, includeCurrent: false) }
        } else {
            syms = weeks.compactMap { complianceSymbol(for: $0, includeCurrent: false) }
        }
        guard !syms.isEmpty else { return nil }
        let both = syms.filter { $0 == symbolBoth }.count
        let one  = syms.filter { $0 == symbolOne  }.count
        let none = syms.filter { $0 == symbolNone }.count
        let over = syms.filter { $0 == symbolOver }.count
        var parts: [String] = []
        if over > 0 { parts.append("\(symbolOver) \(over)") }
        if both > 0 { parts.append("\(symbolBoth) \(both)") }
        if one  > 0 { parts.append("\(symbolOne) \(one)")  }
        if none > 0 { parts.append("\(symbolNone) \(none)") }
        let n = syms.count
        if isFinished {
            let head = L.s("계획 \(n)주:", "\(n)-wk plan:", ja: "計画\(n)週:") + " \(parts.joined(separator: " · "))"
            return pointSummary.map { head + " · " + $0 } ?? head
        }
        return L.s("지난 \(n)주:", "Last \(n) wks:", ja: "直近\(n)週:") + " \(parts.joined(separator: " · "))"
    }

    private func phaseColor(_ p: String) -> Color { mrPhaseColor(p) ?? .white.opacity(0.82) }

    private var legendItems: [(phase: String, desc: String)] {
        let L = AppLanguage.shared
        let present = snapshotWeeks.isEmpty
            ? Set(weeks.map(\.phase))
            : Set(snapshotWeeks.map(\.phase))
        // 다른 계획을 따르는 주("10K 계획")는 실제로 나타난 라벨마다 한 줄
        let following: [(phase: String, desc: String)] = present
            .filter { MRPlanGovernance.isFollowingPhase($0) }
            .sorted()
            .map { (phase: $0, desc: L.s("겹치는 주는 그 계획의 롱런·주간을 그대로 따릅니다. 대회가 지나면 이 계획이 이어받습니다",
                                         "Overlapping weeks follow that plan's long run and volume. This plan resumes after that race", ja: "重なる週はその計画のロング走・週間距離にそのまま従います。レースが終わるとこの計画が引き継ぎます")) }
        return following + [
            (phase: "늘리기",       desc: L.s("롱런을 매주 조금씩 늘립니다",                              "Gradually increase long run each week", ja: "ロング走を毎週少しずつ伸ばします")),
            (phase: "유지",         desc: L.s("롱런을 더 늘리지 않고 그 거리에 익숙해집니다",            "Get comfortable at the current long run distance", ja: "ロング走をこれ以上伸ばさず、その距離に慣れます")),
            (phase: "대회 페이스",   desc: L.s("롱런 안에 대회 페이스로 달리는 구간이 들어갑니다",        "Includes race-pace segments within the long run", ja: "ロング走の中にレースペースで走る区間が入ります")),
            (phase: "대회 주",       desc: L.s("계획 안의 튠업 대회. 단거리는 롱런 유지, 하프는 대회가 롱런. 자기 계획이 있는 대회는 그 전 주도 테이퍼", "Tune-up race inside the plan. Short races keep the long run; a half is the long run. A race with its own plan also tapers the week before", ja: "計画内の調整レース。短い距離はロング走を維持、ハーフはレースがロング走。自分の計画があるレースはその前の週もテーパー")),
            (phase: "회복",         desc: L.s("롱런과 주간 거리를 줄입니다. 몸은 쉴 때 좋아집니다",     "Reduce long run and weekly distance. Bodies improve with rest", ja: "ロング走と週間距離を減らします。体は休むときに強くなります")),
            (phase: "테이퍼",       desc: L.s("대회 전 2주, 거리를 절반 이하로 줄입니다",               "2 weeks before race, cut volume below half", ja: "レース前の2週間、距離を半分以下に減らします")),
        ].filter { present.contains($0.phase) }
    }

    // MARK: - Body

    private func autoExpandCurrent() {
        guard expanded.isEmpty else { return }
        if isFinished {
            // 끝난 계획은 대회 주를 펼쳐 둔다 — 마지막에 무엇을 했는지가 먼저 궁금하다
            if let last = snapshotWeeks.last { expanded.insert(last.idx) }
            return
        }
        if !snapshotWeeks.isEmpty {
            // 이번 주와 다음 주 자동 펼침
            for (i, snap) in snapshotWeeks.enumerated() {
                if isCurrentSnap(snap) {
                    expanded.insert(snap.idx)
                    if i + 1 < snapshotWeeks.count {
                        expanded.insert(snapshotWeeks[i + 1].idx)
                    }
                    break
                }
            }
            // 이번 주가 없으면(미래 계획) 첫 주 펼침
            if expanded.isEmpty, let first = snapshotWeeks.first {
                expanded.insert(first.idx)
            }
        } else {
            for (i, w) in weeks.enumerated() {
                if isCurrent(w) {
                    expanded.insert(w.idx)
                    if i + 1 < weeks.count {
                        expanded.insert(weeks[i + 1].idx)
                    }
                    break
                }
            }
            if expanded.isEmpty, let first = weeks.first {
                expanded.insert(first.idx)
            }
        }
    }

    var body: some View {
        let L = AppLanguage.shared
        VStack(spacing: 0) {
            HStack {
                Text(L.s("주", "Wk", ja: "週")).frame(width: 36, alignment: .leading)
                Text(L.s("날짜", "Date", ja: "日付")).frame(width: 40, alignment: .leading)
                Text(L.s("단계", "Phase", ja: "段階")).frame(width: 64, alignment: .leading)
                Text(L.s("롱런", "Long", ja: "ロング走")).frame(maxWidth: .infinity, alignment: .trailing)
                Text(L.s("주간", "Weekly", ja: "週間")).frame(maxWidth: .infinity, alignment: .trailing)
                if !isFinished && showsProjection {
                    Text(L.s("예상", "Target", ja: "予測")).frame(width: 56, alignment: .trailing)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.72))
            .padding(.bottom, 8)

            if !snapshotWeeks.isEmpty {
                // ── 스냅샷 기반 표시 ───────────────────────────────────────
                // 최초 계획 등록 시점의 주차 데이터를 단일 소스로 사용.
                // 이후 플랜 재계산으로 수치가 바뀌어도 이 값은 변하지 않는다.
                ForEach(snapshotWeeks, id: \.idx) { rawSnap in
                    let snap = displaySnap(rawSnap)
                    let isCurr     = isCurrentSnap(snap)
                    let sym        = complianceSymbolForSnap(snap)
                    let actual     = actualDataForSnap(snap)
                    let projMin    = projectedMinForSnap(snap)
                    let longOver   = actual.map { $0.long   > snap.longRunKm * 1.05 } ?? false
                    let weeklyOver = actual.map { $0.weekly > snap.weeklyKm  * 1.05 } ?? false

                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            HStack(spacing: 0) {
                                Text(sym ?? "")
                                    .frame(width: 14, alignment: .leading)
                                    .foregroundStyle(.white.opacity(0.78))
                                Text("\(snap.idx)")
                                    .frame(width: 22, alignment: .leading)
                                    .foregroundStyle(isCurr ? .white : .white.opacity(0.72))
                                    .fontWeight(isCurr ? .semibold : .regular)
                            }
                            .frame(width: 36, alignment: .leading)
                            Text(dateFmt.string(from: snap.monday))
                                .frame(width: 40, alignment: .leading)
                                .foregroundStyle(isCurr ? .white.opacity(0.92) : .white.opacity(0.72))
                                .monospacedDigit()
                            Text(localizedPhase(snap.phase))
                                .frame(width: 64, alignment: .leading)
                                .foregroundStyle(phaseColor(snap.phase))
                            Text(String(format: "%.1f", snap.longRunKm))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .foregroundStyle(.white.opacity(0.85))
                            Text(String(format: "%.0f", snap.weeklyKm))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .foregroundStyle(.white.opacity(0.82))
                            if !isFinished && showsProjection {
                                Group {
                                    if let pm = projMin {
                                        Text(mrFormatDisplay(pm))
                                            .foregroundStyle(.white.opacity(0.82))
                                    } else {
                                        Text("—").foregroundStyle(.white.opacity(0.65))
                                    }
                                }
                                .frame(width: 56, alignment: .trailing)
                            }
                        }
                        .font(.system(size: 12, design: .rounded))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.18)) {
                                if expanded.contains(snap.idx) { expanded.remove(snap.idx) }
                                else { expanded.insert(snap.idx) }
                            }
                        }

                        // 접힌 상태에서도 보여야 하는 한 줄 — 회복·테이퍼 주 경고
                        if isCurr, EffortLoad.isRecoveryPhase(snap.phase), let note = recoveryEffortNote {
                            Text(note)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: "FFD166"))
                                .padding(.leading, 36).padding(.top, 2)
                        }

                        if expanded.contains(snap.idx) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 12) {
                                    HStack(spacing: 3) {
                                        Text(L.s("롱런", "Long", ja: "ロング走")).foregroundStyle(.white.opacity(0.72))
                                        if let a = actual {
                                            Text(mrRunKm(a.long))
                                                .fontWeight(.bold).foregroundStyle(Color.yellow)   // 노랑 = 실제로 한 것
                                            if longOver { Text(symbolOver).foregroundStyle(.white.opacity(0.85)) }
                                        } else {
                                            Text("—").foregroundStyle(.white.opacity(0.65))
                                        }
                                        Text(String(format: "/%.1fkm", snap.longRunKm))
                                            .foregroundStyle(mrAccentText.opacity(0.70))
                                    }
                                    HStack(spacing: 3) {
                                        Text(L.s("주간", "Weekly", ja: "週間")).foregroundStyle(.white.opacity(0.72))
                                        if let a = actual {
                                            Text(mrTotalKm(a.weekly))
                                                .fontWeight(.bold).foregroundStyle(Color.yellow)
                                            if weeklyOver { Text(symbolOver).foregroundStyle(.white.opacity(0.85)) }
                                        } else {
                                            Text("—").foregroundStyle(.white.opacity(0.65))
                                        }
                                        Text(String(format: "/%.0fkm", snap.weeklyKm))
                                            .foregroundStyle(mrAccentText.opacity(0.70))
                                    }
                                    if isCurr {
                                        Text(L.s("진행 중", "In progress", ja: "進行中"))
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundStyle(mrAccentText.opacity(0.88))
                                            .padding(.horizontal, 5).padding(.vertical, 2)
                                            .background(mrAccent.opacity(0.12), in: Capsule())
                                    }
                                }
                                .font(.system(size: 11, design: .rounded))
                                let bd = breakdownForSnap(snap)
                                if !bd.isEmpty {
                                    Text(bd)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.72))
                                }
                                if let pt = snap.point {
                                    pointLines(pt, monday: snap.monday, longRunKm: snap.longRunKm)
                                }
                                weekRunLines(snap.monday)
                                    .padding(.top, 2)
                            }
                            .padding(.leading, 36).padding(.bottom, 4)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.vertical, 5)
                    .background(isCurr ? .white.opacity(0.05) : .clear)
                }
            } else {
                // ── 라이브 플랜 표시 (스냅샷 없을 때) ──────────────────────
                ForEach(weeks, id: \.idx) { w in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            HStack(spacing: 0) {
                                Text(complianceSymbol(for: w) ?? "")
                                    .frame(width: 14, alignment: .leading)
                                    .foregroundStyle(.white.opacity(0.78))
                                Text("\(w.idx)")
                                    .frame(width: 22, alignment: .leading)
                                    .foregroundStyle(isCurrent(w) ? .white : .white.opacity(0.72))
                                    .fontWeight(isCurrent(w) ? .semibold : .regular)
                            }
                            .frame(width: 36, alignment: .leading)
                            Text(dateFmt.string(from: w.monday))
                                .frame(width: 40, alignment: .leading)
                                .foregroundStyle(isCurrent(w) ? .white.opacity(0.92) : .white.opacity(0.72))
                                .monospacedDigit()
                            Text(localizedPhase(w.phase))
                                .frame(width: 64, alignment: .leading)
                                .foregroundStyle(phaseColor(w.phase))
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(String(format: "%.1f", w.longRunKm))
                                    .foregroundStyle(w.isNewMax ? .white : .white.opacity(0.85))
                                    .fontWeight(w.isNewMax ? .semibold : .regular)
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            Text(String(format: "%.0f", w.weeklyKm))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .foregroundStyle(.white.opacity(0.82))
                            Text(mrFormatDisplay(w.projectedMin))
                                .frame(width: 56, alignment: .trailing)
                                .foregroundStyle(.white.opacity(0.82))
                        }
                        .font(.system(size: 12, design: .rounded))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.18)) {
                                if expanded.contains(w.idx) { expanded.remove(w.idx) }
                                else { expanded.insert(w.idx) }
                            }
                        }

                        // 접힌 상태에서도 보여야 하는 한 줄 — 회복·테이퍼 주 경고
                        if isCurrent(w), EffortLoad.isRecoveryPhase(w.phase), let note = recoveryEffortNote {
                            Text(note)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: "FFD166"))
                                .padding(.leading, 36).padding(.top, 2)
                        }

                        if w.isVolRecord && histMaxWeeklyKm > 0 {
                            Text(L.s("└ 지난 1년 최고치(\(Int(histMaxWeeklyKm.rounded()))km)에 도달", "└ Reached 1-yr high (\(Int(histMaxWeeklyKm.rounded())) km)", ja: "└ 直近1年の最高値(\(Int(histMaxWeeklyKm.rounded()))km)に到達"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.leading, 64).padding(.bottom, 2)
                        }

                        if expanded.contains(w.idx) {
                            let actual     = actualData(for: w)
                            let longOver   = actual.map { $0.long   > w.longRunKm * 1.05 } ?? false
                            let weeklyOver = actual.map { $0.weekly > w.weeklyKm  * 1.05 } ?? false
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 12) {
                                    HStack(spacing: 3) {
                                        Text(L.s("롱런", "Long", ja: "ロング走")).foregroundStyle(.white.opacity(0.72))
                                        if let a = actual {
                                            Text(mrRunKm(a.long))
                                                .fontWeight(.bold).foregroundStyle(Color.yellow)   // 노랑 = 실제로 한 것
                                            if longOver { Text(symbolOver).foregroundStyle(.white.opacity(0.85)) }
                                        } else {
                                            Text("—").foregroundStyle(.white.opacity(0.65))
                                        }
                                        Text(String(format: "/%.1fkm", w.longRunKm))
                                            .foregroundStyle(mrAccentText.opacity(0.70))
                                    }
                                    HStack(spacing: 3) {
                                        Text(L.s("주간", "Weekly", ja: "週間")).foregroundStyle(.white.opacity(0.72))
                                        if let a = actual {
                                            Text(mrTotalKm(a.weekly))
                                                .fontWeight(.bold).foregroundStyle(Color.yellow)
                                            if weeklyOver { Text(symbolOver).foregroundStyle(.white.opacity(0.85)) }
                                        } else {
                                            Text("—").foregroundStyle(.white.opacity(0.65))
                                        }
                                        Text(String(format: "/%.0fkm", w.weeklyKm))
                                            .foregroundStyle(mrAccentText.opacity(0.70))
                                    }
                                    if isCurrent(w) {
                                        Text(L.s("진행 중", "In progress", ja: "進行中"))
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundStyle(mrAccentText.opacity(0.88))
                                            .padding(.horizontal, 5).padding(.vertical, 2)
                                            .background(mrAccent.opacity(0.12), in: Capsule())
                                    }
                                }
                                .font(.system(size: 11, design: .rounded))
                                if !w.breakdown.isEmpty {
                                    Text(compositionText(w.breakdown, point: w.point))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.72))
                                }
                                if let pt = w.point {
                                    pointLines(pt, monday: w.monday, longRunKm: w.longRunKm)
                                }
                                weekRunLines(w.monday)
                                    .padding(.top, 2)
                            }
                            .padding(.leading, 36).padding(.bottom, 4)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.vertical, 5)
                    .background(
                        w.isNewMax
                        ? mrAccent.opacity(0.07)
                        : (isCurrent(w) ? .white.opacity(0.05) : .clear)
                    )
                }
            }

            if let summary = complianceSummary {
                Text(summary)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text(isFinished
                 ? L.s("행 탭 → 그 주 실행 안내와 달린 러닝 · 대회 주는 대회일까지", "Tap row → guidance and runs that week · Race week counts up to race day", ja: "行をタップ → その週の実行ガイドと走ったラン · レース週はレース日まで")
                 : L.s("행 탭 → 실제 기록·달린 러닝 또는 실행 안내 · 진한 주 번호 = 이번 주 · 거리는 이지 페이스 기준", "Tap row → actual log & runs or guidance · Bold = current week · Distance at easy pace", ja: "行をタップ → 実際の記録・走ったラン、または実行ガイド · 太字の週番号 = 今週 · 距離はイージーペース基準"))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.65))
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(L.s("● 둘 다 달성  ◐ 하나만 달성  ○ 미달성  ▲ 10% 초과", "● Both met  ◐ One met  ○ Not met  ▲ 10% over", ja: "● 両方達成  ◐ 片方達成  ○ 未達成  ▲ 10%超過"))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.65))
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)

            // 범례
            VStack(alignment: .leading, spacing: 5) {
                ForEach(legendItems, id: \.phase) { item in
                    HStack(alignment: .top, spacing: 6) {
                        Text(localizedPhase(item.phase))
                            .foregroundStyle(phaseColor(item.phase))
                            .frame(width: 68, alignment: .leading)
                        Text(item.desc)
                            .foregroundStyle(.white.opacity(0.60))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 10))
                }
            }
            .padding(.top, 8)
        }
        .onAppear { autoExpandCurrent() }
    }
}

// MARK: - 목표끼리

struct MRGoalLinksView: View {
    let links: [MRGoalLink]

    // ⚠ 다 맞으면 그리지 않는다.
    //   "문제 없습니다"를 말하려고 카드를 쓰지 않는다 —
    //   묻지도 않은 질문에 답하는 셈이 된다.
    private var problems: [MRGoalLink] { links.filter { !$0.inRange } }

    var body: some View {
        if !problems.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(AppLanguage.shared.s("목표 하나가 나머지와 어긋나 있습니다",
                     "One goal is out of line with the others",
                     ja: "目標のひとつがほかと合っていません"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                // 어긋난 것만 보여준다. 맞는 것까지 나열할 이유가 없다.
                ForEach(problems, id: \.name) { l in
                    HStack {
                        Text(l.name).font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.78))
                        Spacer()
                        Text(l.note).font(.system(size: 12))
                            .foregroundStyle(l.isImpossible ? mrWarn : mrAccentText)
                    }
                }

                // 병목이 어느 목표인지 짚어준다 — 이게 이 카드의 존재 이유다.
                if let bottleneck = bottleneckName {
                    Text(AppLanguage.shared.s("\(bottleneck) 목표를 조정하시면 나머지 둘과 맞아떨어집니다.",
                     "Adjust the \(bottleneck) goal and the other two will line up.",
                     ja: "\(bottleneck)の目標を調整すると、ほかの2つと合います。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(mrCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    /// 세 관계 중 두 개에 등장하는 거리가 병목이다.
    private var bottleneckName: String? {
        var count: [String: Int] = [:]
        for p in problems {
            for part in p.name.components(separatedBy: " → ") {
                count[part.trimmingCharacters(in: .whitespaces), default: 0] += 1
            }
        }
        return count.filter { $0.value >= 2 }.max { $0.value < $1.value }?.key
    }
}

// MARK: - 계획 없는 임박 대회 카드

struct MRPlanlessRaceCard: View {
    let race: MRTargetRace
    /// nil이 아니면 이 대회는 그 계획의 "대회 주"로 흡수된 튠업 — 계획 없음 문구 대신 안내
    var enclosingPlanName: String? = nil
    @EnvironmentObject private var engine: MREngineStore

    // 플래너와 동일한 계산식 — 정수 나눗셈으로 주 수를 구한다.
    private var weeksToRace: Int {
        let cal = Calendar.current
        let days = cal.dateComponents([.day],
                                      from: cal.startOfDay(for: Date()),
                                      to:   cal.startOfDay(for: race.date)).day ?? 0
        return max(days / 7, 0)
    }

    private var raceTemp: Double {
        mrSeasonalTemp(runs: engine.runs, for: race.date) ?? MR_REF_TEMP
    }

    private var prediction: MRPrediction? {
        // ⚠ engine.predictions는 표준 조건(15°C) 값이다.
        //   8월 대회에 그대로 쓰면 실제보다 빠르게 나온다.
        mrPredict(efforts: engine.efforts, fit: engine.fit,
                  profile: engine.profile, heat: engine.heat,
                  asOf: Date(), targetTempC: raceTemp, anchorPool: engine.anchorPool)
            .first { abs($0.distanceM - race.distanceM) / race.distanceM < 0.02 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(race.name).font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RaceBadge.color)   // 대회명 = 대회 뱃지와 같은 노랑
                Spacer()
                Text(race.label).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mrAccentText)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(mrAccent.opacity(0.15)).clipShape(Capsule())
            }
            if let name = enclosingPlanName {
                Text(AppLanguage.shared.s("「\(name)」 계획 안의 '대회 주'로 들어 있습니다. 별도 계획은 만들지 않습니다. 그 주차의 실행 안내를 따르시면 됩니다.",
                     "This race is a race week inside the \(name) plan, so no separate plan is made. Follow that week's guidance.",
                     ja: "「\(name)」の計画の中の「レース週」に入っています。別の計画は作りません。その週の実行ガイドに従ってください。"))
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            } else if weeksToRace < 3 {
                // ⚠ 3주 미만은 훈련으로 바꿀 수 있는 게 없다.
                Text(AppLanguage.shared.s("대회가 가까워 훈련 계획을 세우지 않습니다. 지금부터는 쌓기보다 아끼는 편이 낫습니다.",
                     "The race is too close for a training plan. From here, saving energy beats building.",
                     ja: "レースが近いため練習計画は立てません。ここからは積むより温存するほうがよいです。"))
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // 기간은 충분하지만 기록·훈련량 부족, 또는 앞선 대회 회복 기간과 겹쳐 계획 생성 불가.
                Text(AppLanguage.shared.s("기록이 부족하거나 앞선 대회의 회복 기간과 겹쳐 계획을 만들지 못했습니다.\n러닝을 몇 번 더 하거나 대회 간격을 확인해 보세요.",
                     "Couldn't build a plan — not enough runs, or it overlaps an earlier race's recovery.\nLog a few more runs or check the gap between races.",
                     ja: "記録が足りないか、前のレースの回復期間と重なるため計画を作れませんでした。\nもう何回か走るか、レースの間隔を確認してください。"))
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let p = prediction {
                Text(AppLanguage.shared.s("지금 상태로 \(mrFormatDisplay(p.midMin)) 정도입니다",
                     "About \(mrFormatDisplay(p.midMin)) at your current fitness",
                     ja: "今の状態で\(mrFormatDisplay(p.midMin))ほどです"))
                    .font(.system(size: 14)).foregroundStyle(.white)
                    .padding(.top, 2)
                Text(String(format: "대회 날 기온을 %.0f°C로 봤습니다 (예년 이맘때 본인 러닝 기준)", raceTemp))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(mrCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - '나' 탭에 넣을 묶음

struct MRRacePlanSection: View {
    @EnvironmentObject var engine: MREngineStore
    /// 회복·테이퍼 주 평균 강도 초과 문구 — MeView가 계산해 내려준다
    var recoveryEffortNote: String? = nil
    /// 러닝 종류 읽기 — 진행 중 훈련일지 막대 색
    var manager: HealthKitManager? = nil
    /// 주차표 러닝 줄 → 러닝 상세 — MeView가 자기 내비게이션으로 연다
    var onTapRun: ((MRWorkout) -> Void)? = nil
    @Query private var snapshots: [RacePlanSnapshot]
    // 가장 가까운 대회 하나만 기본 펼침. nil이면 전체 접힘
    @State private var expandedId: String? = nil

    private func snapshot(for check: MRGoalCheck) -> RacePlanSnapshot? {
        let key = mrArchiveKey(raceDate: check.race.date, distanceM: check.race.distanceM)
        return snapshots.first { mrArchiveKey(raceDate: $0.raceDate, distanceM: $0.distanceM) == key }
    }

    var body: some View {
        VStack(spacing: 14) {
            if case .ready = engine.state {
                if engine.raceItems.isEmpty && !engine.userInput.races.isEmpty {
                    Text(AppLanguage.shared.s("아직 예상 기록을 낼 만한 기록이 부족합니다.\n대회에 준하는 노력이 몇 번 쌓이면 여기에 나타납니다.",
                     "Not enough runs yet to predict a time.\nIt appears here after a few race-level efforts.",
                     ja: "まだ予測タイムを出せるほどの記録がありません。\nレースに近い努力が何回か積み重なるとここに表示されます。"))
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .padding(28)
                }
                MRGoalLinksView(links: mrGoalLinks(engine.userInput.goals))
                ForEach(engine.raceItems) { item in
                    let isExpanded = expandedId == item.id
                    // 카드와 준비 비교 블록을 한 묶음으로 — 블록이 카드에 6pt로 붙고, 대회 사이 간격(14)은 그대로
                    VStack(spacing: 6) {
                        switch item {
                        case .planned(let c):
                            MRRacePlanCard(check: c, isExpanded: isExpanded,
                                           runs: engine.runs, snapshot: snapshot(for: c),
                                           recoveryEffortNote: recoveryEffortNote,
                                           onTapRun: onTapRun, manager: manager) {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    expandedId = isExpanded ? nil : item.id
                                }
                            }
                        case .planless(let r):
                            if isExpanded {
                                MRPlanlessRaceCard(race: r)
                            } else {
                                MRRaceCollapsedRow(name: r.name, date: r.date, weekCount: nil) {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        expandedId = item.id
                                    }
                                }
                            }
                        case .tuneUp(let r, let planName):
                            if isExpanded {
                                MRPlanlessRaceCard(race: r, enclosingPlanName: planName)
                            } else {
                                MRRaceCollapsedRow(name: r.name, date: r.date, weekCount: nil) {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        expandedId = item.id
                                    }
                                }
                            }
                        }

                        // 대회 준비 비교(B) — 펼친 대회에만, 카드 바로 아래
                        if isExpanded, let prep = engine.prepComparisons[item.id] {
                            MRPrepComparisonView(result: prep)
                        }
                    }
                }
            } else if case .loading = engine.state {
                ProgressView().tint(.white).frame(height: 80)
            }
        }
        .onAppear {
            // 처음 또는 아이템이 바뀌었을 때 — 가장 가까운 대회를 기본 펼침
            if expandedId == nil || !engine.raceItems.map(\.id).contains(expandedId ?? "") {
                expandedId = engine.raceItems.first?.id
            }
        }
        .onChange(of: engine.raceItems.map(\.id)) { _, ids in
            if let curr = expandedId, ids.contains(curr) { return }
            expandedId = ids.first
        }
    }
}

// MARK: - 접힌 행

private struct MRRaceCollapsedRow: View {
    let name: String
    let date: Date
    let weekCount: Int?
    let onTap: () -> Void

    private var daysLeft: Int {
        // 달력 날짜로 센다 — 위 카드 머리와 같은 규칙(오전 9시 이후 하루 적게 나오던 문제)
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()),
                                  to: cal.startOfDay(for: date)).day ?? 0
    }

    var body: some View {
        Button(action: onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(RaceBadge.color)   // 대회명 = 대회 뱃지와 같은 노랑
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text("D-\(daysLeft)")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(mrAccentText)
                        if let w = weekCount {
                            Text("· \(AppLanguage.shared.s("\(w)주", "\(w) wks", ja: "\(w)週"))")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.60))
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.50))
            }
            .padding(16)
            .background(mrCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 프리뷰

private func _previewGoalCheck() -> MRGoalCheck {
    let race = MRTargetRace(
        date: Calendar.current.date(byAdding: .weekOfYear, value: 32, to: Date())!,
        distanceM: MRDistance.dF, name: "JTBC 마라톤"
    )
    var plan = MRRacePlan(raceDate: race.date, distanceM: MRDistance.dF)
    plan.projectedNow     = 4 * 60 + 27
    plan.projectedFinal   = 4 * 60 + 7.4
    plan.projectedFinalLo = 4 * 60 + 1.5
    plan.projectedFinalHi = 4 * 60 + 13.8
    plan.reachableLongKm  = 22.0
    plan.targetLongKm     = 28.0
    plan.peakWeeklyKm     = 48.3
    plan.histMaxWeeklyKm  = 39.1
    plan.verdict = "완주는 충분, 기록은 다음 대회에"
    return MRGoalCheck(
        race: race, plan: plan,
        goalMin: 4 * 60, gapMin: 7.4,
        verdict: "조금 모자랍니다. 아래를 바꾸면 메워집니다",
        levers: ["롱런 25km → 4:03:12 ⚠ 32주로는 도달 불가 · 2027 서울마라톤에서는 가능"]
    )
}

private func _previewWeeks() -> [MRPlanWeek] {
    let cal = Calendar.current
    return (1...8).map { i in
        let mon = cal.date(byAdding: .weekOfYear, value: i, to: Date())!
        var w = MRPlanWeek(
            idx: i, monday: mon,
            phase: i > 6 ? "테이퍼" : (i % 4 == 0 ? "회복" : (Double(i) > 6 * 0.75 ? "대회 페이스" : "늘리기")),
            longRunKm: Double(10 + i), longRunMin: Double(70 + i * 5),
            weeklyKm: Double(30 + i * 3),
            projectedMin: 4 * 60 + 18 - Double(i) * 1.5,
            isNewMax: i == 3
        )
        w.isVolRecord = (i == 5)
        w.breakdown = String(format: AppLanguage.shared.s("롱런 %.0fkm + 이지 7km × 3회", "Long run %.0fkm + Easy 7km × 3x", ja: "ロング走 %.0fkm + イージー 7km × 3回"), Double(10 + i))
        return w
    }
}

#Preview("플랜 카드 — 예측 범위") {
    MRRacePlanCard(check: _previewGoalCheck())
        .padding()
        .background(Color.black)
        .preferredColorScheme(.dark)
}

#Preview("주차 표 — 과거 최대 초과 표시") {
    ScrollView { MRWeekTable(weeks: _previewWeeks(), histMaxWeeklyKm: 39.1).padding() }
        .background(Color.black).preferredColorScheme(.dark)
}
