import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

/// Engine phát nhạc MVP dựa trên AVPlayer.
/// Phát nền, điều khiển màn hình khóa/tai nghe, xáo trộn, lặp, tốc độ,
/// hẹn giờ tắt nhạc, tự chuyển bài.
@MainActor
final class PlayerController: NSObject, ObservableObject, AudioEngine {
    @Published var queue: [Track] = []
    @Published var currentIndex: Int = -1
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var shuffle: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var speed: Double = 1.0
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    private var fallbackAttempted: Set<String> = []
    private var downloadObservation: NSKeyValueObservation?
    @Published var sleepDeadline: Date?

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var history: [Int] = []
    private var loadTask: Task<Void, Never>?

    private let dataStore: AppDataStore
    private let auth: DriveAuth
    private let library: LibraryStore

    var currentTrack: Track? {
        guard queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }

    var sleepRemainingText: String? {
        guard let deadline = sleepDeadline else { return nil }
        let remaining = deadline.timeIntervalSinceNow
        if remaining <= 0 { return nil }
        return "Tắt nhạc sau \(FormatHelper.time(remaining))"
    }

    init(dataStore: AppDataStore, auth: DriveAuth, library: LibraryStore) {
        self.dataStore = dataStore
        self.auth = auth
        self.library = library
        super.init()
        configureAudioSession()
        setupRemoteCommands()
        setupObservers()
        setupTimeObserver()
    }

    // MARK: Điều khiển chính

    func play(queue: [Track], startIndex: Int) {
        guard !queue.isEmpty else { return }
        self.queue = queue
        history = []
        let index = min(max(startIndex, 0), queue.count - 1)
        loadAndPlay(index: index)
    }

    func play(track: Track, in albumTracks: [Track]) {
        let index = albumTracks.firstIndex(where: { $0.id == track.id }) ?? 0
        play(queue: albumTracks, startIndex: index)
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func resume() {
        guard currentTrack != nil else { return }
        activateAudioSession()
        player.play()
        player.rate = Float(speed)
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func next() {
        advance(auto: false)
    }

    func previous() {
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        if let last = history.popLast() {
            loadAndPlay(index: last)
            return
        }
        guard !queue.isEmpty else { return }
        let index = currentIndex > 0 ? currentIndex - 1 : queue.count - 1
        loadAndPlay(index: index)
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = target
                self?.updateNowPlaying()
            }
        }
        currentTime = target
    }

    func setSpeed(_ newSpeed: Double) {
        speed = newSpeed
        if isPlaying {
            player.rate = Float(newSpeed)
        }
        updateNowPlaying()
    }

    func setSleepTimer(minutes: Int?) {
        if let minutes = minutes {
            sleepDeadline = Date().addingTimeInterval(Double(minutes) * 60)
        } else {
            sleepDeadline = nil
        }
    }

    func renameCurrentIfMatches(trackID: String, title: String, artist: String?) {
        for index in queue.indices where queue[index].id == trackID {
            queue[index].title = title
            if let artist = artist, !artist.isEmpty {
                queue[index].artist = artist
            }
        }
        updateNowPlaying()
    }

    private func advance(auto: Bool) {
        guard !queue.isEmpty else { return }
        if auto && repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        if shuffle && queue.count > 1 {
            var nextIndex = currentIndex
            while nextIndex == currentIndex {
                nextIndex = Int.random(in: 0..<queue.count)
            }
            history.append(currentIndex)
            loadAndPlay(index: nextIndex)
            return
        }
        let nextIndex = currentIndex + 1
        if nextIndex >= queue.count {
            if auto && repeatMode == .off {
                pause()
                seek(to: 0)
                return
            }
            history.append(currentIndex)
            loadAndPlay(index: 0)
        } else {
            history.append(currentIndex)
            loadAndPlay(index: nextIndex)
        }
    }

    // MARK: Nạp bài

    private func loadAndPlay(index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        currentTime = 0
        duration = queue[index].duration ?? 0
        errorMessage = nil
        statusMessage = nil
        let track = queue[index]

        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let item = try await self.makePlayerItem(for: track)
                if Task.isCancelled { return }
                self.observeItemStatus(item)
                self.player.replaceCurrentItem(with: item)
                self.activateAudioSession()
                self.player.play()
                self.player.rate = Float(self.speed)
                self.isPlaying = true
                self.dataStore.recordPlay(track)
                self.updateNowPlaying()
                await self.enrichCurrentTrackMetadata(item: item, trackID: track.id)
            } catch {
                if Task.isCancelled { return }
                self.isPlaying = false
                self.errorMessage = "Không phát được \"\(track.title)\". Kiểm tra mạng rồi bấm phát lại; nếu vẫn lỗi, nhấn giữ bài và chọn Tải về nghe offline."
            }
        }
    }

    private func makePlayerItem(for track: Track) async throws -> AVPlayerItem {
        // Ưu tiên file đã tải offline / trên máy.
        if let localURL = library.localFileURL(for: track) {
            return AVPlayerItem(url: localURL)
        }
        guard let fileID = track.driveFileID else {
            throw MusicCError.message("Không tìm thấy file nhạc trên máy.")
        }
        switch track.source {
        case .local:
            throw MusicCError.message("File trên máy đã bị xóa hoặc di chuyển.")
        case .drivePublic:
            guard let url = DrivePublicClient.streamURL(fileID: fileID) else {
                throw MusicCError.message("Link phát Drive không hợp lệ.")
            }
            return AVPlayerItem(url: url)
        case .driveOAuth:
            guard let url = DriveAPIClient.mediaURL(fileID: fileID) else {
                throw MusicCError.message("Link phát Drive không hợp lệ.")
            }
            let token = try await auth.validAccessToken()
            let asset = AVURLAsset(
                url: url,
                options: [
                    "AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(token)"]
                ]
            )
            return AVPlayerItem(asset: asset)
        }
    }

    private func enrichCurrentTrackMetadata(item: AVPlayerItem, trackID: String) async {
        let asset = item.asset
        if let loadedDuration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(loadedDuration)
            if seconds.isFinite && seconds > 0 {
                duration = seconds
                if let index = queue.firstIndex(where: { $0.id == trackID }) {
                    queue[index].duration = seconds
                }
            }
        }
        if let metadata = try? await asset.load(.commonMetadata) {
            for metadataItem in metadata {
                guard let identifier = metadataItem.identifier else { continue }
                if identifier == .commonIdentifierArtwork,
                   let data = (try? await metadataItem.load(.dataValue)) ?? nil,
                   let index = queue.firstIndex(where: { $0.id == trackID }) {
                    queue[index].artworkData = data
                }
            }
        }
        updateNowPlaying()
    }

    private func observeItemStatus(_ item: AVPlayerItem) {
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            if observedItem.status == .failed {
                let message = observedItem.error?.localizedDescription ?? "Lỗi không rõ."
                _ = message
                Task { @MainActor in
                    guard let self = self else { return }
                    self.handlePlaybackFailure()
                }
            }
        }
    }

    // MARK: Quan sát sự kiện

    private func setupTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self = self else { return }
                self.currentTime = CMTimeGetSeconds(time)
                if let itemDuration = self.player.currentItem?.duration {
                    let seconds = CMTimeGetSeconds(itemDuration)
                    if seconds.isFinite && seconds > 0 {
                        self.duration = seconds
                    }
                }
                if let deadline = self.sleepDeadline, Date() >= deadline {
                    self.sleepDeadline = nil
                    self.pause()
                }
            }
        }
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(itemDidFinish(_:)),
            name: .AVPlayerItemDidPlayToEndTime,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(itemFailed(_:)),
            name: .AVPlayerItemFailedToPlayToEndTime,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(audioSessionInterrupted(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(audioRouteChanged(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func itemDidFinish(_ notification: Notification) {
        Task { @MainActor in
            self.advance(auto: true)
        }
    }

    @objc private func itemFailed(_ notification: Notification) {
        Task { @MainActor in
            self.handlePlaybackFailure()
        }
    }

    /// Phát trực tiếp từ Drive lỗi (vd Operation Stopped): tự tải về máy rồi phát bản local.
    private func handlePlaybackFailure() {
        guard let track = currentTrack else { isPlaying = false; return }
        if track.source == .drivePublic,
           library.localFileURL(for: track) == nil,
           !fallbackAttempted.contains(track.id),
           let fileID = track.driveFileID,
           let url = DrivePublicClient.streamURL(fileID: fileID) {
            fallbackAttempted.insert(track.id)
            isPlaying = false
            statusMessage = "Phát trực tiếp không được, đang tải bài về máy…"
            let index = currentIndex
            let destination = library.downloadDestination(for: track)
            loadTask?.cancel()
            loadTask = Task { [weak self] in
                guard let self = self else { return }
                do {
                    try FileManager.default.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try await self.downloadFile(from: url, to: destination)
                    if Task.isCancelled { return }
                    await self.library.scanLocal()
                    self.statusMessage = nil
                    self.loadAndPlay(index: index)
                } catch {
                    if Task.isCancelled { return }
                    self.statusMessage = nil
                    self.isPlaying = false
                    self.errorMessage = "Không tải được \"\(track.title)\" từ Drive. Kiểm tra mạng và chắc chắn file/thư mục đã chia sẻ \"Bất kỳ ai có đường liên kết\", rồi thử lại."
                }
            }
            return
        }
        isPlaying = false
        statusMessage = nil
        errorMessage = "Không phát được \"\(track.title)\". Kiểm tra mạng rồi thử lại; nếu vẫn lỗi, nhấn giữ bài và chọn Tải về nghe offline."
    }

    private func downloadFile(from url: URL, to destination: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let task = URLSession.shared.downloadTask(with: url) { tempURL, response, error in
                if let error = error { continuation.resume(throwing: error); return }
                if let http = response as? HTTPURLResponse,
                   http.statusCode != 200 || (http.mimeType ?? "").contains("text/html") {
                    continuation.resume(throwing: MusicCError.message("Drive không cho tải file này."))
                    return
                }
                guard let tempURL = tempURL else {
                    continuation.resume(throwing: MusicCError.message("Không nhận được file."))
                    return
                }
                guard DrivePublicClient.looksLikeAudioFile(at: tempURL) else {
                    continuation.resume(throwing: MusicCError.message("Drive trả về trang lỗi thay vì file nhạc."))
                    return
                }
                do {
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: destination)
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
            downloadObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                let percent = Int(progress.fractionCompleted * 100)
                Task { @MainActor in
                    self?.statusMessage = "Đang tải bài về máy… \(percent)%"
                }
            }
            task.resume()
        }
        downloadObservation?.invalidate()
        downloadObservation = nil
    }

    @objc private func audioSessionInterrupted(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        Task { @MainActor in
            switch type {
            case .began:
                self.isPlaying = false
            case .ended:
                if let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    if options.contains(.shouldResume) {
                        self.resume()
                    }
                }
            @unknown default:
                break
            }
        }
    }

    @objc private func audioRouteChanged(_ notification: Notification) {
        guard let info = notification.userInfo,
              let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue),
              reason == .oldDeviceUnavailable else {
            return
        }
        Task { @MainActor in
            self.pause()
        }
    }

    // MARK: Audio session

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            errorMessage = "Không cấu hình được âm thanh: \(error.localizedDescription)"
        }
    }

    private func activateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: Màn hình khóa / tai nghe

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = positionEvent.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistDisplay,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artworkData = track.artworkData, let image = UIImage(data: artworkData) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in
                image
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
