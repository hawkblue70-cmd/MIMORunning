import SwiftUI

/// 만든 목록을 애플 워치에서 듣는 방법. 앱은 워치로 내려받기를 시키지 못하므로 안내로 대신한다.
struct WatchMusicGuideView: View {
    var createdName: String? = nil
    @Environment(\.dismiss) private var dismiss

    private var lang: AppLanguage { AppLanguage.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let createdName {
                        Label(lang.s("\"\(createdName)\"\(KoreanParticle.object(after: createdName)) 만들었습니다",
                                     "Created \"\(createdName)\"",
                                     ja: "「\(createdName)」を作成しました"),
                              systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(Color.mrInk1)
                    }
                    block(lang.s("폰 없이 뛰려면 (처음 한 번)", "To run without your phone (once)", ja: "iPhoneなしで走るには（最初の1回）"), [
                        lang.s("셀룰러 워치: 워치 운동 › 달리기 › 자동 재생에 만든 목록 지정",
                               "Cellular Watch: in Workout on the watch › Running › Autoplay, pick your playlist",
                               ja: "セルラーモデル：Watchのワークアウト › ランニング › 自動再生で作成したリストを指定"),
                        lang.s("GPS 워치: 먼저 목록을 내려받은 뒤 자동 재생 지정",
                               "GPS Watch: download the playlist first, then set Autoplay",
                               ja: "GPSモデル：先にリストをダウンロードしてから自動再生を指定"),
                    ])
                    block(lang.s("내려받기", "Download", ja: "ダウンロード"), [
                        lang.s("아이폰: Watch 앱 › 음악 › 음악 추가",
                               "iPhone: Watch app › Music › Add Music",
                               ja: "iPhone：Watchアプリ › ミュージック › ミュージックを追加"),
                        lang.s("워치: 음악 › 보관함 › 재생목록 › ··· › 다운로드",
                               "Watch: Music › Library › Playlists › ··· › Download",
                               ja: "Watch：ミュージック › ライブラリ › プレイリスト › ··· › ダウンロード"),
                        lang.s("워치를 충전기에 올려 두면 안정적입니다",
                               "Keeping the watch on its charger makes this more reliable",
                               ja: "Watchを充電器に置いておくと安定します"),
                    ])
                    Text(lang.s("블루투스 이어폰은 워치에 연결합니다",
                                "Bluetooth earphones connect to the watch",
                                ja: "Bluetoothイヤホンは Watch に接続します"))
                        .font(.subheadline)
                        .foregroundStyle(Color.mrInk2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(lang.s("워치에서 듣기", "Listen on Watch", ja: "Watchで聴く"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.s("닫기", "Close", ja: "閉じる")) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private func block(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(Color.mrInk1)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Color.mrInk2)
            }
        }
    }
}
