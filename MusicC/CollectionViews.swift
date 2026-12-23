import SwiftUI

/// Danh sách bài dùng chung cho Yêu thích / Playlist / Thống kê.
struct TrackCollectionView: View {
    var title: String
    var tracks: [Track]

    @EnvironmentObject private var player: PlayerController

    var body: some View {
        List {
            if tracks.isEmpty {
                Text("Chưa có bài nào ở đây.")
                    .foregroundColor(.secondary)
            } else {
                Section {
                    Button {
                        player.shuffle = false
                        player.play(queue: tracks, startIndex: 0)
                    } label: {
                        Label("Phát tất cả (\(tracks.count) bài)", systemImage: "play.fill")
                    }
                }
                Section {
                    ForEach(tracks) { track in
                        Button {
                            player.play(track: track, in: tracks)
                        } label: {
                            TrackRow(track: track, showAlbum: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistsView: View {
    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var library: LibraryStore
    @State private var newPlaylistName = ""
    @State private var showCreate = false

    var body: some View {
        List {
            if dataStore.playlists.isEmpty {
                Text("Chưa có playlist. Tạo playlist rồi nhấn giữ một bài hát để thêm vào.")
                    .foregroundColor(.secondary)
            }
            ForEach(dataStore.playlists) { playlist in
                NavigationLink {
                    PlaylistDetailView(playlistID: playlist.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playlist.name)
                        Text("\(playlist.trackIDs.count) bài")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .onDelete { offsets in
                for index in offsets {
                    dataStore.deletePlaylist(dataStore.playlists[index])
                }
            }
        }
        .navigationTitle("Playlist của tôi")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .alert("Playlist mới", isPresented: $showCreate) {
            TextField("Tên playlist", text: $newPlaylistName)
            Button("Tạo") {
                dataStore.createPlaylist(name: newPlaylistName)
                newPlaylistName = ""
            }
            Button("Hủy", role: .cancel) {
                newPlaylistName = ""
            }
        }
    }
}

struct PlaylistDetailView: View {
    var playlistID: UUID

    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    private var playlist: Playlist? {
        dataStore.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        Group {
            if let playlist = playlist {
                let tracks = dataStore.tracks(in: playlist, from: library.allTracks)
                List {
                    if tracks.isEmpty {
                        Text("Playlist trống. Nhấn giữ một bài hát trong thư viện rồi chọn \"Thêm vào playlist\".")
                            .foregroundColor(.secondary)
                    } else {
                        Section {
                            Button {
                                player.shuffle = false
                                player.play(queue: tracks, startIndex: 0)
                            } label: {
                                Label("Phát tất cả (\(tracks.count) bài)", systemImage: "play.fill")
                            }
                        }
                        Section {
                            ForEach(tracks) { track in
                                Button {
                                    player.play(track: track, in: tracks)
                                } label: {
                                    TrackRow(track: track, showAlbum: true)
                                }
                                .buttonStyle(.plain)
                            }
                            .onDelete { offsets in
                                for index in offsets {
                                    dataStore.remove(trackID: tracks[index].id, from: playlist)
                                }
                            }
                        }
                    }
                }
            } else {
                Text("Playlist không còn tồn tại.")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct StatsView: View {
    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        List {
            Section("Tổng quan") {
                LabeledContent("Tổng số bài trong thư viện", value: "\(library.allTracks.count)")
                LabeledContent("Tổng số album", value: "\(library.allAlbums.count)")
                LabeledContent("Tổng lượt nghe", value: "\(dataStore.totalPlayCount)")
                LabeledContent("Bài yêu thích", value: "\(dataStore.favoriteIDs.count)")
            }

            let top = dataStore.topPlayed(from: library.allTracks)
            if !top.isEmpty {
                Section("Nghe nhiều nhất") {
                    ForEach(top) { track in
                        Button {
                            player.play(track: track, in: top)
                        } label: {
                            TrackRow(track: track, showAlbum: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            let recent = dataStore.recentlyPlayed(from: library.allTracks)
            if !recent.isEmpty {
                Section("Nghe gần đây") {
                    ForEach(recent) { track in
                        Button {
                            player.play(track: track, in: recent)
                        } label: {
                            TrackRow(track: track, showAlbum: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Thống kê nghe nhạc")
        .navigationBarTitleDisplayMode(.inline)
    }
}
