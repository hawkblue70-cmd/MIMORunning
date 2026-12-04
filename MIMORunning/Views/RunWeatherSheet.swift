import SwiftUI

// MARK: - 뛸 시간 창 (설계 2026-12-05-home-weather-design.md)

enum RunWeatherText {
    /// 홈 칸·목록의 시각 — 진행 중이면 "지금"
    static func shortHour(_ date: Date, now: Date) -> String {
        let L = AppLanguage.shared
        if date <= now, now < date.addingTimeInterval(3600) { return L.s("지금", "Now", ja: "今") }
        let h = Calendar.current.component(.hour, from: date)
        return L.s("\(h)시", String(format: "%02d", h), ja: "\(h)時")
    }

    /// 날이 바뀐 시각에는 "내일 7시"
    static func dayHour(_ date: Date, now: Date) -> String {
        let hour = shortHour(date, now: now)
        guard date > now, !Calendar.current.isDate(date, inSameDayAs: now) else { return hour }
        return AppLanguage.shared.s("내일 \(hour)", "tomorrow \(hour)", ja: "明日\(hour)")
    }

    /// "14–17시" / "내일 7–9시"
    static func range(_ w: RunWindow, now: Date) -> String {
        let L = AppLanguage.shared
        let cal = Calendar.current
        let a = cal.component(.hour, from: w.start)
        let b = cal.component(.hour, from: w.end)
        let span = L.s("\(a)–\(b)시", String(format: "%02d:00–%02d:00", a, b), ja: "\(a)–\(b)時")
        guard !cal.isDate(w.start, inSameDayAs: now) else { return span }
        return L.s("내일 \(span)", "Tomorrow \(span)", ja: "明日 \(span)")
    }

    /// 근거 한 줄 — "비 없음 · 체감 4° · 밝은 시간"
    static func reason(_ w: RunWindow) -> String {
        let L = AppLanguage.shared
        let chance = w.hours.map(\.precipChance).max() ?? 0
        let rain = chance < 0.2
            ? L.s("비 없음", "No rain expected", ja: "雨なし")
            : L.s("강수확률 \(RunWeatherRules.rainPercent(chance) ?? 0)%",
                  "\(RunWeatherRules.rainPercent(chance) ?? 0)% chance of rain",
                  ja: "降水確率\(RunWeatherRules.rainPercent(chance) ?? 0)%")
        let feels = Int((w.hours.map(\.feelsC).reduce(0, +) / Double(w.hours.count)).rounded())
        let light = w.hours.allSatisfy(\.isDaylight)
            ? L.s("밝은 시간", "Daylight", ja: "明るい時間")
            : L.s("어두운 시간 포함", "Includes dark hours", ja: "暗い時間を含む")
        return [rain, L.s("체감 \(feels)°", "Feels \(feels)°", ja: "体感\(feels)°"), light].joined(separator: " · ")
    }

    static func name(_ item: OutfitItem) -> String {
        let L = AppLanguage.shared
        return switch item {
        case .singletOrTee:    L.s("싱글렛 또는 반팔", "Singlet or tee", ja: "ランシャツまたは半袖")
        case .shortSleeve:     L.s("반팔", "Short sleeves", ja: "半袖")
        case .thinLongOrTee:   L.s("얇은 긴팔 또는 반팔", "Light long sleeves or tee", ja: "薄手の長袖または半袖")
        case .longSleeve:      L.s("긴팔", "Long sleeves", ja: "長袖")
        case .brushedTop:      L.s("기모 상의", "Fleece-lined top", ja: "裏起毛トップス")
        case .windbreaker:     L.s("바람막이", "Windbreaker", ja: "ウィンドブレーカー")
        case .windJacket:      L.s("방풍 재킷", "Windproof jacket", ja: "防風ジャケット")
        case .waterproofShell: L.s("방수 바람막이", "Waterproof shell", ja: "防水シェル")
        case .shorts:          L.s("반바지", "Shorts", ja: "ショートパンツ")
        case .shortsOrTights:  L.s("반바지 또는 타이즈", "Shorts or tights", ja: "ショートパンツまたはタイツ")
        case .longTights:      L.s("긴 타이즈", "Long tights", ja: "ロングタイツ")
        case .brushedTights:   L.s("기모 타이즈", "Fleece-lined tights", ja: "裏起毛タイツ")
        case .cap:             L.s("모자", "Cap", ja: "キャップ")
        case .brimCap:         L.s("챙 모자", "Brimmed cap", ja: "つば付きキャップ")
        case .water:           L.s("물", "Water", ja: "水")
        case .thinGloves:      L.s("얇은 장갑", "Light gloves", ja: "薄手の手袋")
        case .gloves:          L.s("장갑", "Gloves", ja: "手袋")
        case .winterGloves:    L.s("방한 장갑", "Winter gloves", ja: "防寒手袋")
        case .beanie:          L.s("비니", "Beanie", ja: "ニット帽")
        case .neckWarmer:      L.s("넥워머", "Neck warmer", ja: "ネックウォーマー")
        }
    }
}

struct RunWeatherSheet: View {
    let hours: [RunHour]
    let window: RunWindow?
    let restToday: Bool
    let usesLastRun: Bool
    let now: Date

    @Environment(\.dismiss) private var dismiss
    @State private var picked: Date?

    /// 고른 시간 → 없으면 추천 시작 → 없으면 지금
    private var selected: RunHour? {
        hours.first { $0.date == (picked ?? window?.start) } ?? hours.first
    }

    var body: some View {
        let L = AppLanguage.shared
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    bestCard
                    if let h = selected { outfitCard(h) }
                    list
                    VStack(alignment: .leading, spacing: 6) {
                        if usesLastRun {
                            Text(L.s("최근 러닝 위치 기준입니다.", "Based on your latest run's location.", ja: "直近のランの場所が基準です。"))
                        }
                        Text(L.s("복장은 일반적인 기준입니다.", "Clothing tips are general guidance.", ja: "服装は一般的な目安です。"))
                        WeatherAttributionView()
                    }
                    .font(.caption)
                    .foregroundStyle(Color.mrInk3)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(L.s("뛸 시간", "When to run", ja: "走る時間"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L.s("닫기", "Close", ja: "閉じる")) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private var bestCard: some View {
        let L = AppLanguage.shared
        return card {
            if let w = window {
                Text(L.s("뛰기 좋은 시간", "Best time to run", ja: "走りやすい時間"))
                    .font(.caption).foregroundStyle(Color.mrInk3)
                Text(RunWeatherText.range(w, now: now))
                    .font(.title2.weight(.bold)).foregroundStyle(Color.mrInk1)
                Text(RunWeatherText.reason(w))
                    .font(.subheadline).foregroundStyle(Color.mrInk2)
            } else {
                Text(L.s("앞으로 24시간은 비·바람·기온 기준을 넘는 시간뿐입니다.",
                         "Every hour in the next 24 exceeds the rain, wind or temperature limits.",
                         ja: "今後24時間は、雨・風・気温の基準を超える時間のみです。"))
                    .font(.subheadline).foregroundStyle(Color.mrInk2)
            }
            if restToday {
                Text(L.s("아침 제안이 휴식이라 오늘 시간은 추천하지 않습니다.",
                         "This morning's suggestion is rest, so no time is picked for today.",
                         ja: "朝の提案が休養のため、今日の時間はおすすめしません。"))
                    .font(.caption).foregroundStyle(Color.mrInk3)
            }
        }
    }

    private func outfitCard(_ h: RunHour) -> some View {
        let L = AppLanguage.shared
        let when = RunWeatherText.dayHour(h.date, now: now)
        let items = RunWeatherRules.outfit(feelsC: h.feelsC, precipChance: h.precipChance, windKmh: h.windKmh)
        return card {
            Text(L.s("\(when) 복장 · 체감 \(Int(h.feelsC.rounded()))°",
                     "Outfit · \(when) · feels \(Int(h.feelsC.rounded()))°",
                     ja: "\(when)の服装・体感\(Int(h.feelsC.rounded()))°"))
                .font(.caption).foregroundStyle(Color.mrInk3)
            Text(items.map { RunWeatherText.name($0) }.joined(separator: " · "))
                .font(.body.weight(.semibold)).foregroundStyle(Color.mrInk1)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var list: some View {
        let L = AppLanguage.shared
        return card {
            ForEach(hours, id: \.date) { h in
                if startsTomorrow(h) {
                    Text(L.s("내일", "Tomorrow", ja: "明日"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.mrInk3)
                        .padding(.top, 6)
                        .padding(.horizontal, 6)
                }
                Button { picked = h.date } label: {
                    HStack(spacing: 8) {
                        Text(RunWeatherText.shortHour(h.date, now: now))
                            .frame(width: 44, alignment: .leading)
                        Image(systemName: h.symbol)
                            .symbolVariant(.fill)
                            .symbolRenderingMode(.multicolor)
                            .frame(width: 24)
                        Text("\(Int(h.tempC.rounded()))°")
                            .fontWeight(.semibold)
                            .frame(width: 34, alignment: .trailing)
                        Text(L.s("체감 \(Int(h.feelsC.rounded()))°", "feels \(Int(h.feelsC.rounded()))°", ja: "体感\(Int(h.feelsC.rounded()))°"))
                            .font(.caption).foregroundStyle(Color.mrInk3)
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            if let p = RunWeatherRules.rainPercent(h.precipChance) {
                                Text(h.precipMM >= 0.1 ? "\(p)% · \(String(format: "%.1f", h.precipMM))mm" : "\(p)%")
                                    .foregroundStyle(Theme.splitBarHi)
                            }
                            Text(L.s("바람 \(Int(h.windKmh.rounded()))km/h", "wind \(Int(h.windKmh.rounded())) km/h", ja: "風\(Int(h.windKmh.rounded()))km/h"))
                                .foregroundStyle(Color.mrInk3)
                        }
                        .font(.caption)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.mrInk1)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .background(
                        h.date == selected?.date ? Theme.violet.opacity(0.35)
                            : window?.hours.contains(h) == true ? Theme.violet.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 목록에서 날이 바뀌는 첫 칸
    private func startsTomorrow(_ h: RunHour) -> Bool {
        let cal = Calendar.current
        return h.date == hours.first { !cal.isDate($0.date, inSameDayAs: now) && $0.date > now }?.date
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14))
    }
}
