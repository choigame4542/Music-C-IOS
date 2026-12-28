import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var auth: DriveAuth
    @EnvironmentObject private var dataStore: AppDataStore
    @EnvironmentObject private var library: LibraryStore
    @AppStorage("themeMode") private var themeModeRaw: String = ThemeMode.system.rawValue

    private var themeBinding: Binding<ThemeMode> {
        Binding(
            get: { ThemeMode(rawValue: themeModeRaw) ?? .system },
            set: { themeModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        AppNavigation {
            Form {
                Section("Giao diện") {
                    Picker("Chủ đề", selection: themeBinding) {
                        ForEach(ThemeMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                }

                Section {
                    Toggle("Gợi ý bài trùng", isOn: $dataStore.showDuplicateSuggestions)
                    Toggle("Gợi ý đổi tên theo lời", isOn: $dataStore.showLyricsSuggestions)
                } header: {
                    Text("Gợi ý nổi trên giao diện")
                } footer: {
                    Text("Tắt ở đây để ẩn vĩnh viễn các banner gợi ý. Bật lại bất cứ lúc nào; riêng banner bài trùng còn mở lại được từ menu của từng album.")
                }

                Section("Google Drive") {
                    TextField("OAuth Client ID loại iOS", text: $auth.clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if auth.clientID.lowercased().contains("drive.google.com") || auth.clientID.lowercased().hasPrefix("http") {
                        Text("Đây là link Drive, không phải mã đăng nhập. Hãy dán link ở tab Nguồn, mục Cách 1.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                    InfoRow(
                        "Trạng thái",
                        value: auth.isConnected
                            ? (auth.accountEmail ?? "Đã đăng nhập")
                            : "Chưa đăng nhập"
                    )
                }

                Section("Thống kê") {
                    InfoRow("Bài trong thư viện", value: "\(library.allTracks.count)")
                    InfoRow("Tổng lượt nghe", value: "\(dataStore.totalPlayCount)")
                    InfoRow("Bài yêu thích", value: "\(dataStore.favoriteIDs.count)")
                    InfoRow("Playlist", value: "\(dataStore.playlists.count)")
                }

                Section {
                    Text("Phát được: FLAC, MP3, WAV, M4A/AAC, ALAC, AIFF (qua AVFoundation của iOS).")
                    Text("Chưa phát được ở bản MVP: APE, OGG, OPUS, DSF, DFF, ISO (SACD). Các định dạng này cần bộ giải mã FFmpeg, dự kiến ở giai đoạn sau.")
                        .foregroundColor(.secondary)
                } header: {
                    Text("Định dạng nhạc")
                }

                Section("Giới thiệu") {
                    InfoRow("Ứng dụng", value: "Music-C cho iOS")
                    InfoRow("Phiên bản", value: appVersion)
                    Text("Bản iOS viết lại từ ý tưởng Music-C Android (mã nguồn mở MIT của cuongqd85). Mục tiêu là gần đầy đủ tính năng bản Android v2.5.2, làm theo từng giai đoạn. Cập nhật app qua SideStore/AltStore.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Cài đặt")
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
