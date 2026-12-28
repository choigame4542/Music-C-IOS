import Combine
import Foundation

/// Tải bài Drive về máy để nghe offline, có hiển thị tiến trình.
/// File tải về nằm trong Documents/Music/<Album>/ nên sau khi quét lại
/// thư viện sẽ xuất hiện như album trên máy.
@MainActor
final class DownloadManager: ObservableObject {
    @Published var progress: [String: Double] = [:]
    @Published var errorMessage: String?

    private let auth: DriveAuth
    private let library: LibraryStore
    private var observations: [String: NSKeyValueObservation] = [:]

    init(auth: DriveAuth, library: LibraryStore) {
        self.auth = auth
        self.library = library
    }

    func isDownloading(_ track: Track) -> Bool {
        progress[track.id] != nil
    }

    func download(track: Track) async {
        guard track.isDrive, !isDownloading(track) else { return }
        if library.isDownloaded(track) { return }
        errorMessage = nil
        progress[track.id] = 0
        defer {
            progress[track.id] = nil
            observations[track.id]?.invalidate()
            observations[track.id] = nil
        }

        do {
            let request = try await makeRequest(for: track)
            let destination = library.downloadDestination(for: track)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try await performDownload(request: request, trackID: track.id, destination: destination)
            await library.scanLocal()
        } catch {
            errorMessage = "Tải \"\(track.title)\" không được. Kiểm tra mạng và chắc chắn file đã chia sẻ \"Bất kỳ ai có đường liên kết\", rồi thử lại."
        }
    }

    func downloadAlbum(_ album: Album) async {
        for track in album.tracks where track.isDrive && !library.isDownloaded(track) {
            await download(track: track)
        }
    }

    private func makeRequest(for track: Track) async throws -> URLRequest {
        guard let fileID = track.driveFileID else {
            throw MusicCError.message("Bài này không có ID file Drive.")
        }
        switch track.source {
        case .drivePublic:
            guard let url = DrivePublicClient.streamURL(fileID: fileID) else {
                throw MusicCError.message("Link tải Drive không hợp lệ.")
            }
            return URLRequest(url: url)
        case .driveOAuth:
            guard let url = DriveAPIClient.mediaURL(fileID: fileID) else {
                throw MusicCError.message("Link tải Drive không hợp lệ.")
            }
            return try await auth.authorizedRequest(url: url)
        case .local:
            throw MusicCError.message("Bài đã có trên máy.")
        }
    }

    private func performDownload(
        request: URLRequest,
        trackID: String,
        destination: URL
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let task = URLSession.shared.downloadTask(with: request) { tempURL, response, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    continuation.resume(
                        throwing: MusicCError.message("Máy chủ trả về mã \(http.statusCode).")
                    )
                    return
                }
                if let http = response as? HTTPURLResponse,
                   (http.mimeType ?? "").contains("text/html") {
                    continuation.resume(throwing: MusicCError.message("File chưa chia sẻ công khai nên Drive không cho tải."))
                    return
                }
                guard let tempURL = tempURL else {
                    continuation.resume(throwing: MusicCError.message("Không nhận được file tải về."))
                    return
                }
                guard DrivePublicClient.looksLikeAudioFile(at: tempURL) else {
                    continuation.resume(throwing: MusicCError.message("Drive trả về trang lỗi thay vì file nhạc. File/thư mục có thể chưa chia sẻ công khai."))
                    return
                }
                do {
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: destination)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            observations[trackID] = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                let fraction = progress.fractionCompleted
                Task { @MainActor in
                    self?.progress[trackID] = fraction
                }
            }
            task.resume()
        }
    }
}
