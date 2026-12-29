import Foundation

/// Google Drive qua link công khai (ai có link cũng xem được).
///
/// Lưu ý kỹ thuật: Google không có API chính thức cho thư mục công khai
/// mà không cần khóa API/OAuth, nên cách liệt kê ở đây đọc trang
/// "embeddedfolderview" của Drive và phân tích HTML — là cách tốt nhất có
/// thể (best-effort), có thể hỏng nếu Google đổi giao diện trang đó.
/// Cách bền vững cho thư viện riêng tư là đăng nhập OAuth (DriveAuth).
enum DrivePublicClient {
    static let maxDepth = 5
    static let maxTracks = 3000

    /// Tách ID thư mục/file từ các dạng link Drive thường gặp.
    static func parseID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }

        let patterns = [
            "/folders/([A-Za-z0-9_-]+)",
            "/file/d/([A-Za-z0-9_-]+)",
            "[?&]id=([A-Za-z0-9_-]+)",
            "/d/([A-Za-z0-9_-]+)"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(
                   in: trimmed,
                   range: NSRange(trimmed.startIndex..., in: trimmed)
               ),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: trimmed) {
                return String(trimmed[range])
            }
        }
        // Người dùng dán thẳng ID.
        if trimmed.range(of: "^[A-Za-z0-9_-]{10,}$", options: .regularExpression) != nil {
            return trimmed
        }
        return nil
    }

    static func looksLikeFolderLink(_ input: String) -> Bool {
        input.contains("/folders/") || input.contains("embeddedfolderview")
    }

    static func streamURL(fileID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "drive.usercontent.google.com"
        components.path = "/download"
        components.queryItems = [
            URLQueryItem(name: "id", value: fileID),
            URLQueryItem(name: "export", value: "download"),
            URLQueryItem(name: "confirm", value: "t")
        ]
        return components.url
    }

    /// File tải về có đúng là nhạc không (tránh lưu trang HTML lỗi của Drive thành bài hát).
    static func looksLikeAudioFile(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = handle.readData(ofLength: 16)
        guard head.count >= 4 else { return false }
        let bytes = [UInt8](head)
        if bytes[0] == 0x3C { return false } // '<' -> HTML
        let text = String(bytes: bytes, encoding: .ascii) ?? ""
        if text.hasPrefix("fLaC") || text.hasPrefix("ID3") || text.hasPrefix("RIFF")
            || text.hasPrefix("OggS") || text.contains("ftyp") { return true }
        // MP3 frame sync / AAC ADTS
        if bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0 { return true }
        // Định dạng khác: chấp nhận nếu file đủ lớn (>100 KB)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return (size ?? 0) > 100_000
    }

    struct Entry {
        var id: String
        var name: String
        var isFolder: Bool
    }

    /// Quét thư mục công khai đệ quy; mỗi thư mục con chứa nhạc = một album.
    static func scanFolder(
        folderID: String,
        albumName: String,
        depth: Int = 0,
        collected: inout [Track]
    ) async throws {
        guard depth <= maxDepth, collected.count < maxTracks else { return }
        let entries = try await listFolder(folderID: folderID)
        for entry in entries {
            if entry.isFolder {
                try await scanFolder(
                    folderID: entry.id,
                    albumName: entry.name,
                    depth: depth + 1,
                    collected: &collected
                )
            } else if SupportedFormats.isPlayable(fileName: entry.name) {
                let parsed = FilenameParser.parse(fileName: entry.name)
                collected.append(
                    Track(
                        id: "drivePublic|" + entry.id,
                        title: parsed.title,
                        artist: parsed.artist,
                        album: albumName,
                        source: .drivePublic,
                        driveFileID: entry.id,
                        fileName: entry.name
                    )
                )
                if collected.count >= maxTracks { return }
            }
        }
    }

    static func listFolder(folderID: String) async throws -> [Entry] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "drive.google.com"
        components.path = "/embeddedfolderview"
        components.queryItems = [URLQueryItem(name: "id", value: folderID)]
        guard let url = components.url else {
            throw MusicCError.message("Link Drive không hợp lệ.")
        }
        var request = URLRequest(url: url)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw MusicCError.message(
                "Drive trả về mã \(http.statusCode). Kiểm tra thư mục đã chia sẻ công khai chưa."
            )
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw MusicCError.message("Không đọc được nội dung thư mục Drive.")
        }
        let entries = parseEmbeddedFolderHTML(html)
        if entries.isEmpty {
            throw MusicCError.message(
                "Không thấy file nào. Thư mục có thể chưa chia sẻ công khai, hoặc Google đã đổi giao diện trang liệt kê."
            )
        }
        return entries
    }

    /// Phân tích HTML embeddedfolderview một cách phòng thủ:
    /// mỗi mục là một khối "flip-entry" chứa id, link và tiêu đề.
    static func parseEmbeddedFolderHTML(_ html: String) -> [Entry] {
        var entries: [Entry] = []
        var seen: Set<String> = []
        let chunks = html.components(separatedBy: "flip-entry\" id=\"entry-")
        for chunk in chunks.dropFirst() {
            guard let idEnd = chunk.firstIndex(of: "\"") else { continue }
            let entryID = String(chunk[..<idEnd])
            guard !entryID.isEmpty, !seen.contains(entryID) else { continue }

            var name: String?
            if let titleRange = chunk.range(of: "flip-entry-title\">"),
               let titleEnd = chunk[titleRange.upperBound...].firstIndex(of: "<") {
                name = decodeHTMLEntities(String(chunk[titleRange.upperBound..<titleEnd]))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let entryName = name, !entryName.isEmpty else { continue }

            let isFolder = chunk.contains("/drive/folders/") || chunk.contains("/folders/")
            seen.insert(entryID)
            entries.append(Entry(id: entryID, name: entryName, isFolder: isFolder))
        }
        return entries
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " ")
        ]
        for (entity, value) in replacements {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        return result
    }
}

/// Provider Drive công khai theo giao diện CloudSourceProvider.
struct DrivePublicProvider: CloudSourceProvider {
    var kind: CloudProviderKind { .drivePublic }

    func scan(input: String, rootAlbumName: String) async throws -> [Track] {
        guard let id = DrivePublicClient.parseID(from: input) else {
            throw MusicCError.message("Không tách được ID từ link Drive. Hãy dán link thư mục/file Drive đầy đủ.")
        }
        if DrivePublicClient.looksLikeFolderLink(input) || !input.contains("/file/") {
            var tracks: [Track] = []
            do {
                try await DrivePublicClient.scanFolder(
                    folderID: id,
                    albumName: rootAlbumName.isEmpty ? "Drive công khai" : rootAlbumName,
                    collected: &tracks
                )
            } catch {
                if DrivePublicClient.looksLikeFolderLink(input) {
                    throw MusicCError.message("Không đọc được thư mục Drive này. Hãy chắc chắn thư mục đã chia sẻ \"Bất kỳ ai có đường liên kết\" và link dán đúng là link thư mục, rồi thử lại.")
                }
                if input.contains("/file/") {
                    return [await singleFileTrack(id: id, albumName: rootAlbumName)]
                }
                throw error
            }
            if tracks.isEmpty {
                throw MusicCError.message("Đọc được thư mục nhưng không thấy bài nhạc nào (FLAC/MP3/WAV/M4A/AIFF). Kiểm tra lại thư mục đã chia sẻ công khai chưa.")
            }
            return tracks
        }
        return [await singleFileTrack(id: id, albumName: rootAlbumName)]
    }

    /// Thử lấy tên file thật từ header Content-Disposition (không cần khóa API).
    static func resolveFileName(fileID: String) async -> String? {
        guard let url = DrivePublicClient.streamURL(fileID: fileID) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let disposition = http.value(forHTTPHeaderField: "Content-Disposition") else {
            return nil
        }
        // filename*=UTF-8''ten%20file.flac  hoặc  filename="ten file.flac"
        if let range = disposition.range(of: "filename*=UTF-8''") {
            let raw = String(disposition[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "\"; "))
            return raw.removingPercentEncoding
        }
        if let range = disposition.range(of: "filename=\"") {
            let rest = disposition[range.upperBound...]
            if let end = rest.firstIndex(of: "\"") { return String(rest[..<end]) }
        }
        return nil
    }

    private func singleFileTrack(id: String, albumName: String) async -> Track {
        if let name = await Self.resolveFileName(fileID: id),
           SupportedFormats.isPlayable(fileName: name) {
            let parsed = FilenameParser.parse(fileName: name)
            return Track(
                id: "drivePublic|" + id,
                title: parsed.title,
                artist: parsed.artist,
                album: albumName.isEmpty ? "Drive công khai" : albumName,
                source: .drivePublic,
                driveFileID: id,
                fileName: name
            )
        }
        return Track(
            id: "drivePublic|" + id,
            title: "Bài hát từ Drive",
            artist: nil,
            album: albumName.isEmpty ? "Drive công khai" : albumName,
            source: .drivePublic,
            driveFileID: id,
            fileName: "Bài hát từ Drive.flac"
        )
    }
}
