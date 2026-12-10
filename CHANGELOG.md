# Lịch sử phiên bản

Tất cả các thay đổi đáng chú ý dành cho người dùng của **Meeting Live Translator** đều được ghi nhận tại đây.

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
