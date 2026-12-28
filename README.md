# Music-C cho iOS

Bản iOS viết lại (native SwiftUI) lấy cảm hứng từ **Music-C Android** —
trình nghe nhạc cloud & lossless mã nguồn mở MIT của cuongqd85.
Mốc đối chiếu tính năng: **Music-C Android v2.5.2 (Build 51)**.
Yêu cầu **iOS 15.0 trở lên** (từ bản 0.1.1; chạy được trên iPhone 8 Plus iOS 15.5).
Chi tiết lộ trình: [docs/FEATURE_PARITY.md](docs/FEATURE_PARITY.md).

> Đây là bản **MVP (giai đoạn 1)**: nghe nhạc từ Google Drive + thư viện
> trên máy. Mục tiêu dài hạn là gần đầy đủ tính năng bản Android, làm theo
> từng giai đoạn, mỗi giai đoạn đều ra được file IPA cài thử.

## Tính năng bản MVP

- **Thư viện**: album theo thư mục con (giống Android), tìm kiếm, sắp xếp
  (tên / số bài / dung lượng), ảnh bìa + metadata từ file, tên file kiểu
  Việt Nam `02. Tên Bài - Ca Sĩ.flac`, `[01] …`, `02) …`, `02 …` được
  nhận diện đúng tên bài/ca sĩ khi file thiếu metadata (metadata luôn
  được ưu tiên khi có).
- **Nguồn nhạc**:
  - Nhập file/thư mục từ app Files (giữ cấu trúc thư mục, kèm file `.lrc`),
    hoặc chép qua Finder/iTunes vào Documents của app.
  - Google Drive qua **link công khai** (thư mục/file).
  - Google Drive **riêng tư** bằng đăng nhập OAuth (Client ID của chính
    bạn, quyền chỉ đọc `drive.readonly`, token lưu trong Keychain).
- **Phát nhạc**: FLAC, MP3, WAV, M4A/AAC, ALAC, AIFF; phát nền, điều khiển
  màn hình khóa/tai nghe, xáo trộn, lặp tắt/tất cả/một bài, tốc độ phát,
  hẹn giờ tắt nhạc, tự chuyển bài.
- **Offline**: tải từng bài hoặc cả album Drive về máy, có tiến trình.
- **Yêu thích, playlist trên máy, thống kê** (lượt nghe, nghe nhiều nhất,
  nghe gần đây).
- **Lời bài hát**: file `.lrc` đi kèm, lời nhúng trong file, lấy từ LRCLIB;
  lời đồng bộ tô sáng theo thời gian, chạm vào dòng để tua.
- **Chống báo nhầm bài trùng**: khóa trùng là cặp (tên bài, ca sĩ) +
  thời lượng lệch không quá 45 giây — album tuyển tập nhiều ca sĩ hát
  cùng tên bài không bị báo nhầm, cùng một bài có cả MP3 + FLAC thì được
  gợi ý. Chỉ gợi ý bằng banner đóng được, không bao giờ tự xóa; mở lại
  từ menu của album hoặc trong Cài đặt.
- **Gợi ý đổi tên theo lời**: khi lời LRCLIB khớp nhưng tên bài khác,
  app gợi ý đổi tên; đóng cho riêng bài đó hoặc ẩn vĩnh viễn, bật lại
  trong Cài đặt → "Gợi ý nổi trên giao diện".
- **Chủ đề**: Sáng / Tối / AMOLED / theo hệ thống.

## Giới hạn đã biết của MVP

- Chưa phát được **APE, OGG, OPUS, DSF, DFF, ISO (SACD)** — cần bộ giải
  mã FFmpeg (giai đoạn sau). Album SACD/DSF trong Drive sẽ không hiện
  trong thư viện ở bản này.
- Chưa có OneDrive, MEGA, MediaFire, Fshare, Dropbox (đã có khung giao
  diện, xem lộ trình), chưa có PEQ/AutoEq, CUE nguyên đĩa, Lyrics Studio,
  đồng bộ giữa các thiết bị, widget, CarPlay.
- Liệt kê thư mục Drive **công khai** dựa vào trang liệt kê của Google
  (best-effort) nên có thể hỏng nếu Google đổi giao diện; cách bền vững
  cho thư viện riêng tư là đăng nhập OAuth.
- Phát trực tuyến FLAC từ Drive phụ thuộc mạng và cách Drive trả dữ liệu
  theo đoạn (Range); bài nghe thường xuyên nên tải offline.

## Build file IPA (không cần máy Mac)

Dự án dùng GitHub Actions (máy macOS của GitHub) + XcodeGen:

1. Đẩy mã nguồn lên một repo GitHub của bạn.
2. Vào tab **Actions** → workflow **Build unsigned IPA** → **Run workflow**
   (workflow cũng tự chạy khi push lên `main` và khi gắn thẻ `v*`).
3. Tải artifact **Music-C-iOS-unsigned** chứa `Music-C-iOS-unsigned.ipa`
   (bản chưa ký). Trang tóm tắt lần chạy có dung lượng + mã SHA256.
4. Gắn thẻ dạng `v0.1.0` để IPA tự đính kèm vào GitHub Release.

Máy của bạn không cần cài Xcode. Muốn build tại chỗ (nếu có Mac):
cài XcodeGen (`brew install xcodegen`), chạy `xcodegen generate`, mở
`MusicC.xcodeproj` bằng Xcode.


## Cài lên iPhone bằng SideStore / AltStore

File IPA chưa ký cần được ký bằng Apple ID của chính bạn:

1. Cài **SideStore** (gia hạn ngay trên iPhone, cài lần đầu khó hơn) hoặc
   **AltStore** (dễ cài lần đầu, mỗi 7 ngày cần máy tính chạy AltServer
   cùng Wi-Fi để gia hạn) theo hướng dẫn chính thức của từng app.
2. Mở SideStore/AltStore → thêm file `Music-C-iOS-unsigned.ipa` → cài.
3. Lần đầu mở app: vào **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị**
   → tin cậy Apple ID của bạn; iOS 16+ bật thêm **Chế độ nhà phát triển**
   trong **Cài đặt → Quyền riêng tư & Bảo mật** nếu được hỏi.
4. **Apple ID miễn phí: app hết hạn sau 7 ngày**, SideStore/AltStore sẽ
   gia hạn (refresh) để dùng tiếp; dữ liệu trong app được giữ nguyên khi
   cài đè bản mới. Tối đa 3 app tự ký cùng lúc với tài khoản miễn phí.

**Cập nhật app**: bản iOS không dùng cơ chế OTA của Android. Đường cập
nhật là phát hành IPA mới qua GitHub Release và/hoặc **nguồn
SideStore/AltStore** (file JSON trỏ tới IPA mới nhất) để cập nhật một
chạm trong SideStore/AltStore. Nguồn sẽ được bổ sung khi repo phát hành
công khai; hiện tại tải IPA mới từ Actions/Releases rồi cài đè.

## Tạo OAuth Client ID để đăng nhập Drive riêng tư (miễn phí)

App không nhúng sẵn khóa của ai; mỗi người tự tạo Client ID của mình:

1. Vào Google Cloud Console, tạo một project (miễn phí).
2. **APIs & Services → Library**: bật **Google Drive API**.
3. **APIs & Services → OAuth consent screen**: chọn External, điền tên
   app + email của bạn, thêm chính email của bạn vào **Test users**
   (để nguyên trạng thái Testing là dùng được cho cá nhân).
4. **APIs & Services → Credentials → Create credentials → OAuth client ID**
   → Application type: **iOS** → Bundle ID: `com.choigame4542.musicc`.
5. Sao chép Client ID dạng `…apps.googleusercontent.com`, dán vào app ở
   tab **Nguồn** (hoặc **Cài đặt**), bấm **Đăng nhập Google Drive**.
6. Sau khi đăng nhập, dán link hoặc ID thư mục nhạc riêng tư của bạn và
   bấm **Quét thư mục Drive của tôi**. Thư mục con chứa nhạc sẽ thành
   từng album.

Lưu ý: app chỉ xin quyền đọc (`drive.readonly`), không sửa/xóa được gì
trên Drive của bạn. Client ID loại iOS không có "client secret" nên
không có bí mật nào cần giấu; token đăng nhập nằm trong Keychain iPhone.

**Link công khai** không cần Client ID nhưng thư mục phải chia sẻ
"Bất kỳ ai có đường liên kết" — ai có link cũng xem được nhạc, cân nhắc
trước khi dùng cho thư viện riêng tư.

## Nhập nhạc trên máy

- Tab **Nguồn → Nhập file / thư mục từ Files**: chọn cả thư mục album để
  giữ cấu trúc; file `.lrc` cùng tên bài sẽ đi kèm cho lời đồng bộ.
- Hoặc nối iPhone với máy tính, dùng Finder/iTunes chép thư mục nhạc vào
  Documents của app Music-C, rồi trong app kéo xuống để quét lại.

## Lộ trình

- **Giai đoạn 1 (MVP, bản này)**: Drive công khai + Drive OAuth, thư viện
  máy, FLAC/MP3/WAV/M4A/ALAC/AIFF, offline, yêu thích/playlist/thống kê,
  lời LRCLIB + `.lrc`, chống bài trùng, gợi ý ẩn được, chủ đề, hẹn giờ,
  tốc độ phát.
- **Giai đoạn 2**: OneDrive + Dropbox (OAuth chính thức), CUE nguyên đĩa,
  widget, CarPlay, nguồn SideStore/AltStore để cập nhật một chạm.
- **Giai đoạn 3**: MEGA (giải mã AES-128-CTR theo Range), MediaFire,
  Fshare; FFmpeg cho APE/OGG/OPUS/DSF/DFF.
- **Giai đoạn 4**: PEQ 10 băng + AutoEq + nhập/xuất Equalizer APO,
  Lyrics Studio + nhận diện bài hát bằng AI (khóa API do người dùng tự
  nhập), đồng bộ nguồn/EQ/lời giữa thiết bị.

Chi tiết từng tính năng Android và cách làm tương đương trên iOS:
[docs/FEATURE_PARITY.md](docs/FEATURE_PARITY.md).

## Giấy phép

Music-C Android phát hành theo giấy phép MIT. Bản iOS này là mã nguồn
viết mới cho iOS, giữ tinh thần mã nguồn mở; khi phát hành công khai nên
kèm file LICENSE MIT và ghi công tác giả gốc.

> Lưu ý: repo được mở công khai để GitHub Actions build IPA (máy Mac cho repo public được ưu tiên và không tính phút).

Bản 0.1.2: tab Nguồn dễ dùng hơn (dán nhầm link vào ô mã đăng nhập sẽ được gợi ý chuyển sang link công khai), phát Drive lỗi sẽ tự tải về máy rồi phát, thông báo lỗi tiếng Việt rõ ràng.
