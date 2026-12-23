import SwiftUI
import UniformTypeIdentifiers

struct SourcesView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var auth: DriveAuth

    @State private var showImporter = false
    @State private var publicLink = ""
    @State private var publicAlbumName = ""
    @State private var oauthFolderInput = ""
    @State private var oauthAlbumName = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                localSection
                drivePublicSection
                driveOAuthSection
                otherProvidersSection

                if let message = message {
                    Section {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                }
                if let errorText = errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Nguồn nhạc")
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.audio, .folder],
                allowsMultipleSelection: true
            ) { result in
                handleImport(result)
            }
            .overlay {
                if isWorking || auth.isWorking {
                    ProgressView("Đang xử lý…")
                        .padding()
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var localSection: some View {
        Section {
            Button {
                showImporter = true
            } label: {
                Label("Nhập file / thư mục từ Files", systemImage: "folder.badge.plus")
            }
            Text("Chọn thư mục album (chứa FLAC/MP3/WAV…) để sao chép vào app, giữ nguyên cấu trúc thư mục con. File .lrc cùng tên sẽ được nhập kèm. Bạn cũng có thể chép nhạc qua Finder/iTunes vào thư mục Documents của app.")
                .font(.caption)
                .foregroundColor(.secondary)
        } header: {
            Text("Nhạc trên máy")
        }
    }

    private var drivePublicSection: some View {
        Section {
            TextField("Link thư mục hoặc file Drive công khai", text: $publicLink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("Tên album cho thư mục gốc (tùy chọn)", text: $publicAlbumName)
            Button {
                addPublicDrive()
            } label: {
                Label("Quét và thêm vào thư viện", systemImage: "link.badge.plus")
            }
            .disabled(publicLink.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
            Text("Chỉ dùng được khi thư mục đã chia sẻ \"Bất kỳ ai có đường liên kết\". Ai có link cũng xem được nhạc của bạn, nên thư viện riêng tư nên dùng đăng nhập ở mục dưới.")
                .font(.caption)
                .foregroundColor(.secondary)
        } header: {
            Text("Google Drive — link công khai")
        }
    }

    private var driveOAuthSection: some View {
        Section {
            TextField("OAuth Client ID loại iOS của bạn", text: $auth.clientID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if auth.isConnected {
                Label(
                    auth.accountEmail.map { "Đã đăng nhập: \($0)" } ?? "Đã đăng nhập Google Drive",
                    systemImage: "person.crop.circle.badge.checkmark"
                )
                .foregroundColor(.green)
                TextField("Link hoặc ID thư mục Drive riêng tư", text: $oauthFolderInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Tên album cho thư mục gốc (tùy chọn)", text: $oauthAlbumName)
                Button {
                    addOAuthDrive()
                } label: {
                    Label("Quét thư mục Drive của tôi", systemImage: "folder.badge.plus")
                }
                .disabled(oauthFolderInput.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
                Button(role: .destructive) {
                    auth.disconnect()
                    message = "Đã đăng xuất Google Drive."
                } label: {
                    Label("Đăng xuất", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } else {
                Button {
                    Task { await auth.connect() }
                } label: {
                    Label("Đăng nhập Google Drive", systemImage: "person.crop.circle.badge.plus")
                }
                .disabled(auth.isWorking)
            }
            if let authError = auth.errorMessage {
                Text(authError)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            Text("App chỉ xin quyền đọc Drive (drive.readonly), token lưu trong Keychain của iPhone. Cách tạo Client ID miễn phí: xem README của dự án.")
                .font(.caption)
                .foregroundColor(.secondary)
        } header: {
            Text("Google Drive — đăng nhập (riêng tư)")
        }
    }

    private var otherProvidersSection: some View {
        Section {
            ForEach(CloudProviderKind.allCases.filter { !$0.isAvailable }) { kind in
                HStack {
                    Label(kind.label, systemImage: kind.symbolName)
                    Spacer()
                    Text(kind.phaseNote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        } header: {
            Text("Kho cloud khác (sắp có)")
        } footer: {
            Text("Lộ trình đầy đủ tính năng xem trong docs/FEATURE_PARITY.md của dự án.")
        }
    }

    // MARK: Hành động

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard !urls.isEmpty else { return }
            isWorking = true
            message = nil
            errorText = nil
            Task {
                do {
                    let count = try await library.importURLs(urls)
                    message = "Đã nhập \(count) bài vào thư viện trên máy."
                } catch {
                    errorText = "Nhập nhạc thất bại: \(error.localizedDescription)"
                }
                isWorking = false
            }
        case .failure(let error):
            errorText = "Không mở được trình chọn file: \(error.localizedDescription)"
        }
    }

    private func addPublicDrive() {
        isWorking = true
        message = nil
        errorText = nil
        let link = publicLink
        let name = publicAlbumName
        Task {
            do {
                let provider = DrivePublicProvider()
                let tracks = try await provider.scan(input: link, rootAlbumName: name)
                library.addDriveTracks(tracks)
                message = "Đã thêm \(tracks.count) bài từ Drive công khai vào thư viện."
                publicLink = ""
            } catch {
                errorText = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func addOAuthDrive() {
        isWorking = true
        message = nil
        errorText = nil
        let input = oauthFolderInput
        let name = oauthAlbumName
        Task {
            do {
                let provider = DriveOAuthProvider(auth: auth)
                let tracks = try await provider.scan(input: input, rootAlbumName: name)
                library.addDriveTracks(tracks)
                message = "Đã thêm \(tracks.count) bài từ Drive của bạn vào thư viện."
                oauthFolderInput = ""
            } catch {
                errorText = error.localizedDescription
            }
            isWorking = false
        }
    }
}
