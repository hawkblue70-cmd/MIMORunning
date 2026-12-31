import SwiftUI
import Charts
import CoreLocation
import MapKit
import SwiftData

// MARK: - Detail Panel Share Card

/// 경로 카드 팔레트 — 다크/라이트 두 벌.
/// 색은 여기서만 고르고, 레이아웃 코드는 하나를 공유한다.
struct RouteCardPalette {
    let background: LinearGradient
    let textPrimary: Color
    let textSecondary: Color
    let cellBackground: Color
    /// 셀 테두리 — 라이트는 흰 셀이 밝은 배경에 묻혀 경계가 필요하다
    let cellBorder: Color
    let divider: Color
    let wordmarkStroke: Bool
    /// 밝은 배경인가 — 지표 색을 라이트용으로 고를 때 쓴다(구간 카드와 같은 팔레트).
    let isLight: Bool

    /// 지표 셀 스타일 — 앱 상세·구간 카드와 같은 셀 컴포넌트에 넘긴다.
    var metricCellStyle: RunMetricCellStyle {
        isLight ? .light(textPrimary: textPrimary, surface: cellBackground)
                : .dark(textPrimary: textPrimary, surface: cellBackground)
    }

    static let dark = RouteCardPalette(
        background: LinearGradient(colors: [Color(hex: "1A1130"), Color(hex: "0D0D12")],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
        textPrimary: .white,
        textSecondary: .white.opacity(0.60),
        cellBackground: Theme.cardBackground,
        cellBorder: .clear,
        divider: Theme.violet.opacity(0.30),
        wordmarkStroke: false,
        isLight: false
    )

    static let light = RouteCardPalette(
        background: LinearGradient(colors: [Color(hex: "FFFFFF"), Color(hex: "F2F0F7")],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
        textPrimary: Color(hex: "111111"),
        textSecondary: Color(hex: "5A5A66"),
        cellBackground: Color(hex: "FFFFFF"),
        cellBorder: .black.opacity(0.10),
        divider: Color(hex: "5B3FD9").opacity(0.30),
        wordmarkStroke: true,
        isLight: true
    )
}

/// 경로 카드 모양 — 둘 다 지도가 카드를 꽉 채우고 글자를 그 위에 얹는다. 늘 다크.
/// 경로 1: 카드 전체가 지도, 오른쪽 아래에 스탬프 "요약 그리드"(대), 왼쪽 아래에 종류·날짜.
/// 경로 2: 카드 전체가 지도, 왼쪽 아래에 지역·종류·거리·날짜와 지표 4열 2행(애플 요약식)을 얹는다.
///
/// 둥근 패널 안에 지도를 넣던 옛 카드는 삭제했다(2026-09-17). 그 레이아웃(`panelLayout`)은
/// 심박·고도 같은 **차트 패널** 카드가 계속 쓴다 — 축과 라벨이 있어 풀블리드로는 잘린다.
enum RouteCardStyle: Int, CaseIterable, Identifiable {
    case stamp = 1
    case hero = 2
    /// 지도 스냅샷 캐시 파일 이름의 버전. 지도 설정·선 굵기가 바뀌면 올려 옛 스냅샷을 버린다.
    /// 앱 시작 때 옛 버전 파일을 지우는 정리(MRCacheMaintenance)가 이 값들만 남긴다.
    var mapCacheVersion: String {
        switch self {
        case .stamp: return "v9s"
        case .hero:  return "v10h"   // v10h: 지도가 카드 전체(300×375), 경로는 위 45%
        }
    }
    /// 지도 스냅샷 캐시 파일 이름 앞부분 — 정리 쪽에서도 같은 규칙을 봐야 해서 한 곳에 둔다.
    static let mapCachePrefix = "mimo_map_card_"

    /// 스냅샷 크기 — 둘 다 카드 전체
    var mapSize: CGSize {
        switch self {
        case .stamp: return CGSize(width: DetailPanelShareCard.cardWidth, height: DetailPanelShareCard.cardHeight)
        case .hero:  return CGSize(width: DetailPanelShareCard.cardWidth, height: DetailPanelShareCard.cardHeight)
        }
    }
    /// 경로가 놓이는 높이 비율(위에서부터) — 그 아래는 글자 자리. 경로 2는 글자 묶음 + 지표 세 줄이 얹혀 더 위로 올린다.
    var routeBottomLimit: Double {
        switch self {
        case .stamp: return DetailPanelShareCard.mapRouteBottomLimit
        case .hero:  return 0.45
        }
    }
    var id: Int { rawValue }
    var label: String { AppLanguage.shared.s("경로 \(rawValue)", "Route \(rawValue)", ja: "ルート\(rawValue)") }
}

/// 경로 1 영상의 한 프레임 값 — 거리·경과 시간은 "지금까지", 심박은 "지금".
/// 평균 페이스는 거리와 시간에서 나온다. nil이면 정지 카드(최종 수치).
struct RouteProgressSnapshot {
    /// 경로가 그려진 비율(0~1, 거리 기준) — 인터벌 회차 보드가 몇 회차까지 보일지 이 값으로 정한다
    let progress: Double
    let distanceM: Double
    let elapsed: TimeInterval
    /// 그 시점의 심박(순간값). 정지 카드의 평균 심박과는 다른 값이라 라벨도 "HR"로 쓴다.
    let heartRate: Int?
    /// 그 심박의 존 색 — 경로선의 그 지점 색과 같다.
    let heartRateColor: Color?
}

struct DetailPanelShareCard: View {
    let activity: Activity
    let detail: ActivityDetail?
    let activePanel: DetailPanel
    let hrSamples: [(offset: TimeInterval, bpm: Int)]
    let panelSeriesData: [(offset: TimeInterval, value: Double)]
    var mapSnapshot: UIImage? = nil
    var dateText: String = ""
    var condition: ActivityCondition? = nil
    var age: Int? = nil
    var isMale: Bool? = nil
    var theme: ShareTheme = .dark
    /// 출발 지점의 지역명("경기도 안산시") — 역지오코딩 결과. 없으면 줄을 생략한다.
    var placeName: String? = nil
    /// 지도 패널일 때의 카드 모양. 차트 패널에는 영향 없다.
    var routeStyle: RouteCardStyle = .stamp
    /// 경로 1 영상의 한 프레임이면 그 시점 값. nil이면 정지 카드.
    var routeProgress: RouteProgressSnapshot? = nil
    /// 확정된 대회 이름. 있으면 맨 윗줄 오른쪽(워드마크와 같은 줄)에 뱃지로 얹는다.
    var raceName: String? = nil
    /// 화면용 종류 이름("롱런 · 빌드업" 등) — 없으면 detail의 종류 이름.
    var workoutTypeLabel: String? = nil

    private var pal: RouteCardPalette { theme == .light ? .light : .dark }

    /// 경로 1 영상의 인터벌 회차 보드 — 운동 구간 2개 이상일 때만(그 외 nil → 전과 같은 카드).
    /// 미리보기(마지막 프레임)와 내보내기(프레임마다)가 같은 뷰를 같은 자리에 그린다(§5.8).
    /// 회차 보드 심박 숫자 색 — 지도 경로선·스탬프 심박과 **같은 함수**(§5.8). 존 정보가 없으면 nil(흰색).
    private var boardHRColor: ((Int) -> Color?)? {
        let zones = detail?.hrZones ?? []
        guard !zones.isEmpty || hrSamples.count >= 10 else { return nil }
        let bounds = RouteSnapshotRenderer.zoneBounds(zones: zones, hrSamples: hrSamples)
        guard bounds.count >= 2 else { return nil }
        return { bpm in Color(RouteSnapshotRenderer.color(bpm: bpm, bounds: bounds)) }
    }

    private var intervalRepBoard: IntervalRepBoard? {
        IntervalRepBoard.make(segments: detail?.intervalSegments ?? [],
                              activityStart: activity.date,
                              totalDistanceM: activity.distance,
                              totalDuration: activity.duration)
    }

    /// 맨 윗줄 — 왼쪽 워드마크, 오른쪽 대회 뱃지. 경로 1·2가 같이 쓴다.
    /// 뱃지 치수(아이콘 8pt·글자 9pt·캡슐 8/3pt)는 애슬레틱 카드의 대회 뱃지와 같다(§5.8).
    /// 색만 다르다 — 지도 오른쪽 위는 스크림이 닿지 않는 자리라 보라 0.18 배경은 지도에 묻힌다.
    /// 글자는 노랑(Theme.time = "실제로 한 것" 색), 배경은 어두운 캡슐로 지도와 떼어 놓는다.
    private var topRow: some View {
        HStack(alignment: .top, spacing: 8) {
            MIMOWordmark(size: 9, strokeMIMO: false)
            Spacer(minLength: 8)
            if let race = raceName, !race.isEmpty {
                RaceBadge(name: race)
            }
        }
        .padding(.horizontal, 16).padding(.top, 16)
        .frame(width: Self.cardWidth, alignment: .top)
    }

    static let cardWidth:  CGFloat = 300
    static let cardHeight: CGFloat = 375
    /// 경로는 지도 높이의 이 비율 위쪽에만 — 그 아래는 글자 자리(애플 피트니스 요약과 같은 배치).
    static let mapRouteBottomLimit: Double = 0.6

    var body: some View {
        ZStack {
            pal.background
            switch (activePanel, routeStyle) {
            case (.map, .stamp): mapStampLayout
            case (.map, .hero):  mapHeroLayout
            default:             panelLayout
            }
        }
    }

    /// 지도 층 — 스냅샷(없으면 라인아트) + 가운데부터 아래로 스크림. 경로 1·2가 같이 쓴다.
    /// 위쪽은 지도 원색 그대로(경로가 밝게), 아래쪽만 어두워져 흰 글자가 읽힌다 — 애플 피트니스 요약과 같은 밝기 곡선.
    private func mapLayer(height: CGFloat) -> some View {
        Group {
            if let snapshot = mapSnapshot {
                Image(uiImage: snapshot).resizable().scaledToFill()
            } else if let coords = detail?.routeCoordinates, !coords.isEmpty {
                ZStack {
                    Color(hex: "14121C")
                    RouteLineArt(coordinates: coords, lineColor: Theme.violet, lineWidth: 1.5)
                        .padding(30)
                }
            } else {
                Color(hex: "14121C")
            }
        }
        .frame(width: Self.cardWidth, height: height)
        .clipped()
        .overlay(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                   .init(color: .black.opacity(0.45), location: 0.45),
                                   .init(color: .black.opacity(0.86), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: height * 0.63)
        }
    }

    /// 경로 2 — 테두리 없이 지도를 카드 폭으로 펼치고, 그 위에 지역·러닝 종류·거리·시간·날씨를 얹는다. 아래는 지표 상자.
    /// 이 카드는 다크만 — 지도가 늘 어둡고 흰 글자가 얹히므로 화면에서 라이트 선택지를 주지 않는다.
    private var mapHeroLayout: some View {
        // 지도가 카드 전체 — 지표도 상자 없이 지도 위에 얹는다(경로 1과 같은 오버레이, 2026-12-31 사용자).
        ZStack(alignment: .topLeading) {
            mapLayer(height: Self.cardHeight)

            topRow

            // 아래 26pt는 스냅샷의 Apple Maps 표기 자리 — 글자가 그 위에 얹히지 않게 비운다
            VStack(alignment: .leading, spacing: 8) {
                mapHeroText
                mapHeroMetricBox
            }
            .padding(.horizontal, 16).padding(.bottom, 26)
            .frame(width: Self.cardWidth, height: Self.cardHeight, alignment: .bottomLeading)
        }
        .frame(width: Self.cardWidth, height: Self.cardHeight)
    }

    /// 경로 1 — 카드 전체가 지도. 오른쪽 아래 스탬프 "요약 그리드"(대), 왼쪽 아래 지역·종류·날짜·시각·날씨 좁은 열.
    /// 거리는 스탬프가 크게 보여주므로 왼쪽 열에는 없다. 스탬프는 스탬프 카드와 같은 컴포넌트·같은 배율표(§5.8).
    private var mapStampLayout: some View {
        ZStack(alignment: .topLeading) {
            mapLayer(height: Self.cardHeight)

            topRow

            mapStampSideText
                .padding(.leading, 16).padding(.bottom, 26)
                .frame(width: Self.cardWidth, height: Self.cardHeight, alignment: .bottomLeading)

            // 외곽선 없음 — 지도 위에서는 보라 테두리가 번져 보인다. 흰 글자만.
            // 프레임을 14pt 줄여 위에 붙이면 스탬프 바닥이 카드 아래 26pt — 왼쪽 열과 같은 선이고 Apple Maps 표기도 피한다.
            StampCard(data: stampData, template: .summaryGrid, colorMode: .auto,
                      position: .bottomTrailing, sizeLevel: .large, isBrightBackground: false,
                      showTextOutline: false)
                .frame(width: Self.cardWidth, height: Self.cardHeight - 14, alignment: .top)
        }
        .frame(width: Self.cardWidth, height: Self.cardHeight)
    }

    /// "6'21\"" — 초/km를 스탬프와 같은 표기로. 마지막 프레임이 정지 카드와 한 자리도 어긋나지 않게 같은 반올림을 쓴다.
    private func paceText(_ secPerKm: Double) -> String {
        guard secPerKm.isFinite, secPerKm > 0 else { return "--'--\"" }
        let s = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"", s / 60, s % 60)
    }

    /// "44:47" / "1:04:30" — Activity.formattedDuration과 같은 규칙.
    private func durationText(_ t: TimeInterval) -> String {
        let h = Int(t) / 3600, m = (Int(t) % 3600) / 60, s = Int(t) % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 경로 1의 왼쪽 아래 열 — 스탬프 옆 남는 폭에 맞춰 한 줄에 하나씩.
    /// 지역명은 넣지 않는다(지도가 이미 어디인지 보여준다). 바닥을 스탬프와 맞춰 요약 그리드 아래줄과 같은 선에 놓인다.
    private var mapStampSideText: some View {
        VStack(alignment: .leading, spacing: 2) {
            // 영상 프레임이면 종류 제목 위에 인터벌 회차 보드 — 지도 머리가 운동 구간 끝을 지날 때 한 줄씩 쌓인다.
            // 정지 이미지(routeProgress nil)에는 넣지 않는다.
            if let p = routeProgress, let board = intervalRepBoard {
                IntervalRepBoardView(board: board, progress: CGFloat(p.progress), scale: 1,
                                     hrColor: boardHRColor)
                    .padding(.bottom, 22)   // 종류·날짜 묶음과 떨어져 위로 — 경로선과 조금 겹쳐도 된다(사용자 결정)
            }
            Text(workoutTypeLabel ?? detail?.workoutType.koreanLabel ?? activity.type.label)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Text(heroDateOnlyText)
            Text(heroTimeOnlyText)
            if heroTempText != nil || heroHumidityText != nil {
                HStack(spacing: 5) {
                    if let t = heroTempText {
                        HStack(spacing: 2) {
                            Image(systemName: condition?.weather?.systemIcon(at: activity.date) ?? "thermometer.medium")
                                .font(.system(size: 8, weight: .semibold))
                            Text(t)
                        }
                    }
                    if let h = heroHumidityText {
                        if heroTempText != nil { Text("·") }
                        HStack(spacing: 2) {
                            Image(systemName: "humidity").font(.system(size: 8, weight: .semibold))
                            Text(h)
                        }
                    }
                }
            }
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundStyle(.white.opacity(0.75))
        .lineLimit(1)
        .frame(maxWidth: 112, alignment: .leading)
    }

    /// 스탬프 "요약 그리드"에 넘길 데이터 — 스탬프 카드가 만드는 것과 같은 표기(거리·페이스·시간·심박·칼로리·케이던스·고도).
    /// 영상 프레임이면 거리·평균 페이스·시간·심박 넷만 채운다. 나머지는 nil이라 격자가
    /// 페이스·시간·심박 한 줄만 그린다 — 칼로리·케이던스는 시점별 값이 없거나 근사라서 움직일 수 없다.
    private var stampData: StampData {
        if let p = routeProgress {
            let km = p.distanceM / 1000
            return StampData(
                distance: mrRunKm(km),
                distanceUnit: "KM",
                pace: km > 0.02 ? paceText(p.elapsed / km) : "--'--\"",
                time: durationText(p.elapsed),
                heartRate: p.heartRate.map { "\($0)" },
                calories: nil,
                dateText: "", locationText: "", weekday: "",
                heartRateLabel: "HR",          // 순간값 — 정지 카드의 "AVG HR"과 구분한다
                heartRateColor: p.heartRateColor
            )
        }
        var d = StampData(
            distance: distanceValue,
            distanceUnit: "KM",
            pace: activity.formattedPace ?? "--'--\"",
            time: activity.formattedDuration,
            heartRate: activity.avgHeartRate.map { "\($0)" },
            calories: activity.calories.map { String(format: "%.0f", $0) },
            dateText: "", locationText: "", weekday: ""
        )
        d.cadence  = detail?.avgCadence.map { "\($0)" }
        d.elevGain = detail?.elevationGain.map { String(format: "%.0f", $0) }
        d.date     = activity.date
        d.heartRateColor = avgHeartRateZoneColor
        return d
    }

    /// 평균 심박의 존 색 — 영상의 순간 심박과 같은 색 규칙(지도 경로선과도 같다).
    /// 존 정보도 표본도 없으면 색을 주지 않는다 — 최고 심박을 추측해 칠하면 없는 사실을 말하게 된다.
    private var avgHeartRateZoneColor: Color? {
        guard let bpm = activity.avgHeartRate else { return nil }
        let zones = detail?.hrZones ?? []
        guard !zones.isEmpty || hrSamples.count >= 10 else { return nil }
        let bounds = RouteSnapshotRenderer.zoneBounds(zones: zones, hrSamples: hrSamples)
        guard bounds.count >= 2 else { return nil }
        return Color(RouteSnapshotRenderer.color(bpm: bpm, bounds: bounds))
    }

    /// 지도 위 글자 묶음 — 지역 · 러닝 종류 · 거리 · (시작~종료 · 날씨 · 습도 한 줄).
    private var mapHeroText: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let placeName, !placeName.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "location.circle").font(.system(size: 9, weight: .semibold))
                    Text(placeName).font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.85))
            }
            Text(workoutTypeLabel ?? detail?.workoutType.koreanLabel ?? activity.type.label)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(distanceValue)
                    .font(.system(size: 26, weight: .heavy)).fontWidth(.condensed).tracking(-0.5)
                Text("KM")
                    .font(.system(size: 12, weight: .bold)).tracking(1)
            }
            // 연보라 얕은 그라디언트 — 어두운 배경에서 숫자 하단이 묻히지 않게
            .foregroundStyle(LinearGradient(colors: [Color(hex: "A98BFF"), Color(hex: "8C6BFF")],
                                            startPoint: .top, endPoint: .bottom))
            .padding(.top, -2)
            // 날짜 · 날씨 · 습도를 한 줄에 — "날씨"·"습도" 제목 없이 아이콘과 값만. 줄이 하나 줄어 묶음이 아래로 내려간다
            HStack(spacing: 5) {
                Text(heroTimeRangeText)
                if let t = heroTempText {
                    Text("·")
                    HStack(spacing: 2) {
                        Image(systemName: condition?.weather?.systemIcon(at: activity.date) ?? "thermometer.medium")
                            .font(.system(size: 8, weight: .semibold))
                        Text(t)
                    }
                }
                if let h = heroHumidityText {
                    Text("·")
                    HStack(spacing: 2) {
                        Image(systemName: "humidity").font(.system(size: 8, weight: .semibold))
                        Text(h)
                    }
                }
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.white.opacity(0.75))
            .lineLimit(1).minimumScaleFactor(0.85)
            .padding(.top, 2)
        }
    }

    /// 경로 2 지표 묶음(상자 없음, 지도 위) — 4열 2행. 한 칸 = 라벨(흰색 9pt) 위, 값(지표 색 16pt) + 작은 단위 아래.
    private var mapHeroMetricBox: some View {
        let items = mapHeroMetricItems
        let rows = stride(from: 0, to: items.count, by: 4).map { Array(items[$0..<min($0 + 4, items.count)]) }
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 4) {
                    ForEach(row) { item in
                        mapHeroMetricCell(item).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(0..<(4 - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 지도 위 글자라 얕은 그림자로 지도 무늬와 떼어 놓는다
        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
    }

    /// "147 bpm" → 숫자 "147" + 단위 "BPM". 단위가 없는 값(시간·페이스)은 숫자만.
    private func mapHeroMetricCell(_ item: RunMetricItem) -> some View {
        let parts = item.value.split(separator: " ", maxSplits: 1).map(String.init)
        let number = parts.first ?? item.value
        let unit = parts.count > 1 ? parts[1].uppercased() : nil
        return VStack(alignment: .leading, spacing: -1) {
            Text(item.label)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                // 위 보라색 거리 숫자와 같은 글꼴 — 좁은 폭(condensed) heavy · 자간 좁힘, 단위는 bold · 자간 넓힘(2026-12-31 사용자)
                Text(number)
                    .font(.system(size: 17, weight: .heavy)).fontWidth(.condensed).tracking(-0.3)
                    .monospacedDigit()
                if let unit {
                    Text(unit).font(.system(size: 8.5, weight: .bold)).tracking(0.6)
                }
            }
            .foregroundStyle(item.color)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private var distanceValue: String {
        let km = activity.distance / 1000
        return mrRunKm(km)
    }

    private var heroTempText: String? {
        if let t = activity.temperatureC { return String(format: "%.0f°", t) }
        if let w = condition?.weather { return String(format: "%.0f°", w.tempC) }
        return nil
    }

    private var heroHumidityText: String? {
        activity.humidityPercent.map { String(format: "%.0f%%", $0) }
    }

    /// "2026년 9월 16일" — 경로 1 왼쪽 열용(한 줄에 하나)
    private var heroDateOnlyText: String {
        let L = AppLanguage.shared
        let f = DateFormatter(); f.locale = L.locale
        f.dateFormat = L.s("yyyy년 M월 d일", "MMM d, yyyy", ja: "yyyy年M月d日")
        return f.string(from: activity.date)
    }

    /// "오후 6:48~7:39" — 경로 1 왼쪽 열용
    private var heroTimeOnlyText: String {
        let full = heroTimeRangeText
        let datePart = heroDateOnlyText
        return full.hasPrefix(datePart) ? String(full.dropFirst(datePart.count)).trimmingCharacters(in: .whitespaces) : full
    }

    /// "2026년 9월 16일 오후 6:48~7:39" — 종료가 같은 오전/오후면 시:분만 붙인다.
    private var heroTimeRangeText: String {
        let L = AppLanguage.shared
        let locale = L.locale
        let start = activity.date
        let end = start.addingTimeInterval(activity.duration)
        let dateFmt = DateFormatter(); dateFmt.locale = locale
        dateFmt.dateFormat = L.s("yyyy년 M월 d일", "MMM d, yyyy", ja: "yyyy年M月d日")
        let timeFmt = DateFormatter(); timeFmt.locale = locale
        timeFmt.dateStyle = .none; timeFmt.timeStyle = .short
        let hourFmt = DateFormatter(); hourFmt.locale = locale
        hourFmt.dateFormat = L.s("h:mm", "h:mm", ja: "H:mm")   // 일본어 .short는 24시간제
        let cal = Calendar.current
        let samePeriod = (cal.component(.hour, from: start) < 12) == (cal.component(.hour, from: end) < 12)
            && cal.isDate(start, inSameDayAs: end)
        let endText = samePeriod ? hourFmt.string(from: end) : timeFmt.string(from: end)
        return "\(dateFmt.string(from: start)) \(timeFmt.string(from: start))~\(endText)"
    }

    /// 경로 2 지표 — 애플 피트니스 요약의 항목을 같은 순서로(2026-12-31 사용자), 4열 2행.
    /// 시간·거리·칼로리·고도 / 파워·케이던스·페이스·심박. 없는 지표는 빠지고 뒤가 당겨진다.
    /// 총 칼로리(활동 + 기초대사)는 앱이 기초대사 에너지를 읽지 않아 없다.
    private var mapHeroMetricItems: [RunMetricItem] {
        let order: [RunMetricKind] = [.time, .distance, .calories, .elevation, .power, .cadence, .pace, .heartRate]
        let all = RunMetricItem.list(activity: activity, detail: detail, age: age, isMale: isMale)
        return order.compactMap { kind in all.first { $0.kind == kind } }.map { item in
            // 거리 값은 애플 요약처럼 파랑 — 흰색이면 라벨과 구분되지 않는다
            item.kind == .distance
                ? item.recolored(Color(hex: "4FC3F7"))
                : item.recolored(item.kind.shareColor(isLight: pal.isLight, textPrimary: pal.textPrimary))
        }
    }

    /// 차트 패널(심박·고도·케이던스 …) — 축과 라벨이 있어 둥근 패널 안에 그린다.
    private var panelLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
                headerRow
                    .padding(.horizontal, 41).padding(.top, 20)
                panelTitleRow
                    .padding(.horizontal, 41).padding(.top, 5)
                chartArea
                    .frame(height: chartInnerHeight)
                    .frame(maxWidth: .infinity, minHeight: chartAreaHeight, maxHeight: chartAreaHeight, alignment: .center)
                    .padding(.horizontal, 41).padding(.top, 4)
                Rectangle()
                    .fill(pal.divider)
                    .frame(height: 0.5)
                    .padding(.horizontal, 41).padding(.top, 4)
                metricsGrid
                    .padding(.horizontal, 41).padding(.top, 4)
                Spacer(minLength: 0)
        }
    }

    // MARK: Header

    private var headerDateStr: String {
        let L = AppLanguage.shared
        let fmt = DateFormatter()
        fmt.locale = L.locale
        fmt.dateFormat = L.s("yyyy. M.d", "MMM d, yyyy", ja: "yyyy年M月d日")
        return fmt.string(from: activity.date)
    }

    private var headerTimeStr: String {
        let fmt = DateFormatter()
        fmt.locale = AppLanguage.shared.locale
        fmt.dateStyle = .none
        fmt.timeStyle = .short
        return fmt.string(from: activity.date)
    }

    private var weekdayChar: String {
        let weekday = Calendar.current.component(.weekday, from: activity.date)
        switch AppLanguage.shared.current {
        case .ko: return ["일", "월", "화", "수", "목", "금", "토"][(weekday - 1) % 7]
        case .en: return ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][(weekday - 1) % 7]
        case .ja: return ["日", "月", "火", "水", "木", "金", "土"][(weekday - 1) % 7]
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top) {
            MIMOWordmark(size: 9, strokeMIMO: pal.wordmarkStroke)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 3) {
                    Text(headerDateStr)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(pal.textPrimary)
                    Text(weekdayChar)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.time)
                    Text(headerTimeStr)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(pal.textPrimary)
                }
                // 날씨는 날짜 아래 같은 크기로 — 제목 줄에 섞이면 패널 이름과 경쟁한다
                if let weather = condition?.weather {
                    HStack(spacing: 3) {
                        Image(systemName: weather.systemIcon(at: activity.date))
                            .font(.system(size: 9, weight: .medium))
                        Text(activity.temperatureC.map { String(format: "%.0f°C", $0) } ?? weather.formattedTemp)
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundStyle(pal.textSecondary)
                }
            }
        }
    }

    private var panelTitleRow: some View {
        HStack(spacing: 4) {
            Image(systemName: activePanel.icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(accentColor)
            Text(activePanel.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(pal.textPrimary.opacity(0.80))
            Spacer()
        }
    }

    // MARK: Chart

    @ViewBuilder
    private var chartArea: some View {
        Group {
            switch activePanel {
            case .map:
                // 지도는 늘 풀블리드 두 모양(경로 1·2) 중 하나로 그려져 이 패널로 오지 않는다.
                // 둥근 패널 안에 지도를 넣던 옛 카드는 삭제했다.
                placeholder("map.fill")

            case .heartRate:
                if !hrSamples.isEmpty {
                    HRSeriesPanelChart(samples: hrSamples, zones: detail?.hrZones ?? [], compact: true)
                } else { placeholder("heart.fill") }

            case .elevation:
                if let profile = detail?.altitudeProfile, !profile.isEmpty {
                    ElevationPanelChart(profile: profile, compact: true)
                } else { placeholder("mountain.2.fill") }

            case .combined:
                placeholder("chart.xyaxis.line")

            case .cadence, .power, .groundContact, .strideLength, .verticalOscillation:
                if !panelSeriesData.isEmpty {
                    MetricBarPanelChart(
                        samples: panelSeriesData,
                        color: accentColor,
                        unit: seriesUnit,
                        format: seriesFormat,
                        useRangeBar: seriesUseRangeBar,
                        validMin: activePanel == .cadence ? 130 : 0,
                        barWidthOverride: 2,
                        compact: true
                    )
                } else { placeholder(activePanel.icon) }
            }
        }
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func placeholder(_ icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 28)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var chartAreaHeight: CGFloat { 176 }

    var effectiveCardHeight: CGFloat { Self.cardHeight }

    // 비율 유지: 가로 272×0.8=218, 세로 150×0.8=120 → 주변 여백 가로 27pt씩, 세로 15pt씩
    private var chartInnerWidth: CGFloat { 218 }

    private var chartInnerHeight: CGFloat { 168 }

    private var accentColor: Color {
        switch activePanel {
        case .heartRate:                                   return Theme.heartRate
        case .cadence:                                     return Theme.cadence
        case .power:                                       return Theme.power
        case .elevation:                                   return Theme.elevation
        case .groundContact, .strideLength,
             .verticalOscillation:                         return Theme.runningForm
        default:                                           return Theme.violet
        }
    }

    private var seriesUnit: String {
        switch activePanel {
        case .cadence:             return "spm"
        case .power:               return "W"
        case .groundContact:       return "ms"
        case .strideLength:        return "m"
        case .verticalOscillation: return "cm"
        default:                   return ""
        }
    }

    private var seriesFormat: String {
        switch activePanel {
        case .strideLength:        return "%.2f"
        case .verticalOscillation: return "%.1f"
        default:                   return "%.0f"
        }
    }

    private var seriesUseRangeBar: Bool {
        switch activePanel {
        case .power, .groundContact, .strideLength, .verticalOscillation: return true
        default: return false
        }
    }

    // MARK: Metrics grid

    /// 항목 목록도 색도 앱 상세·구간 카드와 같은 출처를 쓴다 — 카드마다 따로 만들지 않는다.
    private var metricItems: [RunMetricItem] {
        RunMetricItem.list(activity: activity, detail: detail, age: age, isMale: isMale)
            .prefix(12)
            .map { $0.recolored($0.kind.shareColor(isLight: pal.isLight, textPrimary: pal.textPrimary)) }
    }

    private var metricsGrid: some View {
        RunMetricGrid(items: metricItems, style: pal.metricCellStyle, scale: 0.46, showsNote: false)
    }


}

// MARK: - Detail Panel Share Card Screen

struct DetailPanelShareCardScreen: View {
    let activity: Activity
    let detail: ActivityDetail?
    let activePanel: DetailPanel
    let hrSamples: [(offset: TimeInterval, bpm: Int)]
    let panelSeriesData: [(offset: TimeInterval, value: Double)]
    var condition: ActivityCondition? = nil
    /// 유산소 피트니스 등급 문구에 쓰인다 — 앱 상세 격자와 같은 목록을 쓰므로 같이 넘긴다.
    var age: Int? = nil
    var isMale: Bool? = nil
    /// 확정된 대회 이름 — 카드 맨 윗줄 오른쪽 뱃지. 정지 이미지·영상 모두에 같이 들어간다.
    var raceName: String? = nil
    /// 화면용 종류 이름("롱런 · 빌드업" 등) — 없으면 detail의 종류 이름.
    var workoutTypeLabel: String? = nil

    @State private var previewImage: UIImage?
    @State private var isRendering = true
    @State private var showShareSheet = false
    /// 카드 모양별 지도 스냅샷 — 크기·지도 스타일이 달라 따로 만든다.
    @State private var mapSnapshots: [RouteCardStyle: UIImage] = [:]
    @State private var placeName: String?
    @State private var cardTheme: ShareTheme = .dark
    @State private var routeStyle: RouteCardStyle = .stamp
    /// 경로 1의 결과물 — 정지 이미지냐 영상이냐. 영상은 경로 1만 된다.
    @State private var stampOutput: StampOutputMode = .image
    @State private var videoURL: URL?
    @State private var isExportingVideo = false
    @State private var videoProgress: Double = 0
    @State private var showVideoShare = false
    /// 영상 모드 미리보기 — 영상의 마지막 프레임 값. 한 번만 계산해 둔다.
    @State private var videoPreviewSnapshot: RouteProgressSnapshot?
    @Environment(\.dismiss) private var dismiss

    private let cardW = DetailPanelShareCard.cardWidth
    private var cardH: CGFloat { DetailPanelShareCard.cardHeight }
    /// 경로 카드는 둘 다 지도 위에 흰 글자를 얹어 다크 고정 — 테마 토글을 숨긴다. 차트 카드만 고른다.
    private var isDarkOnly: Bool { activePanel == .map }
    private var mapSnapshot: UIImage? { mapSnapshots[routeStyle] }
    /// 영상 내보내기 화면인가 — 경로 1에서 "영상"을 고른 경우.
    private var isVideoMode: Bool { activePanel == .map && routeStyle == .stamp && stampOutput == .video }
    private var effectiveTheme: ShareTheme { isDarkOnly ? .dark : cardTheme }

    private var formattedDateText: String { RouteCardAssets.dateText(for: activity.date) }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer()
                    DetailPanelShareCard(
                        activity: activity, detail: detail,
                        activePanel: activePanel,
                        hrSamples: hrSamples, panelSeriesData: panelSeriesData,
                        mapSnapshot: mapSnapshot,
                        dateText: formattedDateText,
                        condition: condition,
                        age: age, isMale: isMale,
                        theme: effectiveTheme,
                        placeName: placeName,
                        routeStyle: routeStyle,
                        // 영상 모드에서는 영상의 마지막 프레임을 그대로 — 러닝 데이터 여섯 칸이 아니라
                        // 영상에 실제로 나오는 거리·페이스·시간·심박 네 칸만 보여준다
                        routeProgress: isVideoMode ? videoPreviewSnapshot : nil,
                        raceName: raceName,
                        workoutTypeLabel: workoutTypeLabel
                    )
                    .frame(width: cardW, height: cardH)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: Theme.violet.opacity(0.30), radius: 28, y: 10)

                    Spacer(minLength: 16)

                    if !isDarkOnly {
                        optionRow
                            .padding(.horizontal, 24)
                            .padding(.bottom, 14)
                    }

                    Group { if isVideoMode { videoCTA } else { shareCTA } }
                        // 시트는 버튼이 아니라 여기에 — 만드는 중 화면에서는 버튼이 없어 버튼에 달면 안 뜬다
                        .sheet(isPresented: $showVideoShare) {
                            if let url = videoURL { VideoShareSheet(url: url) }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, activePanel == .map ? 12 : 36)

                    // 카드 모양 선택은 화면 맨 아래 — 내보내기 버튼 밑. 경로 1만 이미지·영상으로 갈린다.
                    if activePanel == .map {
                        VStack(spacing: 8) {
                            styleRow
                            if routeStyle == .stamp { outputRow }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 36)
                    }
                }
            }
            .navigationTitle(AppLanguage.shared.s("경로 내보내기 카드", "Route Card", ja: "ルート書き出しカード"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppLanguage.shared.s("닫기", "Close", ja: "閉じる")) { dismiss() }
                        .foregroundStyle(Theme.violet)
                }
            }
        }
        .task {
            // 러닝 상세에서 좌우로 넘겨 보고 있던 카드로 연다(경로 2를 보다 누르면 경로 2). 영상은 경로 1만.
            if activePanel == .map, let picked = RouteCardSelection.style(for: activity.id) { routeStyle = picked }
            await renderCard()
        }
    }

    /// 카드 모양 — 경로 1 / 2. 바꾸면 그 모양의 스냅샷(없으면 새로 찍음)으로 다시 그린다.
    private var styleRow: some View {
        HStack(spacing: 0) {
            ForEach(RouteCardStyle.allCases) { style in
                segment(style.label, selected: routeStyle == style) {
                    guard routeStyle != style else { return }
                    routeStyle = style
                    Task { await renderCard() }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    /// 경로 1의 결과물 — 이미지 / 영상. 영상은 경로가 그려지며 거리·평균 페이스·시간이 올라간다.
    private var outputRow: some View {
        let L = AppLanguage.shared
        return HStack(spacing: 0) {
            segment(L.s("이미지", "Image", ja: "画像"), selected: stampOutput == .image) { stampOutput = .image }
            segment(L.s("영상", "Video", ja: "動画"), selected: stampOutput == .video) {
                stampOutput = .video
                if videoPreviewSnapshot == nil {
                    videoPreviewSnapshot = RouteStampVideoExporter.finalSnapshot(
                        activity: activity, detail: detail, hrSamples: hrSamples)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    /// 영상 내보내기 — 285프레임을 한 장씩 그리므로 정지 카드보다 오래 걸린다. 진행률을 보여 준다.
    @ViewBuilder
    private var videoCTA: some View {
        let L = AppLanguage.shared
        if isExportingVideo {
            VStack(spacing: 8) {
                ProgressView(value: videoProgress).tint(Theme.violet)
                Text(L.s("영상 만드는 중 \(Int(videoProgress * 100))%",
                         "Creating video \(Int(videoProgress * 100))%", ja: "動画を作成中 \(Int(videoProgress * 100))%"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
        } else {
            Button { Task { await exportVideo() } } label: {
                Label(L.s("영상 내보내기", "Export Video", ja: "動画を書き出す"), systemImage: "film")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Theme.violet)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func exportVideo() async {
        guard let detail else { return }
        let coords = RouteSnapshotRenderer.validCoordinates(detail.routeCoordinates)
        guard coords.count > 1 else { return }
        isExportingVideo = true
        videoProgress = 0
        let colors = await zoneColors(for: coords)
        do {
            videoURL = try await RouteStampVideoExporter.export(
                activity: activity, detail: detail, condition: condition,
                age: age, isMale: isMale, placeName: placeName,
                raceName: raceName,
                workoutTypeLabel: workoutTypeLabel,
                segmentColors: colors,
                hrSamples: hrSamples,
                onProgress: { p in
                    if Int(p * 100) != Int(videoProgress * 100) { videoProgress = p }
                })
            showVideoShare = true
        } catch {
            videoURL = nil
        }
        isExportingVideo = false
    }

    /// 카드 테마 — 경로선은 늘 심박 존 색(심박이 없으면 자동으로 단색)이라 선택지가 없다
    private var optionRow: some View {
        segmented(left: AppLanguage.shared.s("다크", "Dark", ja: "ダーク"), leftOn: cardTheme == .dark,
                  right: AppLanguage.shared.s("라이트", "Light", ja: "ライト"), rightOn: cardTheme == .light) { wantsDark in
            let next: ShareTheme = wantsDark ? .dark : .light
            guard cardTheme != next else { return }
            cardTheme = next
            Task { await renderCard() }
        }
    }

    private func segmented(left: String, leftOn: Bool, right: String, rightOn: Bool,
                           onSelect: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 0) {
            segment(left, selected: leftOn) { onSelect(true) }
            segment(right, selected: rightOn) { onSelect(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func segment(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? Theme.violet : Color.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(selected ? Theme.violet.opacity(0.22) : Color.white.opacity(0.08))
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.15), value: selected)
    }

    @ViewBuilder
    private var shareCTA: some View {
        if isRendering {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.violet)
                Text(AppLanguage.shared.s("카드 만드는 중...", "Creating card...", ja: "カードを作成中..."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18)
        } else if previewImage != nil {
            Button { showShareSheet = true } label: {
                Label(AppLanguage.shared.s("카드 내보내기", "Export Card", ja: "カードを書き出す"), systemImage: "square.and.arrow.up")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Theme.violet)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .sheet(isPresented: $showShareSheet) {
                if let img = previewImage { ShareSheet(images: [img]) }
            }
        } else {
            Text(AppLanguage.shared.s("카드 생성에 실패했습니다", "Card creation failed", ja: "カードの作成に失敗しました"))
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18)
        }
    }

    @MainActor
    private func renderCard() async {
        isRendering = true
        if activePanel == .map {
            // 카드용 지도는 화면(398×220)과 크기가 달라 캐시를 공유하지 않는다 — 카드 모양별 전용 캐시.
            if mapSnapshots[routeStyle] == nil {
                if let cached = loadCachedMapSnapshot(style: routeStyle) {
                    mapSnapshots[routeStyle] = cached
                } else if let img = await makeMapSnapshot(style: routeStyle) {
                    mapSnapshots[routeStyle] = img
                    saveMapSnapshotToCache(img, style: routeStyle)
                }
            }
            if placeName == nil { placeName = await reverseGeocodedPlaceName() }
        }
        let renderer = ImageRenderer(content:
            DetailPanelShareCard(
                activity: activity, detail: detail,
                activePanel: activePanel,
                hrSamples: hrSamples, panelSeriesData: panelSeriesData,
                mapSnapshot: mapSnapshot,
                dateText: formattedDateText,
                condition: condition,
                age: age, isMale: isMale,
                theme: effectiveTheme,
                placeName: placeName,
                routeStyle: routeStyle,
                raceName: raceName,
                workoutTypeLabel: workoutTypeLabel
            )
            .frame(width: cardW, height: cardH)
        )
        renderer.scale = 3
        previewImage = renderer.uiImage
        isRendering = false
    }

    // MARK: Map snapshot helpers

    private func loadCachedMapSnapshot(style: RouteCardStyle) -> UIImage? {
        RouteCardAssets.loadCachedMapSnapshot(activityID: activity.id, style: style)
    }

    private func saveMapSnapshotToCache(_ image: UIImage, style: RouteCardStyle) {
        RouteCardAssets.saveMapSnapshotToCache(image, activityID: activity.id, style: style)
    }

    private func makeMapSnapshot(style: RouteCardStyle) async -> UIImage? {
        await RouteCardAssets.makeMapSnapshot(style: style, activity: activity, detail: detail, hrSamples: hrSamples)
    }

    private func reverseGeocodedPlaceName() async -> String? {
        await RouteCardAssets.placeName(detail: detail)
    }

    private func zoneColors(for coords: [CLLocationCoordinate2D]) async -> [UIColor]? {
        RouteCardAssets.zoneColors(for: coords, activity: activity, detail: detail, hrSamples: hrSamples)
    }
}


// MARK: - Route card assets (경로 카드 지도·지역명·날짜 — 내보내기 시트와 상세 화면 미리보기 공용)

/// 경로 카드에 들어가는 지도 스냅샷·지역명·날짜 문자열. 내보내기 시트(DetailPanelShareCardScreen)와
/// 러닝 상세의 경로 미리보기(RouteStampCardPreview)가 **같은 함수·같은 캐시**를 써서 화면 = 출력이 된다.
enum RouteCardAssets {
    /// 카드 전용 지도 캐시 — 화면 지도(398×220)와 크기가 달라 따로 둔다. 카드 모양별로 파일이 다르다.
    /// 마커 모양이 바뀌면 v를 올려 옛 스냅샷이 남지 않게 한다 — 옛 버전 파일은 앱 시작 때 정리가 지운다.
    static func cardMapCacheURL(activityID: UUID, style: RouteCardStyle) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(RouteCardStyle.mapCachePrefix)\(style.mapCacheVersion)_\(activityID.uuidString).jpg")
    }

    static func loadCachedMapSnapshot(activityID: UUID, style: RouteCardStyle) -> UIImage? {
        guard let data = try? Data(contentsOf: cardMapCacheURL(activityID: activityID, style: style)) else { return nil }
        return UIImage(data: data)
    }

    static func saveMapSnapshotToCache(_ image: UIImage, activityID: UUID, style: RouteCardStyle) {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        try? data.write(to: cardMapCacheURL(activityID: activityID, style: style))
    }

    /// 경로 지도 — 심박이 있으면 존 색 그라데이션, 없으면 단색.
    /// 그리기는 활동 상세 지도와 같은 구현(RouteSnapshotRenderer)을 쓴다.
    /// 크기만 모양마다 다르고(경로 2은 300×262, 경로 1는 300×375) 나머지 설정은 같다 —
    /// 다크 standard · POI 제외 · 경로는 위 60% · 기본 선 굵기 · km 알약 없음.
    static func makeMapSnapshot(style: RouteCardStyle, activity: Activity, detail: ActivityDetail?,
                                hrSamples: [(offset: TimeInterval, bpm: Int)]) async -> UIImage? {
        guard let coords = detail?.routeCoordinates, !coords.isEmpty else { return nil }
        let valid = RouteSnapshotRenderer.validCoordinates(coords)
        guard valid.count > 1,
              let opts = RouteSnapshotRenderer.options(coordinates: valid,
                                                       size: style.mapSize,
                                                       scale: 3,
                                                       routeBottomLimit: style.routeBottomLimit)
        else { return nil }
        guard let snap = try? await MKMapSnapshotter(options: opts).start() else { return nil }
        let colors = zoneColors(for: valid, activity: activity, detail: detail, hrSamples: hrSamples)
        // 선은 상세 화면과 같은 굵기(애플 요약처럼 얇게), km 알약은 끈다 — 이 폭에서는 경로보다 마커가 커 보인다.
        return RouteSnapshotRenderer.draw(on: snap, coordinates: valid, segmentColors: colors,
                                          lineScale: 1, showKmMarkers: false)
    }

    /// 출발 지점의 "시/도 + 시/군/구" — 스탬프 카드와 같은 역지오코딩. 실패하면 nil(줄 생략).
    static func placeName(detail: ActivityDetail?) async -> String? {
        guard let first = detail?.routeCoordinates.first(where: { CLLocationCoordinate2DIsValid($0) && abs($0.latitude) > 1 })
        else { return nil }
        let location = CLLocation(latitude: first.latitude, longitude: first.longitude)
        guard let pm = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        let parts = [pm.administrativeArea, pm.locality].compactMap { $0 }
        var seen = Set<String>()
        let unique = parts.filter { seen.insert($0).inserted }
        return unique.isEmpty ? nil : unique.joined(separator: " ")
    }

    /// 좌표별 심박 존 색. 존 경계가 없으면 최고 심박에서 추정한다(상세 지도와 같은 폴백).
    static func zoneColors(for coords: [CLLocationCoordinate2D], activity: Activity, detail: ActivityDetail?,
                           hrSamples: [(offset: TimeInterval, bpm: Int)]) -> [UIColor]? {
        guard hrSamples.count >= 10 else { return nil }
        let bounds = RouteSnapshotRenderer.zoneBounds(zones: detail?.hrZones ?? [], hrSamples: hrSamples)
        return RouteSnapshotRenderer.zoneColors(
            coordinates: coords,
            routeTimeOffsets: detail?.routeTimeOffsets ?? [],
            workoutDuration: activity.duration,
            hrSamples: hrSamples,
            zoneBounds: bounds)
    }

    static func dateText(for date: Date) -> String {
        let L = AppLanguage.shared
        let dateFmt = DateFormatter()
        dateFmt.locale = L.locale
        dateFmt.dateFormat = L.s("yyyy. M.d", "MMM d, yyyy", ja: "yyyy年M月d日")
        let timeFmt = DateFormatter()
        timeFmt.locale = L.locale
        timeFmt.dateStyle = .none
        timeFmt.timeStyle = .short
        return "\(dateFmt.string(from: date))  \(timeFmt.string(from: date))"
    }
}

/// 러닝 상세 경로 패널에서 지금 보고 있는 카드 모양 — 경로 내보내기 화면이 그 카드로 열리게 잠깐 들고 있는다.
/// 저장하지 않는다(앱을 다시 켜면 경로 1부터).
@MainActor
enum RouteCardSelection {
    private static var styles: [UUID: RouteCardStyle] = [:]
    static func style(for id: UUID) -> RouteCardStyle? { styles[id] }
    static func set(_ style: RouteCardStyle, for id: UUID) { styles[id] = style }
}

// MARK: - Route stamp card preview (러닝 상세의 경로 표시)

/// 러닝 상세의 "경로" 패널 — 경로 내보내기의 경로 1·경로 2 카드(4:5)를 **그대로** 보여준다(좌우로 넘김).
/// 같은 컴포넌트(DetailPanelShareCard)·같은 지도 캐시라 화면에서 본 모양이 내보내는 이미지·영상 끝 장면과 같다.
/// 카드는 300×375pt 기준으로 그리고 화면 폭에 맞게 비율만 키운다(§5.8 — 크기별 레이아웃을 따로 만들지 않는다).
struct RouteStampCardPreview: View {
    let activity: Activity
    let detail: ActivityDetail?
    let hrSamples: [(offset: TimeInterval, bpm: Int)]
    /// 심박 샘플을 다 받았는가 — 전에 지도를 찍으면 존 색 없는 지도가 캐시에 남아 내보내기에도 쓰인다
    let isReady: Bool
    var condition: ActivityCondition? = nil
    var age: Int? = nil
    var isMale: Bool? = nil
    var raceName: String? = nil
    /// 화면용 종류 이름("롱런 · 빌드업" 등) — 없으면 detail의 종류 이름.
    var workoutTypeLabel: String? = nil

    @State private var snapshots: [RouteCardStyle: UIImage] = [:]
    @State private var placeName: String?
    /// 지금 보이는 카드 — 좌우로 넘겨 경로 1 ↔ 경로 2(2026-12-31 사용자: 내보내기에서만 보이던 경로 2를 상세에서도)
    @State private var page: RouteCardStyle = .stamp

    private let cardW = DetailPanelShareCard.cardWidth
    private let cardH = DetailPanelShareCard.cardHeight
    /// 상세 화면에 보이는 카드 폭 — 높이는 4:5로 따라간다(260 → 325pt)
    static let displayWidth: CGFloat = 260

    var body: some View {
        VStack(spacing: 8) {
            TabView(selection: $page) {
                ForEach(RouteCardStyle.allCases) { style in
                    card(style).tag(style)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: Self.displayWidth * cardH / cardW)
            // 쪽 표시 — 지금 카드만 보라
            HStack(spacing: 6) {
                ForEach(RouteCardStyle.allCases) { style in
                    Circle()
                        .fill(style == page ? Theme.violet : Color.white.opacity(0.25))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .onAppear { if let picked = RouteCardSelection.style(for: activity.id) { page = picked } }
        .onChange(of: page) { _, new in RouteCardSelection.set(new, for: activity.id) }
        .task(id: isReady) {
            guard isReady else { return }
            // 보이는 카드(경로 1) 먼저, 그다음 경로 2 — 내보내기와 같은 지도 캐시
            for style in RouteCardStyle.allCases where snapshots[style] == nil {
                if let cached = RouteCardAssets.loadCachedMapSnapshot(activityID: activity.id, style: style) {
                    snapshots[style] = cached
                } else if let img = await RouteCardAssets.makeMapSnapshot(style: style, activity: activity,
                                                                          detail: detail, hrSamples: hrSamples) {
                    snapshots[style] = img
                    RouteCardAssets.saveMapSnapshotToCache(img, activityID: activity.id, style: style)
                }
                if placeName == nil { placeName = await RouteCardAssets.placeName(detail: detail) }
            }
        }
    }

    /// 내보내기와 같은 카드(DetailPanelShareCard)를 300×375pt로 그리고 비율만 맞춘다(§5.8).
    private func card(_ style: RouteCardStyle) -> some View {
        GeometryReader { geo in
            let k = geo.size.width / cardW
            DetailPanelShareCard(
                activity: activity, detail: detail,
                activePanel: .map,
                hrSamples: hrSamples, panelSeriesData: [],
                mapSnapshot: snapshots[style],
                dateText: RouteCardAssets.dateText(for: activity.date),
                condition: condition,
                age: age, isMale: isMale,
                theme: .dark,
                placeName: placeName,
                routeStyle: style,
                raceName: raceName,
                workoutTypeLabel: workoutTypeLabel
            )
            .frame(width: cardW, height: cardH)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .aspectRatio(cardW / cardH, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        // 화면 폭 가득이면 상세 화면에서 너무 크다 — 폭 260pt(≈카드 0.87배)로 가운데
        .frame(maxWidth: Self.displayWidth)
        .frame(maxWidth: .infinity)
    }
}
