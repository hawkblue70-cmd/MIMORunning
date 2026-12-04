import Foundation

// MARK: - 홈 날씨 — 뛰기 좋은 시간·복장 (설계 2026-12-05-home-weather-design.md)
//
// 문턱·벌점·복장 표는 연구로 정한 기준이 아니라 일반적인 경험칙이다. 화면에도 그렇게 적는다.
// Foundation만 쓰는 순수 함수 — 조회(WeatherKit)와 화면은 따로.

/// 1시간 예보 한 칸
nonisolated struct RunHour: Equatable, Codable {
    let date: Date          // 그 시간의 시작
    let symbol: String      // SF Symbol 이름
    let tempC: Double
    let feelsC: Double
    let precipChance: Double // 0…1
    let precipMM: Double
    let windKmh: Double
    let isDaylight: Bool
}

/// 추천 시간대 — 이어진 1~3칸
nonisolated struct RunWindow: Equatable {
    let hours: [RunHour]
    var start: Date { hours.first!.date }
    var end: Date { hours.last!.date.addingTimeInterval(3600) }
}

nonisolated enum OutfitItem: Equatable {
    case singletOrTee, shortSleeve, thinLongOrTee, longSleeve, brushedTop
    case windbreaker, windJacket, waterproofShell
    case shorts, shortsOrTights, longTights, brushedTights
    case cap, brimCap, water, thinGloves, gloves, winterGloves, beanie, neckWarmer
}

nonisolated enum RunWeatherRules {

    /// 아직 끝나지 않은 시간부터 `count`칸 — 진행 중인 시간은 "지금"으로 남는다
    static func upcoming(_ hours: [RunHour], now: Date, count: Int) -> [RunHour] {
        Array(hours.filter { $0.date.addingTimeInterval(3600) > now }
                   .sorted { $0.date < $1.date }
                   .prefix(count))
    }

    static func isExcluded(_ h: RunHour) -> Bool {
        h.precipChance >= 0.5 || h.precipMM >= 0.5 || h.windKmh >= 36 || h.feelsC >= 33 || h.feelsC <= -12
    }

    /// 낮을수록 좋다
    static func penalty(_ h: RunHour) -> Double {
        let temp = max(0, 5 - h.feelsC) + max(0, h.feelsC - 15)
        let rain = h.precipChance * 10
        let wind = max(0, h.windKmh - 15) / 5
        return temp + rain + wind + (h.isDaylight ? 0 : 2)
    }

    /// 앞으로 24시간 중 05~22시 시작. 최저 벌점(같으면 이른 쪽)과 이어진 +2점 이내, 최대 3시간.
    /// `restToday` — 아침 제안이 휴식이면 오늘 시간은 후보에서 뺀다.
    static func bestWindow(_ hours: [RunHour], now: Date, restToday: Bool,
                           calendar: Calendar = .current) -> RunWindow? {
        let candidates = upcoming(hours, now: now, count: 24).filter { h in
            (5...22).contains(calendar.component(.hour, from: h.date))
                && !isExcluded(h)
                && !(restToday && calendar.isDate(h.date, inSameDayAs: now))
        }
        guard let lowest = candidates.map({ penalty($0) }).min(),
              let seed = candidates.firstIndex(where: { penalty($0) == lowest }) else { return nil }
        func joins(_ i: Int, after j: Int) -> Bool {
            candidates[i].date.timeIntervalSince(candidates[j].date) == 3600
        }
        var lo = seed, hi = seed
        while hi - lo < 2, hi + 1 < candidates.count, joins(hi + 1, after: hi),
              penalty(candidates[hi + 1]) <= lowest + 2 { hi += 1 }
        while hi - lo < 2, lo > 0, joins(lo, after: lo - 1),
              penalty(candidates[lo - 1]) <= lowest + 2 { lo -= 1 }
        return RunWindow(hours: Array(candidates[lo...hi]))
    }

    static func outfit(feelsC: Double, precipChance: Double, windKmh: Double) -> [OutfitItem] {
        var items: [OutfitItem]
        switch feelsC {
        case 25...:     items = [.singletOrTee, .shorts, .cap, .water]
        case 15..<25:   items = [.shortSleeve, .shorts]
        case 10..<15:   items = [.thinLongOrTee, .shorts]
        case 5..<10:    items = [.longSleeve, .shortsOrTights, .thinGloves]
        case 0..<5:     items = [.longSleeve, .windbreaker, .longTights, .gloves]
        case -7..<0:    items = [.brushedTop, .windbreaker, .longTights, .gloves, .beanie]
        default:        items = [.brushedTop, .windJacket, .brushedTights, .winterGloves, .beanie, .neckWarmer]
        }
        if precipChance >= 0.5 {
            items.removeAll { $0 == .cap || $0 == .windbreaker }
            items.append(.brimCap)
            if !items.contains(.windJacket) { items.append(.waterproofShell) }
        } else if windKmh >= 20, !items.contains(.windbreaker), !items.contains(.windJacket) {
            items.append(.windbreaker)
        }
        return items
    }

    /// 강수확률 표시값 — 10% 단위, 0이면 칸을 비운다
    static func rainPercent(_ chance: Double) -> Int? {
        let p = Int((chance * 10).rounded()) * 10
        return p > 0 ? p : nil
    }
}
