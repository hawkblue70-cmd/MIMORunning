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
        list(174, "pl.u-9N9LXAdTxR2pzdV", "%EB%9F%AC%EB%8B%9D-174"),
        list(176, "pl.u-e98lkXqHzjPR0lo", "%EB%9F%AC%EB%8B%9D-176"),
        list(178, "pl.u-38oWXmWtPR3x9EV", "%EB%9F%AC%EB%8B%9D-178"),
        list(180, "pl.u-DdANrV3FapyGB6M", "%EB%9F%AC%EB%8B%9D-180"),
    ]

    private static func list(_ bpm: Int, _ id: String, _ slug: String) -> RunningMusicList {
        RunningMusicList(id: id, bpm: bpm,
                         url: URL(string: "https://music.apple.com/kr/playlist/\(slug)/\(id)")!)
    }

    static func lists(for bpm: Int) -> [RunningMusicList] {
        all.filter { $0.bpm == bpm }
    }
}
