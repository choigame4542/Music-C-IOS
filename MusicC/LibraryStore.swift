import AVFoundation
import Combine
import Foundation

/// Thư viện nhạc: file trên máy (Documents/Music) + bài từ Google Drive
/// (danh sách được lưu lại để mở app là thấy, không phải quét lại).
@MainActor
final class LibraryStore: ObservableObject {
    @Published var localAlbums: [Album] = []
    @Published var driveAlbums: [Album] = []
    @Published var isScanning: Bool = false
    @Published var statusMessage: String?
    @Published var errorMessage: String?

    private var driveTracks: [Track] = []
    /// Tên bài/ca sĩ người dùng đã sửa theo gợi ý lời, giữ qua các lần quét.
    private var titleOverrides: [String: TitleOverride] = [:]

    private struct TitleOverride: Codable {
        var title: String
        var artist: String?
    }

    var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    var musicRootURL: URL {
        documentsURL.appendingPathComponent("Music", isDirectory: true)
    }

    private var driveTracksURL: URL {
        documentsURL.appendingPathComponent("drive-tracks.json")
    }

    private var overridesURL: URL {
        documentsURL.appendingPathComponent("title-overrides.json")
    }

    init() {
        try? FileManager.default.createDirectory(at: musicRootURL, withIntermediateDirectories: true)
        loadDriveTracks()
        loadOverrides()
    }

    var allAlbums: [Album] {
        localAlbums + driveAlbums
    }

    var allTracks: [Track] {
        allAlbums.flatMap { $0.tracks }
    }

    // MARK: Quét thư viện máy

    func scanLocal() async {
        isScanning = true
        defer { isScanning = false }
        try? FileManager.default.createDirectory(at: musicRootURL, withIntermediateDirectories: true)

        var found: [Track] = []
        let rootPath = musicRootURL.path
        if let enumerator = FileManager.default.enumerator(
            at: musicRootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            while let fileURL = enumerator.nextObject() as? URL {
                guard SupportedFormats.isPlayable(fileName: fileURL.lastPathComponent) else { continue }
                let relative = String(fileURL.path.dropFirst(rootPath.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let folder = (relative as NSString).deletingLastPathComponent
                let albumName = folder.isEmpty
                    ? "Thư viện máy"
                    : (folder as NSString).lastPathComponent
                let parsed = FilenameParser.parse(fileName: fileURL.lastPathComponent)
                var size: Int64?
                if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
                   let fileSize = values.fileSize {
                    size = Int64(fileSize)
                }
                var track = Track(
                    id: "local|" + relative,
                    title: parsed.title,
                    artist: parsed.artist,
                    album: albumName,
                    source: .local,
                    localRelativePath: relative,
                    fileName: fileURL.lastPathComponent,
                    fileSize: size
                )
                track = await MetadataReader.enrich(track: track, fileURL: fileURL)
                found.append(applyOverride(to: track))
            }
        }
        localAlbums = Self.groupIntoAlbums(found)
    }

    static func groupIntoAlbums(_ tracks: [Track]) -> [Album] {
        var grouped: [String: [Track]] = [:]
        var order: [String] = []
        for track in tracks {
            let key = track.source.rawValue + "|" + track.album
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(track)
        }
        return order.compactMap { key in
            guard let albumTracks = grouped[key], let first = albumTracks.first else { return nil }
            let sorted = albumTracks.sorted {
                $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending
            }
            return Album(name: first.album, source: first.source, tracks: sorted)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Nhập file / thư mục từ Files

    /// Sao chép vào Documents/Music, giữ cấu trúc thư mục con.
    /// Trả về số file nhạc đã nhập.
    func importURLs(_ urls: [URL]) async throws -> Int {
        var imported = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                continue
            }
            if isDirectory.boolValue {
                imported += try importFolder(url, destinationRoot: musicRootURL)
            } else if SupportedFormats.isPlayable(fileName: url.lastPathComponent) {
                let destinationFolder = musicRootURL.appendingPathComponent("Đã nhập", isDirectory: true)
                try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
                try copyFile(from: url, toFolder: destinationFolder)
                // Kèm file .lrc cùng tên nếu có.
                let lrc = url.deletingPathExtension().appendingPathExtension("lrc")
                if FileManager.default.fileExists(atPath: lrc.path) {
                    try? copyFile(from: lrc, toFolder: destinationFolder)
                }
                imported += 1
            }
        }
        await scanLocal()
        return imported
    }

    private func importFolder(_ folderURL: URL, destinationRoot: URL) throws -> Int {
        var imported = 0
        let basePath = folderURL.deletingLastPathComponent().path
        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        for case let fileURL as URL in enumerator {
            let name = fileURL.lastPathComponent
            let isAudio = SupportedFormats.isPlayable(fileName: name)
            let isLyrics = name.lowercased().hasSuffix(".lrc")
            guard isAudio || isLyrics else { continue }
            let relative = String(fileURL.path.dropFirst(basePath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let destination = destinationRoot.appendingPathComponent(relative)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try copyFile(from: fileURL, toExactDestination: destination)
            if isAudio { imported += 1 }
        }
        return imported
    }

    private func copyFile(from source: URL, toFolder folder: URL) throws {
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        try copyFile(from: source, toExactDestination: destination)
    }

    private func copyFile(from source: URL, toExactDestination destination: URL) throws {
        var finalDestination = destination
        if FileManager.default.fileExists(atPath: finalDestination.path) {
            // Không ghi đè: thêm hậu tố (1), (2)…
            let base = destination.deletingPathExtension().lastPathComponent
            let ext = destination.pathExtension
            var counter = 1
            repeat {
                let newName = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
                finalDestination = destination.deletingLastPathComponent().appendingPathComponent(newName)
                counter += 1
            } while FileManager.default.fileExists(atPath: finalDestination.path)
        }
        try FileManager.default.copyItem(at: source, to: finalDestination)
    }

    // MARK: Bài từ Drive

    func addDriveTracks(_ tracks: [Track]) {
        let newIDs = Set(tracks.map { $0.id })
        driveTracks.removeAll { newIDs.contains($0.id) }
        driveTracks.append(contentsOf: tracks.map { applyOverride(to: $0) })
        driveAlbums = Self.groupIntoAlbums(driveTracks)
        saveDriveTracks()
    }

    func removeDriveAlbum(_ album: Album) {
        driveTracks.removeAll { $0.source == album.source && $0.album == album.name }
        driveAlbums = Self.groupIntoAlbums(driveTracks)
        saveDriveTracks()
    }

    private func loadDriveTracks() {
        guard let data = try? Data(contentsOf: driveTracksURL),
              let decoded = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        driveTracks = decoded
        driveAlbums = Self.groupIntoAlbums(driveTracks)
    }

    private func saveDriveTracks() {
        if let data = try? JSONEncoder().encode(driveTracks) {
            try? data.write(to: driveTracksURL, options: [.atomic])
        }
    }

    // MARK: Xóa bài / album trên máy

    func deleteLocalTrack(_ track: Track) async {
        guard let relative = track.localRelativePath else { return }
        let fileURL = musicRootURL.appendingPathComponent(relative)
        try? FileManager.default.removeItem(at: fileURL)
        let lrcURL = fileURL.deletingPathExtension().appendingPathExtension("lrc")
        try? FileManager.default.removeItem(at: lrcURL)
        await scanLocal()
    }

    func deleteLocalAlbum(_ album: Album) async {
        for track in album.tracks {
            guard let relative = track.localRelativePath else { continue }
            let fileURL = musicRootURL.appendingPathComponent(relative)
            try? FileManager.default.removeItem(at: fileURL)
            let lrcURL = fileURL.deletingPathExtension().appendingPathExtension("lrc")
            try? FileManager.default.removeItem(at: lrcURL)
        }
        await scanLocal()
    }

    // MARK: Đường dẫn file trên máy / tải offline

    /// File trên máy tương ứng với bài (kể cả bài Drive đã tải offline).
    func localFileURL(for track: Track) -> URL? {
        if let relative = track.localRelativePath {
            let url = musicRootURL.appendingPathComponent(relative)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        let downloaded = downloadDestination(for: track)
        return FileManager.default.fileExists(atPath: downloaded.path) ? downloaded : nil
    }

    func isDownloaded(_ track: Track) -> Bool {
        track.source == .local || localFileURL(for: track) != nil
    }

    func downloadDestination(for track: Track) -> URL {
        let safeAlbum = track.album.replacingOccurrences(of: "/", with: "-")
        return musicRootURL
            .appendingPathComponent(safeAlbum, isDirectory: true)
            .appendingPathComponent(track.fileName)
    }

    // MARK: Đổi tên theo gợi ý lời

    func renameTrack(_ track: Track, title: String, artist: String?) {
        titleOverrides[track.id] = TitleOverride(title: title, artist: artist)
        saveOverrides()
        localAlbums = localAlbums.map { album in
            var copy = album
            copy.tracks = album.tracks.map { applyOverride(to: $0) }
            return copy
        }
        driveTracks = driveTracks.map { applyOverride(to: $0) }
        driveAlbums = Self.groupIntoAlbums(driveTracks)
        saveDriveTracks()
    }

    private func applyOverride(to track: Track) -> Track {
        guard let override = titleOverrides[track.id] else { return track }
        var copy = track
        copy.title = override.title
        if let artist = override.artist, !artist.isEmpty {
            copy.artist = artist
        }
        return copy
    }

    private func loadOverrides() {
        guard let data = try? Data(contentsOf: overridesURL),
              let decoded = try? JSONDecoder().decode([String: TitleOverride].self, from: data) else {
            return
        }
        titleOverrides = decoded
        // Áp dụng cho bài Drive đã nạp trước đó.
        driveTracks = driveTracks.map { applyOverride(to: $0) }
        driveAlbums = Self.groupIntoAlbums(driveTracks)
    }

    private func saveOverrides() {
        if let data = try? JSONEncoder().encode(titleOverrides) {
            try? data.write(to: overridesURL, options: [.atomic])
        }
    }
}

// MARK: - Đọc metadata bằng AVFoundation

enum MetadataReader {
    /// Metadata trong file được ưu tiên; thiếu mới dùng tên file đã phân tích.
    static func enrich(track: Track, fileURL: URL) async -> Track {
        var result = track
        let asset = AVURLAsset(url: fileURL)
        if let duration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite && seconds > 0 {
                result.duration = seconds
            }
        }
        if let metadata = try? await asset.load(.commonMetadata) {
            for item in metadata {
                guard let identifier = item.identifier else { continue }
                switch identifier {
                case .commonIdentifierTitle:
                    if let value = (try? await item.load(.stringValue)) ?? nil, !value.isEmpty {
                        result.title = value
                    }
                case .commonIdentifierArtist:
                    if let value = (try? await item.load(.stringValue)) ?? nil, !value.isEmpty {
                        result.artist = value
                    }
                case .commonIdentifierArtwork:
                    if let value = (try? await item.load(.dataValue)) ?? nil {
                        result.artworkData = value
                    }
                default:
                    break
                }
            }
        }
        if let allMetadata = try? await asset.load(.metadata) {
            for item in allMetadata where item.identifier == .iTunesMetadataLyrics {
                if let value = (try? await item.load(.stringValue)) ?? nil, !value.isEmpty {
                    result.embeddedLyrics = value
                }
            }
        }
        return result
    }
}
