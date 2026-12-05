import SwiftUI

/// 나 탭의 러닝 음악 BPM 칸. 여기서는 음악 권한을 묻지 않고 애플 뮤직도 읽지 않는다(MusicKit을 import하지 않는다).
struct RunningMusicSection: View {
    @State private var selected: RunningMusicList?
    @State private var choosingBPM: Int?

    private var lang: AppLanguage { AppLanguage.shared }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(lang.s("러닝 음악", "Running Music", ja: "ランニング音楽"))
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(RunningMusicCatalog.bpms, id: \.self) { cell($0) }
                }
                Text(lang.s("BPM · 흐린 숫자는 준비 중입니다",
                            "BPM · Dimmed numbers are coming soon",
                            ja: "BPM・薄い数字は準備中です"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
        }
        // 신발 상세처럼 시트로 연다 — 화면을 밀어 넣으면 돌아올 때 나 탭의 대회 기록 토글이 초기화된다
        .sheet(item: $selected) { RunningMusicSheet(list: $0) }
        .confirmationDialog("\(choosingBPM ?? 0) BPM",
                            isPresented: .init(get: { choosingBPM != nil },
                                               set: { if !$0 { choosingBPM = nil } }),
                            titleVisibility: .visible,
                            presenting: choosingBPM) { bpm in
            ForEach(Array(RunningMusicCatalog.lists(for: bpm).enumerated()), id: \.element.id) { index, list in
                Button(lang.s("\(bpm) BPM 목록 \(index + 1)",
                              "\(bpm) BPM list \(index + 1)",
                              ja: "\(bpm) BPM リスト\(index + 1)")) { selected = list }
            }
        }
    }

    private func cell(_ bpm: Int) -> some View {
        let lists = RunningMusicCatalog.lists(for: bpm)
        return Button {
            if lists.count > 1 { choosingBPM = bpm } else { selected = lists.first }
        } label: {
            Text(String(bpm))
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Theme.violet.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(lists.isEmpty)
        .opacity(lists.isEmpty ? 0.35 : 1)
        .accessibilityLabel("\(bpm) BPM")
    }
}

private struct RunningMusicSheet: View {
    let list: RunningMusicList
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RunningMusicPlaylistView(list: list)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(AppLanguage.shared.s("닫기", "Close", ja: "閉じる")) { dismiss() }
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}
