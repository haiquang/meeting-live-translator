# Meeting Live Translator (`v0.3.8`)

Ứng dụng desktop đa nền tảng cho **macOS** (`SwiftUI` + `ScreenCaptureKit`), **Windows** (`Tauri v2` + WASAPI Loopback) và **Ubuntu / Linux** (`Tauri v2` + PipeWire / PulseAudio Monitor) sử dụng Gemini Live API để ghi nhận transcript theo thời gian thực, dịch trực tiếp đa ngôn ngữ theo chuyên ngành, tóm tắt ý chính theo từng mốc thời gian và gợi ý câu hỏi văn nói cho **mọi phần mềm họp trực tuyến** (Google Meet, Zoom, Microsoft Teams, Slack, Discord, trình duyệt...) mà không cần cài thêm driver âm thanh ảo hay đưa bot vào phòng họp.

## Kiến trúc 100% Free Tier (Google AI Studio)

```text
+------------------------------------------------------------------------------+
| macOS Audio (ScreenCaptureKit: System / App + Optional Mic)                  |
|   -> Resample 16kHz Mono PCM16 + Silence Gate (300ms pre-roll, 2s hangover)  |
+--------------------------------------+---------------------------------------+
                                       |
                                       v
+------------------------------------------------------------------------------+
| Live Stream: gemini-4-live-translate (20K TPM, Unlimited RPD)                |
|   - inputAudioTranscription  -> Transcript gốc (dưới trái)                   |
|   - outputAudioTranscription -> Bản dịch nháp trực tiếp (dưới phải, bật/tắt) |
|   - Bộ đệm âm thanh 3 giây khi goAway để tránh hụt từ lúc nối lại phiên      |
+--------------------------------------+---------------------------------------+
                                       |
                                       v
+------------------------------------------------------------------------------+
| Context Pipelines: gemini-4-live (65K TPM, Unlimited RPD, xoay vòng phiên)   |
|   1. Dual-Pass Refiner -> Chuẩn hóa bản dịch theo ngữ cảnh & chuyên ngành    |
|   2. Interval & Stage Summary -> Ghi chú mỗi ~30s (±5–10s) & Tổng kết chặng  |
|   3. Spoken Question Coach -> Gợi ý câu hỏi văn nói bằng ngôn ngữ cuộc họp   |
+------------------------------------------------------------------------------+
```

## Tính năng nổi bật (`v0.3.8`)

- **Thu âm độc lập với app họp:** Chọn thu toàn bộ âm thanh hệ thống hoặc lọc đúng ứng dụng (Chrome, Arc, Zoom, Teams...). Hỗ trợ bật/tắt thêm Microphone khi cần ghi giọng của bạn, và **Tạm dừng / Tiếp tục** giữa phiên khi nghỉ giải lao hoặc trao đổi riêng tư.
- **Bố cục 4 vùng rõ ràng:**
  - **Trên trái — Gợi ý câu hỏi:** Nhập ý muốn hỏi bằng tiếng Việt (hoặc ngôn ngữ bạn quen), AI dựa vào tổng kết chặng, ghi chú gần nhất và transcript gốc để tạo 1–2 câu hỏi văn nói đúng ngôn ngữ đang họp.
  - **Trên phải — Ghi chú ý chính & Tổng kết chặng:** Tự động note các ý chính mỗi ~30 giây (tự nới `±5–10s` khi người nói chưa hết câu), hỗ trợ xóa nhanh từng thẻ (`✕`), công tắc **Lọc ngoài lề** (mặc định tắt; khi bật sẽ bỏ qua kiểm tra mic/màn hình và tán gẫu ngoài lề) cùng **Tổng kết chặng** định kỳ cho cuộc họp dài nhiều giờ.
  - **Dưới trái — Transcript gốc (`AUTO`):** Theo dõi liên tục lời thoại gốc theo thời gian thực.
  - **Dưới phải — Dịch trực tiếp:** Hiển thị bản dịch nháp tức thời và tự động chuẩn hóa lại khi dứt câu.
- **Đa ngôn ngữ & 26 chuyên ngành có tìm kiếm:** Hỗ trợ `Tiếng Việt` (mặc định), `English`, `日本語`, `한국어`, `中文`, `Français`, `Deutsch`, `Español` cùng 26 chuyên ngành (mặc định: **Bình thường**, CNTT/Dev, AI/Data, Cloud/Ops, Bảo mật, ERP/SAP, Tài chính/Ngân hàng, Đầu tư, Pháp lý, Y tế/Dược, Logistics, Sản xuất, BĐS...) — đổi trực tiếp ngay khi đang họp.
- **Công tắc Bật/Tắt dịch trực tiếp:** Khi tắt dịch, ứng dụng tập trung ghi Transcript gốc và tóm tắt (Summary) trực tiếp từ Transcript gốc.
- **Biên bản cuộc họp chuẩn MoM & Xuất A4 Word/PDF:** Tổng hợp biên bản đầy đủ cấu trúc bằng **Gemini 4 Hydrogen** (tự động thử lại & chuyển dự phòng sang **Gemini 3.8 Flash** → **Gemma 4 31B**), hỗ trợ xuất chuẩn khổ **A4** ra **Word (`.docx`)**, **PDF (`.pdf`)** và **Markdown (`.md`)**, kèm chọn lại lịch sử các cuộc họp đã lưu để tạo lại biên bản bất kỳ lúc nào.
- **8 ngôn ngữ giao diện ứng dụng:** Chuyển đổi tức thì giao diện app giữa `Tiếng Việt`, `English`, `中文 (简体)`, `日本語`, `한국어`, `Français`, `Español`, `Deutsch` hoặc theo ngôn ngữ hệ thống macOS (tách biệt với ngôn ngữ dịch cuộc họp).
- **Chọn mô hình AI linh hoạt trong Cài đặt:** Lựa chọn trực tiếp model Dịch, Tóm tắt và Biên bản từ danh sách có sẵn (hoặc nhập Custom Model ID).
- **Bền bỉ cho cuộc họp dài, tự khôi phục sau Sleep & Tự động lưu `.md`:** Tự xoay vòng phiên kết nối, tự động khôi phục thu âm và API sau khi tắt màn hình / ngủ máy, và tự động lưu biên bản Markdown (`.md`) vào `~/Documents/MeetingLiveTranslator/Sessions/`.
- **Đồng bộ Google Drive (mặc định tắt, 1 chạm kết nối):** Kết nối trực tiếp tài khoản Google Drive qua OAuth 2.0 + PKCE (phạm vi tối thiểu `drive.file`), tự động tạo thư mục `<Thư mục chính>/<YYYYMMDD>/` (mặc định `Summary`), đặt tên file theo tiền tố ngày giờ + tiêu đề biên bản (`yyyyMMdd_HHmm - <Tiêu đề>`), tự đẩy đúng cuộc họp vừa tạo Biên bản xong (Transcript/Dịch `.md` + Biên bản `.docx`/`.pdf`/`.md`), kèm nút **Đẩy lên Drive** và **Mở trên Drive**.
- **Giao diện Cài đặt mới 5 tab gọn gàng:** Sidebar 5 nhóm trực quan (*Chung & API*, *Dịch & Tóm tắt*, *Mô hình AI*, *Lưu trữ & Drive*, *Hiển thị*) đồng bộ trên cả macOS, Windows và Ubuntu.
- **Chế độ kép `Full Mode` ↔ `Mini PiP Mode` (`⌘⇧M`):**
  - *Full Mode:* Mặc định không ghim nổi để `Cmd+Tab` thoải mái; có thể chỉnh độ trong suốt nền độc lập (`55%–100%`) mà nút bấm và chữ vẫn sắc nét.
  - *Mini PiP Mode:* Thanh phụ đề nổi gọn nhẹ (`EN` + bản dịch tách bạch), kéo thả tự do phía trên màn hình họp.
- **Ẩn khỏi chia sẻ màn hình & Glossary:** Tàng hình cửa sổ khi share screen trên Meet/Zoom, và hỗ trợ bảng thuật ngữ Glossary riêng cho từng cuộc họp.

## Yêu cầu & Cách build / chạy

### 1. macOS Native (`Sources/`, SwiftUI)

- macOS `14.0` trở lên (Apple Silicon / Intel), Swift `5.10+` / Xcode.

```bash
cd ~/Works/meeting-live-translator
./scripts/build-app.sh
```

Lệnh trên sẽ build bản release, đóng gói `build/MeetingLiveTranslator.app`, ký ad-hoc, reset quyền ScreenCapture cũ để tránh lệch chữ ký và tự động mở app.

Hoặc chạy bộ kiểm thử đơn vị macOS:

```bash
swift test
```

### 2. Windows & Ubuntu Edition (`desktop/`, Tauri v2 + React)

- **Windows 10 / 11:** Thu âm trực tiếp qua **WASAPI Loopback** (không cần Virtual Audio Cable / VB-Cable). Cần Rust `1.77+`, Node.js `22+`, `pnpm` và WebView2 (có sẵn trên Windows 10/11).
- **Ubuntu 22.04 / 24.04 (PipeWire / PulseAudio):** Thu âm qua monitor nguồn phát (`parec` trong `pulseaudio-utils` hoặc `pw-cat`). Cài các gói hệ thống trước khi build:

```bash
sudo apt-get update
sudo apt-get install -y libwebkit2gtk-4.1-dev libappindicator3-dev librsvg2-dev patchelf pulseaudio-utils
```

Chạy kiểm thử & build frontend / gói cài đặt `.exe` / `.msi` / `.deb` / `.AppImage`:

```bash
cd ~/Works/meeting-live-translator/desktop
pnpm install
pnpm typecheck && pnpm test
pnpm tauri dev     # Chạy thử nghiệm trên máy Windows / Ubuntu
pnpm tauri build   # Đóng gói installer cho hệ điều hành hiện tại
```

GitHub Actions (`.github/workflows/desktop-ci.yml` và `.github/workflows/release.yml`) tự động kiểm tra và đóng gói cả 3 nền tảng **macOS (`.zip`)**, **Windows (`.exe` / `.msi`)** và **Ubuntu (`.deb` / `.AppImage`)** mỗi khi phát hành tag `v*`.

## Cấp quyền lần đầu trên macOS

1. Mở app và nhấn **Cài đặt (⚙️)** để nhập **Gemini API Key** từ [Google AI Studio](https://aistudio.google.com/apikey) (hoặc đặt biến môi trường `GEMINI_API_KEY`).
2. Khi nhấn **Bắt đầu**, macOS sẽ hỏi quyền **Screen & System Audio Recording** cho `MeetingLiveTranslator`. Hãy bật quyền trong **System Settings → Privacy & Security → Screen & System Audio Recording** và mở lại app nếu macOS yêu cầu.
3. Khuyến nghị dùng tai nghe để tránh tiếng vọng. Nếu dùng tai nghe Bluetooth (AirPods), nên tắt nút **Mic** để giữ chất lượng âm thanh nghe trong hơn (chỉ bật **Mic** khi muốn ghi thêm giọng bạn).

## Lưu ý quyền riêng tư (Free Tier)

Trên gói miễn phí của Google AI Studio, dữ liệu audio/text gửi lên có thể được Google sử dụng để cải thiện mô hình. Ứng dụng không tự lưu file ghi âm thanh xuống ổ cứng; khi bật **Auto-save**, chỉ biên bản chữ (`.md`) được lưu cục bộ trên máy của bạn.

## Lịch sử phiên bản

- Xem chi tiết từng phiên bản tại [CHANGELOG.md](CHANGELOG.md), [docs/releases/v0.3.8.md](docs/releases/v0.3.8.md), [docs/releases/v0.3.7.md](docs/releases/v0.3.7.md), [docs/releases/v0.3.6.md](docs/releases/v0.3.6.md), [docs/releases/v0.3.5.md](docs/releases/v0.3.5.md), [docs/releases/v0.3.4.md](docs/releases/v0.3.4.md), [docs/releases/v0.3.3.md](docs/releases/v0.3.3.md), [docs/releases/v0.3.2.md](docs/releases/v0.3.2.md), [docs/releases/v0.3.1.md](docs/releases/v0.3.1.md), [docs/releases/v0.3.0.md](docs/releases/v0.3.0.md), [docs/releases/v0.2.0.md](docs/releases/v0.2.0.md) và [docs/releases/v0.1.0.md](docs/releases/v0.1.0.md).

## Code Signing Policy

Free code signing provided by [SignPath.io](https://signpath.io), certificate by [SignPath Foundation](https://signpath.org).

- **Team Roles:** `@haiquang` (Repository Owner, Maintainer, Committer, Reviewer & Release Approver — GitHub account protected with Multi-Factor Authentication).
- **Signing Scope & Build Integrity:** Only Windows installer binaries (`.exe` / `.msi`) built directly from this public repository's source code on official GitHub-hosted runners (`windows-latest`) via [`.github/workflows/release.yml`](.github/workflows/release.yml) are submitted for signing. Upstream third-party binaries or locally built artifacts are never signed.
- **Privacy & Security:** This open-source project contains no proprietary code, telemetry, analytics, or bundled adware. Audio and transcript data are transmitted solely to the Google Gemini API endpoint configured by the end user with their own API key; optional session transcripts (`.md`) are saved strictly locally.

## License

Dự án được phát hành theo giấy phép **GNU General Public License v3.0 (GPLv3)** — xem chi tiết trong [LICENSE](LICENSE).
