import Foundation

/// Chống báo nhầm bài trùng, theo cách Music-C Android v2.5.2:
/// khóa trùng là cặp (tên bài, ca sĩ) đã chuẩn hóa + độ lệch thời lượng
/// không quá 45 giây. Nhờ vậy album tuyển tập nhiều ca sĩ hát cùng một tên
/// bài không bị báo nhầm, còn cùng một bài có cả bản MP3 và FLAC thì bị
/// phát hiện. Chỉ gợi ý, không bao giờ tự xóa.
struct DuplicateGroup: Identifiable {
    var id: String
    var title: String
    var artist: String?
    var tracks: [Track]
}

enum DuplicateFinder {
    static let maxDurationDifference: Double = 45

    static func normalize(_ text: String?) -> String {
        guard let text = text else { return "" }
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let lowered = folded.lowercased()
        var result = ""
        var lastWasSpace = true
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                result.append(" ")
                lastWasSpace = true
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    static func groups(in tracks: [Track]) -> [DuplicateGroup] {
        var byKey: [String: [Track]] = [:]
        for track in tracks {
            let titleKey = normalize(track.title)
            guard !titleKey.isEmpty else { continue }
            let artistKey = normalize(track.artist)
            let key = titleKey + "|" + artistKey
            byKey[key, default: []].append(track)
        }

        var result: [DuplicateGroup] = []
        for (key, candidates) in byKey where candidates.count >= 2 {
            // Gom theo cụm thời lượng: hai bài coi là trùng khi lệch <= 45s.
            // Bài chưa rõ thời lượng được giữ trong cụm để người dùng tự xem,
            // nhưng chỉ tạo nhóm khi có ít nhất một cặp khớp thời lượng
            // hoặc mọi bài đều chưa rõ thời lượng.
            let sorted = candidates.sorted {
                ($0.duration ?? 0) < ($1.duration ?? 0)
            }
            var clusters: [[Track]] = []
            for track in sorted {
                if var last = clusters.last,
                   let lastDuration = last.last?.duration,
                   let duration = track.duration,
                   abs(duration - lastDuration) <= maxDurationDifference {
                    last.append(track)
                    clusters[clusters.count - 1] = last
                } else if var last = clusters.last,
                          last.last?.duration == nil || track.duration == nil {
                    last.append(track)
                    clusters[clusters.count - 1] = last
                } else {
                    clusters.append([track])
                }
            }
            for cluster in clusters where cluster.count >= 2 {
                let first = cluster[0]
                result.append(
                    DuplicateGroup(
                        id: key + "|" + cluster.map { $0.id }.joined(separator: ","),
                        title: first.title,
                        artist: first.artist,
                        tracks: cluster
                    )
                )
            }
        }
        return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func duplicateCount(in tracks: [Track]) -> Int {
        groups(in: tracks).reduce(0) { $0 + $1.tracks.count }
    }
}
