import Foundation

/// 곡 화면에서 "내 플레이리스트로 만들기" 자리에 무엇을 보여 줄지.
enum RunningMusicGate: Equatable {
    case denied, needsSubscription, needsSync, canCreate
}

/// MusicKit 없이 확인할 수 있는 러닝 음악 판정.
enum RunningMusicLogic {
    static func playlistName(bpm: Int, original: String) -> String {
        let name = original.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "MIMO \(bpm)" : "MIMO \(bpm) · \(name)"
    }

    /// `excluded`는 줄 번호 — 같은 곡이 두 번 있어도 줄마다 따로 고른다.
    static func chosen<T>(_ items: [T], excluded: Set<Int>) -> [T] {
        items.enumerated().filter { !excluded.contains($0.offset) }.map(\.element)
    }

    static func gate(authorized: Bool, canPlayCatalog: Bool, hasCloudLibrary: Bool) -> RunningMusicGate {
        if !authorized { return .denied }
        if !canPlayCatalog { return .needsSubscription }
        if !hasCloudLibrary { return .needsSync }
        return .canCreate
    }
}

/// 이 기기에서 이미 만든 원본 목록의 기록.
struct RunningMusicCreatedStore {
    private static let key = "mimo.runningMusic.created.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var ids: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    func contains(_ listID: String) -> Bool { ids.contains(listID) }

    func insert(_ listID: String) {
        guard !contains(listID) else { return }
        defaults.set(ids + [listID], forKey: Self.key)
    }
}
