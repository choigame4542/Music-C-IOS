# Đối chiếu tính năng Music-C Android → iOS

**Mốc đối chiếu (parity baseline): Music-C Android v2.5.2 (Build 51)** —
bản phát hành mới nhất tại thời điểm bắt đầu dự án iOS. Ba cải tiến của
v2.5.2 được đưa vào ngay giai đoạn 1 của iOS:

1. Nhận diện tên file kiểu Việt Nam (`02. Tên Bài - Ca Sĩ.flac`, `[01] …`,
   `02) …`, `02 …`) không đảo ngược tên bài/ca sĩ; metadata trong file
   được ưu tiên, tên file chỉ là phương án dự phòng.
2. Chống báo nhầm bài trùng: khóa (tên bài, ca sĩ) đã chuẩn hóa + thời
   lượng lệch ≤ 45 giây; đúng với album tuyển tập nhiều ca sĩ và bản
   MP3 + FLAC của cùng một bài. Banner gợi ý đóng được, mở lại từ menu
   album, không tự xóa.
3. Gợi ý nổi ẩn được: gợi ý đổi tên theo lời có nút đóng (bài này) và
   "Ẩn luôn", banner bài trùng đóng được, Cài đặt có mục "Gợi ý nổi trên
   giao diện" để bật lại.

Không sao chép dòng versionCode/SHA256 OTA của Android: iOS cập nhật qua
**nguồn SideStore/AltStore** trỏ tới IPA phát hành trên GitHub Releases.

## Bảng đối chiếu

| Tính năng Android v2.5.2 | Tương đương iOS | Giai đoạn | Cách làm trên iOS / lưu ý |
|---|---|---|---|
| Google Drive OAuth thư mục riêng tư | Đăng nhập Drive riêng tư | 1 (xong) | OAuth 2.0 + PKCE, Client ID iOS của người dùng, scope drive.readonly, token trong Keychain, Drive API v3 |
| Google Drive link công khai | Link công khai | 1 (xong) | Liệt kê qua trang embeddedfolderview (best-effort), phát/tải qua usercontent download |
| OneDrive (1drv.ms, SharePoint) | OneDrive | 2 | Microsoft Graph OAuth + PKCE, /me/drive items, downloadUrl có Range |
| Dropbox (raw=1) | Dropbox | 2 | Dropbox OAuth PKCE, list_folder + get_temporary_link; link raw=1 chỉ là dự phòng |
| MEGA giải mã AES-128-CTR theo HTTP Range 206 | MEGA | 3 | Tự triển khai giao thức MEGA: khóa file từ link, giải mã AES-128-CTR từng đoạn Range, lớp stream tự chế (AVAssetResourceLoader) |
| MediaFire | MediaFire | 3 | Phân tích trang/link tải trực tiếp; độ bền thấp, cần kiểm chứng thực tế |
| Fshare (quét thư mục + đăng nhập VIP) | Fshare | 3 | Cần tài khoản VIP của người dùng; API không chính thức là rủi ro |
| Quét thư mục đa tầng thành album, Quét lại giữ yêu thích/lượt nghe/ảnh bìa/offline | Album theo thư mục con | 1 (xong phần quét) | Đệ quy thư mục, album = thư mục con; dữ liệu người dùng giữ theo ID bài ổn định |
| FLAC/WAV/APE/ALAC/MP3/AAC/OGG/OPUS (FFmpeg Hi-Res) | FLAC/MP3/WAV/M4A/AAC/ALAC/AIFF ở MVP; APE/OGG/OPUS/DSF/DFF sau | 1 + 3 | AVFoundation phát sẵn nhóm đầu; nhóm sau cần FFmpegKit (dung lượng IPA, giấy phép LGPL) + engine tự giải mã |
| PEQ 64-bit 10 băng + Preamp | PEQ iOS | 4 | AVAudioUnitEQ chỉ có băng cố định; PEQ thật cần tự giải mã PCM + lọc biquad 64-bit, tức thay engine phát |
| 11 hồ sơ AutoEq (Harman), nhập/xuất .txt Equalizer APO | AutoEq + APO txt | 4 | Dữ liệu hồ sơ + parser APO viết lại được; phụ thuộc engine PEQ |
| Gán preset theo tai nghe/USB DAC, đồng bộ Phone ↔ TV | Preset theo thiết bị ra | 4 | iOS hạn chế nhận diện tai nghe/DAC cụ thể; chỉ phân biệt tuyến âm thanh chung |
| Skip Silence, Crossfade/Gapless | Bỏ khoảng lặng, chuyển bài mượt | 3–4 | Cần engine tự giải mã/đệm PCM; AVPlayer chỉ gapless hạn chế |
| CUE nguyên đĩa (.cue + .flac/.wav/.ape), track ảo, lời riêng từng bài, offline dùng chung 1 file | CUE iOS | 2 | Parser CUE (UTF-8/BOM/UTF-16/Windows-1252, 75 fps) + phát theo đoạn; APE+CUE chờ FFmpeg |
| Lyrics: lời nhúng, .lrc từ LRCLIB | Lời nhúng/.lrc/LRCLIB | 1 (xong) | LRCLIB không cần khóa; lời đồng bộ tô sáng, chạm dòng để tua |
| Lyrics Studio khóa cứng, Tap-Sync Karaoke, đồng bộ xuống điện thoại/TV | Lyrics Studio iOS | 4 | Cần máy chủ đồng bộ + giao thức khóa lời; có thể làm Tap-Sync trên máy trước |
| Nhận diện AudD/ACRCloud, đa AI Gemini/Groq/OpenRouter/OpenAI | AI lời bài hát | 4 | Khóa API do người dùng tự nhập, lưu Keychain; không nhúng khóa sẵn |
| Web Studio PWA + Web Companion đồng bộ E2E qua Supabase | Đồng bộ iOS | 4 | Chặn: giao thức/máy chủ Supabase của bản Android chưa công khai đủ; hoặc máy chủ riêng không tương thích dữ liệu cũ |
| Android TV 10-foot D-Pad, ghép đôi QR, Karaoke phòng khách | tvOS (nếu làm) | Ngoài lộ trình | iPhone không thay được TV; cần app tvOS riêng + ký cho Apple TV |
| Tải offline từng bài/cả album | Offline | 1 (xong) | URLSession tải về Documents/Music theo album, tiến trình từng bài |
| Widget màn hình chính 4x1/4x2 | Widget iOS | 2 | WidgetKit extension; ký lại bằng Apple ID miễn phí có thể làm extension không chạy/tốn suất app — kiểm chứng trên máy thật |
| Thống kê cá nhân | Thống kê | 1 (xong) | Lượt nghe, nghe nhiều nhất, nghe gần đây, lưu trên máy |
| Giao diện Sáng/Tối/AMOLED | Chủ đề | 1 (xong) | Theo hệ thống/Sáng/Tối/AMOLED đen tuyền |
| Android Auto | CarPlay | 2 | CarPlay cần entitlement Apple (thường cần tài khoản trả phí + phê duyệt); tự ký miễn phí có thể không dùng được |
| Tự cập nhật OTA qua GitHub Releases + SHA-256 | Nguồn SideStore/AltStore | 2 | Nguồn JSON trỏ tới IPA trên GitHub Releases; SHA256 ghi trong ghi chú phát hành |
| Yêu thích, playlist | Yêu thích/playlist | 1 (xong) | Lưu trên máy; đồng bộ playlist chờ giai đoạn đồng bộ |
| Chép về Drive tôi (server-side) | Chép về Drive | 3 | Drive API files.copy cần scope ghi — cân nhắc riêng tư trước khi xin thêm quyền |
| Hẹn giờ tắt, tốc độ phát | Hẹn giờ/tốc độ | 1 (xong) | AVPlayer rate + hẹn giờ trong player |

## Điểm chặn trung thực (blockers)

- **Đồng bộ E2E với hệ sinh thái Android**: chưa biết giao thức/máy chủ
  Supabase, định dạng dữ liệu mã hóa và cách cấp tài khoản; không thể
  hứa tương thích cho tới khi có tài liệu hoặc mã nguồn phía web.
- **Fshare VIP**: cần tài khoản trả phí của người dùng và API không
  chính thức; có thể thay đổi bất cứ lúc nào.
- **AI/nhận diện bài hát**: cần khóa API của người dùng (AudD/ACRCloud/
  Gemini/…), chi phí và giới hạn theo từng nhà cung cấp.
- **CarPlay + widget + extension**: giới hạn tự ký bằng Apple ID miễn
  phí (7 ngày, 3 app, entitlement) — kiểm chứng trên iPhone thật trước
  khi hứa.
- **PEQ thật + APE/OGG/OPUS/DSF**: cần FFmpeg và engine tự giải mã; thay
  đổi kiến trúc lớn nhất, để ở giai đoạn 3–4 để không đe dọa bản MVP.
