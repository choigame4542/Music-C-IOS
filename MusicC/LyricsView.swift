import SwiftUI

struct LyricsView: View {
    var track: Track

    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var dataStore: AppDataStore
    @Environment(\.dismiss) private var dismiss

    @State private var result: LyricsResult?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Đang tìm lời bài hát…")
                } else if let result = result {
                    lyricsList(result)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "text.quote")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("Không tìm thấy lời cho bài này.")
                            .foregroundColor(.secondary)
                        Text("Bạn có thể đặt file .lrc cùng tên cạnh file nhạc, hoặc thử lại khi có mạng (lời lấy từ LRCLIB).")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                }
            }
            .navigationTitle(track.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
            .task {
                let service = CompositeLyricsService(
                    localFileURL: library.localFileURL(for: track)
                )
                result = await service.lyrics(for: track)
                isLoading = false
            }
        }
    }

    @ViewBuilder
    private func lyricsList(_ result: LyricsResult) -> some View {
        let currentLineID = currentLineID(in: result)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if shouldShowRenameSuggestion(result) {
                        renameSuggestionBanner(result)
                    }
                    Text("Nguồn lời: \(result.sourceLabel)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ForEach(result.lines) { line in
                        Text(line.text.isEmpty ? "• • •" : line.text)
                            .font(line.id == currentLineID ? .title3.bold() : .body)
                            .foregroundColor(line.id == currentLineID ? .accentColor : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                            .onTapGesture {
                                if let time = line.time {
                                    player.seek(to: time)
                                }
                            }
                    }
                }
                .padding()
            }
            .onChange(of: currentLineID) { newValue in
                guard result.isSynced, let newValue = newValue else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func currentLineID(in result: LyricsResult) -> Int? {
        guard result.isSynced, player.currentTrack?.id == track.id else { return nil }
        let now = player.currentTime
        var current: Int?
        for line in result.lines {
            if let time = line.time, time <= now {
                current = line.id
            } else {
                break
            }
        }
        return current
    }

    // MARK: Gợi ý đổi tên theo lời (đóng được / ẩn vĩnh viễn)

    private func shouldShowRenameSuggestion(_ result: LyricsResult) -> Bool {
        guard dataStore.showLyricsSuggestions,
              !dataStore.dismissedLyricsTrackIDs.contains(track.id),
              let suggestedTitle = result.suggestedTitle,
              !suggestedTitle.isEmpty else {
            return false
        }
        return DuplicateFinder.normalize(suggestedTitle) != DuplicateFinder.normalize(track.title)
    }

    @ViewBuilder
    private func renameSuggestionBanner(_ result: LyricsResult) -> some View {
        let suggestedTitle = result.suggestedTitle ?? track.title
        let suggestedArtist = result.suggestedArtist
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text("Khớp lời? Đổi tên theo lời này")
                    .font(.subheadline.bold())
                Spacer()
                Button {
                    dataStore.dismissLyricsSuggestion(trackID: track.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ẩn gợi ý cho bài này")
            }
            Text(suggestedArtist.map { "\(suggestedTitle) — \($0)" } ?? suggestedTitle)
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                Button("Đổi tên") {
                    library.renameTrack(track, title: suggestedTitle, artist: suggestedArtist)
                    player.renameCurrentIfMatches(
                        trackID: track.id,
                        title: suggestedTitle,
                        artist: suggestedArtist
                    )
                    dataStore.dismissLyricsSuggestion(trackID: track.id)
                }
                .buttonStyle(.borderedProminent)
                Button("Ẩn luôn") {
                    dataStore.hideLyricsSuggestionsForever()
                }
                .buttonStyle(.bordered)
            }
            .font(.caption)
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
