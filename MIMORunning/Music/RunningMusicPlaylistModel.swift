import Foundation
import MusicKit
import Observation
import os

/// 곡 화면 하나의 상태 — 공유 목록을 읽고, 고른 곡으로 내 플레이리스트를 만든다. 재생은 하지 않는다.
@MainActor
@Observable
final class RunningMusicPlaylistModel {
    enum Phase: Equatable { case loading, loaded, failed, empty, denied }

    let list: RunningMusicList
    private(set) var phase: Phase = .loading
    private(set) var gate: RunningMusicGate = .canCreate
    private(set) var name = ""
    private(set) var tracks: [Track] = []
    /// 선택을 푼 줄 번호
    private(set) var excluded: Set<Int> = []
    private(set) var isCreating = false
    private(set) var createFailed = false
    var createdName: String?

    private let store = RunningMusicCreatedStore()
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MIMORunning", category: "RunningMusic")

    init(list: RunningMusicList) {
        self.list = list
    }

    var chosen: [Track] { RunningMusicLogic.chosen(tracks, excluded: excluded) }
    var alreadyCreated: Bool { store.contains(list.id) }

    func toggle(_ index: Int) {
        if excluded.contains(index) { excluded.remove(index) } else { excluded.insert(index) }
    }

    func load() async {
        phase = .loading
        excluded = []
        guard await MusicAuthorization.request() == .authorized else {
            gate = .denied
            phase = .denied
            return
        }
        await refreshGate()
        do {
            var request = MusicCatalogResourceRequest<Playlist>(matching: \.id, equalTo: MusicItemID(list.id))
            request.properties = [.tracks]
            guard let playlist = try await request.response().items.first else {
                log.error("playlist not found")
                phase = .failed
                return
            }
            var batch = playlist.tracks ?? []
            var all = Array(batch)
            while batch.hasNextBatch, let next = try await batch.nextBatch() {
                all += Array(next)
                batch = next
            }
            name = playlist.name
            tracks = all
            phase = all.isEmpty ? .empty : .loaded
        } catch {
            log.error("playlist read failed: \(String(describing: error), privacy: .public)")
            phase = .failed
        }
    }

    /// 구독·보관함 동기화 상태. 설정에서 켜고 돌아왔을 때도 다시 부른다.
    func refreshGate() async {
        let authorized = MusicAuthorization.currentStatus == .authorized
        do {
            let subscription = try await MusicSubscription.current
            gate = RunningMusicLogic.gate(authorized: authorized,
                                          canPlayCatalog: subscription.canPlayCatalogContent,
                                          hasCloudLibrary: subscription.hasCloudLibraryEnabled)
        } catch {
            // 확인하지 못하면 막지 않는다 — 안 되는 경우는 만들기에서 드러난다
            log.error("subscription check failed: \(String(describing: error), privacy: .public)")
            gate = authorized ? .canCreate : .denied
        }
    }

    func create() async {
        let items = chosen
        guard !isCreating, !items.isEmpty else { return }
        isCreating = true
        createFailed = false
        defer { isCreating = false }
        do {
            let made = try await MusicLibrary.shared.createPlaylist(
                name: RunningMusicLogic.playlistName(bpm: list.bpm, original: name),
                description: "MIMORunning",
                items: items)
            store.insert(list.id)
            createdName = made.name
        } catch {
            log.error("playlist create failed: \(String(describing: error), privacy: .public)")
            createFailed = true
        }
    }
}
