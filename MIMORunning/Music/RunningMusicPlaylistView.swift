import SwiftUI
import MusicKit

/// 한 BPM 목록의 곡 화면. 음악 접근 권한은 여기 처음 들어올 때 묻는다.
struct RunningMusicPlaylistView: View {
    @State private var model: RunningMusicPlaylistModel
    @State private var confirmingAgain = false
    @State private var showingGuide = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    init(list: RunningMusicList) {
        _model = State(initialValue: RunningMusicPlaylistModel(list: list))
    }

    private var lang: AppLanguage { AppLanguage.shared }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) { footer }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("\(model.list.bpm) BPM")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if model.phase != .loaded { await model.load() }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, model.gate == .needsSubscription || model.gate == .needsSync else { return }
                Task { await model.refreshGate() }
            }
            .onChange(of: model.createdName) { _, name in
                if name != nil { showingGuide = true }
            }
            .sheet(isPresented: $showingGuide, onDismiss: { model.createdName = nil }) {
                WatchMusicGuideView(createdName: model.createdName)
            }
            .alert(lang.s("하나 더 만들어집니다. 계속하시겠습니까?",
                          "This creates one more copy. Continue?",
                          ja: "もう1つ作成されます。続けますか？"),
                   isPresented: $confirmingAgain) {
                Button(lang.s("만들기", "Create", ja: "作成")) { Task { await model.create() } }
                Button(lang.s("취소", "Cancel", ja: "キャンセル"), role: .cancel) {}
            }
    }

    // MARK: - 본문

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView()
        case .denied:
            notice(lang.s("설정에서 음악 접근을 켜 주세요.",
                          "Allow music access in Settings.",
                          ja: "設定で音楽へのアクセスを許可してください。"),
                   button: lang.s("설정 열기", "Open Settings", ja: "設定を開く")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .failed:
            notice(lang.s("목록을 읽지 못했습니다.",
                          "Couldn't load the playlist.",
                          ja: "リストを読み込めませんでした。"),
                   button: lang.s("다시 시도", "Try Again", ja: "再試行")) {
                Task { await model.load() }
            }
        case .empty:
            notice(lang.s("목록에 곡이 없습니다.",
                          "This playlist has no songs.",
                          ja: "リストに曲がありません。"),
                   button: lang.s("다시 시도", "Try Again", ja: "再試行")) {
                Task { await model.load() }
            }
        case .loaded:
            List {
                Section {
                    ForEach(Array(model.tracks.enumerated()), id: \.offset) { index, track in
                        row(index, track)
                    }
                    .listRowBackground(Theme.cardBackground)
                } header: {
                    Text(model.name)
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func notice(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.mrInk2)
                .multilineTextAlignment(.center)
            Button(button, action: action)
                .buttonStyle(.bordered)
                .tint(Theme.violetText)
        }
        .padding(.horizontal, 32)
    }

    private func row(_ index: Int, _ track: Track) -> some View {
        let selected = !model.excluded.contains(index)
        return Button {
            model.toggle(index)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.violetText : Color.mrInk3)
                if let artwork = track.artwork {
                    ArtworkImage(artwork, width: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .foregroundStyle(Color.mrInk1)
                        .lineLimit(1)
                    Text(track.artistName)
                        .font(.caption)
                        .foregroundStyle(Color.mrInk2)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 아래 고정

    private var footer: some View {
        VStack(spacing: 12) {
            if model.phase == .loaded { createArea }
            HStack(spacing: 24) {
                Link(lang.s("Apple Music에서 원본 열기", "Open original in Apple Music", ja: "Apple Musicで元のリストを開く"),
                     destination: model.list.url)
                Button(lang.s("워치에서 듣기", "Listen on Watch", ja: "Watchで聴く")) { showingGuide = true }
            }
            .font(.footnote)
            .tint(Theme.violetText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    @ViewBuilder
    private var createArea: some View {
        switch model.gate {
        case .canCreate:
            if model.createFailed {
                Text(lang.s("만들지 못했습니다. 다시 시도하세요.",
                            "Couldn't create it. Try again.",
                            ja: "作成できませんでした。もう一度お試しください。"))
                    .font(.caption)
                    .foregroundStyle(Color.mrInk2)
            }
            createButton
        case .needsSubscription:
            gateText(lang.s("Apple Music 구독이 필요합니다.",
                            "An Apple Music subscription is required.",
                            ja: "Apple Musicのサブスクリプションが必要です。"))
        case .needsSync:
            gateText(lang.s("설정 › 음악에서 보관함 동기화를 켜 주세요.",
                            "Turn on Sync Library in Settings › Music.",
                            ja: "設定 › ミュージックで「ライブラリを同期」をオンにしてください。"))
        case .denied:
            EmptyView()
        }
    }

    private func gateText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Color.mrInk2)
            .multilineTextAlignment(.center)
    }

    private var createButton: some View {
        let count = model.chosen.count
        return Button {
            if model.alreadyCreated { confirmingAgain = true } else { Task { await model.create() } }
        } label: {
            Group {
                if model.isCreating {
                    ProgressView()
                } else {
                    Text(lang.s("내 플레이리스트로 만들기 (\(count)곡)",
                                "Create my playlist (\(count) songs)",
                                ja: "マイプレイリストを作成（\(count)曲）"))
                        .font(.headline)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.violet)
        .disabled(model.isCreating || count == 0)
    }
}
