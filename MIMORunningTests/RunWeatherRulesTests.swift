import Testing
import Foundation
@testable import MIMORunning

/// 홈 날씨 — 뛰기 좋은 시간·복장 규칙(설계 2026-12-05-home-weather-design.md)
@Suite struct RunWeatherRulesTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func hour(_ day: Int, _ h: Int, feels: Double = 10, chance: Double = 0, mm: Double = 0,
                      wind: Double = 5, light: Bool = true) -> RunHour {
        RunHour(date: at(day, h), symbol: "cloud", tempC: feels, feelsC: feels, precipChance: chance,
                precipMM: mm, windKmh: wind, isDaylight: light)
    }

    @Test func currentHourStays() {
        let hs = [hour(5, 7), hour(5, 8), hour(5, 9)]
        let up = RunWeatherRules.upcoming(hs, now: at(5, 8, 36), count: 5)
        #expect(up.map(\.date) == [at(5, 8), at(5, 9)])
    }

    @Test func emptyAndPast() {
        #expect(RunWeatherRules.upcoming([], now: at(5, 8), count: 5).isEmpty)
        #expect(RunWeatherRules.bestWindow([hour(5, 6)], now: at(5, 8), restToday: false, calendar: cal) == nil)
    }

    @Test func exclusionThresholds() {
        #expect(RunWeatherRules.isExcluded(hour(5, 9, chance: 0.5)))
        #expect(RunWeatherRules.isExcluded(hour(5, 9, mm: 0.5)))
        #expect(RunWeatherRules.isExcluded(hour(5, 9, wind: 36)))
        #expect(RunWeatherRules.isExcluded(hour(5, 9, feels: 33)))
        #expect(RunWeatherRules.isExcluded(hour(5, 9, feels: -12)))
        #expect(!RunWeatherRules.isExcluded(hour(5, 9, feels: 32, chance: 0.4, mm: 0.4, wind: 35)))
    }

    @Test func penaltySum() {
        // 체감 2°(3점) + 강수 30%(3점) + 바람 25(2점) + 어두움 2점
        #expect(RunWeatherRules.penalty(hour(5, 6, feels: 2, chance: 0.3, wind: 25, light: false)) == 10)
        #expect(RunWeatherRules.penalty(hour(5, 14, feels: 18)) == 3)
        #expect(RunWeatherRules.penalty(hour(5, 14, feels: 10)) == 0)
    }

    @Test func windowIsContiguousMax3() throws {
        let hs = [hour(5, 9, feels: -2), hour(5, 13, feels: 4), hour(5, 14), hour(5, 15), hour(5, 16), hour(5, 17)]
        let w = try #require(RunWeatherRules.bestWindow(hs, now: at(5, 8, 36), restToday: false, calendar: cal))
        #expect(w.start == at(5, 14))
        #expect(w.end == at(5, 17))
        #expect(w.hours.count == 3)
    }

    @Test func nightHoursAreNotCandidates() throws {
        let hs = [hour(5, 23), hour(6, 4), hour(6, 7, feels: 0)]
        let w = try #require(RunWeatherRules.bestWindow(hs, now: at(5, 23, 10), restToday: false, calendar: cal))
        #expect(w.start == at(6, 7))
    }

    @Test func restDaySkipsToday() throws {
        let hs = [hour(5, 14), hour(6, 7, feels: 0)]
        let w = try #require(RunWeatherRules.bestWindow(hs, now: at(5, 8), restToday: true, calendar: cal))
        #expect(w.start == at(6, 7))
    }

    @Test func allExcluded() {
        let hs = [hour(5, 9, chance: 0.9), hour(5, 10, wind: 50)]
        #expect(RunWeatherRules.bestWindow(hs, now: at(5, 8), restToday: false, calendar: cal) == nil)
    }

    @Test func outfitBands() {
        func o(_ f: Double) -> [OutfitItem] { RunWeatherRules.outfit(feelsC: f, precipChance: 0, windKmh: 0) }
        #expect(o(25) == [.singletOrTee, .shorts, .cap, .water])
        #expect(o(15) == [.shortSleeve, .shorts])
        #expect(o(10) == [.thinLongOrTee, .shorts])
        #expect(o(5) == [.longSleeve, .shortsOrTights, .thinGloves])
        #expect(o(0) == [.longSleeve, .windbreaker, .longTights, .gloves])
        #expect(o(-7) == [.brushedTop, .windbreaker, .longTights, .gloves, .beanie])
        #expect(o(-7.1) == [.brushedTop, .windJacket, .brushedTights, .winterGloves, .beanie, .neckWarmer])
    }

    @Test func rainAndWindAdd() {
        #expect(RunWeatherRules.outfit(feelsC: 25, precipChance: 0.5, windKmh: 0)
                == [.singletOrTee, .shorts, .water, .brimCap, .waterproofShell])
        // 방수 바람막이가 바람막이를 대신한다
        #expect(RunWeatherRules.outfit(feelsC: 2, precipChance: 0.6, windKmh: 30)
                == [.longSleeve, .longTights, .gloves, .brimCap, .waterproofShell])
        #expect(RunWeatherRules.outfit(feelsC: 16, precipChance: 0, windKmh: 20)
                == [.shortSleeve, .shorts, .windbreaker])
        #expect(RunWeatherRules.outfit(feelsC: -10, precipChance: 0, windKmh: 30).contains(.windbreaker) == false)
    }

    @Test func rainPercentRounds() {
        #expect(RunWeatherRules.rainPercent(0) == nil)
        #expect(RunWeatherRules.rainPercent(0.04) == nil)
        #expect(RunWeatherRules.rainPercent(0.05) == 10)
        #expect(RunWeatherRules.rainPercent(0.67) == 70)
    }
}
