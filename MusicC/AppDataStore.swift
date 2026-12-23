import Combine
import Foundation

/// Dữ liệu người dùng lưu trên máy: yêu thích, playlist, thống kê nghe,
/// trạng thái gợi ý nổi (bài trùng / đổi tên theo lời).
@MainActor
final class AppDataStore: ObservableObject {
    @Published var favoriteIDs: Set<String> = []
    @Published var playlists: [Playlist] = []
    @Published var stats: [String: TrackStats] = [:]

    // Gợi ý nổi trên giao diện (kiểu Music-C Android v2.5.2)
    @Published var showDuplicateSuggestions: Bool = true {
        didSet { defaults.set(showDuplicateSuggestions, forKey: Keys.showDuplicates) }
    }
    @Published var showLyricsSuggestions: Bool = true {
        didSet { defaults.set(showLyricsSuggestions, forKey: Keys.showLyrics) }
    }
    /// Album đã đóng banner bài trùng (mở lại được từ menu album).
    @Published var dismissedDuplicateAlbumIDs: Set<String> = []
    /// Bài đã đóng gợi ý đổi tên theo lời.
    @Published var dismissedLyricsTrackIDs: Set<String> = []

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let showDuplicates = "showDuplicateSuggestions"
        static let showLyrics = "showLyricsSuggestions"
    }

    private struct Persisted: Codable {
        var favoriteIDs: [String]
        var playlists: [Playlist]
        var stats: [String: TrackStats]
        var dismissedDuplicateAlbumIDs: [String]
        var dismissedLyricsTrackIDs: [String]
    }

    private var fileURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return documents.appendingPathComponent("musicc-data.json")
    }

    init() {
        if defaults.object(forKey: Keys.showDuplicates) != nil {
            showDuplicateSuggestions = defaults.bool(forKey: Keys.showDuplicates)
        }
        if defaults.object(forKey: Keys.showLyrics) != nil {
            showLyricsSuggestions = defaults.bool(forKey: Keys.showLyrics)
        }
        load()
    }

    // MARK: Yêu thích

    func isFavorite(_ track: Track) -> Bool {
        favoriteIDs.contains(track.id)
    }

    func toggleFavorite(_ track: Track) {
        if favoriteIDs.contains(track.id) {
            favoriteIDs.remove(track.id)
        } else {
            favoriteIDs.insert(track.id)
        }
        save()
    }

    // MARK: Playlist

    func createPlaylist(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        playlists.append(Playlist(name: trimmed))
        save()
    }

    func deletePlaylist(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        save()
    }

    func add(_ track: Track, to playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !playlists[index].trackIDs.contains(track.id) {
            playlists[index].trackIDs.append(track.id)
            save()
        }
    }

    func remove(trackID: String, from playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index].trackIDs.removeAll { $0 == trackID }
        save()
    }

    func tracks(in playlist: Playlist, from allTracks: [Track]) -> [Track] {
        let byID = Dictionary(allTracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return playlist.trackIDs.compactMap { byID[$0] }
    }

    // MARK: Thống kê

    func recordPlay(_ track: Track) {
        var entry = stats[track.id] ?? TrackStats(playCount: 0, lastPlayed: nil)
        entry.playCount += 1
        entry.lastPlayed = Date()
        stats[track.id] = entry
        save()
    }

    func playCount(for track: Track) -> Int {
        stats[track.id]?.playCount ?? 0
    }

    var totalPlayCount: Int {
        stats.values.reduce(0) { $0 + $1.playCount }
    }

    func topPlayed(from allTracks: [Track], limit: Int = 20) -> [Track] {
        allTracks
            .filter { playCount(for: $0) > 0 }
            .sorted { playCount(for: $0) > playCount(for: $1) }
            .prefix(limit)
            .map { $0 }
    }

    func recentlyPlayed(from allTracks: [Track], limit: Int = 20) -> [Track] {
        allTracks
            .filter { stats[$0.id]?.lastPlayed != nil }
            .sorted {
                (stats[$0.id]?.lastPlayed ?? .distantPast) > (stats[$1.id]?.lastPlayed ?? .distantPast)
            }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: Gợi ý nổi

    func dismissDuplicateBanner(albumID: String) {
        dismissedDuplicateAlbumIDs.insert(albumID)
        save()
    }

    func reopenDuplicateBanner(albumID: String) {
        dismissedDuplicateAlbumIDs.remove(albumID)
        showDuplicateSuggestions = true
        save()
    }

    func dismissLyricsSuggestion(trackID: String) {
        dismissedLyricsTrackIDs.insert(trackID)
        save()
    }

    func hideLyricsSuggestionsForever() {
        showLyricsSuggestions = false
    }

    // MARK: Lưu / đọc

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(Persisted.self, from: data) else {
            return
        }
        favoriteIDs = Set(decoded.favoriteIDs)
        playlists = decoded.playlists
        stats = decoded.stats
        dismissedDuplicateAlbumIDs = Set(decoded.dismissedDuplicateAlbumIDs)
        dismissedLyricsTrackIDs = Set(decoded.dismissedLyricsTrackIDs)
    }

    private func save() {
        let persisted = Persisted(
            favoriteIDs: Array(favoriteIDs),
            playlists: playlists,
            stats: stats,
            dismissedDuplicateAlbumIDs: Array(dismissedDuplicateAlbumIDs),
            dismissedLyricsTrackIDs: Array(dismissedLyricsTrackIDs)
        )
        if let data = try? JSONEncoder().encode(persisted) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}
