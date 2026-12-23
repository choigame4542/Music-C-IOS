import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var player: PlayerController
    @AppStorage("themeMode") private var themeModeRaw: String = ThemeMode.system.rawValue

    @State private var searchText = ""
    @State private var sort: AlbumSort = .name

    private var filteredAlbums: [Album] {
        var albums = library.allAlbums
        if !searchText.isEmpty {
            albums = albums.filter { album in
                album.name.localizedCaseInsensitiveContains(searchText)
                    || album.tracks.contains {
                        $0.title.localizedCaseInsensitiveContains(searchText)
                            || ($0.artist ?? "").localizedCaseInsensitiveContains(searchText)
                    }
            }
        }
        switch sort {
        case .name:
            albums.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .trackCount:
            albums.sort { $0.trackCount > $1.trackCount }
        case .size:
            albums.sort { $0.totalSize > $1.totalSize }
        }
        return albums
    }

    private var searchTrackResults: [Track] {
        guard !searchText.isEmpty else { return [] }
        return library.allTracks.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
                || ($0.artist ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    private var duplicateGroups: [DuplicateGroup] {
        DuplicateFinder.groups(in: library.allTracks)
    }

    var body: some View {
        NavigationStack {
            List {
                if library.allTracks.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Chưa có nhạc trong thư viện")
                                .font(.headline)
                            Text("Vào tab Nguồn để nhập nhạc từ Files, dán link Google Drive công khai, hoặc đăng nhập Drive riêng tư của bạn.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 8)
                    }
                }

                if dataStore.showDuplicateSuggestions
                    && !duplicateGroups.isEmpty
                    && !dataStore.dismissedDuplicateAlbumIDs.contains("library") {
                    Section {
                        DuplicateBannerView(groups: duplicateGroups) {
                            dataStore.dismissDuplicateBanner(albumID: "library")
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                Section {
                    NavigationLink {
                        TrackCollectionView(
                            title: "Yêu thích",
                            tracks: library.allTracks.filter { dataStore.isFavorite($0) }
                        )
                    } label: {
                        Label("Yêu thích", systemImage: "heart.fill")
                    }
                    NavigationLink {
                        PlaylistsView()
                    } label: {
                        Label("Playlist của tôi", systemImage: "list.bullet.rectangle.fill")
                    }
                    NavigationLink {
                        StatsView()
                    } label: {
                        Label("Thống kê nghe nhạc", systemImage: "chart.bar.fill")
                    }
                }

                if !searchTrackResults.isEmpty {
                    Section("Bài hát khớp tìm kiếm") {
                        ForEach(searchTrackResults) { track in
                            Button {
                                player.play(track: track, in: searchTrackResults)
                            } label: {
                                TrackRow(track: track, showAlbum: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("Album (\(filteredAlbums.count))") {
                    ForEach(filteredAlbums) { album in
                        NavigationLink {
                            AlbumDetailView(albumID: album.id)
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(data: album.artworkData, size: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(album.name)
                                        .lineLimit(1)
                                    Text("\(album.trackCount) bài • \(album.source.label)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(themeModeRaw == ThemeMode.amoled.rawValue ? .hidden : .automatic)
            .background(themeModeRaw == ThemeMode.amoled.rawValue ? Color.black : Color.clear)
            .navigationTitle("Thư viện")
            .searchable(text: $searchText, prompt: "Tìm bài hát, ca sĩ, album")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Picker("Sắp xếp album", selection: $sort) {
                            ForEach(AlbumSort.allCases) { option in
                                Text(option.label).tag(option)
                            }
                        }
                        Button {
                            Task { await library.scanLocal() }
                        } label: {
                            Label("Quét lại nhạc trên máy", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .refreshable {
                await library.scanLocal()
            }
            .overlay {
                if library.isScanning {
                    ProgressView("Đang quét thư viện…")
                        .padding()
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}

// MARK: - Chi tiết album

struct AlbumDetailView: View {
    var albumID: String

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var downloads: DownloadManager
    @State private var showDeleteConfirm = false

    private var album: Album? {
        library.allAlbums.first { $0.id == albumID }
    }

    var body: some View {
        Group {
            if let album = album {
                albumList(album)
            } else {
                Text("Album không còn tồn tại.")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle(album?.name ?? "Album")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func albumList(_ album: Album) -> some View {
        let groups = DuplicateFinder.groups(in: album.tracks)
        List {
            Section {
                HStack(spacing: 12) {
                    ArtworkView(data: album.artworkData, size: 72, cornerRadius: 12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(album.name).font(.headline)
                        Text("\(album.trackCount) bài • \(album.source.label)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if album.totalSize > 0 {
                            Text(FormatHelper.bytes(album.totalSize))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                HStack {
                    Button {
                        player.shuffle = false
                        player.play(queue: album.tracks, startIndex: 0)
                    } label: {
                        Label("Phát tất cả", systemImage: "play.fill")
                    }
                    Spacer()
                    Button {
                        player.shuffle = true
                        let start = album.tracks.isEmpty ? 0 : Int.random(in: 0..<album.tracks.count)
                        player.play(queue: album.tracks, startIndex: start)
                    } label: {
                        Label("Xáo trộn", systemImage: "shuffle")
                    }
                }
            }

            if dataStore.showDuplicateSuggestions
                && !groups.isEmpty
                && !dataStore.dismissedDuplicateAlbumIDs.contains(album.id) {
                Section {
                    DuplicateBannerView(groups: groups) {
                        dataStore.dismissDuplicateBanner(albumID: album.id)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            Section {
                ForEach(album.tracks) { track in
                    Button {
                        player.play(track: track, in: album.tracks)
                    } label: {
                        TrackRow(track: track)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    if album.source != .local {
                        Button {
                            Task { await downloads.downloadAlbum(album) }
                        } label: {
                            Label("Tải cả album về nghe offline", systemImage: "arrow.down.circle")
                        }
                    }
                    Button {
                        dataStore.reopenDuplicateBanner(albumID: album.id)
                    } label: {
                        Label("Hiện gợi ý bài trùng", systemImage: "doc.on.doc")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label(
                            album.source == .local ? "Xóa album khỏi máy" : "Gỡ album khỏi thư viện",
                            systemImage: "trash"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            album.source == .local
                ? "Xóa toàn bộ file của album này khỏi máy?"
                : "Gỡ album này khỏi thư viện? File trên Drive không bị ảnh hưởng.",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Xóa", role: .destructive) {
                if album.source == .local {
                    Task { await library.deleteLocalAlbum(album) }
                } else {
                    library.removeDriveAlbum(album)
                }
            }
            Button("Hủy", role: .cancel) {}
        }
    }
}
