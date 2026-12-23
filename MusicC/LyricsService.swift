import Foundation

/// Phân tích file .lrc (mốc [phút:giây.xx], một dòng có thể nhiều mốc).
enum LRCParser {
    static func parse(_ text: String) -> [LyricsLine] {
        var lines: [LyricsLine] = []
        var nextID = 0
        let pattern = "\\[(\\d{1,2}):(\\d{2})(?:[.:](\\d{1,3}))?\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for rawLine in text.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            if matches.isEmpty {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                // Bỏ dòng metadata kiểu [ti:...], [ar:...]
                if !trimmed.isEmpty && !trimmed.hasPrefix("[") {
                    lines.append(LyricsLine(id: nextID, time: nil, text: trimmed))
                    nextID += 1
                }
                continue
            }
            var lyricText = rawLine
            // Xóa các mốc thời gian khỏi phần chữ.
            lyricText = regex.stringByReplacingMatches(
                in: lyricText,
                range: NSRange(location: 0, length: (lyricText as NSString).length),
                withTemplate: ""
            ).trimmingCharacters(in: .whitespaces)

            for match in matches {
                let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fractionText = nsLine.substring(with: match.range(at: 3))
                    if let value = Double(fractionText) {
                        fraction = value / pow(10.0, Double(fractionText.count))
                    }
                }
                lines.append(
                    LyricsLine(
                        id: nextID,
                        time: minutes * 60 + seconds + fraction,
                        text: lyricText
                    )
                )
                nextID += 1
            }
        }
        let hasTimes = lines.contains { $0.time != nil }
        if hasTimes {
            lines = lines.filter { $0.time != nil }
                .sorted { ($0.time ?? 0) < ($1.time ?? 0) }
            for index in lines.indices {
                lines[index].id = index
            }
        }
        return lines
    }

    static func plainLines(_ text: String) -> [LyricsLine] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { LyricsLine(id: $0.offset, time: nil, text: $0.element) }
    }
}

/// Lời từ LRCLIB (miễn phí, không cần khóa API).
struct LRCLIBLyricsService: LyricsService {
    private struct Response: Decodable {
        var trackName: String?
        var artistName: String?
        var syncedLyrics: String?
        var plainLyrics: String?
    }

    func lyrics(for track: Track) async -> LyricsResult? {
        if let exact = await fetchExact(track: track) {
            return exact
        }
        return await fetchSearch(track: track)
    }

    private func fetchExact(track: Track) async -> LyricsResult? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = "/api/get"
        var queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist ?? ""),
            URLQueryItem(name: "album_name", value: track.album)
        ]
        if let duration = track.duration, duration > 0 {
            queryItems.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        components.queryItems = queryItems
        guard let url = components.url else { return nil }
        return await request(url: url)
    }

    private func fetchSearch(track: Track) async -> LyricsResult? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = "/api/search"
        let query = [track.title, track.artist ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let results = try? JSONDecoder().decode([Response].self, from: data),
              let first = results.first else {
            return nil
        }
        return makeResult(from: first)
    }

    private func request(url: URL) async -> LyricsResult? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            return nil
        }
        return makeResult(from: decoded)
    }

    private func makeResult(from response: Response) -> LyricsResult? {
        if let synced = response.syncedLyrics, !synced.isEmpty {
            let lines = LRCParser.parse(synced)
            if !lines.isEmpty {
                return LyricsResult(
                    lines: lines,
                    isSynced: true,
                    sourceLabel: "LRCLIB (lời đồng bộ)",
                    suggestedTitle: response.trackName,
                    suggestedArtist: response.artistName
                )
            }
        }
        if let plain = response.plainLyrics, !plain.isEmpty {
            return LyricsResult(
                lines: LRCParser.plainLines(plain),
                isSynced: false,
                sourceLabel: "LRCLIB",
                suggestedTitle: response.trackName,
                suggestedArtist: response.artistName
            )
        }
        return nil
    }
}

/// Thứ tự ưu tiên: file .lrc cạnh file nhạc -> lời nhúng -> LRCLIB.
struct CompositeLyricsService: LyricsService {
    /// File trên máy của bài (nếu có), để tìm .lrc đi kèm.
    var localFileURL: URL?
    var remote = LRCLIBLyricsService()

    func lyrics(for track: Track) async -> LyricsResult? {
        if let localURL = localFileURL {
            let lrcURL = localURL.deletingPathExtension().appendingPathExtension("lrc")
            if let text = try? String(contentsOf: lrcURL, encoding: .utf8) {
                let lines = LRCParser.parse(text)
                if !lines.isEmpty {
                    return LyricsResult(
                        lines: lines,
                        isSynced: lines.contains { $0.time != nil },
                        sourceLabel: "File .lrc trên máy",
                        suggestedTitle: nil,
                        suggestedArtist: nil
                    )
                }
            }
        }
        if let embedded = track.embeddedLyrics, !embedded.isEmpty {
            let parsed = LRCParser.parse(embedded)
            if parsed.contains(where: { $0.time != nil }) {
                return LyricsResult(
                    lines: parsed,
                    isSynced: true,
                    sourceLabel: "Lời nhúng trong file",
                    suggestedTitle: nil,
                    suggestedArtist: nil
                )
            }
            return LyricsResult(
                lines: LRCParser.plainLines(embedded),
                isSynced: false,
                sourceLabel: "Lời nhúng trong file",
                suggestedTitle: nil,
                suggestedArtist: nil
            )
        }
        return await remote.lyrics(for: track)
    }
}
