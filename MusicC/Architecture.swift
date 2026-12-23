import Foundation

// Seams for later phases. Baseline: Music-C Android v2.5.2 (Build 51).

enum CloudProviderKind: String, CaseIterable, Identifiable {
    case drivePublic
    case driveOAuth
    case oneDrive
    case mega
    case mediaFire
    case fshare
    case dropbox

    var id: String { rawValue }

    var label: String {
        switch self {
        case .drivePublic: return "Google Drive (link công khai)"
        case .driveOAuth: return "Google Drive (đăng nhập)"
        case .oneDrive: return "OneDrive"
        case .mega: return "MEGA"
        case .mediaFire: return "MediaFire"
        case .fshare: return "Fshare"
        case .dropbox: return "Dropbox"
        }
    }

    var symbolName: String {
        switch self {
        case .drivePublic, .driveOAuth: return "folder.fill"
        case .oneDrive: return "cloud.fill"
        case .mega: return "lock.shield.fill"
        case .mediaFire: return "flame.fill"
        case .fshare: return "square.and.arrow.down.fill"
        case .dropbox: return "archivebox.fill"
        }
    }

    var isAvailable: Bool {
        switch self {
        case .drivePublic, .driveOAuth: return true
        case .oneDrive, .mega, .mediaFire, .fshare, .dropbox: return false
        }
    }

    var phaseNote: String {
        switch self {
        case .drivePublic, .driveOAuth: return "Đã có ở MVP"
        case .oneDrive, .dropbox: return "Giai đoạn 2 (OAuth chính thức)"
        case .mega: return "Giai đoạn 3 (giải mã AES-128-CTR theo Range)"
        case .mediaFire, .fshare: return "Giai đoạn 3 (cần kiểm chứng link/login)"
        }
    }
}

protocol CloudSourceProvider {
    var kind: CloudProviderKind { get }
    func scan(input: String, rootAlbumName: String) async throws -> [Track]
}

struct UnavailableCloudProvider: CloudSourceProvider {
    var kind: CloudProviderKind

    func scan(input: String, rootAlbumName: String) async throws -> [Track] {
        throw MusicCError.notImplemented(kind.label)
    }
}

@MainActor
protocol AudioEngine: AnyObject {
    var currentTrack: Track? { get }
    var isPlaying: Bool { get }
    func play(queue: [Track], startIndex: Int)
    func togglePlayPause()
    func next()
    func previous()
    func seek(to seconds: Double)
}

struct LyricsLine: Identifiable, Hashable {
    var id: Int
    var time: Double?
    var text: String
}

struct LyricsResult {
    var lines: [LyricsLine]
    var isSynced: Bool
    var sourceLabel: String
    var suggestedTitle: String?
    var suggestedArtist: String?
}

protocol LyricsService {
    func lyrics(for track: Track) async -> LyricsResult?
}

protocol SyncService {
    var isConfigured: Bool { get }
    var statusText: String { get }
    func pushSources() async throws
    func pullSources() async throws
}

struct StubSyncService: SyncService {
    var isConfigured: Bool { false }
    var statusText: String {
        "Chưa đồng bộ: cần giao thức/máy chủ đồng bộ của Music-C hoặc máy chủ riêng."
    }

    func pushSources() async throws {
        throw MusicCError.notImplemented("Đồng bộ Music-C")
    }

    func pullSources() async throws {
        throw MusicCError.notImplemented("Đồng bộ Music-C")
    }
}
