import Testing
import Foundation
@testable import MIMORunning

@Suite("러닝 음악 판정")
struct RunningMusicLogicTests {
    @Test func bpmGroups() {
        #expect(RunningMusicCatalog.bpms == [174, 176, 178, 180, 182, 184, 186, 188, 190, 192])
        #expect(RunningMusicCatalog.lists(for: 174).map(\.id) == ["pl.u-9N9LXAdTxR2pzdV"])
        #expect(RunningMusicCatalog.lists(for: 176).map(\.id) == ["pl.u-e98lkXqHzjPR0lo"])
        #expect(RunningMusicCatalog.lists(for: 178).map(\.id) == ["pl.u-38oWXmWtPR3x9EV"])
        #expect(RunningMusicCatalog.lists(for: 180).map(\.id) == ["pl.u-DdANrV3FapyGB6M"])
        #expect(RunningMusicCatalog.all.allSatisfy { $0.url.lastPathComponent == $0.id })
        #expect(Set(RunningMusicCatalog.all.map(\.id)).count == RunningMusicCatalog.all.count)
        #expect(RunningMusicCatalog.lists(for: 182).isEmpty)
        #expect(RunningMusicCatalog.lists(for: 181).isEmpty)
        #expect(RunningMusicCatalog.all.allSatisfy { RunningMusicCatalog.bpms.contains($0.bpm) })
    }

    @Test func name() {
        #expect(RunningMusicLogic.playlistName(bpm: 180, original: "러닝") == "MIMO 180 · 러닝")
        #expect(RunningMusicLogic.playlistName(bpm: 180, original: "  ") == "MIMO 180")
    }

    @Test func chosenKeepsOrderAndDuplicates() {
        #expect(RunningMusicLogic.chosen(["a", "b", "a"], excluded: [0]) == ["b", "a"])
        #expect(RunningMusicLogic.chosen(["a"], excluded: [0]).isEmpty)
    }

    @Test func gate() {
        #expect(RunningMusicLogic.gate(authorized: false, canPlayCatalog: true, hasCloudLibrary: true) == .denied)
        #expect(RunningMusicLogic.gate(authorized: true, canPlayCatalog: false, hasCloudLibrary: false) == .needsSubscription)
        #expect(RunningMusicLogic.gate(authorized: true, canPlayCatalog: true, hasCloudLibrary: false) == .needsSync)
        #expect(RunningMusicLogic.gate(authorized: true, canPlayCatalog: true, hasCloudLibrary: true) == .canCreate)
    }

    @Test func createdStoreSurvivesBadValue() throws {
        let d = try #require(UserDefaults(suiteName: "RunningMusicLogicTests"))
        d.removePersistentDomain(forName: "RunningMusicLogicTests")
        d.set(42, forKey: "mimo.runningMusic.created.v1")
        let store = RunningMusicCreatedStore(defaults: d)
        #expect(!store.contains("x"))
        store.insert("x")
        store.insert("x")
        #expect(store.contains("x"))
        #expect(d.stringArray(forKey: "mimo.runningMusic.created.v1") == ["x"])
    }

    // 만든 목록 이름은 애플 뮤직 원본 이름에 따라 끝소리가 달라진다
    @Test func createdNameParticle() {
        #expect(KoreanParticle.object(after: "MIMO 180 · 러닝") == "을")
        #expect(KoreanParticle.object(after: "MIMO 180 · 발라드") == "를")
        #expect(KoreanParticle.object(after: "MIMO 180") == "을")
        #expect(KoreanParticle.object(after: "MIMO 182") == "를")
        #expect(KoreanParticle.object(after: "MIMO 180 · K-Pop") == "를")
    }
}
