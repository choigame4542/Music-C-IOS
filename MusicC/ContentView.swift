import SwiftUI
import UIKit

// MARK: - Tương thích iOS 15

/// NavigationView (iOS 15) thay NavigationStack (iOS 16+), ép kiểu stack.
struct AppNavigation<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationView {
            content()
        }
        .navigationViewStyle(.stack)
    }
}

/// Hàng nhãn–giá trị thay LabeledContent (iOS 16+).
struct InfoRow: View {
    let label: String
    let value: String

    init(_ label: String, value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

extension View {
    /// scrollContentBackground chỉ có từ iOS 16; iOS 15 giữ nền mặc định.
    @ViewBuilder
    func compatScrollContentBackground(hidden: Bool) -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(hidden ? .hidden : .automatic)
        } else {
            self
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var player: PlayerController
    @AppStorage("themeMode") private var themeModeRaw: String = ThemeMode.system.rawValue
    @State private var showNowPlaying = false

    private var themeMode: ThemeMode {
        ThemeMode(rawValue: themeModeRaw) ?? .system
    }

    private var colorScheme: ColorScheme? {
        switch themeMode {
        case .system: return nil
        case .light: return .light
        case .dark, .amoled: return .dark
        }
    }

    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("Thư viện", systemImage: "music.note.list") }
            SourcesView()
                .tabItem { Label("Nguồn", systemImage: "cloud.fill") }
            SettingsView()
                .tabItem { Label("Cài đặt", systemImage: "gearshape.fill") }
        }
        .preferredColorScheme(colorScheme)
        .background(themeMode == .amoled ? Color.black : Color.clear)
        .safeAreaInset(edge: .bottom) {
            if player.currentTrack != nil {
                MiniPlayerView {
                    showNowPlaying = true
                }
                // Nâng mini-player lên trên thanh tab để không che nút Thư viện/Nguồn/Cài đặt.
                .padding(.bottom, 58)
            }
        }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingView()
        }
        .alert(
            "Không phát được nhạc",
            isPresented: Binding(
                get: { player.errorMessage != nil },
                set: { if !$0 { player.errorMessage = nil } }
            )
        ) {
            Button("Đã hiểu", role: .cancel) { player.errorMessage = nil }
        } message: {
            Text(player.errorMessage ?? "")
        }
    }
}

// MARK: - Ảnh bìa

struct ArtworkView: View {
    var data: Data?
    var size: CGFloat = 48
    var cornerRadius: CGFloat = 8

    var body: some View {
        Group {
            if let data = data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.accentColor.opacity(0.18)
                    Image(systemName: "music.note")
                        .foregroundColor(.accentColor)
                        .font(.system(size: size * 0.42))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

// MARK: - Hàng bài hát

struct TrackRow: View {
    var track: Track
    var showAlbum: Bool = false

    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(data: track.artworkData, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .lineLimit(1)
                    .foregroundColor(
                        player.currentTrack?.id == track.id ? .accentColor : .primary
                    )
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if dataStore.isFavorite(track) {
                Image(systemName: "heart.fill")
                    .foregroundColor(.pink)
                    .font(.caption)
            }
            if let fraction = downloads.progress[track.id] {
                ProgressView(value: fraction)
                    .frame(width: 44)
            } else if track.isDrive && !library.isDownloaded(track) {
                Image(systemName: "icloud.and.arrow.down")
                    .foregroundColor(.secondary)
                    .font(.caption)
            }
            if track.duration != nil {
                Text(FormatHelper.time(track.duration))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                dataStore.toggleFavorite(track)
            } label: {
                Label(
                    dataStore.isFavorite(track) ? "Bỏ yêu thích" : "Yêu thích",
                    systemImage: dataStore.isFavorite(track) ? "heart.slash" : "heart"
                )
            }
            if !dataStore.playlists.isEmpty {
                Menu {
                    ForEach(dataStore.playlists) { playlist in
                        Button(playlist.name) {
                            dataStore.add(track, to: playlist)
                        }
                    }
                } label: {
                    Label("Thêm vào playlist", systemImage: "text.badge.plus")
                }
            }
            if track.isDrive && !library.isDownloaded(track) {
                Button {
                    Task { await downloads.download(track: track) }
                } label: {
                    Label("Tải về nghe offline", systemImage: "arrow.down.circle")
                }
            }
            if track.source == .local {
                Button(role: .destructive) {
                    Task { await library.deleteLocalTrack(track) }
                } label: {
                    Label("Xóa khỏi máy", systemImage: "trash")
                }
            }
        }
    }

    private var subtitle: String {
        var parts = [track.artistDisplay]
        if showAlbum {
            parts.append(track.album)
        }
        let count = dataStore.playCount(for: track)
        if count > 0 {
            parts.append("Đã nghe \(count) lần")
        }
        return parts.joined(separator: " • ")
    }
}

// MARK: - Banner gợi ý bài trùng (đóng được, không tự xóa)

struct DuplicateBannerView: View {
    var groups: [DuplicateGroup]
    var onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "doc.on.doc.fill")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Có thể có bài trùng")
                    .font(.subheadline.bold())
                Text(summary)
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(groups.prefix(3)) { group in
                    Text("• \(group.title) — \(group.artist ?? "Chưa rõ nghệ sĩ") (\(group.tracks.count) bản)")
                        .font(.caption)
                        .lineLimit(1)
                }
                Text("App chỉ gợi ý, không tự xóa. Hãy tự kiểm tra trước khi xóa bản thừa.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ẩn gợi ý bài trùng")
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var summary: String {
        let total = groups.reduce(0) { $0 + $1.tracks.count }
        return "\(groups.count) nhóm, \(total) bài có cùng tên + ca sĩ và thời lượng lệch không quá 45 giây."
    }
}
