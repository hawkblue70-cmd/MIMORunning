# App Store 심사 메모 초안 — 러닝 음악 · 홈 날씨 (2026-12-05)

App Store Connect › 해당 버전 › **App Review Information › Notes**에 아래 영어 문단을 붙여 넣습니다.

## Notes (English — 붙여 넣기용)

```
New in this version

1. Running Music (Apple Music / MusicKit)
- Where: "Me" tab > "Running Music". Tap 174, 176, 178 or 180 (dimmed numbers have no list yet).
- The app asks for Apple Music access only when a song list is opened for the first time.
- It shows the songs of playlists the developer shared on Apple Music. The user selects songs and taps
  "Create my playlist", which creates a playlist in the user's own library.
- The app does not play, download or upload music. Playback is done by the Apple Music app / Apple Watch.
- Creating a playlist requires an Apple Music subscription with Sync Library turned on.
  Without them the song list is still shown with an explanation.
- No payment, advertising or data collection is tied to Apple Music access.

2. Hourly weather on the home screen (WeatherKit)
- Where: home tab, to the right of the logo. Location permission is requested only when the user taps
  "Show weather". Approximate location is sufficient.
- If location is not allowed, the start point of the latest outdoor run is used.
- Tap the weather strip for the suggested time to run, clothing and a 24-hour list.
  Apple Weather attribution is shown there.

The app reads running data from Apple Health (read-only). It does not record workouts itself.
```

## 우리말 뜻
- 러닝 음악: 나 탭에서 174·176·178·180을 누릅니다. 권한은 곡 목록을 처음 열 때만 묻습니다. 앱은 재생·내려받기를 하지 않고, 고른 곡으로 사용자 보관함에 플레이리스트를 만듭니다. 만들기에는 구독과 보관함 동기화가 필요합니다.
- 홈 날씨: '날씨 보기'를 누를 때만 위치를 묻습니다. 거절하면 최근 야외 러닝 출발 지점을 씁니다.

## 제출 전에 직접 확인할 것
- 심사 담당자에게 건강 데이터가 없을 때 보이는 화면(러닝 기록이 없어도 나 탭의 러닝 음악은 들어갈 수 있는지).
- **App Privacy(개인정보 라벨)**: 위치·Apple Music 정보는 개발자 서버로 보내지 않습니다. Apple 서비스에만 전달되는 정보를 '수집 안 함'으로 둘 수 있는지 라벨 설명을 읽고 확인합니다.
- App Store 스크린샷에 앨범 그림이 나오면 기능을 보여 주는 화면만 씁니다(심사 지침 4.5.2). 광고 이미지에는 쓰지 않습니다.
- 위 목록(174·176·178·180)이 바뀌었으면 메모의 숫자를 고칩니다.
