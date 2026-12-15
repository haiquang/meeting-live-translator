# Lịch sử phiên bản

Tất cả các thay đổi đáng chú ý dành cho người dùng của **Meeting Live Translator** đều được ghi nhận tại đây.

## [0.3.8] - 2026-12-15

Cải tiến chất lượng dịch live 1 lượt đúng ngữ cảnh hơn mà không tự động viết lại làm xao nhãng khi đọc, kèm nhập nhanh ngữ cảnh cuộc họp và nút dịch chuẩn theo yêu cầu trên từng dòng cho cả **macOS**, **Windows** và **Ubuntu**.

### Tính năng mới & Cải tiến

- **Tắt mặc định tự động viết lại câu (`Context Refiner` → OFF):** Chữ dịch live đứng yên dễ theo dõi, đồng thời vẫn giữ công tắc bật lại trong Cài đặt.
- **Dịch live 1 lượt bám ngữ cảnh (`Dynamic Context Carry-Over`):** Nâng cấp prompt thông dịch viên đồng thời và tự động nạp tóm tắt ngữ cảnh cuộc họp động vào `LiveTranslateClient` sau ~90 giây đầu và mỗi lần xoay phiên 6 phút.
- **Popover `Ngữ cảnh` & Nút dịch lại `✨` trên từng dòng:** Thêm ô nhập nhanh tên riêng/thuật ngữ áp dụng ngay giữa cuộc họp ngay trên header Dịch trực tiếp và nút `✨` trên từng dòng bản dịch để dịch chuẩn theo yêu cầu bất kỳ lúc nào (đầy đủ 8 ngôn ngữ).
- Chi tiết release notes xem tại [docs/releases/v0.3.8.md](docs/releases/v0.3.8.md).

## [0.3.7] - 2026-12-14

Bổ sung nút chuyển nhanh **Hiển thị: Mượt ↔ Batch** ngay trên giao diện chính và tối ưu toàn diện đường truyền + bộ nhớ ngữ cảnh cho cuộc họp dài 45–90+ phút trên cả **macOS**, **Windows** và **Ubuntu**.

### Tính năng mới & Tối ưu

- **Nút chuyển nhanh Mượt ↔ Batch (macOS, Windows & Ubuntu):** Thêm pill **Hiển thị: Mượt** / **Hiển thị: Batch** trên thanh trạng thái dưới cùng (8 ngôn ngữ, đồng bộ với *Cài đặt → Hiển thị*), chuyển đổi tức thì giữa cuộc họp mà không mất chữ đang hiển thị và đưa về cơ chế batch cũ khi tắt.
- **Chống đuối & đứng hình ở cuối cuộc họp dài:** Bật `contextWindowCompression` (`slidingWindow`) kèm fallback `1007`, tự động xoay phiên WebSocket `LiveTranslateClient` mỗi ~8 phút theo nhịp `turnComplete`, thêm `backpressure guard` chống dồn gói gửi và `fast-path` bỏ qua parse frame audio 24kHz trả về không chứa chữ.
- **Trộn System Audio + Microphone chuẩn 1.0x realtime & Giảm tải CPU (macOS):** Thêm `DualChannelPCMMixer` trộn System + Mic thành 1 luồng PCM 16kHz duy nhất, throttle `onAudioLevel` (~15 Hz), lazy-tokenize trong `SmoothTextPacer`, và đẩy auto-save Markdown ra background thread.
- Chi tiết release notes xem tại [docs/releases/v0.3.7.md](docs/releases/v0.3.7.md).

## [0.3.6] - 2026-12-14

Bản vá cải thiện trải nghiệm hàng ngày trên **macOS**: bật/tắt nóng Microphone giữa cuộc họp, đóng cửa sổ thoát sạch tiến trình khỏi Dock, và bỏ popup đòi mật khẩu Keychain khi cập nhật phiên bản mới.

### Cải tiến & Sửa lỗi

- **Bật / tắt nóng Microphone giữa phiên họp (macOS Full & Mini Mode):** Cho phép bật hoặc tắt Microphone ngay cả khi đang ghi cuộc họp mà không gián đoạn luồng thu âm hệ thống hay kết nối Gemini, kèm nút Mic gọn trên chế độ Mini và kiểm tra quyền hệ thống an toàn.
- **Sửa lỗi đóng cửa sổ nhưng còn chấm chạy dưới Dock (macOS):** Tự động lưu phiên cuối, dừng thu âm và thoát ứng dụng hoàn toàn khi đóng cửa sổ chính.
- **Loại bỏ popup mật khẩu Keychain khi cập nhật (macOS):** Chuyển lưu token Google Drive sang tệp `gdrive-tokens.json` phân quyền `0600` trong `Application Support`.
- Chi tiết release notes xem tại [docs/releases/v0.3.6.md](docs/releases/v0.3.6.md).

## [0.3.5] - 2026-12-12

Bổ sung tính năng đồng bộ Biên bản, Transcript & Bản dịch lên **Google Drive** và thiết kế lại cửa sổ **Cài đặt 5 tab** trên cả **macOS**, **Windows** và **Ubuntu**.

### Tính năng mới & Cải tiến

- **Đồng bộ Google Drive (mặc định tắt, 1 chạm kết nối):** Đăng nhập Google qua OAuth 2.0 + PKCE (phạm vi tối thiểu `drive.file`, hỗ trợ Client ID tích hợp sẵn lẫn cấu hình riêng), tự tạo cây thư mục `<Thư mục chính>/<YYYYMMDD>/` (mặc định `Summary`), đặt tên file theo tiền tố ngày giờ + tiêu đề Biên bản (`yyyyMMdd_HHmm - <Tiêu đề>`), tự động đồng bộ đúng phiên vừa tạo Biên bản xong (Transcript/Dịch `.md` + Biên bản `.docx`/`.pdf`/`.md`), kèm nút **Đẩy lên Drive** và **Mở trên Drive** trong cửa sổ Biên bản.
- **Giao diện Cài đặt mới phân 5 tab:** Chia 5 nhóm (*Chung & API*, *Dịch & Tóm tắt*, *Mô hình AI*, *Lưu trữ & Drive*, *Hiển thị*) kèm chấm trạng thái API Key / Google Drive, điều hướng gọn và đầy đủ 8 ngôn ngữ.
- Chi tiết release notes xem tại [docs/releases/v0.3.5.md](docs/releases/v0.3.5.md).

## [0.3.4] - 2026-12-12

Bổ sung bộ công cụ chủ động kiểm soát nội dung Tóm tắt và Biên bản cuộc họp trên cả **macOS**, **Windows** và **Ubuntu**.

### Tính năng mới & Cải tiến

- **Tùy chọn Lọc ngoài lề (mặc định tắt):** Đã thêm công tắc bật/tắt nhanh ngay trên thanh tiêu đề ô Tóm tắt và trong Cài đặt (đủ 8 ngôn ngữ giao diện), giúp tóm tắt trọn vẹn các cuộc trò chuyện bình thường khi tắt và tự bỏ qua kiểm tra mic/màn hình, chào hỏi chờ người hoặc tán gẫu ngoài lề khi bật trong họp công việc.
- **Xóa nhanh từng thẻ Tóm tắt (`✕`):** Cho phép loại bỏ ngay từng mốc tóm tắt không mong muốn khỏi giao diện, tệp lịch sử `.md` và nguồn tạo Biên bản cuộc họp.
- **Tạm dừng & Tiếp tục giữa phiên (`Tạm dừng` / `Tiếp tục`):** Đã thêm nút tạm dừng thu âm và tóm tắt trên cả cửa sổ chính lẫn thanh Mini để giữ nguyên phiên họp hiện tại khi nghỉ giải lao hoặc trao đổi riêng tư.
- Chi tiết release notes xem tại [docs/releases/v0.3.4.md](docs/releases/v0.3.4.md).

## [0.3.3] - 2026-12-11

Nâng cấp trải nghiệm hiển thị chữ chảy mượt liên tục, tự bám nhịp nói và giảm tải khung hình trên cả **macOS**, **Windows** và **Ubuntu**.

### Cải tiến & Sửa lỗi

- **Chữ chảy mượt liên tục (Transcript, Dịch, Tóm tắt, Gợi ý câu hỏi & Mini View):** Hiển thị từng ký tự nguyên dấu kèm dải mờ dần ở đuôi câu và bộ đệm tự cân chỉnh theo nhịp nói thực tế; giữ nguyên phần mở đầu trùng khớp khi chuẩn hóa lại câu dịch và hiện ngay ký tự đầu ở Tóm tắt.
- **Tự ngắt đoạn gọn & cuộn mượt khi họp dài:** Tự tách đoạn hội thoại dài thành các khối 3–5 dòng, cô lập phần vẽ thanh âm lượng và đồng hồ khỏi danh sách chữ, thêm nút **Mới nhất** khi cuộn xem lại trên Windows/Ubuntu và cho phép chế độ Mini tự trượt theo đuôi câu.
- **Tùy chọn Bật/Tắt trong Cài đặt:** Thêm công tắc bật hoặc tắt chế độ hiển thị chữ mượt trong phần Cài đặt (mặc định bật) cho cả 8 ngôn ngữ giao diện.
- Chi tiết release notes xem tại [docs/releases/v0.3.3.md](docs/releases/v0.3.3.md).

## [0.3.2] - 2026-12-11

Bản vá khắc phục lỗi Tóm tắt trực tiếp, Tinh chỉnh bản dịch và Gợi ý câu hỏi trên Windows & Ubuntu, cải thiện độ ổn định âm thanh micro và làm gọn gói phát hành Ubuntu.

### Cải tiến & Sửa lỗi

- **Sửa lỗi Tóm tắt trực tiếp, Tinh chỉnh bản dịch và Gợi ý câu hỏi trên Windows & Ubuntu:** Tự động chuyển sang luồng tương thích với mô hình `Gemini 4 Live`, khắc phục tình trạng không tạo được tóm tắt hoặc bị treo trạng thái đang xử lý khi lỗi kết nối, đồng thời tự dùng lời thoại gốc làm nguồn dự phòng khi bản dịch chưa kịp hoàn tất.
- **Cải thiện độ ổn định âm thanh micro:** Đồng bộ bản vá xử lý tần số lấy mẫu giúp micro Bluetooth và USB tránh trôi nhịp.
- **Làm gọn danh sách file tải Ubuntu:** Loại bỏ các tệp phụ trợ đóng gói thừa khỏi trang phát hành.
- Chi tiết release notes xem tại [docs/releases/v0.3.2.md](docs/releases/v0.3.2.md).

## [0.3.1] - 2026-12-10

Bản vá tập trung cải thiện thanh điều khiển và khả năng bật/tắt Microphone trực tiếp trên Windows.

### Cải tiến & Sửa lỗi

- **Sửa lỗi tràn và đè nút trên thanh công cụ Windows:** Gom nhóm gọn thanh điều khiển để không bị đè nút `Bắt đầu` hay mất nút `Xóa` / `Cài đặt` ở các màn hình DPI 125%–150%.
- **Bật/tắt Microphone mọi lúc với màu trạng thái rõ rệt:** Cho phép bật/tắt `Mic` ngay trong lúc đang ghi phiên họp, kèm biểu tượng tắt/bật rõ ràng.
- **Đồng bộ tần số lấy mẫu Micro trên Windows:** Hỗ trợ tốt hơn cho micro Bluetooth/USB khác tần số với thiết bị phát, kèm thông báo rõ nếu Windows chưa cấp quyền micro.
- Chi tiết release notes xem tại [docs/releases/v0.3.1.md](docs/releases/v0.3.1.md).

## [0.3.0] - 2026-12-10

Mở rộng sang **Windows** và **Ubuntu**, thiết kế lại chế độ **Mini** mảnh gọn phân 3 tab (`Dịch`, `Gốc`, `Tóm tắt`), thêm hộp thoại xác nhận khi xóa phiên và tự chuyển tóm tắt về chế độ bình thường khi tắt dịch trực tiếp.

### Tính năng mới

- **Phiên bản Windows và Ubuntu:** Hỗ trợ đầy đủ bộ cài `.exe` / `.msi` (Windows) và `.deb` / `.AppImage` (Ubuntu) với khả năng thu âm cuộc họp trực tiếp không cần cài phần mềm ảo, cùng đầy đủ bộ tính năng dịch chuyên ngành, tóm tắt, gợi ý câu hỏi và xuất biên bản Word/PDF khổ A4.
- **Chế độ Mini mảnh gọn phân 3 tab:** Thanh phụ đề nổi trải ngang, bỏ khung lồng nhau để nhìn rõ nền cuộc họp phía sau, hỗ trợ chuyển tab `Dịch` / `Gốc` / `Tóm tắt` và chỉnh nhanh độ trong suốt nền xuống tới `25%`.

### Cải tiến & Sửa lỗi

- **Xác nhận trước khi Xóa phiên (Clear):** Hiển thị hộp thoại xác nhận để tránh xóa nhầm nội dung đang hiển thị (vẫn giữ nguyên file `.md` đã tự động lưu trên máy).
- **Tóm tắt bình thường khi tắt Dịch trực tiếp:** Tự động chuyển sang tóm tắt tổng quát theo lời thoại gốc thay vì áp ngữ cảnh chuyên ngành dịch khi tắt dịch trực tiếp.
- Chi tiết release notes xem tại [docs/releases/v0.3.0.md](docs/releases/v0.3.0.md).

## [0.2.0] - 2026-12-10

Bản cập nhật lớn bổ sung tạo Biên bản cuộc họp (MoM) chuẩn A4, chọn lại lịch sử để tạo biên bản, 8 ngôn ngữ giao diện, chọn mô hình AI trong Cài đặt và tự khôi phục kết nối sau khi ngủ máy.

### Tính năng mới

- **Tạo biên bản cuộc họp chuẩn (MoM):** Tự động tổng hợp biên bản hoàn chỉnh từ tóm tắt hoặc lịch sử bằng Gemini 4 Hydrogen, có cơ chế thử lại và chuyển dự phòng sang Gemini 3.8 Flash hoặc Gemma 4 31B kèm thông báo khi xong.
- **Xuất Word (`.docx`) và PDF (`.pdf`) chuẩn khổ A4:** Đánh số trang tự động ở chân trang, chia tỷ lệ cột bảng thông minh, giữ chữ và lề cân đối khi mở in hoặc chia sẻ.
- **Chọn lịch sử cuộc họp để tạo lại biên bản:** Cho phép chọn trực tiếp các file cuộc họp đã lưu trong thư mục tự động lưu hoặc mở file `.md` từ máy để xem lại và tạo lại biên bản.
- **8 ngôn ngữ giao diện ứng dụng:** Thêm Tiếng Việt, English, Tiếng Trung giản thể, Tiếng Nhật, Tiếng Hàn, Tiếng Pháp, Tiếng Tây Ban Nha, Tiếng Đức và theo ngôn ngữ macOS, chuyển đổi tức thì không cần khởi động lại.
- **Chọn mô hình AI trong Cài đặt:** Hỗ trợ chọn nhanh từ danh sách model kèm tùy chọn ID tùy chỉnh và khôi phục mặc định.

### Cải tiến & Sửa lỗi

- **Khôi phục sau khi ngủ máy hoặc dừng rồi chạy lại:** Tự động nối lại luồng thu âm và kết nối AI khi mở lại màn hình hoặc khôi phục mạng.
- **Bố cục 4 khung khít sát và thẳng hàng:** Đồng bộ chiều cao hai hàng tiêu đề và loại bỏ khoảng hở giữa 4 khung khi dùng chế độ nền trong suốt.
- Chi tiết release notes xem tại [docs/releases/v0.2.0.md](docs/releases/v0.2.0.md).

## [0.1.0] - 2026-12-10

Phiên bản phát hành đầu tiên hỗ trợ ghi lời thoại, dịch trực tiếp, tóm tắt theo thời gian thực và gợi ý câu hỏi văn nói trên macOS.

### Tính năng mới

- **Ghi nhận âm thanh từ mọi ứng dụng họp:** Thu âm thanh toàn hệ thống hoặc lọc theo từng ứng dụng (Google Meet, Zoom, Microsoft Teams, Slack, trình duyệt) mà không cần cài thêm phần mềm ảo hay bot tham gia phòng, kèm tùy chọn bật hoặc tắt thu thêm microphone.
- **Song ngữ trực tiếp và chuẩn hóa theo ngữ cảnh:** Hiển thị lời thoại gốc và bản dịch theo thời gian thực, tự động hoàn thiện lại câu dịch khi dứt câu dựa trên ngữ cảnh cuộc họp và bảng thuật ngữ Glossary.
- **Hỗ trợ 8 ngôn ngữ dịch và 26 chuyên ngành tìm kiếm nhanh:** Đổi ngay ngôn ngữ đích (mặc định là tiếng Việt) và chuyên ngành dịch (mặc định là Bình thường) trong lúc họp để thuật ngữ chuyên môn được giữ chuẩn xác.
- **Tùy chọn bật hoặc tắt dịch trực tiếp:** Cho phép chuyển nhanh sang chế độ chỉ ghi lời thoại gốc và tóm tắt trực tiếp từ lời thoại gốc.
- **Ghi chú ý chính theo chu kỳ và Tổng kết chặng:** Trích xuất ý chính theo từng mốc thời gian và tự động gộp thành Tổng kết chặng giúp họp nhiều giờ vẫn bám sát ngữ cảnh mà không tràn giới hạn token miễn phí.
- **Gợi ý câu hỏi văn nói:** Tạo nhanh 1 đến 2 phương án câu hỏi tự nhiên bằng đúng ngôn ngữ cuộc họp dựa trên nội dung vừa thảo luận.
- **Giao diện linh hoạt và riêng tư:** Chuyển đổi nhanh giữa cửa sổ đầy đủ và thanh phụ đề nổi qua `⌘⇧M`, chỉnh độ trong suốt nền cửa sổ mà vẫn giữ chữ sắc nét, và ẩn cửa sổ khi chia sẻ màn hình.
- **Tự động lưu biên bản Markdown:** Tự động lưu biên bản cuộc họp xuống thư mục cục bộ khi cập nhật tóm tắt, khi dừng và khi thoát ứng dụng.

### Cài đặt & Yêu cầu

- Hỗ trợ macOS 14 trở lên cùng Gemini API Key miễn phí từ Google AI Studio.
- Chi tiết release notes xem tại [docs/releases/v0.1.0.md](docs/releases/v0.1.0.md).
