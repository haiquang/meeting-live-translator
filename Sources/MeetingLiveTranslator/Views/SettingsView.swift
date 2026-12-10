import SwiftUI
import AppKit
import MeetingCore

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var revealAPIKey = false
    @State private var showAdvancedModels = false
    @State private var showDomainPopover = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Cài đặt Meeting Live Translator")
                    .font(.headline)
                Spacer()
                Button("Xong") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            Form {
                Section("Gemini API Key (Google AI Studio Free Tier)") {
                    HStack {
                        if revealAPIKey {
                            TextField("AIza...", text: $settings.apiKey)
                                .textFieldStyle(.roundedBorder)
                        } else {
                            SecureField("AIza...", text: $settings.apiKey)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button(revealAPIKey ? "Ẩn" : "Hiện") {
                            revealAPIKey.toggle()
                        }
                    }

                    HStack {
                        Link("Lấy Free API Key tại Google AI Studio", destination: URL(string: "https://aistudio.google.com/apikey")!)
                            .font(.caption)
                        Spacer()
                        Text("Hỗ trợ biến môi trường GEMINI_API_KEY")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Dịch & Tóm tắt Live") {
                    Toggle("Bật dịch trực tiếp (tắt để chỉ ghi gốc & tóm tắt từ transcript gốc)", isOn: $settings.enableLiveTranslation)

                    Picker("Ngôn ngữ dịch đích", selection: $settings.targetLanguageCode) {
                        ForEach(TargetLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang.rawValue)
                        }
                    }
                    .disabled(!settings.enableLiveTranslation)
                    .help("Mặc định là Tiếng Việt (vi). Thay đổi ngay cả khi đang họp.")

                    HStack {
                        Text("Chuyên ngành dịch")
                        Spacer()
                        Text(TranslationDomain.resolve(id: settings.translationDomainID).displayName)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button("Chọn / Tìm...") {
                            showDomainPopover.toggle()
                        }
                        .controlSize(.small)
                        .popover(isPresented: $showDomainPopover, arrowEdge: .trailing) {
                            DomainPickerPopover(selectedDomainID: $settings.translationDomainID) {
                                showDomainPopover = false
                            }
                        }
                    }
                    .disabled(!settings.enableLiveTranslation)
                    .help("Mặc định là Bình thường. Có thể tìm kiếm và đổi chuyên ngành ngay cả khi đang họp.")

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Chu kỳ note ý chính (tự nới ±5–10s nếu đang nói):")
                            Spacer()
                            Text("\(Int(settings.summaryIntervalSeconds)) giây")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.summaryIntervalSeconds, in: 15...90, step: 5)
                    }

                    Toggle("Lọc khoảng lặng (Silence Gate - tiết kiệm 20K TPM)", isOn: $settings.enableSilenceGate)

                    Toggle("Chuẩn hóa bản dịch theo ngữ cảnh (Dịch 2 nhịp - Free Tier)", isOn: $settings.enableContextRefiner)
                        .disabled(!settings.enableLiveTranslation)
                        .help("Hiện bản dịch nháp tức thời (<2s), rồi tự động dịch chuẩn lại theo ngữ cảnh cuộc họp ngay khi hết câu.")
                }

                Section("Hiển thị & Trong suốt (Full & Mini PiP)") {
                    Toggle("Hiện ô tiếng Anh trong Mini Mode", isOn: $settings.miniShowEnglish)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Độ mờ cửa sổ chính (Full Mode):")
                            Spacer()
                            Text("\(Int((settings.fullModeOpacity * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.fullModeOpacity, in: 0.55...1.0, step: 0.05)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Độ mờ cửa sổ Mini PiP:")
                            Spacer()
                            Text("\(Int((settings.miniOpacity * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.miniOpacity, in: 0.55...1.0, step: 0.05)
                    }
                }

                Section("Tự động lưu biên bản (Auto-save)") {
                    Toggle("Tự động lưu biên bản Markdown (.md)", isOn: $settings.enableAutoSave)
                        .help("Tự động lưu sau mỗi lượt Summary, định kỳ mỗi phút, khi dừng hoặc khi thoát app.")

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Thư mục lưu:")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(settings.autoSaveDirectoryPath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .textSelection(.enabled)

                        HStack(spacing: 8) {
                            Button("Chọn thư mục...") {
                                chooseAutoSaveDirectory()
                            }
                            .controlSize(.small)

                            Button("Mở thư mục") {
                                let expanded = (settings.autoSaveDirectoryPath as NSString).expandingTildeInPath
                                let url = URL(fileURLWithPath: expanded, isDirectory: true)
                                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(url)
                            }
                            .controlSize(.small)
                        }
                    }
                    .disabled(!settings.enableAutoSave)
                }

                Section("Glossary / Ngữ cảnh cuộc họp (tùy chọn)") {
                    Text("Dán tên dự án, thành viên, thuật ngữ viết tắt để dịch chuẩn hơn:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $settings.glossaryContext)
                        .font(.callout)
                        .frame(height: 90)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                }

                Section {
                    DisclosureGroup("Nâng cao (Model IDs)", isExpanded: $showAdvancedModels) {
                        TextField("Translate Model", text: $settings.translateModel)
                        TextField("Summary Model", text: $settings.summaryModel)
                    }
                }

                Section("Lưu ý quyền riêng tư & hiển thị") {
                    Text("• Trên gói miễn phí của Google AI Studio, dữ liệu audio/transcript gửi lên có thể được Google sử dụng để cải thiện mô hình. App không tự lưu file ghi âm xuống ổ cứng; chỉ tự động lưu biên bản chữ (.md) khi bật Auto-save.\n• Khi bật \"Ẩn khỏi chia sẻ màn hình\", cửa sổ sẽ ẩn khỏi cả Meet/Zoom và công cụ chụp ảnh màn hình của macOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 540, height: 670)
        .preferredColorScheme(.dark)
    }

    private func chooseAutoSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let currentDir = (settings.autoSaveDirectoryPath as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: currentDir, isDirectory: true)

        if panel.runModal() == .OK, let url = panel.url {
            settings.autoSaveDirectoryPath = url.path
        }
    }
}
