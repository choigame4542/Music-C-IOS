# Ghi chú build & kiểm chứng

## Cây file

```
music-c-ios/
├── README.md                  Hướng dẫn người dùng (tiếng Việt)
├── BUILD_NOTES.md             File này
├── docs/FEATURE_PARITY.md     Đối chiếu tính năng Android v2.5.2 → iOS
├── project.yml                Định nghĩa project cho XcodeGen
├── .gitignore
├── .github/workflows/
│   └── build-ipa.yml          CI macOS: XcodeGen → xcodebuild → IPA chưa ký
└── MusicC/
    ├── MusicCApp.swift        Điểm vào, nối các store
    ├── Models.swift           Track/Album/Playlist/Stats, phân tích tên file
    ├── Architecture.swift     Giao diện CloudSource/AudioEngine/Lyrics/Sync
    ├── AppDataStore.swift     Yêu thích/playlist/thống kê/gợi ý, lưu JSON
    ├── LibraryStore.swift     Quét máy, nhập file, metadata, bài Drive
    ├── DrivePublic.swift      Drive link công khai (embeddedfolderview)
    ├── DriveAuth.swift        OAuth PKCE + Keychain
    ├── DriveAPI.swift         Drive API v3 đệ quy thư mục
    ├── PlayerController.swift AVPlayer, nền, màn hình khóa, hẹn giờ
    ├── DownloadManager.swift  Tải offline có tiến trình
    ├── LyricsService.swift    .lrc / lời nhúng / LRCLIB
    ├── DuplicateFinder.swift  Chống báo nhầm bài trùng (≤45 giây)
    ├── ContentView.swift      Tab, mini-player, hàng bài, banner trùng
    ├── LibraryViews.swift     Thư viện + chi tiết album
    ├── CollectionViews.swift  Yêu thích/playlist/thống kê
    ├── SourcesView.swift      Nhập nhạc, Drive công khai/OAuth
    ├── SettingsView.swift     Chủ đề, gợi ý, định dạng, giới thiệu
    ├── PlayerViews.swift      Mini-player + màn hình Đang phát
    ├── LyricsView.swift       Lời đồng bộ + gợi ý đổi tên
    ├── Info.plist             Background audio, document types, chia sẻ file
    └── Assets.xcassets/       AppIcon 1024 + AccentColor
```

## Quyết định thiết kế chính

- **Không thư viện ngoài** (không SPM/CocoaPods): CI chỉ cần XcodeGen,
  giảm rủi ro hỏng build lần đầu. SwiftUI + AVFoundation + MediaPlayer +
  AuthenticationServices + CryptoKit đều là framework hệ thống.
- **iOS 16.0, Swift 5.9**, API bảo thủ (NavigationStack, fileImporter,
  searchable, scrollContentBackground đều có từ iOS 16).
- **XcodeGen** thay vì commit file .xcodeproj: project.yml dễ đọc, CI tự
  sinh project. Info.plist một phần + `GENERATE_INFOPLIST_FILE` để Xcode
  tự sinh scene manifest/launch screen, phần tùy biến (background audio,
  document types, file sharing) nằm trong MusicC/Info.plist.
- **ID bài ổn định**: `local|<đường dẫn tương đối>`,
  `drivePublic|<fileID>`, `driveOAuth|<fileID>` — yêu thích/playlist/
  thống kê giữ nguyên qua các lần quét lại.
- **Album = thư mục con** chứa nhạc, giống Android; bài ở thư mục gốc
  nhận tên album do người dùng đặt khi quét.
- **OAuth**: Client ID iOS của người dùng, PKCE S256, scope duy nhất
  drive.readonly, token trong Keychain, scheme chuyển hướng suy ra từ
  Client ID (`com.googleusercontent.apps.<phần đầu>`), không cần khai
  báo URL scheme trong Info.plist vì ASWebAuthenticationSession tự chặn
  callback. Không nhúng client ID/token/ID thư mục nào.
- **Kiến trúc mở rộng**: `CloudSourceProvider` (Drive thật; OneDrive/
  MEGA/MediaFire/Fshare/Dropbox là provider báo chưa triển khai),
  `AudioEngine` (AVPlayer hiện tại; FFmpeg+AVAudioEngine cho PEQ sau),
  `LyricsService`, `SyncService` (stub trung thực, chưa đồng bộ).
- **Baseline v2.5.2**: tên file Việt Nam, chống bài trùng (tên+ca sĩ,
  ≤45 giây), gợi ý nổi ẩn được — xem docs/FEATURE_PARITY.md.

## Rủi ro / phần chưa kiểm chứng được trên Linux

Mã nguồn này **chưa từng được biên dịch** (máy viết code là Linux, không
có Xcode/Swift). Lần chạy CI đầu tiên là lần biên dịch thật đầu tiên.

1. **Phân tích HTML embeddedfolderview** (Drive công khai): dựa trên cấu
   trúc khối `flip-entry` hiện tại của Google; nếu Google đổi giao diện,
   quét link công khai sẽ báo không thấy file. Cần thử với một thư mục
   công khai thật.
2. **Phát FLAC trực tuyến từ Drive**: AVPlayer cần máy chủ trả dữ liệu
   theo đoạn (Range). Link usercontent và Drive API `alt=media` thường
   hỗ trợ, nhưng file lớn/mạng yếu có thể đệm lâu hoặc lỗi giữa chừng;
   tải offline là đường chắc chắn. Cần thử trên iPhone thật.
3. **OAuth redirect scheme**: suy ra từ Client ID theo quy ước Google
   cho client iOS; cần thử đăng nhập thật với Client ID do người dùng
   tạo (bundle ID `com.choigame4542.musicc`). Nếu Google yêu cầu khai
   báo thêm, bổ sung CFBundleURLTypes vào Info.plist.
4. **Metadata FLAC**: AVFoundation đọc được duration và một phần
   metadata; ảnh bìa/lời nhúng trong FLAC (Vorbis comment) có thể không
   hiện, khi đó app dùng tên file đã phân tích — đúng thiết kế dự phòng.
5. **Ký lại bằng SideStore/AltStore**: IPA chưa ký, không entitlement
   đặc biệt; phát nền audio là background mode thường nên phải giữ được
   sau ký lại. Widget/CarPlay chưa làm vì rủi ro entitlement ở bản tự ký.
6. **LRCLIB**: API công khai không khóa; tên bài/ca sĩ tiếng Việt có dấu
   có thể khớp ít hơn, đã có tìm kiếm dự phòng.

## Lần CI đầu tiên sẽ kiểm chứng gì

1. XcodeGen sinh được `MusicC.xcodeproj` từ project.yml.
2. Toàn bộ Swift biên dịch với iOS 16 SDK, không thư viện ngoài.
3. Đóng gói được `MusicC.app` → `Payload/` → `Music-C-iOS-unsigned.ipa`,
   in dung lượng + SHA256, tải lên artifact (và Release khi gắn thẻ v*).
4. Icon/asset catalog hợp lệ.

Sau CI xanh, kiểm chứng tiếp trên iPhone thật: cài qua SideStore,
nhập một album FLAC từ Files, quét một thư mục Drive công khai nhỏ,
đăng nhập Drive riêng tư và quét thư mục thật, phát nền/khóa màn hình,
tải offline, lời LRCLIB, banner bài trùng với album có MP3+FLAC.
