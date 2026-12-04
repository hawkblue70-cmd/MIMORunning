import SwiftUI
import CoreLocation

// MARK: - 홈 로고 오른쪽 날씨 칸 (설계 2026-12-05-home-weather-design.md)

struct HomeWeatherStrip: View {
    var manager: HealthKitManager
    @EnvironmentObject private var engine: MREngineStore
    @Environment(\.scenePhase) private var scenePhase
    private let store = RunWeatherStore.shared
    @State private var showSheet = false
    /// 화면에 돌아올 때 "지금" 칸을 다시 고르기 위한 기준 시각
    @State private var now = Date()

    private var restToday: Bool { engine.todayCard?.readinessLevel == .rest }

    var body: some View {
        let upcoming = RunWeatherRules.upcoming(store.hours, now: now, count: 24)
        let window = RunWeatherRules.bestWindow(store.hours, now: now, restToday: restToday)
        Group {
            if store.access == .notAsked {
                Button {
                    Task { await store.requestAccess(fallback: lastRunCoordinate()) }
                } label: {
                    Label(AppLanguage.shared.s("날씨 보기", "Show weather", ja: "天気を表示"), systemImage: "cloud.sun")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.violetText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.violet.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            } else if !upcoming.isEmpty {
                VStack(alignment: .trailing, spacing: 3) {
                    // 폭이 모자라면(큰 글자 설정 등) 3칸
                    ViewThatFits(in: .horizontal) {
                        columns(Array(upcoming.prefix(5)), window: window)
                        columns(Array(upcoming.prefix(3)), window: window)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { showSheet = true }
                    .accessibilityAddTraits(.isButton)
                    WeatherAttributionView()
                        .scaleEffect(0.7, anchor: .trailing)
                }
            }
        }
        .task(id: manager.activities.count) { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .sheet(isPresented: $showSheet) {
            RunWeatherSheet(hours: upcoming, window: window, restToday: restToday,
                            usesLastRun: store.usesLastRun, now: now)
        }
    }

    private func columns(_ hours: [RunHour], window: RunWindow?) -> some View {
        HStack(spacing: 0) {
            ForEach(hours, id: \.date) { h in
                VStack(spacing: 3) {
                    Text(RunWeatherText.shortHour(h.date, now: now))
                        .font(.caption2)
                        .foregroundStyle(Color.mrInk3)
                    Image(systemName: h.symbol)
                        .symbolVariant(.fill)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 14))
                        .frame(height: 18)
                    Text("\(Int(h.tempC.rounded()))°")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.mrInk1)
                    Text(RunWeatherRules.rainPercent(h.precipChance).map { "\($0)%" } ?? " ")
                        .font(.caption2)
                        .foregroundStyle(Theme.splitBarHi)
                }
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 36)
                .padding(.vertical, 4)
                .background(
                    window?.hours.contains(h) == true ? Theme.violet.opacity(0.22) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func reload() async {
        now = Date()
        // 위치를 쓸 수 있으면 최근 러닝 좌표는 예비값일 뿐
        await store.refresh(fallback: lastRunCoordinate())
        now = Date()
    }

    /// 가장 최근 야외 러닝의 출발 좌표(상세 캐시에 있는 것)
    private func lastRunCoordinate() -> CLLocationCoordinate2D? {
        for a in manager.activities.lazy.filter({ $0.type == .running }).prefix(20) {
            if let c = manager.detailFromCache(a.id)?.routeCoordinates.first { return c }
        }
        return nil
    }
}
