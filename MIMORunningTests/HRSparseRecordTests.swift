import Testing
import Foundation
@testable import MIMORunning

/// 드문드문한 심박 기록 판별(hrRecordIsSparse) — 2026-11-27 다른 러너 12.03km(3·5·8km 심박 없음, 9km 180 → 10~12km 150)
@Suite("드문드문한 심박 기록", .korean)
struct HRSparseRecordTests {

    private func split(_ id: Int, hr: Int?) -> SplitData {
        SplitData(id: id, distanceM: 1000, duration: 380, avgHeartRate: hr, avgCadence: nil,
                  avgPower: nil, avgGroundContactTime: nil, avgStrideLength: nil, avgVerticalOscillation: nil)
    }

    @Test func interiorMissingKmsAreSparse() {
        let hr: [Int?] = [140, 145, nil, 150, nil, 152, 155, nil, 180, 150, 151, 152]
        let splits = hr.enumerated().map { split($0.offset + 1, hr: $0.element) }
        #expect(hrRecordIsSparse(splits: splits))
    }

    @Test func oneMissingKmIsNotSparse() {
        let hr: [Int?] = [140, 145, nil, 150, 151, 152, 155, 156, 157, 158]
        let splits = hr.enumerated().map { split($0.offset + 1, hr: $0.element) }
        #expect(!hrRecordIsSparse(splits: splits))
    }

    @Test func leadingMissingOnlyIsNotSparse() {
        let hr: [Int?] = [nil, 145, 150, 151, 152, 155, 156, 157, 158, 159]
        let splits = hr.enumerated().map { split($0.offset + 1, hr: $0.element) }
        #expect(!hrRecordIsSparse(splits: splits))
    }

    @Test func lowCoverageIsSparse() {
        let hr: [Int?] = [nil, nil, nil, nil, 150, 151, 152, 155, 156, 157]
        let splits = hr.enumerated().map { split($0.offset + 1, hr: $0.element) }
        #expect(hrRecordIsSparse(splits: splits))
    }

    @Test func wideSampleGapIsSparse() {
        let splits = (1...5).map { split($0, hr: 150) }
        let samples = (0..<20).map { (offset: TimeInterval($0) * 90, bpm: 150) }
        #expect(hrRecordIsSparse(splits: splits, samples: samples))
    }

    @Test func normalWatchSamplesAreNotSparse() {
        let splits = (1...5).map { split($0, hr: 150) }
        let samples = (0..<400).map { (offset: TimeInterval($0) * 5, bpm: 150) }
        #expect(!hrRecordIsSparse(splits: splits, samples: samples))
    }

    @Test func noHRIsNotSparse() {
        let splits = (1...5).map { split($0, hr: nil) }
        #expect(!hrRecordIsSparse(splits: splits))
    }
}
