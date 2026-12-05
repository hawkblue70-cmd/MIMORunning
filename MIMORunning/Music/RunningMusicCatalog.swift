import Foundation

/// 제작자가 애플 뮤직에서 만든 공유 목록 하나. 이름과 곡은 애플 뮤직에서 읽는다.
struct RunningMusicList: Identifiable, Hashable {
    /// 애플 뮤직 공유 목록 식별자 (`pl.u-…`)
    let id: String
    /// 제작자가 정한 분류. 앱은 곡의 BPM을 검사하지 않는다.
    let bpm: Int
    /// "애플 뮤직에서 원본 열기"에 쓰는 주소
    let url: URL
}

/// BPM → 공유 목록 표. 목록을 더하려면 `all`에 한 줄을 넣는다.
enum RunningMusicCatalog {
    static let bpms = [174, 176, 178, 180, 182, 184, 186, 188, 190, 192]

    static let all: [RunningMusicList] = [
        // "러닝" — BPM은 제작자가 알려 주기 전까지 임시로 180
        RunningMusicList(
            id: "pl.u-e98lkXqHzjPR0lo",
            bpm: 180,
            url: URL(string: "https://music.apple.com/kr/playlist/%EB%9F%AC%EB%8B%9D/pl.u-e98lkXqHzjPR0lo")!),
    ]

    static func lists(for bpm: Int) -> [RunningMusicList] {
        all.filter { $0.bpm == bpm }
    }
}
