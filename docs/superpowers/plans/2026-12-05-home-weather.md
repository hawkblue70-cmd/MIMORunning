# 홈 시간별 날씨 + 뛸 시간 창 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (Native). Steps use checkbox syntax.

**Goal:** 홈 로고 오른쪽에 5시간 날씨, 누르면 뛰기 좋은 시간·복장·24시간 목록 창.

**Architecture:** 판정은 Foundation만 쓰는 순수 함수(`RunWeatherRules`), 위치·WeatherKit 조회는 `RunWeatherStore`, 화면은 `HomeWeatherStrip`·`RunWeatherSheet`.

**Tech Stack:** SwiftUI · WeatherKit · CoreLocation · Swift Testing

**Spec:** docs/superpowers/specs/2026-12-05-home-weather-design.md

## Global Constraints
- iOS 17.6 배포 타깃. 문구 ko/en/ja(`AppLanguage.shared.s`), 합쇼체. 기온 °C.
- 위치: 버튼을 누를 때만 권한 요청, 대략적 위치. 좌표는 저장하지 않는다.
- 다른 세션의 미커밋 파일(pbxproj 포함)은 건드리지 않는다. 커밋은 경로 명시.
- 시뮬레이터 사용 안 함: 순수 규칙은 맥에서 swiftc로 확인, 앱은 build-for-testing 컴파일 확인.

## Review Focus
- 예보가 비었거나 모두 과거(오프라인) → 칸 비움, 추천 nil (Task 1 `emptyAndPast`).
- 진행 중인 시간(8:36의 8시)은 "지금"으로 남는다 (Task 1 `currentHourStays`).
- 휴식일 밤에는 오늘 시간이 아니라 내일만 추천 (Task 1 `restDaySkipsToday`).
- 모든 시간이 제외 → nil (Task 1 `allExcluded`).
- 거절·러닝 좌표 없음 → 로고만, 권한 창 반복 없음 (Task 2, 실기기 확인).

---

### Task 1: 규칙
**Files:** Create `MIMORunning/Engine/RunWeatherRules.swift`, `MIMORunningTests/RunWeatherRulesTests.swift`

**Interfaces (Produces):**
- `struct RunHour: Equatable, Codable { date: Date; symbol: String; tempC, feelsC, precipChance /*0…1*/, precipMM, windKmh: Double; isDaylight: Bool }`
- `struct RunWindow: Equatable { hours: [RunHour]; var start: Date; var end: Date }`
- `enum OutfitItem: Equatable` (설계 복장 표)
- `RunWeatherRules.upcoming(_:now:count:) -> [RunHour]`, `isExcluded(_:)`, `penalty(_:) -> Double`, `bestWindow(_:now:restToday:calendar:) -> RunWindow?`, `outfit(feelsC:precipChance:windKmh:) -> [OutfitItem]`, `rainPercent(_ chance:) -> Int?`

- [ ] 테스트: `currentHourStays`, `emptyAndPast`, `exclusionThresholds`, `penaltySum`, `windowIsContiguousMax3`, `restDaySkipsToday`, `allExcluded`, `outfitBands`, `rainAndWindAdd`, `rainPercentRounds`
- [ ] 구현
- [ ] 맥에서 swiftc 확인(Foundation만)

### Task 2: 위치·조회
**Files:** Create `MIMORunning/Health/RunWeatherStore.swift`; Modify `MIMORunning/Info.plist`, `MIMORunning/InfoPlist.xcstrings`

**Interfaces (Produces):** `@MainActor @Observable final class RunWeatherStore` — `static shared`, `hours: [RunHour]`, `access: .notAsked | .allowed | .denied`, `usesLastRun: Bool`, `isLoading: Bool`, `refresh(fallback: CLLocationCoordinate2D?) async`, `requestAccess(fallback:) async`
- 30분 지나면 재조회, 캐시는 UserDefaults(시간 예보·받은 시각만).
- `NSLocationWhenInUseUsageDescription`, `NSLocationDefaultAccuracyReduced = true`

### Task 3: 화면
**Files:** Create `MIMORunning/Views/HomeWeatherStrip.swift`, `MIMORunning/Views/RunWeatherSheet.swift`; Modify `MIMORunning/Views/ActivityListView.swift`(워드마크 줄), `docs/privacy-running-draft.md`는 건드리지 않는다.

- `HomeWeatherStrip(manager:)` — 5칸, `ViewThatFits`로 3칸. 추천 칸 옅은 보라. 아래 작은 출처 표장. 권한 전 "날씨 보기".
- `RunWeatherSheet(hours:window:restToday:usesLastRun:)` — 설계 "창" 1~4.
- 최근 야외 러닝 좌표: 최근 러닝 20개의 `detailFromCache(id)?.routeCoordinates.first`.

### Task 4: 확인·커밋
- [ ] `xcodebuild build-for-testing … CODE_SIGNING_ALLOWED=NO` → `** TEST BUILD SUCCEEDED **`
- [ ] 새 파일·수정 파일만 경로 지정 커밋, `git show --stat HEAD`
