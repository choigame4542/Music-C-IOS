import Foundation

// MARK: - Nguồn nhạc

enum TrackSource: String, Codable, CaseIterable {
    case local
    case drivePublic
    case driveOAuth

    var label: String {
        switch self {
        case .local: return "Trên máy"
        case .drivePublic: return "Drive (link công khai)"
        case .driveOAuth: return "Drive (tài khoản của bạn)"
        }
    }

    var symbolName: String {
        switch self {
        case .local: return "iphone"
        case .drivePublic: return "link"
        case .driveOAuth: return "person.crop.circle"
        }
    }
}

// MARK: - Track / Album

struct Track: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var artist: String?
    /// Tên thư mục chứa bài = tên album (giống Music-C Android).
    var album: String
    var source: TrackSource
    /// Đường dẫn tương đối trong Documents/Music (chỉ với nguồn local).
    var localRelativePath: String?
    var driveFileID: String?
    /// Tên file gốc, dùng khi tải offline và hiển thị.
    var fileName: String
    var duration: Double?
    var fileSize: Int64?
    /// Không lưu xuống đĩa (nặng), chỉ giữ trong bộ nhớ khi quét/phát.
    var artworkData: Data?
    /// Lời nhúng trong file, không lưu xuống đĩa.
    var embeddedLyrics: String?

    init(
        id: String,
        title: String,
        artist: String? = nil,
        album: String,
        source: TrackSource,
        localRelativePath: String? = nil,
        driveFileID: String? = nil,
        fileName: String,
        duration: Double? = nil,
        fileSize: Int64? = nil,
        artworkData: Data? = nil,
        embeddedLyrics: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.source = source
        self.localRelativePath = localRelativePath
        self.driveFileID = driveFileID
        self.fileName = fileName
        self.duration = duration
        self.fileSize = fileSize
        self.artworkData = artworkData
        self.embeddedLyrics = embeddedLyrics
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, artist, album, source, localRelativePath
        case driveFileID, fileName, duration, fileSize
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
        album = try container.decode(String.self, forKey: .album)
        source = try container.decode(TrackSource.self, forKey: .source)
        localRelativePath = try container.decodeIfPresent(String.self, forKey: .localRelativePath)
        driveFileID = try container.decodeIfPresent(String.self, forKey: .driveFileID)
        fileName = try container.decode(String.self, forKey: .fileName)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        fileSize = try container.decodeIfPresent(Int64.self, forKey: .fileSize)
        artworkData = nil
        embeddedLyrics = nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(artist, forKey: .artist)
        try container.encode(album, forKey: .album)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(localRelativePath, forKey: .localRelativePath)
        try container.encodeIfPresent(driveFileID, forKey: .driveFileID)
        try container.encode(fileName, forKey: .fileName)
        try container.encodeIfPresent(duration, forKey: .duration)
        try container.encodeIfPresent(fileSize, forKey: .fileSize)
    }

    var isDrive: Bool { source != .local }
    var artistDisplay: String { artist?.isEmpty == false ? (artist ?? "") : "Chưa rõ nghệ sĩ" }
}

struct Album: Identifiable, Hashable {
    var name: String
    var source: TrackSource
    var tracks: [Track]

    var id: String { source.rawValue + "|" + name }
    var trackCount: Int { tracks.count }
    var totalSize: Int64 { tracks.reduce(0) { $0 + ($1.fileSize ?? 0) } }
    var artworkData: Data? { tracks.first(where: { $0.artworkData != nil })?.artworkData }
}

// MARK: - Playlist / thống kê

struct Playlist: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var trackIDs: [String]
    var createdAt: Date

    init(id: UUID = UUID(), name: String, trackIDs: [String] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
        self.createdAt = createdAt
    }
}

struct TrackStats: Codable, Hashable {
    var playCount: Int
    var lastPlayed: Date?
}

// MARK: - Cài đặt hiển thị / phát

enum ThemeMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark
    case amoled

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "Theo hệ thống"
        case .light: return "Sáng"
        case .dark: return "Tối"
        case .amoled: return "AMOLED (đen tuyền)"
        }
    }
}

enum RepeatMode: String, CaseIterable {
    case off
    case all
    case one

    var symbolName: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var label: String {
        switch self {
        case .off: return "Không lặp"
        case .all: return "Lặp tất cả"
        case .one: return "Lặp một bài"
        }
    }

    func next() -> RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

enum AlbumSort: String, CaseIterable, Identifiable {
    case name
    case trackCount
    case size

    var id: String { rawValue }

    var label: String {
        switch self {
        case .name: return "Tên A–Z"
        case .trackCount: return "Nhiều bài nhất"
        case .size: return "Dung lượng lớn nhất"
        }
    }
}

// MARK: - Định dạng hỗ trợ

enum SupportedFormats {
    /// Phát trực tiếp bằng AVFoundation trên iOS.
    static let playableExtensions: Set<String> = [
        "flac", "mp3", "wav", "wave", "m4a", "aac", "alac", "aiff", "aif", "caf", "mp4"
    ]

    /// Chưa phát được ở MVP, cần FFmpeg ở giai đoạn sau.
    static let notYetExtensions: [String] = ["ape", "ogg", "opus", "dsf", "dff", "iso", "wv", "tta"]

    static func isPlayable(fileName: String) -> Bool {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return playableExtensions.contains(ext)
    }

    static func isPlayable(mimeType: String?, fileName: String) -> Bool {
        if let mimeType = mimeType, mimeType.hasPrefix("audio/") {
            return isPlayable(fileName: fileName)
        }
        return isPlayable(fileName: fileName)
    }
}

// MARK: - Lỗi

enum MusicCError: LocalizedError {
    case message(String)
    case notImplemented(String)

    var errorDescription: String? {
        switch self {
        case .message(let text):
            return text
        case .notImplemented(let feature):
            return "\(feature) chưa có trong bản MVP này, sẽ bổ sung ở giai đoạn sau."
        }
    }
}

// MARK: - Phân tích tên file "02. Tên Bài - Ca Sĩ.flac"

enum FilenameParser {
    static func parse(fileName: String) -> (title: String, artist: String?) {
        var base = (fileName as NSString).deletingPathExtension
        base = base.trimmingCharacters(in: .whitespaces)
        // Tên file tải tạm kiểu drive-<ID> không hiện ID thô cho người dùng.
        if base.lowercased().hasPrefix("drive-"), base.count > 20 {
            return (title: "Bài hát từ Drive", artist: nil)
        }

        // Bỏ số thứ tự đầu file: "02. ", "[01] ", "02) ", "02 - ", "02 "
        let patterns = [
            "^\\[\\d{1,3}\\]\\s*[-._]?\\s*",
            "^\\d{1,3}\\s*[.)]\\s*",
            "^\\d{1,3}\\s*-\\s*",
            "^\\d{1,3}\\s+"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(base.startIndex..., in: base)
                let replaced = regex.stringByReplacingMatches(in: base, range: range, withTemplate: "")
                if replaced != base {
                    base = replaced.trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }

        // Tách "Tên bài - Ca sĩ" (ưu tiên dấu gạch có khoảng trắng hai bên).
        if let separatorRange = base.range(of: " - ") {
            let left = String(base[..<separatorRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(base[separatorRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty && !right.isEmpty {
                return (title: left, artist: right)
            }
        }
        return (title: base.isEmpty ? fileName : base, artist: nil)
    }
}

// MARK: - Định dạng hiển thị

enum FormatHelper {
    static func time(_ seconds: Double?) -> String {
        guard let seconds = seconds, seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func bytes(_ value: Int64?) -> String {
        guard let value = value, value > 0 else { return "" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: value)
    }
}
