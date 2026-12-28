import SwiftUI

struct MiniPlayerView: View {
    var onTap: () -> Void

    @EnvironmentObject private var player: PlayerController

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 12) {
                Button {
                    onTap()
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(data: track.artworkData, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.bold())
                                .lineLimit(1)
                                .foregroundColor(.primary)
                            Text(player.statusMessage ?? track.artistDisplay)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                }
                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 6, y: 2)
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
    }
}

struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var dataStore: AppDataStore
    @Environment(\.dismiss) private var dismiss

    @State private var isSeeking = false
    @State private var seekValue: Double = 0
    @State private var showLyrics = false

    var body: some View {
        AppNavigation {
            Group {
                if let track = player.currentTrack {
                    content(track: track)
                } else {
                    Text("Chưa phát bài nào.")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Đang phát")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(isPresented: $showLyrics) {
                if let track = player.currentTrack {
                    LyricsView(track: track)
                }
            }
        }
    }

    @ViewBuilder
    private func content(track: Track) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                ArtworkView(data: track.artworkData, size: 280, cornerRadius: 20)
                    .shadow(radius: 12, y: 6)
                    .padding(.top, 16)

                VStack(spacing: 4) {
                    Text(track.title)
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)
                    Text("\(track.artistDisplay) • \(track.album)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)

                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { isSeeking ? seekValue : player.currentTime },
                            set: { seekValue = $0 }
                        ),
                        in: 0...max(player.duration, 1),
                        onEditingChanged: { editing in
                            if editing {
                                isSeeking = true
                                seekValue = player.currentTime
                            } else {
                                player.seek(to: seekValue)
                                isSeeking = false
                            }
                        }
                    )
                    HStack {
                        Text(FormatHelper.time(isSeeking ? seekValue : player.currentTime))
                        Spacer()
                        Text(FormatHelper.time(player.duration))
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                .padding(.horizontal)

                HStack(spacing: 36) {
                    Button {
                        player.shuffle.toggle()
                    } label: {
                        Image(systemName: "shuffle")
                            .foregroundColor(player.shuffle ? .accentColor : .secondary)
                    }
                    Button {
                        player.previous()
                    } label: {
                        Image(systemName: "backward.fill").font(.title2)
                    }
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 64))
                    }
                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill").font(.title2)
                    }
                    Button {
                        player.repeatMode = player.repeatMode.next()
                    } label: {
                        Image(systemName: player.repeatMode.symbolName)
                            .foregroundColor(player.repeatMode == .off ? .secondary : .accentColor)
                    }
                }

                HStack(spacing: 28) {
                    Button {
                        dataStore.toggleFavorite(track)
                    } label: {
                        Image(systemName: dataStore.isFavorite(track) ? "heart.fill" : "heart")
                            .foregroundColor(dataStore.isFavorite(track) ? .pink : .secondary)
                    }

                    Menu {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                            Button {
                                player.setSpeed(value)
                            } label: {
                                if player.speed == value {
                                    Label("\(value, specifier: "%.2g")x", systemImage: "checkmark")
                                } else {
                                    Text("\(value, specifier: "%.2g")x")
                                }
                            }
                        }
                    } label: {
                        Label("\(player.speed, specifier: "%.2g")x", systemImage: "gauge.with.dots.needle.33percent")
                    }

                    Menu {
                        Button("Tắt hẹn giờ") { player.setSleepTimer(minutes: nil) }
                        ForEach([10, 20, 30, 45, 60, 90], id: \.self) { minutes in
                            Button("\(minutes) phút") {
                                player.setSleepTimer(minutes: minutes)
                            }
                        }
                    } label: {
                        Image(systemName: player.sleepDeadline == nil ? "moon" : "moon.fill")
                            .foregroundColor(player.sleepDeadline == nil ? .secondary : .accentColor)
                    }

                    Button {
                        showLyrics = true
                    } label: {
                        Image(systemName: "text.quote")
                    }
                }
                .font(.title3)

                if let sleepText = player.sleepRemainingText {
                    Text(sleepText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Text("Lặp: \(player.repeatMode.label)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.bottom, 32)
        }
    }
}
