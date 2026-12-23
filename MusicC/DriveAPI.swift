import Foundation

/// Google Drive API v3 cho thư viện riêng tư (sau khi đăng nhập OAuth).
@MainActor
final class DriveAPIClient {
    private let auth: DriveAuth

    init(auth: DriveAuth) {
        self.auth = auth
    }

    private struct FileListResponse: Decodable {
        struct DriveFile: Decodable {
            var id: String
            var name: String
            var mimeType: String?
            var size: String?
        }
        var files: [DriveFile]?
        var nextPageToken: String?
    }

    static let folderMimeType = "application/vnd.google-apps.folder"

    /// Quét đệ quy một thư mục; thư mục con chứa nhạc = một album.
    func scanFolder(rootID: String, rootAlbumName: String) async throws -> [Track] {
        var tracks: [Track] = []
        try await scan(folderID: rootID, albumName: rootAlbumName, depth: 0, into: &tracks)
        return tracks
    }

    private func scan(
        folderID: String,
        albumName: String,
        depth: Int,
        into tracks: inout [Track]
    ) async throws {
        guard depth <= 6, tracks.count < 5000 else { return }
        let files = try await listChildren(folderID: folderID)
        for file in files {
            if file.mimeType == Self.folderMimeType {
                try await scan(
                    folderID: file.id,
                    albumName: file.name,
                    depth: depth + 1,
                    into: &tracks
                )
            } else if SupportedFormats.isPlayable(mimeType: file.mimeType, fileName: file.name) {
                let parsed = FilenameParser.parse(fileName: file.name)
                tracks.append(
                    Track(
                        id: "driveOAuth|" + file.id,
                        title: parsed.title,
                        artist: parsed.artist,
                        album: albumName,
                        source: .driveOAuth,
                        driveFileID: file.id,
                        fileName: file.name,
                        fileSize: file.size.flatMap { Int64($0) }
                    )
                )
                if tracks.count >= 5000 { return }
            }
        }
    }

    private func listChildren(folderID: String) async throws -> [FileListResponse.DriveFile] {
        var all: [FileListResponse.DriveFile] = []
        var pageToken: String?
        repeat {
            var components = URLComponents()
            components.scheme = "https"
            components.host = "www.googleapis.com"
            components.path = "/drive/v3/files"
            var queryItems = [
                URLQueryItem(name: "q", value: "'\(folderID)' in parents and trashed = false"),
                URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,mimeType,size)"),
                URLQueryItem(name: "pageSize", value: "1000"),
                URLQueryItem(name: "orderBy", value: "name"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
                URLQueryItem(name: "includeItemsFromAllDrives", value: "true")
            ]
            if let pageToken = pageToken {
                queryItems.append(URLQueryItem(name: "pageToken", value: pageToken))
            }
            components.queryItems = queryItems
            guard let url = components.url else {
                throw MusicCError.message("Địa chỉ Drive API không hợp lệ.")
            }
            let request = try await auth.authorizedRequest(url: url)
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw MusicCError.message(
                    "Drive API trả về mã \(http.statusCode). Kiểm tra ID thư mục và quyền truy cập."
                )
            }
            let decoded = try JSONDecoder().decode(FileListResponse.self, from: data)
            all.append(contentsOf: decoded.files ?? [])
            pageToken = decoded.nextPageToken
        } while pageToken != nil
        return all
    }

    /// URL phát/tải nội dung file (cần header Authorization).
    static func mediaURL(fileID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.googleapis.com"
        components.path = "/drive/v3/files/\(fileID)"
        components.queryItems = [
            URLQueryItem(name: "alt", value: "media"),
            URLQueryItem(name: "supportsAllDrives", value: "true")
        ]
        return components.url
    }
}

/// Provider Drive đăng nhập theo giao diện CloudSourceProvider.
@MainActor
final class DriveOAuthProvider: CloudSourceProvider {
    nonisolated var kind: CloudProviderKind { .driveOAuth }
    private let client: DriveAPIClient

    init(auth: DriveAuth) {
        client = DriveAPIClient(auth: auth)
    }

    func scan(input: String, rootAlbumName: String) async throws -> [Track] {
        guard let id = DrivePublicClient.parseID(from: input) else {
            throw MusicCError.message("Không tách được ID thư mục Drive từ nội dung đã nhập.")
        }
        let tracks = try await client.scanFolder(
            rootID: id,
            rootAlbumName: rootAlbumName.isEmpty ? "Drive của tôi" : rootAlbumName
        )
        if tracks.isEmpty {
            throw MusicCError.message("Thư mục không có file nhạc phát được (FLAC/MP3/WAV/M4A/AIFF).")
        }
        return tracks
    }
}
